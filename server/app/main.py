"""FastAPI application entrypoint implementing all 11 /v1 endpoints."""

from __future__ import annotations

from collections import OrderedDict
from contextlib import asynccontextmanager
from datetime import datetime, timezone
import hmac
import json
import math
import os
import re
import uuid

from fastapi import Depends, FastAPI, Query, Request
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
import httpx
from starlette.exceptions import HTTPException as StarletteHTTPException

from .auth import (
    AuthManager,
    generate_recovery_code,
    get_auth_dependency,
    get_auth_details_dependency,
    hash_password,
    hash_recovery_code,
    normalize_email,
    verify_password,
)
from .config import Settings
from .db import Database
from .engine_pool import StockfishPool
from .landing import load_release_metadata, render_landing_html
from .models import (
    AiCoachRequest,
    AiCoachResponse,
    ApiError,
    AuthMeResponse,
    AuthResponse,
    ChangePasswordRequest,
    EngineAnalyzeRequest,
    EngineBotRequest,
    EngineGameRequest,
    EnginePlayoutRequest,
    GuestAuthRequest,
    LoginRequest,
    RecoverPasswordRequest,
    RegisterRequest,
    SyncPushRequest,
)
from .syzygy import SyzygyService
from .sync_merge import default_sync_state, merge_sync_state


def _error_response(
    status_code: int,
    code: str,
    message: str,
    request_id: str,
    *,
    details: dict | None = None,
    retry_after_ms: int | None = None,
) -> JSONResponse:
    body = {
        "error": {
            "code": code,
            "message": message,
            "details": details,
            "request_id": request_id,
            "retry_after_ms": retry_after_ms,
        }
    }
    headers = {"X-Request-Id": request_id}
    if status_code in (429, 503, 504):
        ms = 1500 if retry_after_ms is None else max(0, retry_after_ms)
        body["error"]["retry_after_ms"] = ms
        headers["Retry-After"] = str(max(1, math.ceil(ms / 1000.0)))
    return JSONResponse(status_code=status_code, content=body, headers=headers)


def create_app(settings: Settings | None = None) -> FastAPI:
    cfg = settings or Settings.from_env()
    db = Database(cfg.db_path, cfg.lichess_daily_url)
    auth = AuthManager(cfg, db)
    pool = StockfishPool(cfg, db)
    syzygy = SyzygyService(db, cfg.syzygy_upstream_url)
    ai_coach_cache: OrderedDict[str, str] = OrderedDict()
    require_user = get_auth_dependency(auth)
    require_user_details = get_auth_details_dependency(auth)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        await pool.start()
        try:
            yield
        finally:
            await pool.stop()

    app = FastAPI(title="ChessMind Unified Backend", version="2.1.0", lifespan=lifespan)

    static_dir = os.path.join(os.path.dirname(__file__), "static")
    if os.path.isdir(static_dir):
        app.mount("/static", StaticFiles(directory=static_dir), name="static")

    @app.middleware("http")
    async def correlation_and_size_middleware(request: Request, call_next):
        req_id = request.headers.get("X-Request-Id", "").strip()
        if not req_id or len(req_id) > 128:
            req_id = f"req_{uuid.uuid4().hex[:16]}"
        request.state.request_id = req_id

        cl_raw = request.headers.get("Content-Length")
        if cl_raw and cl_raw.isdigit() and int(cl_raw) > cfg.max_body_bytes:
            return _error_response(
                413,
                "VALIDATION_ERROR",
                f"Request body exceeds maximum {cfg.max_body_bytes} bytes.",
                req_id,
            )
        if request.method in ("POST", "PUT", "PATCH"):
            raw_body = await request.body()
            if len(raw_body) > cfg.max_body_bytes:
                return _error_response(
                    413,
                    "VALIDATION_ERROR",
                    f"Request body exceeds maximum {cfg.max_body_bytes} bytes.",
                    req_id,
                )

        response = await call_next(request)
        response.headers["X-Request-Id"] = req_id
        return response

    @app.exception_handler(ApiError)
    async def api_error_handler(request: Request, exc: ApiError):
        req_id = getattr(request.state, "request_id", f"req_{uuid.uuid4().hex[:12]}")
        return _error_response(
            exc.status_code,
            exc.code,
            exc.message,
            req_id,
            details=exc.details,
            retry_after_ms=exc.retry_after_ms,
        )

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request, exc: RequestValidationError):
        req_id = getattr(request.state, "request_id", f"req_{uuid.uuid4().hex[:12]}")
        errs = exc.errors()
        is_json_decode = any(e.get("type") == "json_invalid" for e in errs)
        safe_errs = jsonable_encoder(errs[:5], custom_encoder={BaseException: str})
        return _error_response(
            400 if is_json_decode else 422,
            "VALIDATION_ERROR",
            "Request validation failed.",
            req_id,
            details={"errors": safe_errs},
        )

    @app.exception_handler(StarletteHTTPException)
    async def http_exception_handler(request: Request, exc: StarletteHTTPException):
        req_id = getattr(request.state, "request_id", f"req_{uuid.uuid4().hex[:12]}")
        status = int(exc.status_code)
        code_map = {
            401: "AUTH_MISSING",
            403: "AUTH_INVALID",
            404: "NOT_FOUND",
            405: "VALIDATION_ERROR",
            429: "RATE_LIMITED",
            502: "UPSTREAM_ERROR",
            503: "ENGINE_BUSY",
            504: "ENGINE_TIMEOUT",
        }
        code = code_map.get(status, "VALIDATION_ERROR" if 400 <= status < 500 else "INTERNAL_ERROR")
        detail = str(exc.detail) if exc.detail else f"HTTP {status}"
        return _error_response(status, code, detail, req_id)

    @app.exception_handler(Exception)
    async def unhandled_error_handler(request: Request, exc: Exception):
        req_id = getattr(request.state, "request_id", f"req_{uuid.uuid4().hex[:12]}")
        return _error_response(500, "INTERNAL_ERROR", f"Internal server error: {type(exc).__name__}", req_id)

    @app.get("/v1/health")
    async def get_health(request: Request):
        try:
            c = db.counts()
        except Exception as exc:
            req_id = getattr(request.state, "request_id", f"req_{uuid.uuid4().hex[:12]}")
            return _error_response(503, "INTERNAL_ERROR", f"SQLite unreachable: {exc}", req_id, retry_after_ms=2000)
        return {
            "status": "ok" if pool.ready else "degraded",
            "version": "2.1.0",
            "auth_modes": ["bearer", "guest", "email_password", "legacy_key"],
            "ai_coach_ready": bool(cfg.ai_api_key),
            "ai_coach_model": cfg.ai_model if cfg.ai_api_key else None,
            "stockfish_ready": pool.ready,
            "stockfish_version": pool.version,
            "puzzles_count": c["puzzles_count"],
            "openings_count": c["openings_count"],
            "syzygy_cached_count": c["syzygy_cached_count"],
            "active_analyses": pool.active_analyses,
            "max_concurrent_analyses": cfg.max_concurrent_analyses,
            "server_time_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        }

    @app.post("/v1/auth/guest", response_model=AuthResponse)
    async def post_auth_guest(req: GuestAuthRequest, request: Request):
        auth.check_ip_rate_limit(request)
        user, token = db.provision_guest(
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
        )
        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="guest",
            email=None,
            display_name=user.get("display_name"),
            session_token=token,
            recovery_code=None,
        )

    @app.post("/v1/auth/register", response_model=AuthResponse, status_code=201)
    async def post_auth_register(req: RegisterRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        pw_hash = hash_password(req.password)
        recovery_code = generate_recovery_code()
        rec_hash = hash_recovery_code(recovery_code)

        guest_uid: str | None = None
        if req.guest_token:
            g_user = db.lookup_session_user(req.guest_token.strip())
            if g_user is not None and g_user.get("account_type") == "guest":
                guest_uid = str(g_user["user_id"])

        user, token = db.register_user(
            email=email,
            password_hash=pw_hash,
            recovery_code_hash=rec_hash,
            display_name=req.display_name,
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
        )

        merged_ts, merged_state = db.merge_guest_and_client_into_account(
            target_user_id=str(user["user_id"]),
            guest_user_id=guest_uid,
            client_updated_at=req.client_updated_at,
            client_state=req.client_state,
            merge_fn=merge_sync_state,
        )

        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="registered",
            email=email,
            display_name=user.get("display_name"),
            session_token=token,
            recovery_code=recovery_code,
            server_updated_at=merged_ts,
            merged_state=merged_state,
        )

    @app.post("/v1/auth/login", response_model=AuthResponse)
    async def post_auth_login(req: LoginRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        user = db.get_user_auth_by_email(email)
        if user is None or not verify_password(req.password, user.get("password_hash")):
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or password.")

        guest_uid: str | None = None
        if req.guest_token:
            g_user = db.lookup_session_user(req.guest_token.strip())
            if g_user is not None and g_user.get("account_type") == "guest":
                guest_uid = str(g_user["user_id"])

        token = db.create_session(
            user_id=str(user["user_id"]),
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
            prefix="cm_usr_",
        )

        merged_ts, merged_state = db.merge_guest_and_client_into_account(
            target_user_id=str(user["user_id"]),
            guest_user_id=guest_uid,
            client_updated_at=req.client_updated_at,
            client_state=req.client_state,
            merge_fn=merge_sync_state,
        )

        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="registered",
            email=email,
            display_name=user.get("display_name"),
            session_token=token,
            recovery_code=None,
            server_updated_at=merged_ts,
            merged_state=merged_state,
        )

    @app.get("/v1/auth/me", response_model=AuthMeResponse)
    async def get_auth_me(user_info: dict = Depends(require_user_details)):
        return AuthMeResponse(
            user_id=str(user_info["user_id"]),
            account_type=str(user_info["account_type"]),
            email=user_info.get("email"),
            display_name=user_info.get("display_name"),
            created_at=user_info.get("created_at"),
        )

    @app.post("/v1/auth/change-password")
    async def post_auth_change_password(
        req: ChangePasswordRequest,
        user_info: dict = Depends(require_user_details),
    ):
        if user_info.get("account_type") != "registered":
            raise ApiError(400, "VALIDATION_ERROR", "Password change requires a registered account.")
        uid = str(user_info["user_id"])
        full_user = db.get_user_auth_by_id(uid)
        if full_user is None or not verify_password(req.current_password, full_user.get("password_hash")):
            raise ApiError(401, "INVALID_CREDENTIALS", "Current password is incorrect.")
        new_hash = hash_password(req.new_password)
        db.update_user_credentials(
            user_id=uid,
            new_password_hash=new_hash,
            revoke_other_sessions=True,
            keep_raw_token=user_info.get("raw_token"),
        )
        return {"status": "ok"}

    @app.post("/v1/auth/recover", response_model=AuthResponse)
    async def post_auth_recover(req: RecoverPasswordRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        user = db.get_user_auth_by_email(email)
        if user is None or not user.get("recovery_code_hash"):
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or recovery code.")
        provided_hash = hash_recovery_code(req.recovery_code)
        if not hmac.compare_digest(provided_hash, str(user["recovery_code_hash"])):
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or recovery code.")

        new_pw_hash = hash_password(req.new_password)
        next_recovery_code = generate_recovery_code()
        next_recovery_hash = hash_recovery_code(next_recovery_code)
        uid = str(user["user_id"])
        db.update_user_credentials(
            user_id=uid,
            new_password_hash=new_pw_hash,
            new_recovery_code_hash=next_recovery_hash,
            revoke_other_sessions=True,
            keep_raw_token=None,
        )
        token = db.create_session(
            user_id=uid,
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
            prefix="cm_usr_",
        )
        return AuthResponse(
            user_id=uid,
            account_type="registered",
            email=email,
            display_name=user.get("display_name"),
            session_token=token,
            recovery_code=next_recovery_code,
        )

    @app.post("/v1/auth/logout")
    async def post_auth_logout(user_info: dict = Depends(require_user_details)):
        raw_tok = user_info.get("raw_token")
        if raw_tok and user_info.get("account_type") in ("guest", "registered"):
            db.revoke_session(str(raw_tok))
        return {"status": "ok"}

    @app.post("/v1/engine/analyze")
    async def post_engine_analyze(req: EngineAnalyzeRequest, _user: str = Depends(require_user)):
        return await pool.analyze(
            req.fen,
            req.depth or 12,
            req.movetime_ms or 1200,
            req.multipv or 1,
        )

    @app.post("/v1/engine/game")
    async def post_engine_game(req: EngineGameRequest, _user: str = Depends(require_user)):
        return await pool.analyze_game(req)

    @app.post("/v1/engine/playout")
    async def post_engine_playout(req: EnginePlayoutRequest, _user: str = Depends(require_user)):
        return await pool.playout(
            req.fen,
            req.skill_level if req.skill_level is not None else 20,
            req.movetime_ms or 400,
            bool(req.explain),
            req.mode or "free",
        )

    @app.post("/v1/engine/bot")
    async def post_engine_bot(req: EngineBotRequest, _user: str = Depends(require_user)):
        return await pool.bot_move(req.fen, req.elo, req.movetime_ms)

    @app.get("/v1/puzzles/query")
    async def get_puzzles_query(
        _user: str = Depends(require_user),
        theme: str | None = Query(default=None, max_length=256),
        min_elo: int = Query(default=200, ge=200, le=3200),
        max_elo: int = Query(default=3200, ge=200, le=3200),
        q: str | None = Query(default=None, max_length=100),
        limit: int = Query(default=20, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=250000),
        seed: int | None = Query(default=None),
    ):
        return db.query_puzzles(
            theme=theme,
            min_elo=min_elo,
            max_elo=max_elo,
            q=q,
            limit=limit,
            offset=offset,
            seed=seed,
        )

    @app.get("/v1/puzzles/daily")
    async def get_puzzles_daily(_user: str = Depends(require_user)):
        return await db.get_daily_puzzle()

    @app.get("/v1/openings/search")
    async def get_openings_search(
        _user: str = Depends(require_user),
        q: str | None = Query(default=None, max_length=120),
        fen: str | None = Query(default=None, min_length=15, max_length=128),
        moves_uci: str | None = Query(default=None, max_length=512),
        elo_band: str = Query(default="all", pattern="^(all|under1400|1400_1900|1900_plus)$"),
        limit: int = Query(default=25, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=1000000),
    ):
        return db.search_openings(
            q=q,
            fen=fen,
            moves_uci=moves_uci,
            elo_band=elo_band,
            limit=limit,
            offset=offset,
        )

    @app.get("/v1/syzygy/probe")
    async def get_syzygy_probe(
        _user: str = Depends(require_user),
        fen: str = Query(..., min_length=15, max_length=128),
    ):
        return await syzygy.probe(fen)

    @app.get("/", response_class=HTMLResponse)
    async def get_landing():
        counts = db.counts()
        release = load_release_metadata(cfg.apk_download_path, cfg.release_meta_path)
        return HTMLResponse(
            content=render_landing_html(
                puzzles_count=counts["puzzles_count"],
                openings_count=counts["openings_count"],
                release=release,
            )
        )

    @app.get("/download/chessmind-latest.apk")
    async def get_latest_apk():
        if not os.path.isfile(cfg.apk_download_path):
            raise ApiError(404, "APK_NOT_FOUND", "Latest APK is not uploaded yet.")
        release = load_release_metadata(cfg.apk_download_path, cfg.release_meta_path)
        dl_name = str(release.get("filename") or "ChessMind-Latest-Release.apk")
        return FileResponse(
            path=cfg.apk_download_path,
            filename=dl_name,
            media_type="application/vnd.android.package-archive",
            headers={
                "Cache-Control": "public, max-age=86400",
                "Accept-Ranges": "bytes",
                "X-Content-Type-Options": "nosniff",
            },
        )

    @app.post("/v1/ai/coach", response_model=AiCoachResponse)
    async def post_ai_coach(req: AiCoachRequest, _user: str = Depends(require_user)):
        if not cfg.ai_api_key:
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "المدرب الذكي الافتراضي غير مفعّل حالياً على السيرفر — يمكنك تبديل الموديل أو إضافة مفتاح AI خاص بك من الإعدادات."
                if req.locale == "ar"
                else "Default AI Coach is currently unavailable — you can switch the model or add your own AI API key in Settings.",
            )

        cache_key = f"{req.locale}|{req.fen.strip()}|{req.last_move or ''}|{req.best_move or ''}|{req.question.strip().lower()}"
        if cache_key in ai_coach_cache:
            ai_coach_cache.move_to_end(cache_key)
            return AiCoachResponse(
                answer=ai_coach_cache[cache_key],
                provider="sovereigneg",
                model=cfg.ai_model,
                cached=True,
            )

        sys_prompt = (
            "أنت مدرب شطرنج دولي محترف داخل تطبيق ChessMind. "
            "اشرح بالعربية الواضحة والمختصرة (3 إلى 5 جمل كحد أقصى) بالاعتماد حصراً على الـ FEN وتقييم Stockfish المرفقين، ولا تخترع نقلات غير قانونية."
            if req.locale == "ar"
            else "You are an International Master chess coach inside ChessMind. "
            "Respond concisely (3–5 sentences max) grounded strictly in the provided FEN and Stockfish evaluation; never hallucinate illegal moves."
        )
        user_msg = (
            f"FEN: {req.fen}\n"
            f"Last move: {req.last_move or 'N/A'}\n"
            f"Engine best move: {req.best_move or 'N/A'}\n"
            f"Engine eval: {req.eval_text or 'N/A'}\n"
            f"Question: {req.question}"
        )

        try:
            async with httpx.AsyncClient(timeout=32.0) as client:
                resp = await client.post(
                    f"{cfg.ai_base_url}/chat/completions",
                    headers={
                        "Authorization": f"Bearer {cfg.ai_api_key}",
                        "Content-Type": "application/json",
                    },
                    json={
                        "model": cfg.ai_model,
                        "messages": [
                            {"role": "system", "content": sys_prompt},
                            {"role": "user", "content": user_msg},
                        ],
                        "temperature": 0.35,
                        "max_tokens": 900,
                        "chat_template_kwargs": {"enable_thinking": False},
                    },
                )
        except Exception:
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "خدمة المدرب الذكي الافتراضي خارجة عن الخدمة مؤقتاً — يمكنك تبديل الموديل أو إضافة مفتاح AI خاص بك من الإعدادات."
                if req.locale == "ar"
                else "Default AI Coach is temporarily unreachable — you can switch the model or add your own AI API key in Settings.",
            )

        if resp.status_code < 200 or resp.status_code >= 300:
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                f"المدرب الذكي الافتراضي خارج الخدمة حالياً (HTTP {resp.status_code}) — يمكنك تبديل الموديل أو إضافة مفتاح AI خاص بك من الإعدادات."
                if req.locale == "ar"
                else f"Default AI Coach is currently out of service (HTTP {resp.status_code}) — you can switch the model or add your own API key in Settings.",
            )

        try:
            data = resp.json()
            msg_obj = data["choices"][0]["message"] if data.get("choices") else {}
            raw_content = msg_obj.get("content") or ""
            answer = re.sub(r"<think>[\s\S]*?</think>", "", str(raw_content)).strip()
        except Exception:
            answer = ""

        if not answer:
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "لم يرجع المدرب الذكي رداً صالحاً — يمكنك تجربة مزوّد AI آخر من الإعدادات."
                if req.locale == "ar"
                else "Default AI Coach returned an empty response — you can configure another provider in Settings.",
            )

        ai_coach_cache[cache_key] = answer
        if len(ai_coach_cache) > 512:
            ai_coach_cache.popitem(last=False)

        return AiCoachResponse(
            answer=answer,
            provider="sovereigneg",
            model=cfg.ai_model,
            cached=False,
        )

    @app.get("/v1/sync")
    async def get_sync(user_id: str = Depends(require_user)):
        initialized, server_ts, state = db.read_sync_state(user_id)
        return {
            "schema_version": 1,
            "initialized": initialized,
            "server_updated_at": server_ts,
            "state": state if state is not None else default_sync_state(),
        }

    @app.post("/v1/sync")
    async def post_sync(req: SyncPushRequest, user_id: str = Depends(require_user)):
        new_ts, merged_state, conflicts = db.transactional_merge_sync(
            user_id,
            lambda s_ts, s_state: merge_sync_state(s_ts, s_state, req.client_updated_at, req.state),
        )
        return {
            "schema_version": 1,
            "server_updated_at": new_ts,
            "state": merged_state,
            "conflict_resolutions": conflicts,
        }

    return app


app = create_app()
