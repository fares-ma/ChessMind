"""ChessMind unified FastAPI backend (Auth, Sync, Stockfish Engine, Puzzles, Openings, Syzygy, AI Coach, Multiplayer, Social, Friend Play, Releases & Landing)."""

from __future__ import annotations

import asyncio
import base64
from collections import OrderedDict
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
import hashlib
import hmac
import io
import json
import logging
import math
import os
import re
import smtplib
import ssl
import time
from typing import Any
import uuid

import chess.pgn
from fastapi import BackgroundTasks, Depends, FastAPI, Query, Request, WebSocket, WebSocketDisconnect
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, RedirectResponse, StreamingResponse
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
from .db import Database, validate_board_fen
from .engine_pool import StockfishPool
from .landing import load_release_metadata, render_landing_html
from .legal_pages import render_delete_account_html, render_privacy_html
from .models import (
    AiCoachRequest,
    AiCoachResponse,
    ApiError,
    AuthMeResponse,
    AuthResponse,
    ChangePasswordRequest,
    BossChallengeCreateRequest,
    BossRecordReport,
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
    MpGameActionRequest,
    MpJoinRoomRequest,
    MpQueueRequest,
    OAuthAppleRequest,
    OAuthGoogleRequest,
    RecoverPasswordRequest,
    RegisterRequest,
    ResetPasswordRequest,
    PuzzleShareCreateRequest,
    PuzzleShareResultRequest,
    ShareGameRequest,
    SyncPushRequest,
)
from .multiplayer import MultiplayerHub
from .share_viewer import render_shared_game_html
from .syzygy import SyzygyService
from .sync_merge import default_sync_state, merge_sync_state

logger = logging.getLogger("chessmind.server")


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
    db = Database(cfg.db_path, cfg.lichess_daily_url, session_ttl_days=cfg.session_ttl_days)
    auth = AuthManager(cfg, db)
    pool = StockfishPool(cfg, db)
    syzygy = SyzygyService(db, cfg.syzygy_upstream_url)
    mp_hub = MultiplayerHub(db)
    ai_coach_cache: OrderedDict[str, str] = OrderedDict()
    club_msg_times: dict[str, list[float]] = {}
    CLUB_MSG_LIMIT = 8
    CLUB_MSG_WINDOW_SEC = 30.0
    apple_jwks_cache: dict[str, Any] = {"fetched_at": 0.0, "last_attempt": 0.0, "keys": []}
    apple_jwks_lock = asyncio.Lock()
    require_user = get_auth_dependency(auth)
    require_user_details = get_auth_details_dependency(auth)
    local_origin_re = re.compile(r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$", re.IGNORECASE)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        try:
            await pool.start()
        except Exception:
            pass
        warmup_task = asyncio.create_task(asyncio.to_thread(db.counts))
        mp_hub.start_watchdog()
        try:
            yield
        finally:
            if not warmup_task.done():
                warmup_task.cancel()
            await mp_hub.stop_watchdog()
            await pool.stop()

    app = FastAPI(title="ChessMind Unified Backend", version="2.2.0", lifespan=lifespan)
    app.state.mp_hub = mp_hub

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
            total_bytes = 0
            chunks: list[bytes] = []
            async for chunk in request.stream():
                total_bytes += len(chunk)
                if total_bytes > cfg.max_body_bytes:
                    return _error_response(
                        413,
                        "VALIDATION_ERROR",
                        f"Request body exceeds maximum {cfg.max_body_bytes} bytes.",
                        req_id,
                    )
                chunks.append(chunk)
            request._body = b"".join(chunks)

        response = await call_next(request)
        response.headers["X-Request-Id"] = req_id
        if request.url.path.startswith("/static/") and response.status_code == 200:
            response.headers.setdefault("Cache-Control", "public, max-age=86400")
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("X-Frame-Options", "DENY")
        response.headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
        ctype = (response.headers.get("content-type") or "").lower()
        if "text/html" in ctype:
            response.headers.setdefault(
                "Content-Security-Policy",
                "default-src 'self'; img-src 'self' data: https:; "
                "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; "
                "font-src 'self' https://fonts.gstatic.com; "
                "script-src 'self' 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
            )
        else:
            response.headers.setdefault("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
        return response

    app.add_middleware(
        CORSMiddleware,
        allow_origins=list(cfg.cors_allow_origins),
        allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$" if cfg.allow_localhost_cors else None,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "X-ChessMind-Key", "X-Request-Id"],
    )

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
        logger.exception("Unhandled error %s", req_id)
        return _error_response(500, "INTERNAL_ERROR", f"Internal server error: {type(exc).__name__}", req_id)

    @app.api_route("/v1/health", methods=["GET", "HEAD"])
    async def get_health(request: Request):
        try:
            c = await asyncio.to_thread(db.counts)
        except Exception:
            req_id = getattr(request.state, "request_id", f"req_{uuid.uuid4().hex[:12]}")
            return _error_response(503, "INTERNAL_ERROR", "Database temporarily unavailable.", req_id, retry_after_ms=2000)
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
        user, token, new_secret = await asyncio.to_thread(
            db.provision_guest,
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
            device_secret=req.device_secret,
        )
        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="guest",
            email=None,
            display_name=user.get("display_name"),
            session_token=token,
            device_secret=new_secret,
            recovery_code=None,
        )

    @app.post("/v1/auth/register", response_model=AuthResponse, status_code=201)
    async def post_auth_register(req: RegisterRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        pw_hash = await asyncio.to_thread(hash_password, req.password)
        recovery_code = generate_recovery_code()
        rec_hash = hash_recovery_code(recovery_code)

        user, token, merged_ts, merged_state = await asyncio.to_thread(
            db.register_user_with_merge,
            email=email,
            password_hash=pw_hash,
            recovery_code_hash=rec_hash,
            display_name=req.display_name,
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
            guest_raw_token=req.guest_token,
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
        user = await asyncio.to_thread(db.get_user_auth_by_email, email)
        stored_pw = user.get("password_hash") if user is not None else None
        ok = await asyncio.to_thread(verify_password, req.password, stored_pw)
        if user is None or not ok:
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or password.")

        guest_uid: str | None = None
        guest_raw = req.guest_token.strip() if req.guest_token and req.guest_token.strip() else None
        if guest_raw:
            g_user = await asyncio.to_thread(db.lookup_session_user, guest_raw)
            if g_user is not None and g_user.get("account_type") == "guest":
                guest_uid = str(g_user["user_id"])

        merged_ts, merged_state = await asyncio.to_thread(
            db.merge_guest_and_client_into_account,
            target_user_id=str(user["user_id"]),
            guest_user_id=guest_uid,
            client_updated_at=req.client_updated_at,
            client_state=req.client_state,
            merge_fn=merge_sync_state,
        )
        if guest_raw and guest_uid is not None:
            await asyncio.to_thread(db.revoke_session, guest_raw)

        token = await asyncio.to_thread(
            db.create_session,
            user_id=str(user["user_id"]),
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
            prefix="cm_usr_",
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
        full_user = await asyncio.to_thread(db.get_user_auth_by_id, uid)
        stored_pw = full_user.get("password_hash") if full_user is not None else None
        ok = await asyncio.to_thread(verify_password, req.current_password, stored_pw)
        if full_user is None or not ok:
            raise ApiError(401, "INVALID_CREDENTIALS", "Current password is incorrect.")
        new_hash = await asyncio.to_thread(hash_password, req.new_password)
        await asyncio.to_thread(
            db.update_user_credentials,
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
        next_recovery_code = generate_recovery_code()
        next_recovery_hash = hash_recovery_code(next_recovery_code)
        user = await asyncio.to_thread(
            db.verify_and_consume_recovery_code,
            email=email,
            recovery_code=req.recovery_code,
            new_password=req.new_password,
            next_recovery_code_hash=next_recovery_hash,
        )
        uid = str(user["user_id"])
        token = await asyncio.to_thread(
            db.create_session,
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
            await asyncio.to_thread(db.revoke_session, str(raw_tok))
        return {"status": "ok"}

    @app.delete("/v1/account")
    async def delete_account(user_info: dict = Depends(require_user_details)):
        """In-app account deletion (Apple 5.1.1(v) / Google Play policy):
        removes the account, all sessions and all synced/social data."""
        if user_info.get("account_type") not in ("guest", "registered"):
            raise ApiError(400, "VALIDATION_ERROR", "Only user accounts can be deleted.")
        uid = str(user_info["user_id"])
        # End live games first so their results are persisted (and the
        # opponent is notified) before the account rows are anonymised.
        await mp_hub.forfeit_user(uid)
        await asyncio.to_thread(db.delete_user_account, uid)
        return {"status": "deleted"}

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
        if n <= 0 or e <= 1:
            return False
        k = (n.bit_length() + 7) // 8
        if k < 128 or len(signature) != k:
            return False
        s_int = int.from_bytes(signature, "big")
        if s_int < 0 or s_int >= n:
            return False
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

    def _merge_oauth_guest(
        *,
        target_user_id: str,
        guest_token: str | None,
        client_updated_at: str | None,
        client_state: dict[str, Any] | None,
    ) -> tuple[str | None, dict[str, Any] | None]:
        guest_uid: str | None = None
        guest_raw = guest_token.strip() if guest_token and guest_token.strip() else None
        if guest_raw:
            g_user = db.lookup_session_user(guest_raw)
            if g_user is not None and g_user.get("account_type") == "guest":
                guest_uid = str(g_user["user_id"])
        if not guest_uid and not (isinstance(client_state, dict) and client_state):
            return None, None
        merged_ts, merged_state = db.merge_guest_and_client_into_account(
            target_user_id=target_user_id,
            guest_user_id=guest_uid,
            client_updated_at=client_updated_at,
            client_state=client_state,
            merge_fn=merge_sync_state,
        )
        if guest_raw and guest_uid is not None:
            db.revoke_session(guest_raw)
        return merged_ts, merged_state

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
                resp = await client.post(
                    "https://oauth2.googleapis.com/tokeninfo",
                    data={"id_token": req.id_token},
                )
        except Exception as exc:
            raise ApiError(502, "UPSTREAM_ERROR", "Google token verification unavailable.") from exc
        if resp.status_code != 200:
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid Google ID token.")
        try:
            info = resp.json()
        except ValueError as exc:
            raise ApiError(502, "UPSTREAM_ERROR", "Google token verification returned invalid JSON.") from exc
        if not isinstance(info, dict):
            raise ApiError(502, "UPSTREAM_ERROR", "Unexpected Google verification payload.")
        iss = str(info.get("iss") or "").strip()
        if iss not in ("accounts.google.com", "https://accounts.google.com"):
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid Google token issuer.")
        try:
            exp_ts = float(info.get("exp") or 0)
        except (ValueError, TypeError):
            exp_ts = 0.0
        if exp_ts <= time.time():
            raise ApiError(401, "INVALID_CREDENTIALS", "Expired Google ID token.")
        tok_nonce = str(info.get("nonce") or "").strip()
        if req.nonce or tok_nonce:
            clean_req_nonce = (req.nonce or "").strip()
            if not tok_nonce or not clean_req_nonce or not hmac.compare_digest(tok_nonce, clean_req_nonce):
                raise ApiError(401, "INVALID_CREDENTIALS", "Google token nonce mismatch.")
        aud = str(info.get("aud") or "")
        allowed_auds = {a.strip() for a in cfg.google_oauth_client_id.split(",") if a.strip()}
        if aud not in allowed_auds:
            raise ApiError(401, "INVALID_CREDENTIALS", "Google token audience mismatch.")
        sub = str(info.get("sub") or "").strip()
        if not sub:
            raise ApiError(401, "INVALID_CREDENTIALS", "Google token missing subject.")
        email_verified = str(info.get("email_verified") or "").strip().lower() == "true" or info.get("email_verified") is True
        if not email_verified:
            raise ApiError(401, "INVALID_CREDENTIALS", "Google email is not verified.")
        user, token = await asyncio.to_thread(
            db.oauth_login_or_register,
            provider="google",
            sub=sub,
            email=info.get("email"),
            email_verified=email_verified,
            display_name=info.get("name"),
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
        )
        merged_ts, merged_state = await asyncio.to_thread(
            _merge_oauth_guest,
            target_user_id=str(user["user_id"]),
            guest_token=req.guest_token,
            client_updated_at=req.client_updated_at,
            client_state=req.client_state,
        )
        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="registered",
            email=user.get("email"),
            display_name=user.get("display_name"),
            session_token=token,
            server_updated_at=merged_ts,
            merged_state=merged_state,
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
            raise ApiError(401, "INVALID_CREDENTIALS", "Malformed Apple JWT.") from exc
        if not isinstance(header, dict) or not isinstance(claims, dict):
            raise ApiError(401, "INVALID_CREDENTIALS", "Malformed Apple JWT.")

        kid = str(header.get("kid") or "")
        alg = str(header.get("alg") or "")
        if alg != "RS256" or not kid:
            raise ApiError(401, "INVALID_CREDENTIALS", "Unsupported Apple JWT algorithm.")

        now_jwks = time.time()
        jwks = (
            list(apple_jwks_cache["keys"])
            if (now_jwks - float(apple_jwks_cache["fetched_at"])) < 3600.0 and apple_jwks_cache["keys"]
            else None
        )

        async def _fetch_apple_jwks(*, force: bool = False) -> list[dict[str, Any]]:
            async with apple_jwks_lock:
                now_inner = time.time()
                if (
                    not force
                    and (now_inner - float(apple_jwks_cache["fetched_at"])) < 3600.0
                    and apple_jwks_cache["keys"]
                ):
                    return list(apple_jwks_cache["keys"])
                if force and (now_inner - float(apple_jwks_cache.get("last_attempt", 0.0))) < 60.0:
                    return list(apple_jwks_cache["keys"])
                apple_jwks_cache["last_attempt"] = now_inner
                try:
                    async with httpx.AsyncClient(timeout=8.0) as client:
                        jwks_resp = await client.get("https://appleid.apple.com/auth/keys")
                    if jwks_resp.status_code != 200:
                        raise ApiError(502, "UPSTREAM_ERROR", "Apple JWKS lookup returned non-200 status.")
                    jwks_body = jwks_resp.json()
                    fetched = jwks_body.get("keys", []) if isinstance(jwks_body, dict) else []
                    if fetched:
                        apple_jwks_cache["keys"] = fetched
                        apple_jwks_cache["fetched_at"] = time.time()
                    return list(fetched)
                except ApiError:
                    raise
                except ValueError as exc:
                    raise ApiError(502, "UPSTREAM_ERROR", "Apple JWKS returned invalid JSON.") from exc
                except Exception as exc:
                    raise ApiError(502, "UPSTREAM_ERROR", "Apple JWKS lookup unavailable.") from exc

        if jwks is None:
            jwks = await _fetch_apple_jwks(force=False)

        matched_key = next((k for k in jwks if k.get("kid") == kid), None)
        if not matched_key and (time.time() - float(apple_jwks_cache.get("last_attempt", 0.0))) >= 60.0:
            jwks = await _fetch_apple_jwks(force=True)
            matched_key = next((k for k in jwks if k.get("kid") == kid), None)
        if not matched_key:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple signing key not found.")
        signing_input = f"{parts[0]}.{parts[1]}".encode("ascii")
        try:
            valid_sig = _verify_rs256_pkcs1(signing_input, signature, str(matched_key["n"]), str(matched_key["e"]))
        except Exception:
            valid_sig = False
        if not valid_sig:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple JWT signature invalid.")

        if str(claims.get("iss") or "") != "https://appleid.apple.com":
            raise ApiError(401, "INVALID_CREDENTIALS", "Invalid Apple issuer.")
        allowed_apple_auds = {a.strip() for a in cfg.apple_client_id.split(",") if a.strip()}
        if str(claims.get("aud") or "") not in allowed_apple_auds:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple audience mismatch.")
        now_sec = time.time()
        try:
            exp_val = float(claims.get("exp") or 0)
        except (ValueError, TypeError):
            exp_val = 0.0
        if exp_val <= now_sec:
            raise ApiError(401, "INVALID_CREDENTIALS", "Expired Apple identity token.")
        if claims.get("nbf") is not None:
            try:
                if float(claims["nbf"]) > now_sec + 60.0:
                    raise ApiError(401, "INVALID_CREDENTIALS", "Apple token not yet valid.")
            except (ValueError, TypeError) as exc:
                raise ApiError(401, "INVALID_CREDENTIALS", "Malformed Apple JWT timing.") from exc
        if claims.get("iat") is not None:
            try:
                if float(claims["iat"]) > now_sec + 300.0:
                    raise ApiError(401, "INVALID_CREDENTIALS", "Invalid Apple token issue time.")
            except (ValueError, TypeError) as exc:
                raise ApiError(401, "INVALID_CREDENTIALS", "Malformed Apple JWT timing.") from exc
        claim_nonce = str(claims.get("nonce") or "").strip()
        if req.nonce or claim_nonce:
            clean_nonce = (req.nonce or "").strip()
            sha_nonce = hashlib.sha256(clean_nonce.encode("utf-8")).hexdigest() if clean_nonce else ""
            if not claim_nonce or not clean_nonce or not (
                hmac.compare_digest(claim_nonce, clean_nonce) or hmac.compare_digest(claim_nonce, sha_nonce)
            ):
                raise ApiError(401, "INVALID_CREDENTIALS", "Apple token nonce mismatch.")
        sub = str(claims.get("sub") or "").strip()
        if not sub:
            raise ApiError(401, "INVALID_CREDENTIALS", "Apple token missing subject.")
        apple_email_verified = (
            claims.get("email_verified") is True
            or str(claims.get("email_verified") or "").strip().lower() == "true"
        )

        user, token = await asyncio.to_thread(
            db.oauth_login_or_register,
            provider="apple",
            sub=sub,
            email=claims.get("email") if apple_email_verified else None,
            email_verified=apple_email_verified,
            display_name=req.display_name,
            device_id=req.device_id,
            client_app=req.client_app,
            platform=req.platform,
        )
        merged_ts, merged_state = await asyncio.to_thread(
            _merge_oauth_guest,
            target_user_id=str(user["user_id"]),
            guest_token=req.guest_token,
            client_updated_at=req.client_updated_at,
            client_state=req.client_state,
        )
        return AuthResponse(
            user_id=str(user["user_id"]),
            account_type="registered",
            email=user.get("email"),
            display_name=user.get("display_name"),
            session_token=token,
            server_updated_at=merged_ts,
            merged_state=merged_state,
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
            tls_ctx = ssl.create_default_context()
            if cfg.smtp_port == 465:
                with smtplib.SMTP_SSL(cfg.smtp_host, cfg.smtp_port, timeout=10, context=tls_ctx) as smtp:
                    if cfg.smtp_user and cfg.smtp_password:
                        smtp.login(cfg.smtp_user, cfg.smtp_password)
                    smtp.send_message(msg)
            else:
                with smtplib.SMTP(cfg.smtp_host, cfg.smtp_port, timeout=10) as smtp:
                    smtp.starttls(context=tls_ctx)
                    if cfg.smtp_user and cfg.smtp_password:
                        smtp.login(cfg.smtp_user, cfg.smtp_password)
                    smtp.send_message(msg)
            return True
        except Exception as exc:
            logger.warning("Password reset email delivery failed (%s)", type(exc).__name__)
            return False

    @app.post("/v1/auth/password/forgot")
    async def post_password_forgot(
        req: ForgotPasswordRequest,
        request: Request,
        background_tasks: BackgroundTasks,
    ):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        created = await asyncio.to_thread(db.create_password_reset_code, email)
        smtp_ready = bool(cfg.smtp_host)
        dev_code: str | None = None
        if created is not None:
            code, _ = created
            if smtp_ready:
                background_tasks.add_task(_send_reset_email, email, code)
            is_local_dev = cfg.public_base_url.startswith(("http://127.0.0.1", "http://localhost")) or bool(
                os.environ.get("PYTEST_CURRENT_TEST")
            )
            if cfg.expose_dev_reset_code and not smtp_ready and is_local_dev:
                dev_code = code
        out: dict[str, Any] = {
            "status": "ok",
            # Uniform response avoids disclosing whether an email exists.
            "email_sent": smtp_ready,
            "smtp_configured": smtp_ready,
        }
        if dev_code is not None:
            out["dev_code"] = dev_code
        return out

    @app.post("/v1/auth/password/reset", response_model=AuthResponse)
    async def post_password_reset(req: ResetPasswordRequest, request: Request):
        auth.check_ip_rate_limit(request)
        email = normalize_email(req.email)
        user = await asyncio.to_thread(
            db.consume_password_reset_code,
            email,
            req.code,
            new_password=req.new_password,
        )
        uid = str(user["user_id"])
        token = await asyncio.to_thread(
            db.create_session,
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
        seed: int | None = Query(default=None, ge=-2147483648, le=2147483647),
    ):
        return await asyncio.to_thread(
            db.query_puzzles,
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
        return await asyncio.to_thread(
            db.search_openings,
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
            apk_arm32_path=cfg.apk_arm32_download_path,
        )

    def _apk_response(path: str, filename: str) -> FileResponse:
        if not path or not os.path.isfile(path):
            raise ApiError(404, "APK_NOT_FOUND", "Requested APK is not uploaded yet.")
        return FileResponse(
            path=path,
            filename=filename,
            media_type="application/vnd.android.package-archive",
            headers={
                "Cache-Control": "public, max-age=60, must-revalidate",
                "Accept-Ranges": "bytes",
                "X-Content-Type-Options": "nosniff",
            },
        )

    def _external_apk_url(release: dict[str, Any]) -> str | None:
        editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
        full_ed = editions.get("full") if isinstance(editions.get("full"), dict) else {}
        for candidate in (full_ed.get("download_path"), release.get("download_url")):
            if isinstance(candidate, str) and candidate.strip().startswith("https://"):
                return candidate.strip()
        return None

    def _apk_download_response(
        path: str,
        filename: str,
        external_url: str | None = None,
    ) -> FileResponse | RedirectResponse:
        if external_url and external_url.startswith("https://"):
            return RedirectResponse(
                url=external_url,
                status_code=302,
                headers={"Cache-Control": "public, max-age=300"},
            )
        return _apk_response(path, filename)

    @app.api_route("/", methods=["GET", "HEAD"], response_class=HTMLResponse)
    async def get_landing():
        counts = await asyncio.to_thread(db.counts)
        release = _current_release()
        return HTMLResponse(
            content=render_landing_html(
                puzzles_count=counts["puzzles_count"],
                openings_count=counts["openings_count"],
                release=release,
            ),
            headers={
                "Cache-Control": "public, max-age=300, s-maxage=600, stale-while-revalidate=600",
            },
        )

    @app.api_route("/privacy", methods=["GET", "HEAD"], response_class=HTMLResponse)
    async def get_privacy_page():
        return HTMLResponse(
            content=render_privacy_html(),
            headers={"Cache-Control": "public, max-age=3600"},
        )

    @app.api_route("/delete-account", methods=["GET", "HEAD"], response_class=HTMLResponse)
    async def get_delete_account_page():
        return HTMLResponse(
            content=render_delete_account_html(),
            headers={"Cache-Control": "no-store"},
        )

    @app.api_route("/v1/release", methods=["GET", "HEAD"])
    async def get_release_manifest():
        return _current_release()

    @app.api_route("/download/chessmind-latest.apk", methods=["GET", "HEAD"])
    async def get_latest_apk():
        release = _current_release()
        full_path = cfg.apk_full_download_path.strip() or cfg.apk_download_path
        dl_name = str(release.get("filename") or "ChessMind-Latest-Release.apk")
        return _apk_download_response(full_path, dl_name, _external_apk_url(release))

    @app.api_route("/download/chessmind-full.apk", methods=["GET", "HEAD"])
    async def get_full_apk():
        release = _current_release()
        editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
        full_ed = editions.get("full") if isinstance(editions.get("full"), dict) else {}
        full_path = cfg.apk_full_download_path.strip() or cfg.apk_download_path
        dl_name = str(full_ed.get("filename") or release.get("filename") or "ChessMind-Full.apk")
        return _apk_download_response(full_path, dl_name, _external_apk_url(release))

    @app.api_route("/download/chessmind-lite.apk", methods=["GET", "HEAD"])
    async def get_lite_apk():
        release = _current_release()
        editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
        full_ed = editions.get("full") if isinstance(editions.get("full"), dict) else {}
        lite_path = cfg.apk_lite_download_path.strip()
        if lite_path and os.path.isfile(lite_path):
            return _apk_response(lite_path, "ChessMind-Lite.apk")
        full_path = cfg.apk_full_download_path.strip() or cfg.apk_download_path
        dl_name = str(full_ed.get("filename") or release.get("filename") or "ChessMind-Full.apk")
        return _apk_download_response(full_path, dl_name, _external_apk_url(release))

    @app.api_route("/download/chessmind-arm32.apk", methods=["GET", "HEAD"])
    async def get_arm32_apk():
        release = _current_release()
        editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
        arm32_ed = editions.get("arm32") if isinstance(editions.get("arm32"), dict) else {}
        ext_candidate = arm32_ed.get("download_path")
        ext_url = (
            ext_candidate.strip()
            if isinstance(ext_candidate, str) and ext_candidate.strip().startswith("https://")
            else None
        )
        dl_name = str(arm32_ed.get("filename") or "ChessMind-arm32.apk")
        return _apk_download_response(cfg.apk_arm32_download_path.strip(), dl_name, ext_url)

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

    @app.api_route("/download/nnue/nn-1a298aa575a0.nnue", methods=["GET", "HEAD"])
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
        board = validate_board_fen(req.fen)
        norm_fen = board.fen()
        norm_fen_after: str | None = None
        if req.fen_after:
            norm_fen_after = validate_board_fen(req.fen_after).fen()
        eval_norm = (req.eval_text or "").strip()
        cache_key = (
            f"{cfg.ai_model}|{req.locale}|{norm_fen}|{req.last_move or ''}|{req.best_move or ''}|"
            f"{eval_norm}|{req.question.strip().lower()}"
        )
        extra_parts = [
            req.dialect if req.dialect != "fusha" else "",
            norm_fen_after or "",
            req.pv_line or "",
            req.refutation_line or "",
            req.user_color or "",
            str(req.player_elo) if req.player_elo is not None else "",
            req.board_facts or "",
        ]
        if any(extra_parts):
            cache_key = f"{cache_key}|" + "|".join(extra_parts)

        side_en = "White" if board.turn else "Black"
        side_ar = "الأبيض" if board.turn else "الأسود"
        if req.locale == "ar":
            dialect_note = (
                "تحدث بالعامية المصرية الهادئة والذكية (واحفظ رموز النقلات مثل Nf3 وO-O بالإنجليزية)."
                if req.dialect == "egyptian"
                else "تحدث بالعربية الفصحى السلسة والواضحة بدون ترجمة حرفية ركيكة (تجنب كلمات مثل السيخ أو نقلة كتابية أو مادة)."
            )
            sys_prompt = (
                "أنت مدرب شطرنج دولي هادئ وذكي داخل تطبيق ChessMind. "
                f"{dialect_note} "
                "اشرح الفكرة العملية أو التهديد الحقيقي في 2 إلى 4 جمل إنسانية واضحة بالاعتماد حصراً على الـ FEN وتكملة Stockfish المرفقة. "
                "لا تذكر السنتيبون (cp) ولا رموز UCI الخام مثل g1f3، ولا تخترع نقلات غير قانونية."
            )
        else:
            sys_prompt = (
                "You are a calm, practical International Master chess coach inside ChessMind. "
                "Answer directly in 2–4 plain, human sentences grounded strictly in the provided FEN and Stockfish continuation. "
                "Explain the concrete threat, plan, or mistake in plain chess language—never cite raw centipawns (cp), raw UCI coordinates, or illegal moves."
            )

        lines = [
            f"Position FEN (side to move: {side_en} / {side_ar}): {norm_fen}",
        ]
        if norm_fen_after:
            lines.append(f"Position AFTER played move FEN: {norm_fen_after}")
        if req.user_color:
            lines.append(f"User plays as: {req.user_color}")
        if req.player_elo is not None:
            lines.append(f"Player rating: ~{req.player_elo}")
        lines.append(f"Played move: {req.last_move or 'N/A'}")
        lines.append(f"Engine best move: {req.best_move or 'N/A'}")
        if req.pv_line:
            lines.append(f"Engine continuation (PV): {req.pv_line}")
        if req.refutation_line:
            lines.append(f"Refutation line: {req.refutation_line}")
        lines.append(f"Engine eval (before move if FEN is before-move): {eval_norm or 'N/A'}")
        if req.board_facts:
            lines.append(f"Board facts: {req.board_facts}")
        lines.append(f"Question: {req.question}")
        user_msg = "\n".join(lines)
        return cache_key, sys_prompt, user_msg

    def _consume_ai_quotas(user_info: dict, request: Request, locale: str) -> tuple[str, str]:
        user_id = str(user_info["user_id"])
        is_guest = user_info.get("account_type") == "guest"
        user_cap = cfg.ai_guest_daily_quota if is_guest else cfg.ai_daily_quota_per_user
        ip = auth.extract_client_ip(request)
        ip_key = f"ip:{ip}"
        ok_ip, used_ip, cap_ip = db.consume_ai_quota(ip_key, cfg.ai_ip_daily_quota)
        if not ok_ip:
            raise ApiError(
                429,
                "AI_QUOTA_EXCEEDED",
                f"بلغت الحد اليومي للشبكة للمدرب السحابي ({used_ip}/{cap_ip}) — يستمر المدرب المحلي أوفلاين بالعمل مجاناً."
                if locale == "ar"
                else f"Daily network cloud AI quota reached ({used_ip}/{cap_ip}) — local offline Stockfish coach stays unlimited.",
                retry_after_ms=60000,
            )
        allowed, used, cap = db.consume_ai_quota(user_id, user_cap)
        if not allowed:
            db.refund_ai_quota(ip_key)
            raise ApiError(
                429,
                "AI_QUOTA_EXCEEDED",
                f"بلغت الحد اليومي للمدرب السحابي ({used}/{cap}) — يستمر المدرب المحلي أوفلاين بالعمل مجاناً، أو أضف مفتاح AI الخاص بك."
                if locale == "ar"
                else f"Daily cloud AI quota reached ({used}/{cap}) — local offline Stockfish coach stays unlimited, or add your own AI key.",
                retry_after_ms=60000,
            )
        return user_id, ip_key

    def _refund_ai_quotas(user_id: str, ip_key: str) -> None:
        db.refund_ai_quota(user_id)
        db.refund_ai_quota(ip_key)

    @app.post("/v1/ai/coach", response_model=AiCoachResponse)
    async def post_ai_coach(
        req: AiCoachRequest,
        request: Request,
        user_info: dict = Depends(require_user_details),
    ):
        cache_key, sys_prompt, user_msg = _build_ai_prompts(req)
        if cache_key in ai_coach_cache:
            ai_coach_cache.move_to_end(cache_key)
            return AiCoachResponse(
                answer=ai_coach_cache[cache_key],
                provider="sovereigneg",
                model=cfg.ai_model,
                cached=True,
            )

        db_hit = await asyncio.to_thread(db.get_cached_ai_coach, cache_key)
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
                "المدرب السحابي غير متاح حالياً — يواصل المدرب المحلي الشرح أوفلاين، أو يمكنك إضافة مزوّد آخر من الإعدادات."
                if req.locale == "ar"
                else "Cloud coach is currently unavailable — the local offline coach will answer instead, or you can configure another provider in Settings.",
            )

        user_id, ip_key = await asyncio.to_thread(_consume_ai_quotas, user_info, request, req.locale)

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
            await asyncio.to_thread(_refund_ai_quotas, user_id, ip_key)
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "تعذّر الوصول للمدرب السحابي مؤقتاً — يمكنك الاعتماد على المدرب المحلي حالياً."
                if req.locale == "ar"
                else "Cloud coach is temporarily unreachable — falling back to the local offline coach.",
            )

        if resp.status_code < 200 or resp.status_code >= 300:
            await asyncio.to_thread(_refund_ai_quotas, user_id, ip_key)
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "المدرب السحابي مشغول مؤقتاً — يمكنك الاعتماد على المدرب المحلي حالياً."
                if req.locale == "ar"
                else "Cloud coach is temporarily busy — falling back to the local offline coach.",
            )

        try:
            data = resp.json()
            msg_obj = data["choices"][0]["message"] if data.get("choices") else {}
            raw_content = msg_obj.get("content") or ""
            answer = re.sub(r"<think>[\s\S]*?</think>", "", str(raw_content)).strip()
        except Exception:
            answer = ""

        if not answer:
            await asyncio.to_thread(_refund_ai_quotas, user_id, ip_key)
            raise ApiError(
                503,
                "AI_SERVICE_UNAVAILABLE",
                "تعذّر الحصول على رد واضح من المدرب السحابي — يمكنك الاعتماد على المدرب المحلي."
                if req.locale == "ar"
                else "Cloud coach could not generate a reply right now — using the local coach instead.",
            )

        ai_coach_cache[cache_key] = answer
        if len(ai_coach_cache) > 512:
            ai_coach_cache.popitem(last=False)
        try:
            await asyncio.to_thread(db.put_cached_ai_coach, cache_key, answer, cfg.ai_model)
        except Exception:
            pass

        return AiCoachResponse(
            answer=answer,
            provider="sovereigneg",
            model=cfg.ai_model,
            cached=False,
        )

    @app.post("/v1/ai/coach/stream")
    async def post_ai_coach_stream(
        req: AiCoachRequest,
        request: Request,
        user_info: dict = Depends(require_user_details),
    ):
        cache_key, sys_prompt, user_msg = _build_ai_prompts(req)
        cached_ans = ai_coach_cache.get(cache_key)
        cached_model = cfg.ai_model
        if cached_ans is None:
            db_hit = await asyncio.to_thread(db.get_cached_ai_coach, cache_key)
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

        user_id, ip_key = await asyncio.to_thread(_consume_ai_quotas, user_info, request, req.locale)

        async def _upstream_sse():
            buf: list[str] = []
            in_think = False
            pending = ""
            emitted_any = False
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
                            await asyncio.to_thread(_refund_ai_quotas, user_id, ip_key)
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
                                emitted_any = True
                                buf.append(emit)
                                yield f"data: {json.dumps({'delta': emit, 'model': cfg.ai_model}, ensure_ascii=False)}\n\n"
                if not in_think and pending:
                    emitted_any = True
                    buf.append(pending)
                    yield f"data: {json.dumps({'delta': pending, 'model': cfg.ai_model}, ensure_ascii=False)}\n\n"
            except BaseException as exc:
                if not emitted_any:
                    await asyncio.to_thread(_refund_ai_quotas, user_id, ip_key)
                if isinstance(exc, Exception):
                    yield f"data: {json.dumps({'error': type(exc).__name__, 'done': True})}\n\n"
                    return
                raise

            full_answer = "".join(buf).strip()
            if full_answer:
                ai_coach_cache[cache_key] = full_answer
                if len(ai_coach_cache) > 512:
                    ai_coach_cache.popitem(last=False)
                try:
                    await asyncio.to_thread(db.put_cached_ai_coach, cache_key, full_answer, cfg.ai_model)
                except Exception:
                    pass
            else:
                await asyncio.to_thread(_refund_ai_quotas, user_id, ip_key)
            yield f"data: {json.dumps({'done': True, 'cached': False, 'model': cfg.ai_model}, ensure_ascii=False)}\n\n"

        return StreamingResponse(_upstream_sse(), media_type="text/event-stream")

    @app.get("/v1/sync")
    async def get_sync(user_id: str = Depends(require_user)):
        initialized, server_ts, state = await asyncio.to_thread(db.read_sync_state, user_id)
        return {
            "schema_version": 1,
            "initialized": initialized,
            "server_updated_at": server_ts,
            "state": state if state is not None else default_sync_state(),
        }

    @app.post("/v1/sync")
    async def post_sync(req: SyncPushRequest, user_id: str = Depends(require_user)):
        new_ts, merged_state, conflicts = await asyncio.to_thread(
            db.transactional_merge_sync,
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
        if st.get("my_side") is None and (
            st.get("status") == "waiting" or st.get("room_code") is not None
        ):
            raise ApiError(403, "FORBIDDEN", "Private room access denied.")
        return st

    @app.post("/v1/mp/games/{game_id}/action")
    async def post_mp_game_action(
        game_id: str,
        req: MpGameActionRequest,
        user_id: str = Depends(require_user),
    ):
        # Same rules as the WebSocket path; lets clients behind proxies that
        # block WebSockets still move/resign/draw. Opponents connected over
        # WebSocket receive the usual broadcast.
        payload: dict[str, object] = {"type": req.type}
        if req.type == "move":
            if not req.uci:
                raise ApiError(422, "VALIDATION_ERROR", "uci is required for move.")
            payload["uci"] = req.uci
        err = await mp_hub.handle_ws_action(game_id=game_id, user_id=user_id, payload=payload)
        if err is not None and err.get("type") == "error":
            code = str(err.get("code") or "ACTION_FAILED")
            status = {"NOT_FOUND": 404, "FORBIDDEN": 403}.get(code, 409)
            raise ApiError(status, code, str(err.get("message") or "Action failed."))
        st = await mp_hub.get_game_state(game_id, user_id)
        if st is None:
            raise ApiError(404, "NOT_FOUND", "Multiplayer game not found.")
        return st

    @app.get("/v1/mp/active")
    async def get_mp_active(user_id: str = Depends(require_user)):
        """The caller's live game (or open waiting room), for resuming after a
        page refresh / app restart. ``game`` is null when there is none."""
        return {"game": await mp_hub.get_active_game(user_id)}

    @app.get("/v1/mp/history")
    async def get_mp_history(limit: int = Query(default=20, ge=1, le=50), user_id: str = Depends(require_user)):
        rating, games = await asyncio.gather(
            asyncio.to_thread(db.get_mp_rating, user_id),
            asyncio.to_thread(db.list_mp_history, user_id, limit=limit),
        )
        return {
            "rating": rating,
            "games": games,
        }

    @app.get("/v1/mp/online")
    async def get_mp_online(user_id: str = Depends(require_user)):
        players = await mp_hub.list_online_players(exclude_user_id=user_id)
        return {
            "count": len(players),
            "players": players,
        }

    def _is_ws_origin_allowed(websocket: WebSocket) -> bool:
        origin = (websocket.headers.get("origin") or "").strip().rstrip("/")
        if not origin:
            return True
        if origin in cfg.cors_allow_origins or (cfg.allow_localhost_cors and local_origin_re.match(origin)):
            return True
        return False

    async def _safe_ws_close(websocket: WebSocket, code: int) -> None:
        try:
            await websocket.close(code=code)
        except Exception:
            pass

    async def _authenticate_ws_connection(websocket: WebSocket) -> tuple[dict[str, Any] | None, bool]:
        await websocket.accept()
        if not _is_ws_origin_allowed(websocket):
            await _safe_ws_close(websocket, 4403)
            return None, True
        try:
            auth.check_ip_rate_limit(websocket)  # type: ignore[arg-type]
        except ApiError:
            await _safe_ws_close(websocket, 4429)
            return None, True
        tok = (websocket.query_params.get("token") or "").strip()
        if tok:
            await _safe_ws_close(websocket, 4401)
            return None, True
        key_hdr = websocket.headers.get("x-chessmind-key")
        auth_hdr = websocket.headers.get("authorization")
        if key_hdr or auth_hdr:
            try:
                return await asyncio.to_thread(auth.authenticate_details, key_hdr, auth_hdr), True
            except ApiError:
                await _safe_ws_close(websocket, 4401)
                return None, True
        try:
            msg = await asyncio.wait_for(websocket.receive(), timeout=5.0)
            if msg.get("type") == "websocket.disconnect":
                return None, True
            first_raw = msg.get("text")
            if not isinstance(first_raw, str):
                await _safe_ws_close(websocket, 1003)
                return None, True
            if len(first_raw.encode("utf-8")) > 16384:
                await _safe_ws_close(websocket, 1009)
                return None, True
            first_msg = json.loads(first_raw)
        except Exception:
            await _safe_ws_close(websocket, 4401)
            return None, True
        if not isinstance(first_msg, dict) or first_msg.get("type") != "auth":
            await _safe_ws_close(websocket, 4401)
            return None, True
        frame_tok = str(first_msg.get("token") or "").strip()
        try:
            return await asyncio.to_thread(auth.authenticate_details, frame_tok, None), True
        except ApiError:
            await _safe_ws_close(websocket, 4401)
            return None, True

    def _ws_rate_ok(timestamps: list[float], now_mono: float, limit: int = 30, window: float = 10.0) -> bool:
        cutoff = now_mono - window
        while timestamps and timestamps[0] < cutoff:
            timestamps.pop(0)
        if len(timestamps) >= limit:
            return False
        timestamps.append(now_mono)
        return True

    @app.websocket("/v1/mp/lobby/ws")
    async def ws_mp_lobby(websocket: WebSocket):
        user, _ = await _authenticate_ws_connection(websocket)
        if user is None:
            return

        uid = str(user["user_id"])
        display_name = websocket.query_params.get("name") or user.get("display_name")
        await mp_hub.register_lobby_socket(
            user_id=uid,
            display_name=str(display_name) if display_name is not None else None,
            ws=websocket,
        )
        msg_times: list[float] = []
        try:
            while True:
                msg = await websocket.receive()
                if msg.get("type") == "websocket.disconnect":
                    break
                raw_msg = msg.get("text")
                if not isinstance(raw_msg, str):
                    await _safe_ws_close(websocket, 1003)
                    break
                if len(raw_msg.encode("utf-8")) > 16384:
                    await websocket.send_text(json.dumps({"type": "error", "code": "FRAME_TOO_LARGE", "message": "Frame exceeds 16 KB."}))
                    await _safe_ws_close(websocket, 1009)
                    break
                if not _ws_rate_ok(msg_times, time.monotonic()):
                    await websocket.send_text(json.dumps({"type": "error", "code": "RATE_LIMITED", "message": "Too many messages."}))
                    continue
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
        user, _ = await _authenticate_ws_connection(websocket)
        if user is None:
            return

        uid = str(user["user_id"])
        initial = await mp_hub.get_game_state(game_id, uid)
        if initial is None:
            await _safe_ws_close(websocket, 4404)
            return
        if initial.get("my_side") is None and (
            initial.get("status") == "waiting" or initial.get("room_code") is not None
        ):
            await _safe_ws_close(websocket, 4403)
            return

        was_disconnected = await mp_hub.register_socket(game_id, websocket, uid)
        if was_disconnected:
            await mp_hub.broadcast_opponent_status(game_id, uid, connected=True)
        msg_times: list[float] = []
        try:
            await websocket.send_text(json.dumps({"type": "state", "game": initial}, ensure_ascii=False))
            while True:
                msg = await websocket.receive()
                if msg.get("type") == "websocket.disconnect":
                    break
                raw_msg = msg.get("text")
                if not isinstance(raw_msg, str):
                    await _safe_ws_close(websocket, 1003)
                    break
                if len(raw_msg.encode("utf-8")) > 16384:
                    await websocket.send_text(json.dumps({"type": "error", "code": "FRAME_TOO_LARGE", "message": "Frame exceeds 16 KB."}))
                    await _safe_ws_close(websocket, 1009)
                    break
                if not _ws_rate_ok(msg_times, time.monotonic()):
                    await websocket.send_text(json.dumps({"type": "error", "code": "RATE_LIMITED", "message": "Too many messages."}))
                    continue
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
            disconnected_uid = await mp_hub.unregister_socket(game_id, websocket)
            if disconnected_uid:
                await mp_hub.broadcast_opponent_status(game_id, disconnected_uid, connected=False)

    def _validate_day_utc(raw: str | None) -> str:
        clean = (raw or "").strip()
        today = datetime.now(timezone.utc).date()
        if not clean:
            return today.strftime("%Y-%m-%d")
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", clean):
            raise ApiError(422, "VALIDATION_ERROR", "day_utc must be YYYY-MM-DD.")
        try:
            parsed = datetime.strptime(clean, "%Y-%m-%d").date()
        except ValueError as exc:
            raise ApiError(422, "VALIDATION_ERROR", "Invalid day_utc date.") from exc
        if parsed > today + timedelta(days=1) or parsed.year < 2020:
            raise ApiError(422, "VALIDATION_ERROR", "day_utc out of valid range.")
        return clean

    @app.post("/v1/daily/attempt")
    async def post_daily_attempt(req: DailyAttemptRequest, user_id: str = Depends(require_user)):
        day_utc = _validate_day_utc(req.day_utc)
        # Attempts are only accepted for the current daily puzzle (±1 day for
        # time zones); past days could otherwise be farmed for rank 1 / 100%.
        today = datetime.now(timezone.utc).date()
        if abs((datetime.strptime(day_utc, "%Y-%m-%d").date() - today).days) > 1:
            raise ApiError(422, "VALIDATION_ERROR", "Attempts are only accepted for the current daily puzzle.")
        return await asyncio.to_thread(
            db.record_daily_attempt,
            day_utc=day_utc,
            user_id=user_id,
            solved=req.solved,
            time_ms=req.time_ms,
            mistakes=req.mistakes,
        )

    @app.get("/v1/daily/stats")
    async def get_daily_stats_endpoint(day_utc: str | None = None, user_id: str = Depends(require_user)):
        day = _validate_day_utc(day_utc)
        return await asyncio.to_thread(db.get_daily_stats, day, user_id)

    @app.get("/auth/lichess", response_class=HTMLResponse)
    async def get_lichess_oauth_callback(
        code: str | None = None,
        state: str | None = None,
        error: str | None = None,
    ):
        """Lightweight Lichess PKCE callback page for Web / fallback browser redirects."""
        payload_json = (
            json.dumps(
                {"code": code or "", "state": state or "", "error": error or ""},
                ensure_ascii=False,
            )
            .replace("&", "\\u0026")
            .replace("<", "\\u003c")
            .replace(">", "\\u003e")
            .replace("\u2028", "\\u2028")
            .replace("\u2029", "\\u2029")
        )
        return HTMLResponse(
            content=f"""<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>ChessMind — Lichess Auth</title></head>
<body style="font-family:system-ui,sans-serif;background:#101419;color:#F6F4F1;display:grid;place-items:center;min-height:100vh;margin:0;padding:24px;text-align:center;">
  <div style="max-width:440px;padding:24px;border-radius:16px;background:#1A1F26;border:1px solid #2C3340;">
    <h2 style="margin-top:0;">ChessMind · Lichess</h2>
    <p id="msg" style="color:#C7CCD6;">Completing Lichess authorization…</p>
    <code id="codeBox" style="display:none;padding:8px 12px;background:#101419;border-radius:8px;word-break:break-all;"></code>
  </div>
  <script>
    const d = {payload_json};
    if (d.error) {{
      document.getElementById('msg').textContent = 'Authorization cancelled or failed: ' + d.error;
    }} else if (d.code) {{
      if (window.opener && !window.opener.closed) {{
        try {{ window.opener.postMessage({{ type: 'chessmind-lichess-oauth', code: d.code, state: d.state }}, window.location.origin); }} catch (_) {{}}
      }}
      document.getElementById('msg').textContent = 'Authorization received! You can return to ChessMind.';
      const box = document.getElementById('codeBox');
      box.style.display = 'inline-block';
      box.textContent = d.code;
    }} else {{
      document.getElementById('msg').textContent = 'No authorization code found.';
    }}
  </script>
</body>
</html>""",
            status_code=200,
            headers={"Cache-Control": "no-store"},
        )

    def _validate_share_pgn(pgn_text: str) -> None:
        parsed = chess.pgn.read_game(io.StringIO(pgn_text))
        if parsed is None or parsed.errors:
            raise ApiError(422, "VALIDATION_ERROR", "Invalid PGN payload.")
        b = parsed.board()
        for mv in parsed.mainline_moves():
            if mv not in b.legal_moves:
                raise ApiError(422, "VALIDATION_ERROR", "PGN contains illegal moves.")
            b.push(mv)

    @app.post("/v1/games/share")
    async def post_share_game(req: ShareGameRequest, request: Request, user_id: str = Depends(require_user)):
        await asyncio.to_thread(_validate_share_pgn, req.pgn)
        created = await asyncio.to_thread(
            db.create_shared_game,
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
        base = cfg.public_base_url or str(request.base_url).rstrip("/")
        return {
            "share_id": sid,
            "path": path,
            "url": f"{base}{path}",
            "created_at": created["created_at"],
        }

    @app.get("/v1/games/share/{share_id}")
    async def get_shared_game_json(share_id: str, request: Request):
        auth.check_ip_rate_limit(request)
        row = await asyncio.to_thread(db.get_shared_game, share_id)
        if row is None:
            raise ApiError(404, "NOT_FOUND", "Shared game not found.")
        return row

    @app.get("/g/{share_id}", response_class=HTMLResponse)
    async def get_shared_game_page(share_id: str, request: Request):
        auth.check_ip_rate_limit(request)
        row = await asyncio.to_thread(db.get_shared_game, share_id)
        if row is None:
            return HTMLResponse("<h1>404 - Shared game not found</h1>", status_code=404)
        html_out = await asyncio.to_thread(render_shared_game_html, row)
        return HTMLResponse(html_out, status_code=200)

    # --- Social Hub: Friends, Leaderboards & Clubs ---

    @app.get("/v1/social/users/search")
    async def get_social_user_search(
        q: str = Query(default="", min_length=1, max_length=64),
        limit: int = Query(default=20, ge=1, le=30),
        user_id: str = Depends(require_user),
    ):
        items = await asyncio.to_thread(db.search_users, q, user_id, limit=limit)
        status_map = await mp_hub.get_online_status_map()
        for it in items:
            it["presence"] = status_map.get(str(it["user_id"]), "offline")
        return {"items": items}

    @app.get("/v1/social/friends")
    async def get_social_friends(user_id: str = Depends(require_user)):
        status_map = await mp_hub.get_online_status_map()
        return await asyncio.to_thread(db.list_friends_and_requests, user_id, online_status_map=status_map)

    @app.post("/v1/social/friends/request")
    async def post_social_friend_request(req: FriendRequestBody, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.send_friend_request, user_id, req.to_user_id)

    @app.post("/v1/social/friends/respond")
    async def post_social_friend_respond(req: FriendRespondBody, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.respond_friend_request, user_id, req.requester_user_id, req.accept)

    @app.delete("/v1/social/friends/{friend_user_id}")
    async def delete_social_friend(friend_user_id: str, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.remove_friend, user_id, friend_user_id)

    @app.get("/v1/social/leaderboard")
    async def get_social_leaderboard(
        board: str = Query(default="online_elo"),
        limit: int = Query(default=50, ge=1, le=100),
        user_id: str = Depends(require_user),
    ):
        return await asyncio.to_thread(db.get_leaderboard, board=board, viewer_user_id=user_id, limit=limit)

    @app.get("/v1/social/rivalry/{friend_user_id}")
    async def get_social_rivalry(friend_user_id: str, user_id: str = Depends(require_user)):
        if not friend_user_id or len(friend_user_id) > 64:
            raise ApiError(422, "VALIDATION_ERROR", "Invalid friend id.")
        return await asyncio.to_thread(db.get_rivalry, user_id, friend_user_id)

    @app.get("/v1/social/clubs")
    async def get_social_clubs(
        q: str | None = Query(default=None, max_length=64),
        limit: int = Query(default=40, ge=1, le=80),
        user_id: str = Depends(require_user),
    ):
        items = await asyncio.to_thread(db.list_clubs, user_id, q=q, limit=limit)
        return {"items": items}

    @app.post("/v1/social/clubs", status_code=201)
    async def post_social_create_club(req: CreateClubRequest, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(
            db.create_club,
            owner_user_id=user_id,
            name=req.name,
            description=req.description,
            badge_color=req.badge_color,
            is_public=req.is_public,
        )

    @app.get("/v1/social/clubs/{club_id}")
    async def get_social_club_detail(club_id: str, user_id: str = Depends(require_user)):
        detail = await asyncio.to_thread(db.get_club_detail, club_id, viewer_user_id=user_id)
        if detail is None:
            raise ApiError(404, "CLUB_NOT_FOUND", "Club not found.")
        return detail

    @app.post("/v1/social/clubs/{club_id}/join")
    async def post_social_join_club(club_id: str, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.join_club, club_id, user_id)

    @app.post("/v1/social/clubs/{club_id}/leave")
    async def post_social_leave_club(club_id: str, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.leave_club, club_id, user_id)

    @app.post("/v1/social/clubs/{club_id}/messages", status_code=201)
    async def post_social_club_message(
        club_id: str,
        req: ClubMessageRequest,
        user_id: str = Depends(require_user),
    ):
        now_mono = time.monotonic()
        stamps = club_msg_times.setdefault(user_id, [])
        if not _ws_rate_ok(stamps, now_mono, limit=CLUB_MSG_LIMIT, window=CLUB_MSG_WINDOW_SEC):
            raise ApiError(
                429,
                "RATE_LIMITED",
                "You are posting too fast; wait a moment.",
                retry_after_ms=int(CLUB_MSG_WINDOW_SEC * 1000),
            )
        if len(club_msg_times) > 5000:
            cutoff_club = now_mono - CLUB_MSG_WINDOW_SEC
            stale_uids = [uid for uid, ts_list in club_msg_times.items() if not ts_list or ts_list[-1] < cutoff_club]
            for uid in stale_uids:
                club_msg_times.pop(uid, None)
            if len(club_msg_times) > 5000:
                oldest = sorted(
                    club_msg_times.items(),
                    key=lambda item: item[1][-1] if item[1] else 0.0,
                )
                for uid, _ in oldest[: len(club_msg_times) - 5000]:
                    club_msg_times.pop(uid, None)
        return await asyncio.to_thread(db.post_club_message, club_id, user_id, req.body)

    # --- Friends play: "beat my boss result" + puzzles sent to a friend ---

    def _valid_id(raw: str, prefix: str) -> str:
        if not raw.startswith(prefix) or len(raw) > 40:
            raise ApiError(404, "NOT_FOUND", "Not found.")
        return raw

    @app.get("/v1/social/boss-challenges")
    async def get_boss_challenges(
        friend_user_id: str | None = Query(default=None, min_length=2, max_length=64),
        user_id: str = Depends(require_user),
    ):
        items = await asyncio.to_thread(db.list_boss_challenges, user_id, friend_user_id)
        return {"items": items}

    @app.post("/v1/social/boss-challenges", status_code=201)
    async def post_boss_challenge(req: BossChallengeCreateRequest, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(
            lambda: db.create_boss_challenge(
                user_id,
                to_user_id=req.to_user_id,
                stage_id=req.stage_id,
                stars=req.stars,
                best_turns=req.best_turns,
            )
        )

    @app.post("/v1/social/boss-records")
    async def post_boss_record(req: BossRecordReport, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(
            lambda: db.report_boss_record(user_id, stage_id=req.stage_id, stars=req.stars, best_turns=req.best_turns)
        )

    @app.delete("/v1/social/boss-challenges/{challenge_id}")
    async def delete_boss_challenge(challenge_id: str, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.delete_boss_challenge, user_id, _valid_id(challenge_id, "bch_"))

    @app.get("/v1/social/puzzle-shares")
    async def get_puzzle_shares(user_id: str = Depends(require_user)):
        return await asyncio.to_thread(db.list_puzzle_shares, user_id)

    @app.post("/v1/social/puzzle-shares", status_code=201)
    async def post_puzzle_share(req: PuzzleShareCreateRequest, user_id: str = Depends(require_user)):
        return await asyncio.to_thread(
            lambda: db.create_puzzle_share(
                user_id,
                to_user_id=req.to_user_id,
                puzzle_id=req.puzzle_id,
                fen=req.fen,
                moves_uci=req.moves_uci,
                rating=req.rating,
                themes=req.themes,
            )
        )

    @app.post("/v1/social/puzzle-shares/{share_id}/result")
    async def post_puzzle_share_result(
        share_id: str, req: PuzzleShareResultRequest, user_id: str = Depends(require_user)
    ):
        return await asyncio.to_thread(
            lambda: db.finish_puzzle_share(
                user_id,
                _valid_id(share_id, "pzs_"),
                solved=req.solved,
                wrong_moves=req.wrong_moves,
                revealed=req.revealed,
                time_ms=req.time_ms,
            )
        )

    return app


app = create_app()
