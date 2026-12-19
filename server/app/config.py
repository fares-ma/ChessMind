"""Runtime configuration for ChessMind backend."""

from __future__ import annotations

from dataclasses import dataclass
import os


@dataclass(frozen=True)
class Settings:
    db_path: str
    key_u1: str
    key_u2: str
    key_u3: str
    stockfish_path: str
    max_concurrent_analyses: int
    max_engine_queue: int
    stockfish_hash_mb: int
    rate_limit_rpm: int
    syzygy_upstream_url: str
    lichess_daily_url: str
    max_body_bytes: int
    ai_base_url: str = "https://backend.sovereigneg.com/v1"
    ai_api_key: str = ""
    ai_model: str = "SovereignEG/Qwen3.8-27B-FP8"
    apk_download_path: str = "/data/ChessMind-latest.apk"
    apk_full_download_path: str = ""
    apk_lite_download_path: str = "/data/ChessMind-lite-latest.apk"
    apk_arm32_download_path: str = "/data/ChessMind-arm32-latest.apk"
    release_meta_path: str = "/data/release_meta.json"
    ai_daily_quota_per_user: int = 25
    nnue_download_path: str = "/data/nn-1a298aa575a0.nnue"
    nnue_sha256: str = ""
    google_oauth_client_id: str = ""
    apple_client_id: str = ""
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_from_email: str = "noreply@chess.digitbox.tech"
    expose_dev_reset_code: bool = False
    public_base_url: str = "https://chess.digitbox.tech"
    trusted_proxies: tuple[str, ...] = ("127.0.0.1", "::1", "testclient")
    trust_cloudflare_headers: bool = False
    ai_guest_daily_quota: int = 5
    ai_ip_daily_quota: int = 60
    session_ttl_days: int = 30
    cors_allow_origins: tuple[str, ...] = ("https://chess.digitbox.tech",)
    allow_localhost_cors: bool = False

    @classmethod
    def from_env(cls) -> Settings:
        raw_proxies = os.environ.get("CHESSMIND_TRUSTED_PROXIES", "127.0.0.1,::1,testclient")
        proxies = tuple(p.strip() for p in raw_proxies.split(",") if p.strip()) or ("127.0.0.1", "::1", "testclient")
        raw_cors = os.environ.get("CHESSMIND_CORS_ORIGINS", "https://chess.digitbox.tech")
        cors_origins = tuple(o.strip().rstrip("/") for o in raw_cors.split(",") if o.strip())
        return cls(
            db_path=os.environ.get("CHESSMIND_DB_PATH", "/data/chessmind.db"),
            key_u1=os.environ.get("CHESSMIND_KEY_U1", "").strip(),
            key_u2=os.environ.get("CHESSMIND_KEY_U2", "").strip(),
            key_u3=os.environ.get("CHESSMIND_KEY_U3", "").strip(),
            stockfish_path=os.environ.get("STOCKFISH_PATH", "/usr/games/stockfish"),
            max_concurrent_analyses=max(1, int(os.environ.get("MAX_CONCURRENT_ANALYSES", "2"))),
            max_engine_queue=max(1, int(os.environ.get("MAX_ENGINE_QUEUE", "12"))),
            stockfish_hash_mb=max(16, int(os.environ.get("STOCKFISH_HASH_MB", "64"))),
            rate_limit_rpm=max(10, int(os.environ.get("RATE_LIMIT_RPM", "240"))),
            syzygy_upstream_url=os.environ.get("SYZYGY_UPSTREAM_URL", "https://tablebase.lichess.ovh/standard"),
            lichess_daily_url=os.environ.get("LICHESS_DAILY_URL", "https://lichess.org/api/puzzle/daily"),
            max_body_bytes=max(65536, int(os.environ.get("MAX_BODY_BYTES", str(2 * 1024 * 1024)))),
            ai_base_url=os.environ.get("SOVEREIGN_AI_BASE_URL", "https://backend.sovereigneg.com/v1").strip().rstrip("/"),
            ai_api_key=os.environ.get("SOVEREIGN_AI_API_KEY", "").strip(),
            ai_model=os.environ.get("SOVEREIGN_AI_MODEL", "SovereignEG/Qwen3.8-27B-FP8").strip(),
            apk_download_path=os.environ.get("CHESSMIND_APK_PATH", "/data/ChessMind-latest.apk").strip(),
            apk_full_download_path=os.environ.get("CHESSMIND_APK_FULL_PATH", "").strip(),
            apk_lite_download_path=os.environ.get("CHESSMIND_APK_LITE_PATH", "/data/ChessMind-lite-latest.apk").strip(),
            apk_arm32_download_path=os.environ.get("CHESSMIND_APK_ARM32_PATH", "/data/ChessMind-arm32-latest.apk").strip(),
            release_meta_path=os.environ.get("CHESSMIND_RELEASE_META", "/data/release_meta.json").strip(),
            ai_daily_quota_per_user=max(1, int(os.environ.get("CHESSMIND_AI_DAILY_QUOTA", "25"))),
            nnue_download_path=os.environ.get("CHESSMIND_NNUE_PATH", "/data/nn-1a298aa575a0.nnue").strip(),
            nnue_sha256=os.environ.get("CHESSMIND_NNUE_SHA256", "").strip(),
            google_oauth_client_id=os.environ.get("GOOGLE_OAUTH_CLIENT_ID", "").strip(),
            apple_client_id=os.environ.get("APPLE_CLIENT_ID", "").strip(),
            smtp_host=os.environ.get("SMTP_HOST", "").strip(),
            smtp_port=max(1, int(os.environ.get("SMTP_PORT", "587"))),
            smtp_user=os.environ.get("SMTP_USER", "").strip(),
            smtp_password=os.environ.get("SMTP_PASSWORD", "").strip(),
            smtp_from_email=os.environ.get("SMTP_FROM_EMAIL", "noreply@chess.digitbox.tech").strip(),
            expose_dev_reset_code=os.environ.get("CHESSMIND_EXPOSE_DEV_RESET_CODE", "").strip().lower()
            in ("1", "true", "yes"),
            public_base_url=os.environ.get("CHESSMIND_PUBLIC_ORIGIN", "https://chess.digitbox.tech").strip().rstrip("/"),
            trusted_proxies=proxies,
            trust_cloudflare_headers=os.environ.get("CHESSMIND_TRUST_CLOUDFLARE_HEADERS", "").strip().lower()
            in ("1", "true", "yes"),
            ai_guest_daily_quota=max(1, int(os.environ.get("CHESSMIND_AI_GUEST_DAILY_QUOTA", "5"))),
            ai_ip_daily_quota=max(1, int(os.environ.get("CHESSMIND_AI_IP_DAILY_QUOTA", "60"))),
            session_ttl_days=max(1, int(os.environ.get("CHESSMIND_SESSION_TTL_DAYS", "30"))),
            cors_allow_origins=cors_origins,
            allow_localhost_cors=os.environ.get("CHESSMIND_ALLOW_LOCALHOST_CORS", "").strip().lower()
            in ("1", "true", "yes"),
        )
