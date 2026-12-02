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
    release_meta_path: str = "/data/release_meta.json"

    @classmethod
    def from_env(cls) -> Settings:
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
            release_meta_path=os.environ.get("CHESSMIND_RELEASE_META", "/data/release_meta.json").strip(),
        )
