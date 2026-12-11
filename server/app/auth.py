"""Authentication (Bearer session tokens + Guest auto-provisioning + Email/Password + legacy X-ChessMind-Key) and rate limiting."""

from __future__ import annotations

from collections import deque
import asyncio
import hashlib
import hmac
import ipaddress
import math
import re
import secrets
import threading
import time
from typing import TYPE_CHECKING

from fastapi import Header, Request

from .config import Settings
from .models import ApiError

if TYPE_CHECKING:
    from .db import Database


EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
RECOVERY_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
PBKDF2_ITERATIONS = 260_000
_DUMMY_PBKDF2_SALT = b"chessmind_dummy_salt"
_DUMMY_PBKDF2_DIGEST = hashlib.pbkdf2_hmac("sha256", b"dummy_password_value", _DUMMY_PBKDF2_SALT, PBKDF2_ITERATIONS)


def normalize_email(raw: str) -> str:
    email = raw.strip().lower()
    if len(email) < 5 or len(email) > 254 or not EMAIL_RE.match(email):
        raise ApiError(422, "VALIDATION_ERROR", "Please enter a valid email address.")
    return email


def hash_token(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def hash_password(password: str) -> str:
    if len(password) < 8:
        raise ApiError(422, "VALIDATION_ERROR", "Password must be at least 8 characters.")
    salt = secrets.token_bytes(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, PBKDF2_ITERATIONS)
    return f"pbkdf2_sha256${PBKDF2_ITERATIONS}${salt.hex()}${dk.hex()}"


def dummy_verify_password(password: str) -> None:
    """Constant-time work factor matching verify_password to eliminate email enumeration timing."""
    candidate = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), _DUMMY_PBKDF2_SALT, PBKDF2_ITERATIONS)
    hmac.compare_digest(candidate, _DUMMY_PBKDF2_DIGEST)


def verify_password(password: str, stored_hash: str | None) -> bool:
    if not stored_hash or not stored_hash.startswith("pbkdf2_sha256$"):
        dummy_verify_password(password)
        return False
    parts = stored_hash.split("$")
    if len(parts) != 4:
        dummy_verify_password(password)
        return False
    try:
        iters = int(parts[1])
        salt = bytes.fromhex(parts[2])
        expected = bytes.fromhex(parts[3])
    except ValueError:
        dummy_verify_password(password)
        return False
    candidate = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iters)
    return hmac.compare_digest(candidate, expected)


def generate_recovery_code() -> str:
    groups = ["".join(secrets.choice(RECOVERY_ALPHABET) for _ in range(4)) for _ in range(3)]
    return "CM-" + "-".join(groups)


def normalize_recovery_code(raw: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9]", "", raw.strip().upper())
    if cleaned.startswith("CM") and len(cleaned) == 14:
        return f"CM-{cleaned[2:6]}-{cleaned[6:10]}-{cleaned[10:14]}"
    return raw.strip().upper()


def hash_recovery_code(code: str) -> str:
    norm = normalize_recovery_code(code)
    salt = secrets.token_hex(16)
    digest = hashlib.sha256(f"{salt}${norm}".encode("utf-8")).hexdigest()
    return f"s256${salt}${digest}"


def verify_recovery_code(raw_code: str, stored_hash: str | None) -> bool:
    if not stored_hash:
        return False
    norm = normalize_recovery_code(raw_code)
    if stored_hash.startswith("s256$"):
        parts = stored_hash.split("$")
        if len(parts) != 3:
            return False
        salt, expected = parts[1], parts[2]
        candidate = hashlib.sha256(f"{salt}${norm}".encode("utf-8")).hexdigest()
        return hmac.compare_digest(candidate, expected)
    # Legacy unsalted SHA-256 recovery code compatibility
    legacy_candidate = hashlib.sha256(norm.encode("utf-8")).hexdigest()
    return hmac.compare_digest(legacy_candidate, stored_hash)


def extract_bearer_or_key(
    key_header: str | None,
    authorization_header: str | None,
) -> str | None:
    if authorization_header:
        val = authorization_header.strip()
        if val.lower().startswith("bearer "):
            tok = val[7:].strip()
            if tok:
                return tok
    if key_header and key_header.strip():
        return key_header.strip()
    return None


class AuthManager:
    def __init__(self, settings: Settings, db: Database | None = None) -> None:
        self._db = db
        self._hashes: list[tuple[str, bytes]] = []
        for uid, raw_key in (
            ("u1", settings.key_u1),
            ("u2", settings.key_u2),
            ("u3", settings.key_u3),
        ):
            if raw_key:
                self._hashes.append((uid, hashlib.sha256(raw_key.encode("utf-8")).digest()))
        self._rpm = settings.rate_limit_rpm
        self._auth_ip_rpm = 40
        self._trust_cloudflare_headers = bool(settings.trust_cloudflare_headers)
        self._trusted_proxies = {p.strip() for p in settings.trusted_proxies if p.strip()}
        self._trusted_networks: list[ipaddress.IPv4Network | ipaddress.IPv6Network] = []
        for entry in self._trusted_proxies:
            if "/" in entry:
                try:
                    self._trusted_networks.append(ipaddress.ip_network(entry, strict=False))
                except ValueError:
                    pass
        self._lock = threading.Lock()
        self._buckets: dict[str, deque[float]] = {
            "u1": deque(),
            "u2": deque(),
            "u3": deque(),
        }
        self._ip_buckets: dict[str, deque[float]] = {}

    def _is_trusted_proxy(self, host: str) -> bool:
        if host in self._trusted_proxies or host in ("127.0.0.1", "::1", "localhost", "testclient"):
            return True
        try:
            addr = ipaddress.ip_address(host)
            if addr.is_loopback:
                return True
            return any(addr in net for net in self._trusted_networks)
        except ValueError:
            return False

    @staticmethod
    def _valid_ip_or_none(raw: str) -> str | None:
        clean = raw.strip()
        if not clean:
            return None
        try:
            return str(ipaddress.ip_address(clean))
        except ValueError:
            return None

    @staticmethod
    def _prune_empty_buckets(buckets: dict[str, deque[float]], cutoff: float, *, max_entries: int = 10000) -> None:
        if len(buckets) <= 2048:
            return
        stale = [k for k, q in buckets.items() if not q or q[-1] < cutoff]
        for k in stale:
            buckets.pop(k, None)
        if len(buckets) > max_entries:
            # Evict oldest buckets to cap memory under distributed floods
            by_age = sorted(buckets.items(), key=lambda item: item[1][-1] if item[1] else 0.0)
            for k, _ in by_age[: len(buckets) - max_entries]:
                buckets.pop(k, None)

    def extract_client_ip(self, request: Request) -> str:
        peer_host = request.client.host if request.client else "unknown"
        if not self._is_trusted_proxy(peer_host):
            return peer_host
        if self._trust_cloudflare_headers:
            cf_ip = self._valid_ip_or_none(request.headers.get("CF-Connecting-IP") or "")
            if cf_ip:
                return cf_ip
        xff_raw = (request.headers.get("X-Forwarded-For") or "").strip()
        if xff_raw:
            valid_hops = [
                ip
                for raw in xff_raw.split(",")
                if (ip := self._valid_ip_or_none(raw)) is not None
            ]
            for hop in reversed(valid_hops):
                if not self._is_trusted_proxy(hop):
                    return hop
            if valid_hops:
                return valid_hops[0]
        return peer_host

    def check_ip_rate_limit(self, request: Request) -> str:
        ip = self.extract_client_ip(request)
        now = time.monotonic()
        cutoff = now - 60.0
        with self._lock:
            self._prune_empty_buckets(self._ip_buckets, cutoff)
            q = self._ip_buckets.setdefault(ip, deque())
            while q and q[0] < cutoff:
                q.popleft()
            if len(q) >= self._auth_ip_rpm:
                wait_sec = max(0.5, 60.0 - (now - q[0]))
                raise ApiError(
                    429,
                    "RATE_LIMITED",
                    "Too many authentication requests; retry shortly.",
                    retry_after_ms=int(math.ceil(wait_sec * 1000)),
                )
            q.append(now)
        return ip

    def _enforce_user_rpm(self, user_id: str) -> None:
        now = time.monotonic()
        cutoff = now - 60.0
        with self._lock:
            self._prune_empty_buckets(self._buckets, cutoff)
            q = self._buckets.setdefault(user_id, deque())
            while q and q[0] < cutoff:
                q.popleft()
            if len(q) >= self._rpm:
                wait_sec = max(0.2, 60.0 - (now - q[0]))
                retry_ms = int(math.ceil(wait_sec * 1000))
                raise ApiError(
                    429,
                    "RATE_LIMITED",
                    "Per-user rate limit exceeded; retry shortly.",
                    details={"user_id": user_id, "limit_rpm": self._rpm},
                    retry_after_ms=retry_ms,
                )
            q.append(now)

    def authenticate_details(
        self,
        key_header: str | None,
        authorization_header: str | None = None,
    ) -> dict[str, str | None]:
        raw_token = extract_bearer_or_key(key_header, authorization_header)
        if not raw_token:
            raise ApiError(
                401,
                "AUTH_MISSING",
                "Missing Authorization Bearer token or X-ChessMind-Key header.",
            )

        candidate = hashlib.sha256(raw_token.encode("utf-8")).digest()
        matched_legacy: str | None = None
        for uid, expected in self._hashes:
            if hmac.compare_digest(candidate, expected):
                matched_legacy = uid
        if matched_legacy is not None:
            self._enforce_user_rpm(matched_legacy)
            return {
                "user_id": matched_legacy,
                "account_type": "legacy_key",
                "email": None,
                "display_name": matched_legacy.upper(),
                "created_at": None,
                "raw_token": raw_token,
            }

        if self._db is not None:
            user = self._db.lookup_session_user(raw_token)
            if user is not None:
                self._enforce_user_rpm(str(user["user_id"]))
                user["raw_token"] = raw_token
                return user

        raise ApiError(403, "AUTH_INVALID", "Invalid or revoked session token.")

    def authenticate(
        self,
        key_header: str | None,
        authorization_header: str | None = None,
    ) -> str:
        info = self.authenticate_details(key_header, authorization_header)
        return str(info["user_id"])


def get_auth_dependency(auth_manager: AuthManager):
    async def _require_user(
        x_chessmind_key: str | None = Header(default=None),
        authorization: str | None = Header(default=None),
    ) -> str:
        return await asyncio.to_thread(auth_manager.authenticate, x_chessmind_key, authorization)

    return _require_user


def get_auth_details_dependency(auth_manager: AuthManager):
    async def _require_user_details(
        x_chessmind_key: str | None = Header(default=None),
        authorization: str | None = Header(default=None),
    ) -> dict[str, str | None]:
        return await asyncio.to_thread(auth_manager.authenticate_details, x_chessmind_key, authorization)

    return _require_user_details
