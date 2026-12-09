"""FastAPI application entrypoint implementing all 11 /v1 endpoints."""

from __future__ import annotations

import base64
from collections import OrderedDict
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from email.message import EmailMessage
import hashlib
import hmac
import io
import json
import math
import os
import re
import smtplib
import time
from typing import Any
import uuid

import chess.pgn
from fastapi import Depends, FastAPI, Query, Request, WebSocket, WebSocketDisconnect
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, StreamingResponse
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
    ClubMessageRequest,
    CreateClubRequest,
    DailyAttemptRequest,
    EngineAnalyzeRequest,
    EngineBotRequest,
    EngineGameRequest,
    EnginePlayoutRequest,
    ForgotPasswordRequest,
    FriendRequestBody,
    FriendRespondBody,
    GuestAuthRequest,
    LoginRequest,
    MpCreateRoomRequest,
    MpJoinRoomRequest,
    MpQueueRequest,
    OAuthAppleRequest,
    OAuthGoogleRequest,
    RecoverPasswordRequest,
    RegisterRequest,
    ResetPasswordRequest,
    ShareGameRequest,
    SyncPushRequest,
)
from .multiplayer import MultiplayerHub
from .share_viewer import render_shared_game_html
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
    mp_hub = MultiplayerHub(db)
    ai_coach_cache: OrderedDict[str, str] = OrderedDict()
    require_user = get_auth_dependency(auth)
    require_user_details = get_auth_details_dependency(auth)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        await pool.start()
        mp_hub.start_watchdog()
        try:
            yield
        finally:
            await mp_hub.stop_watchdog()
            await pool.stop()

    app = FastAPI(title="ChessMind Unified Backend", version="2.2.0", lifespan=lifespan)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
    )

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
            "version": "2.2.0",
            "auth_modes": ["bearer", "guest", "email_password", "legacy_key"],
            "ai_coach_ready": bool(cfg.ai_api_key),
            "ai_coach_model": cfg.ai_model if cfg.ai_api_key else None,
            "ai_daily_quota": cfg.ai_daily_quota_per_user,
            "stockfish_ready": pool.ready,
            "stockfish_version": pool.version,
            "puzzles_count": c["puzzles_count"],
            "openings_count": c["openings_count"],
            "syzygy_cached_count": c["syzygy_cached_count"],
            "eval_cached_count": c.get("eval_cached_count", 0),
            "ai_cached_count": c.get("ai_cached_count", 0),
            "mp_active_games": mp_hub.active_games_count,
            "mp_games_count": c.get("mp_games_count", 0),
            "shared_games_count": c.get("shared_games_count", 0),
            "nnue_download_available": bool(cfg.nnue_download_path and os.path.isfile(cfg.nnue_download_path)),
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

    @app.get("/v1/auth/providers")
    async def get_auth_providers():
        return {
            "google_enabled": bool(cfg.google_oauth_client_id),
            "apple_enabled": bool(cfg.apple_client_id),
            "email_reset_enabled": bool(cfg.smtp_host),
        }

    def _b64url_decode(raw: str) -> bytes:
        pad = "=" * ((4 - len(raw) % 4) % 4)
        return base64.urlsafe_b64decode(raw + pad)

    def _verify_rs256_pkcs1(signing_input: bytes, signature: bytes, n_b64: str, e_b64: str) -> bool:
        n = int.from_bytes(_b64url_decode(n_b64), "big")
        e = int.from_bytes(_b64url_decode(e_b64), "big")
        k = (n.bit_length() + 7) // 8
        if len(signature) != k:
            return False
        s_int = int.from_bytes(signature, "big")
        m_int = pow(s_int, e, n)
        em = m_int.to_bytes(k, "big")
        digest = hashlib.sha256(signing_input).digest()
        # DER prefix for SHA-256 DigestInfo
        prefix = bytes.fromhex("3031300d060960864801650304020105000420")
        t = prefix + digest
        ps_len = k - len(t) - 3
        if ps_len < 8:
            return False
        expected = b"\x00\x01" + (b"\xff" * ps_len) + b"\x00" + t
        return hmac.compare_digest(em, expected)

    @app.post("/v1/auth/oauth/google", response_model=AuthResponse)
    async def post_oauth_google(req: OAuthGoogleRequest, request: Request):
        auth.check_ip_rate_limit(request)
        if not cfg.google_oauth_client_id:
            raise ApiError(
                503,
                "OAUTH_NOT_CONFIGURED",
                "Google Sign-In is not configured on the server yet (set GOOGLE_OAUTH_CLIENT_ID).",
            )
        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                resp = await client.get(
                    "https://oauth2.googleapis.com/tokeninfo",
                    params={"id_token": req.id_token},
                )
        except Exception as exc:
            raise ApiError(502, "UPSTREAM_ERROR", f"Google token verification failed: {exc}") from exc
        if resp.status_code != 200:
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid Google ID token.")
        info = resp.json()
        aud = str(info.get("aud") or "")
        allowed_auds = {a.strip() for a in cfg.google_oauth_client_id.split(",") if a.strip()}
        if aud not in allowed_auds:
            raise ApiError(401, "INVALID_CREDENTIALS", "Google token audience mismatch.")
        sub = str(info.get("sub") or "").strip()
        if not sub:
            raise ApiError(401, "INVALID_CREDENTIALS", "Google token missing subject.")
        user, token = db.oauth_login_or_register(
            provider="google",
            sub=sub,
            email=info.get("email"),
            display_name=info.get("name"),
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
        )
        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="registered",
            email=user.get("email"),
            display_name=user.get("display_name"),
            session_token=token,
        )

    @app.post("/v1/auth/oauth/apple", response_model=AuthResponse)
    async def post_oauth_apple(req: OAuthAppleRequest, request: Request):
        auth.check_ip_rate_limit(request)
        if not cfg.apple_client_id:
            raise ApiError(
                503,
                "OAUTH_NOT_CONFIGURED",
                "Sign in with Apple is not configured on the server yet (set APPLE_CLIENT_ID).",
            )
        parts = req.identity_token.split(".")
        if len(parts) != 3:
            raise ApiError(401, "INVALID_CREDENTIALS", "Malformed Apple identity token.")
        try:
            header = json.loads(_b64url_decode(parts[0]))
            claims = json.loads(_b64url_decode(parts[1]))
            signature = _b64url_decode(parts[2])
        except Exception as exc:
            raise ApiError(401, "INVALID_CREDENTIALS", f"Malformed Apple JWT: {exc}") from exc

        kid = str(header.get("kid") or "")
        alg = str(header.get("alg") or "")
        if alg != "RS256" or not kid:
            raise ApiError(401, "INVALID_CREDENTIALS", "Unsupported Apple JWT algorithm.")

        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                jwks_resp = await client.get("https://appleid.apple.com/auth/keys")
            jwks = jwks_resp.json().get("keys", []) if jwks_resp.status_code == 200 else []
        except Exception as exc:
            raise ApiError(502, "UPSTREAM_ERROR", f"Apple JWKS lookup failed: {exc}") from exc

        matched_key = next((k for k in jwks if k.get("kid") == kid), None)
        if not matched_key:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple signing key not found.")
        signing_input = f"{parts[0]}.{parts[1]}".encode("ascii")
        if not _verify_rs256_pkcs1(signing_input, signature, str(matched_key["n"]), str(matched_key["e"])):
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple JWT signature invalid.")

        if str(claims.get("iss") or "") != "https://appleid.apple.com":
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid Apple issuer.")
        if str(claims.get("aud") or "") != cfg.apple_client_id:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple audience mismatch.")
        if float(claims.get("exp") or 0) < time.time():
            raise ApiError(401, "INVALID_CREDENTIALS", "Expired Apple identity token.")
        sub = str(claims.get("sub") or "").strip()
        if not sub:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple token missing subject.")

        user, token = db.oauth_login_or_register(
            provider="apple",
            sub=sub,
            email=claims.get("email"),
            display_name=req.display_name,
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
        )
        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="registered",
            email=user.get("email"),
            display_name=user.get("display_name"),
            session_token=token,
        )

    def _send_reset_email(to_email: str, code: str) -> bool:
        if not cfg.smtp_host:
            return False
        try:
            msg = EmailMessage()
            msg["Subject"] = "ChessMind Password Reset Code"
            msg["From"] = cfg.smtp_from_email
            msg["To"] = to_email
            msg.set_content(
                f"Your ChessMind password reset code is: {code}\n"
                "This code expires in 15 minutes.\n"
                "كود استعادة كلمة المرور في تشيس مايند: "
                f"{code}\n"
            )
            with smtplib.SMTP(cfg.smtp_host, cfg.smtp_port, timeout=10) as smtp:
                smtp.starttls()
                if cfg.smtp_user and cfg.smtp_password:
                    smtp.login(cfg.smtp_user, cfg.smtp_password)
                smtp.send_message(msg)
            return True
        except Exception:
            return False

    @app.post("/v1/auth/password/forgot")
    async def post_password_forgot(req: ForgotPasswordRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        created = db.create_password_reset_code(email)
        sent_email = False
        dev_code: str | None = None
        if created is not None:
            code, _ = created
            sent_email = _send_reset_email(email, code)
            if cfg.expose_dev_reset_code:
                dev_code = code
        out: dict[str, Any] = {
            "status": "ok",
            "email_sent": sent_email,
            "smtp_configured": bool(cfg.smtp_host),
        }
        if dev_code is not None:
            out["dev_code"] = dev_code
        return out

    @app.post("/v1/auth/password/reset", response_model=AuthResponse)
    async def post_password_reset(req: ResetPasswordRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        new_pw_hash = hash_password(req.new_password)
        user = db.consume_password_reset_code(email, req.code, new_pw_hash)
        uid = str(user["user_id"])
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
            email=user.get("email"),
            display_name=user.get("display_name"),
            session_token=token,
        )

    @app.post("/v1/auth/password/change")
    async def post_auth_password_change_alias(
        req: ChangePasswordRequest,
        user_info: dict = Depends(require_user_details),
    ):
        return await post_auth_change_password(req, user_info)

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

    def _current_release() -> dict[str, Any]:
        return load_release_metadata(
            cfg.apk_download_path,
            cfg.release_meta_path,
            apk_full_path=cfg.apk_full_download_path,
            apk_lite_path=cfg.apk_lite_download_path,
        )

    def _apk_response(path: str, filename: str) -> FileResponse:
        if not path or not os.path.isfile(path):
            raise ApiError(404, "APK_NOT_FOUND", "Requested APK is not uploaded yet.")
        return FileResponse(
            path=path,
            filename=filename,
            media_type="application/vnd.android.package-archive",
            headers={
                "Cache-Control": "public, max-age=86400",
                "Accept-Ranges": "bytes",
                "X-Content-Type-Options": "nosniff",
            },
        )

    @app.get("/", response_class=HTMLResponse)
    async def get_landing():
        counts = db.counts()
        release = _current_release()
        return HTMLResponse(
            content=render_landing_html(
                puzzles_count=counts["puzzles_count"],
                openings_count=counts["openings_count"],
                release=release,
            )
        )

    @app.get("/v1/release")
    async def get_release_manifest():
        return _current_release()

    @app.get("/download/chessmind-latest.apk")
    async def get_latest_apk():
        release = _current_release()
        full_path = cfg.apk_full_download_path.strip() or cfg.apk_download_path
        dl_name = str(release.get("filename") or "ChessMind-Latest-Release.apk")
        return _apk_response(full_path, dl_name)

    @app.get("/download/chessmind-full.apk")
    async def get_full_apk():
        release = _current_release()
        editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
        full_ed = editions.get("full") if isinstance(editions.get("full"), dict) else {}
        full_path = cfg.apk_full_download_path.strip() or cfg.apk_download_path
        dl_name = str(full_ed.get("filename") or release.get("filename") or "ChessMind-Full.apk")
        return _apk_response(full_path, dl_name)

    @app.get("/download/chessmind-lite.apk")
    async def get_lite_apk():
        release = _current_release()
        editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
        lite_ed = editions.get("lite") if isinstance(editions.get("lite"), dict) else {}
        dl_name = str(lite_ed.get("filename") or "ChessMind-Lite.apk")
        return _apk_response(cfg.apk_lite_download_path.strip(), dl_name)

    @app.get("/v1/nnue/manifest")
    async def get_nnue_manifest():
        nnue_path = cfg.nnue_download_path.strip()
        available = bool(nnue_path and os.path.isfile(nnue_path))
        size_bytes = os.path.getsize(nnue_path) if available else 0
        return {
            "available": available,
            "filename": "nn-1a298aa575a0.nnue",
            "size_bytes": size_bytes,
            "sha256": cfg.nnue_sha256,
            "download_path": "/download/nnue/nn-1a298aa575a0.nnue",
        }

    @app.get("/download/nnue/nn-1a298aa575a0.nnue")
    async def get_nnue_file():
        nnue_path = cfg.nnue_download_path.strip()
        if not nnue_path or not os.path.isfile(nnue_path):
            raise ApiError(404, "NNUE_NOT_FOUND", "NNUE network file is not uploaded on server yet.")
        return FileResponse(
            path=nnue_path,
            filename="nn-1a298aa575a0.nnue",
            media_type="application/octet-stream",
            headers={
                "Cache-Control": "public, max-age=2592000",
                "Accept-Ranges": "bytes",
                "X-Content-Type-Options": "nosniff",
            },
        )

    def _build_ai_prompts(req: AiCoachRequest) -> tuple[str, str, str]:
        cache_key = f"{cfg.ai_model}|{req.locale}|{req.fen.strip()}|{req.last_move or ''}|{req.best_move or ''}|{req.question.strip().lower()}"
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
        return cache_key, sys_prompt, user_msg

    @app.post("/v1/ai/coach", response_model=AiCoachResponse)
    async def post_ai_coach(req: AiCoachRequest, user_id: str = Depends(require_user)):
        cache_key, sys_prompt, user_msg = _build_ai_prompts(req)
        if cache_key in ai_coach_cache:
            ai_coach_cache.move_to_end(cache_key)
            return AiCoachResponse(
                answer=ai_coach_cache[cache_key],
                provider="sovereigneg",
                model=cfg.ai_model,
                cached=True,
            )

        db_hit = db.get_cached_ai_coach(cache_key)
        if db_hit is not None:
            ans_cached, model_cached = db_hit
            ai_coach_cache[cache_key] = ans_cached
            if len(ai_coach_cache) > 512:
                ai_coach_cache.popitem(last=False)
            return AiCoachResponse(
                answer=ans_cached,
                provider="sovereigneg",
                model=model_cached,
                cached=True,
            )

        if not cfg.ai_api_key:
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "المدرب الذكي الافتراضي غير مفعّل حالياً على السيرفر — يمكنك تبديل الموديل أو إضافة مفتاح AI خاص بك من الإعدادات."
                if req.locale == "ar"
                else "Default AI Coach is currently unavailable — you can switch the model or add your own AI API key in Settings.",
            )

        allowed, used, cap = db.consume_ai_quota(user_id, cfg.ai_daily_quota_per_user)
        if not allowed:
            raise ApiError(
                429,
                "AI_QUOTA_EXCEEDED",
                f"بلغت الحد اليومي للمدرب السحابي ({used}/{cap}) — يستمر المدرب المحلي أوفلاين بالعمل مجاناً، أو أضف مفتاح AI الخاص بك."
                if req.locale == "ar"
                else f"Daily cloud AI quota reached ({used}/{cap}) — local offline Stockfish coach stays unlimited, or add your own AI key.",
                retry_after_ms=60000,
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
            db.refund_ai_quota(user_id)
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "خدمة المدرب الذكي الافتراضي خارجة عن الخدمة مؤقتاً — يمكنك تبديل الموديل أو إضافة مفتاح AI خاص بك من الإعدادات."
                if req.locale == "ar"
                else "Default AI Coach is temporarily unreachable — you can switch the model or add your own AI API key in Settings.",
            )

        if resp.status_code < 200 or resp.status_code >= 300:
            db.refund_ai_quota(user_id)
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
            db.refund_ai_quota(user_id)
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
        try:
            db.put_cached_ai_coach(cache_key, answer, cfg.ai_model)
        except Exception:
            pass

        return AiCoachResponse(
            answer=answer,
            provider="sovereigneg",
            model=cfg.ai_model,
            cached=False,
        )

    @app.post("/v1/ai/coach/stream")
    async def post_ai_coach_stream(req: AiCoachRequest, user_id: str = Depends(require_user)):
        cache_key, sys_prompt, user_msg = _build_ai_prompts(req)
        cached_ans = ai_coach_cache.get(cache_key)
        cached_model = cfg.ai_model
        if cached_ans is None:
            db_hit = db.get_cached_ai_coach(cache_key)
            if db_hit is not None:
                cached_ans, cached_model = db_hit
                ai_coach_cache[cache_key] = cached_ans
                if len(ai_coach_cache) > 512:
                    ai_coach_cache.popitem(last=False)

        if cached_ans is not None:
            async def _cached_sse():
                yield f"data: {json.dumps({'delta': cached_ans, 'model': cached_model}, ensure_ascii=False)}\n\n"
                yield f"data: {json.dumps({'done': True, 'cached': True, 'model': cached_model}, ensure_ascii=False)}\n\n"
            return StreamingResponse(_cached_sse(), media_type="text/event-stream")

        if not cfg.ai_api_key:
            raise ApiError(503, "AI_SERVICE_UNAVAILABLE", "AI Coach unavailable.")

        allowed, used, cap = db.consume_ai_quota(user_id, cfg.ai_daily_quota_per_user)
        if not allowed:
            raise ApiError(
                429,
                "AI_QUOTA_EXCEEDED",
                f"Daily cloud AI quota reached ({used}/{cap}).",
                retry_after_ms=60000,
            )

        async def _upstream_sse():
            buf: list[str] = []
            in_think = False
            pending = ""
            try:
                async with httpx.AsyncClient(timeout=35.0) as client:
                    async with client.stream(
                        "POST",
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
                            "stream": True,
                            "chat_template_kwargs": {"enable_thinking": False},
                        },
                    ) as resp:
                        if resp.status_code < 200 or resp.status_code >= 300:
                            db.refund_ai_quota(user_id)
                            yield f"data: {json.dumps({'error': f'HTTP {resp.status_code}', 'done': True})}\n\n"
                            return
                        async for line in resp.aiter_lines():
                            line = line.strip()
                            if not line.startswith("data:"):
                                continue
                            raw_data = line[5:].strip()
                            if raw_data == "[DONE]":
                                break
                            try:
                                chunk = json.loads(raw_data)
                                delta = chunk.get("choices", [{}])[0].get("delta", {}).get("content") or ""
                            except Exception:
                                continue
                            if not delta:
                                continue
                            pending += delta
                            out_parts: list[str] = []
                            while pending:
                                if in_think:
                                    end_idx = pending.find("</think>")
                                    if end_idx != -1:
                                        in_think = False
                                        pending = pending[end_idx + len("</think>") :]
                                    else:
                                        if len(pending) > 7:
                                            pending = pending[-7:]
                                        break
                                else:
                                    start_idx = pending.find("<think>")
                                    if start_idx != -1:
                                        if start_idx > 0:
                                            out_parts.append(pending[:start_idx])
                                        in_think = True
                                        pending = pending[start_idx + len("<think>") :]
                                    else:
                                        hold = 0
                                        for k in range(min(6, len(pending)), 0, -1):
                                            if "<think>".startswith(pending[-k:]):
                                                hold = k
                                                break
                                        emit_text = pending[: len(pending) - hold] if hold else pending
                                        pending = pending[len(pending) - hold :] if hold else ""
                                        if emit_text:
                                            out_parts.append(emit_text)
                                        break
                            emit = "".join(out_parts)
                            if emit:
                                buf.append(emit)
                                yield f"data: {json.dumps({'delta': emit, 'model': cfg.ai_model}, ensure_ascii=False)}\n\n"
                if not in_think and pending:
                    buf.append(pending)
                    yield f"data: {json.dumps({'delta': pending, 'model': cfg.ai_model}, ensure_ascii=False)}\n\n"
            except Exception as exc:
                db.refund_ai_quota(user_id)
                yield f"data: {json.dumps({'error': type(exc).__name__, 'done': True})}\n\n"
                return

            full_answer = "".join(buf).strip()
            if full_answer:
                ai_coach_cache[cache_key] = full_answer
                if len(ai_coach_cache) > 512:
                    ai_coach_cache.popitem(last=False)
                try:
                    db.put_cached_ai_coach(cache_key, full_answer, cfg.ai_model)
                except Exception:
                    pass
            else:
                db.refund_ai_quota(user_id)
            yield f"data: {json.dumps({'done': True, 'cached': False, 'model': cfg.ai_model}, ensure_ascii=False)}\n\n"

        return StreamingResponse(_upstream_sse(), media_type="text/event-stream")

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

    # --- Wave 2: Live Multiplayer (REST + WebSocket), Daily Percentiles & Web Share ---

    @app.post("/v1/mp/rooms")
    async def post_mp_create_room(req: MpCreateRoomRequest, user: dict = Depends(require_user_details)):
        return await mp_hub.create_room(
            user_id=str(user["user_id"]),
            display_name=req.display_name or user.get("display_name"),
            time_control_ms=req.time_control_ms,
            increment_ms=req.increment_ms,
            preferred_side=req.preferred_side,
            variant=req.variant,
            chess960_pos=req.chess960_pos,
        )

    @app.post("/v1/mp/rooms/{room_code}/join")
    async def post_mp_join_room(
        room_code: str,
        req: MpJoinRoomRequest,
        user: dict = Depends(require_user_details),
    ):
        return await mp_hub.join_room(
            room_code=room_code,
            user_id=str(user["user_id"]),
            display_name=req.display_name or user.get("display_name"),
        )

    @app.post("/v1/mp/queue")
    async def post_mp_queue(req: MpQueueRequest, user: dict = Depends(require_user_details)):
        return await mp_hub.enqueue(
            user_id=str(user["user_id"]),
            display_name=req.display_name or user.get("display_name"),
            time_control_ms=req.time_control_ms,
            increment_ms=req.increment_ms,
            variant=req.variant,
        )

    @app.get("/v1/mp/queue/status")
    async def get_mp_queue_status(user_id: str = Depends(require_user)):
        return await mp_hub.queue_status(user_id)

    @app.delete("/v1/mp/queue")
    async def delete_mp_queue(user_id: str = Depends(require_user)):
        return await mp_hub.leave_queue(user_id)

    @app.get("/v1/mp/games/{game_id}")
    async def get_mp_game(game_id: str, user_id: str = Depends(require_user)):
        st = await mp_hub.get_game_state(game_id, user_id)
        if st is None:
            raise ApiError(404, "NOT_FOUND", "Multiplayer game not found.")
        return st

    @app.get("/v1/mp/history")
    async def get_mp_history(limit: int = Query(default=20, ge=1, le=50), user_id: str = Depends(require_user)):
        return {
            "rating": db.get_mp_rating(user_id),
            "games": db.list_mp_history(user_id, limit=limit),
        }

    @app.get("/v1/mp/online")
    async def get_mp_online(user_id: str = Depends(require_user)):
        players = await mp_hub.list_online_players(exclude_user_id=user_id)
        return {
            "count": len(players),
            "players": players,
        }

    async def _authenticate_ws_connection(websocket: WebSocket) -> dict[str, Any] | None:
        tok = websocket.query_params.get("token")
        key_hdr = websocket.headers.get("x-chessmind-key") or tok
        auth_hdr = websocket.headers.get("authorization")
        if key_hdr or auth_hdr:
            try:
                return auth.authenticate_details(key_hdr, auth_hdr)
            except ApiError:
                await websocket.close(code=4401)
                return None
        await websocket.accept()
        try:
            first_raw = await websocket.receive_text()
            first_msg = json.loads(first_raw)
        except Exception:
            await websocket.close(code=4401)
            return None
        if not isinstance(first_msg, dict) or first_msg.get("type") != "auth":
            await websocket.close(code=4401)
            return None
        frame_tok = str(first_msg.get("token") or "").strip()
        try:
            return auth.authenticate_details(frame_tok, None)
        except ApiError:
            await websocket.close(code=4401)
            return None

    @app.websocket("/v1/mp/lobby/ws")
    async def ws_mp_lobby(websocket: WebSocket):
        already_accepted = not (
            websocket.query_params.get("token")
            or websocket.headers.get("x-chessmind-key")
            or websocket.headers.get("authorization")
        )
        user = await _authenticate_ws_connection(websocket)
        if user is None:
            return
        if not already_accepted:
            await websocket.accept()

        uid = str(user["user_id"])
        display_name = websocket.query_params.get("name") or user.get("display_name")
        await mp_hub.register_lobby_socket(
            user_id=uid,
            display_name=str(display_name) if display_name is not None else None,
            ws=websocket,
        )
        try:
            while True:
                raw_msg = await websocket.receive_text()
                try:
                    payload = json.loads(raw_msg)
                except Exception:
                    await websocket.send_text(json.dumps({"type": "error", "code": "INVALID_JSON", "message": "Invalid JSON"}))
                    continue
                if not isinstance(payload, dict):
                    continue
                reply = await mp_hub.handle_lobby_action(user_id=uid, payload=payload)
                if reply is not None:
                    await websocket.send_text(json.dumps(reply, ensure_ascii=False))
        except WebSocketDisconnect:
            pass
        finally:
            await mp_hub.unregister_lobby_socket(uid, websocket)

    @app.websocket("/v1/mp/ws/{game_id}")
    async def ws_mp_game(websocket: WebSocket, game_id: str):
        already_accepted = not (
            websocket.query_params.get("token")
            or websocket.headers.get("x-chessmind-key")
            or websocket.headers.get("authorization")
        )
        user = await _authenticate_ws_connection(websocket)
        if user is None:
            return

        uid = str(user["user_id"])
        initial = await mp_hub.get_game_state(game_id, uid)
        if initial is None:
            await websocket.close(code=4404)
            return

        if not already_accepted:
            await websocket.accept()
        was_disconnected = mp_hub.register_socket(game_id, websocket, uid)
        if was_disconnected:
            await mp_hub.broadcast_opponent_status(game_id, uid, connected=True)
        try:
            await websocket.send_text(json.dumps({"type": "state", "game": initial}, ensure_ascii=False))
            while True:
                raw_msg = await websocket.receive_text()
                try:
                    payload = json.loads(raw_msg)
                except Exception:
                    await websocket.send_text(json.dumps({"type": "error", "code": "INVALID_JSON", "message": "Invalid JSON"}))
                    continue
                if not isinstance(payload, dict):
                    continue
                err = await mp_hub.handle_ws_action(game_id=game_id, user_id=uid, payload=payload)
                if err is not None:
                    await websocket.send_text(json.dumps(err, ensure_ascii=False))
        except WebSocketDisconnect:
            pass
        finally:
            disconnected_uid = mp_hub.unregister_socket(game_id, websocket)
            if disconnected_uid:
                await mp_hub.broadcast_opponent_status(game_id, disconnected_uid, connected=False)

    @app.post("/v1/daily/attempt")
    async def post_daily_attempt(req: DailyAttemptRequest, user_id: str = Depends(require_user)):
        day_utc = (req.day_utc or "").strip() or datetime.now(timezone.utc).strftime("%Y-%m-%d")
        return db.record_daily_attempt(
            day_utc=day_utc,
            user_id=user_id,
            solved=req.solved,
            time_ms=req.time_ms,
            mistakes=req.mistakes,
        )

    @app.get("/v1/daily/stats")
    async def get_daily_stats_endpoint(day_utc: str | None = None, user_id: str = Depends(require_user)):
        day = (day_utc or "").strip() or datetime.now(timezone.utc).strftime("%Y-%m-%d")
        return db.get_daily_stats(day, user_id)

    @app.post("/v1/games/share")
    async def post_share_game(req: ShareGameRequest, request: Request, user_id: str = Depends(require_user)):
        parsed = chess.pgn.read_game(io.StringIO(req.pgn))
        if parsed is None:
            raise ApiError(422, "VALIDATION_ERROR", "Invalid PGN payload.")
        created = db.create_shared_game(
            user_id=user_id,
            title=req.title,
            white=req.white,
            black=req.black,
            result=req.result,
            pgn=req.pgn,
            white_accuracy=req.white_accuracy,
            black_accuracy=req.black_accuracy,
        )
        sid = str(created["share_id"])
        path = f"/g/{sid}"
        base = str(request.base_url).rstrip("/")
        return {
            "share_id": sid,
            "path": path,
            "url": f"{base}{path}",
            "created_at": created["created_at"],
        }

    @app.get("/v1/games/share/{share_id}")
    async def get_shared_game_json(share_id: str):
        row = db.get_shared_game(share_id)
        if row is None:
            raise ApiError(404, "NOT_FOUND", "Shared game not found.")
        return row

    @app.get("/g/{share_id}", response_class=HTMLResponse)
    async def get_shared_game_page(share_id: str):
        row = db.get_shared_game(share_id)
        if row is None:
            return HTMLResponse("<h1>404 - Shared game not found</h1>", status_code=404)
        return HTMLResponse(render_shared_game_html(row), status_code=200)

    # --- Social Hub: Friends, Leaderboards & Clubs ---

    @app.get("/v1/social/users/search")
    async def get_social_user_search(
        q: str = Query(default="", min_length=1, max_length=64),
        limit: int = Query(default=20, ge=1, le=30),
        user_id: str = Depends(require_user),
    ):
        items = db.search_users(q, user_id, limit=limit)
        status_map = await mp_hub.get_online_status_map()
        for it in items:
            it["presence"] = status_map.get(str(it["user_id"]), "offline")
        return {"items": items}

    @app.get("/v1/social/friends")
    async def get_social_friends(user_id: str = Depends(require_user)):
        status_map = await mp_hub.get_online_status_map()
        return db.list_friends_and_requests(user_id, online_status_map=status_map)

    @app.post("/v1/social/friends/request")
    async def post_social_friend_request(req: FriendRequestBody, user_id: str = Depends(require_user)):
        return db.send_friend_request(user_id, req.to_user_id)

    @app.post("/v1/social/friends/respond")
    async def post_social_friend_respond(req: FriendRespondBody, user_id: str = Depends(require_user)):
        return db.respond_friend_request(user_id, req.requester_user_id, req.accept)

    @app.delete("/v1/social/friends/{friend_user_id}")
    async def delete_social_friend(friend_user_id: str, user_id: str = Depends(require_user)):
        return db.remove_friend(user_id, friend_user_id)

    @app.get("/v1/social/leaderboard")
    async def get_social_leaderboard(
        board: str = Query(default="online_elo"),
        limit: int = Query(default=50, ge=1, le=100),
        user_id: str = Depends(require_user),
    ):
        return db.get_leaderboard(board=board, viewer_user_id=user_id, limit=limit)

    @app.get("/v1/social/clubs")
    async def get_social_clubs(
        q: str | None = None,
        limit: int = Query(default=40, ge=1, le=80),
        user_id: str = Depends(require_user),
    ):
        return {"items": db.list_clubs(user_id, q=q, limit=limit)}

    @app.post("/v1/social/clubs", status_code=201)
    async def post_social_create_club(req: CreateClubRequest, user_id: str = Depends(require_user)):
        return db.create_club(
            owner_user_id=user_id,
            name=req.name,
            description=req.description,
            badge_color=req.badge_color,
            is_public=req.is_public,
        )

    @app.get("/v1/social/clubs/{club_id}")
    async def get_social_club_detail(club_id: str, user_id: str = Depends(require_user)):
        detail = db.get_club_detail(club_id, viewer_user_id=user_id)
        if detail is None:
            raise ApiError(404, "CLUB_NOT_FOUND", "Club not found.")
        return detail

    @app.post("/v1/social/clubs/{club_id}/join")
    async def post_social_join_club(club_id: str, user_id: str = Depends(require_user)):
        return db.join_club(club_id, user_id)

    @app.post("/v1/social/clubs/{club_id}/leave")
    async def post_social_leave_club(club_id: str, user_id: str = Depends(require_user)):
        return db.leave_club(club_id, user_id)

    @app.post("/v1/social/clubs/{club_id}/messages", status_code=201)
    async def post_social_club_message(
        club_id: str,
        req: ClubMessageRequest,
        user_id: str = Depends(require_user),
    ):
        return db.post_club_message(club_id, user_id, req.body)

    return app


app = create_app()
