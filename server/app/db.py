"""SQLite + FTS5 query layer for puzzles, openings, daily puzzle, Syzygy cache, and sync."""

from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
import hashlib
import hmac
import json
import math
import re
import secrets
import sqlite3
import threading
import time
import chess
import chess.pgn
import httpx
import io

from .auth import hash_password, hash_recovery_code, verify_recovery_code
from .friend_play import FRIEND_PLAY_SCHEMA, FRIEND_PLAY_TABLES, FriendPlayMixin
from .models import (
    ApiError,
    DailyPuzzleResponse,
    OpeningItem,
    OpeningMoveStat,
    OpeningSearchResponse,
    PuzzleItem,
    PuzzleQueryResponse,
)


FTS_KEYWORDS = {"AND", "OR", "NOT", "NEAR"}
TOKEN_RE = re.compile(r"[A-Za-z0-9\u0600-\u06FF]+")
CAMEL_SPLIT_RE = re.compile(r"([a-z0-9])([A-Z])")
SAFE_THEME_TOKEN_RE = re.compile(r"^[A-Za-z0-9_]+$")

CANONICAL_36_THEMES: frozenset[str] = frozenset(
    {
        "advanced_pawn",
        "attraction",
        "back_rank",
        "back_rank_mate",
        "bishop_endgame",
        "capturing_defender",
        "clearance",
        "deflection",
        "discovered_attack",
        "double_check",
        "endgame",
        "exposed_king",
        "fork",
        "hanging_piece",
        "interference",
        "intermezzo",
        "kingside_attack",
        "knight_endgame",
        "mate",
        "mate_in1",
        "mate_in2",
        "mate_in3",
        "opening",
        "pawn_endgame",
        "pin",
        "promotion",
        "queen_endgame",
        "queen_rook_endgame",
        "quiet_move",
        "rook_endgame",
        "sacrifice",
        "skewer",
        "smothered_mate",
        "trapped_piece",
        "x_ray_attack",
        "zugzwang",
    }
)

THEME_COMPACT_MAP: dict[str, str] = {
    "advancedpawn": "advanced_pawn",
    "backrank": "back_rank",
    "backrankmate": "back_rank_mate",
    "bishopendgame": "bishop_endgame",
    "capturingdefender": "capturing_defender",
    "discoveredattack": "discovered_attack",
    "doublecheck": "double_check",
    "exposedking": "exposed_king",
    "hangingpiece": "hanging_piece",
    "kingsideattack": "kingside_attack",
    "knightendgame": "knight_endgame",
    "matein1": "mate_in1",
    "matein2": "mate_in2",
    "matein3": "mate_in3",
    "pawnendgame": "pawn_endgame",
    "queenendgame": "queen_endgame",
    "queenrookendgame": "queen_rook_endgame",
    "quietmove": "quiet_move",
    "rookendgame": "rook_endgame",
    "smotheredmate": "smothered_mate",
    "trappedpiece": "trapped_piece",
    "xrayattack": "x_ray_attack",
}

THEME_EXPANSIONS: dict[str, tuple[str, ...]] = {
    "advanced_pawn": ("advanced_pawn", "promotion"),
    "promotion": ("promotion", "advanced_pawn"),
    "back_rank": ("back_rank", "back_rank_mate"),
    "back_rank_mate": ("back_rank_mate", "back_rank"),
    "endgame": (
        "endgame",
        "pawn_endgame",
        "knight_endgame",
        "bishop_endgame",
        "rook_endgame",
        "queen_endgame",
        "queen_rook_endgame",
    ),
    "mate": (
        "mate",
        "mate_in1",
        "mate_in2",
        "mate_in3",
        "back_rank",
        "back_rank_mate",
        "smothered_mate",
    ),
}

THEME_FTS_ALIASES: dict[str, tuple[str, ...]] = {
    "advanced_pawn": ("advanced_pawn", "advancedPawn"),
    "back_rank": ("back_rank", "backRank"),
    "back_rank_mate": ("back_rank_mate", "backRankMate"),
    "bishop_endgame": ("bishop_endgame", "bishopEndgame"),
    "capturing_defender": ("capturing_defender", "capturingDefender"),
    "discovered_attack": ("discovered_attack", "discoveredAttack"),
    "double_check": ("double_check", "doubleCheck"),
    "exposed_king": ("exposed_king", "exposedKing"),
    "hanging_piece": ("hanging_piece", "hangingPiece"),
    "kingside_attack": ("kingside_attack", "kingsideAttack"),
    "knight_endgame": ("knight_endgame", "knightEndgame"),
    "mate_in1": ("mate_in1", "mateIn1", "mate_in_1"),
    "mate_in2": ("mate_in2", "mateIn2", "mate_in_2"),
    "mate_in3": ("mate_in3", "mateIn3", "mate_in_3"),
    "pawn_endgame": ("pawn_endgame", "pawnEndgame"),
    "queen_endgame": ("queen_endgame", "queenEndgame"),
    "queen_rook_endgame": ("queen_rook_endgame", "queenRookEndgame"),
    "quiet_move": ("quiet_move", "quietMove"),
    "rook_endgame": ("rook_endgame", "rookEndgame"),
    "smothered_mate": ("smothered_mate", "smotheredMate"),
    "trapped_piece": ("trapped_piece", "trappedPiece"),
    "x_ray_attack": ("x_ray_attack", "xRayAttack"),
}


def fen_4_key(fen: str) -> str:
    parts = fen.strip().split()
    return " ".join(parts[:4])


def iso_week_bounds(now: datetime | None = None) -> tuple[str, datetime, datetime]:
    """ISO week key ("2026-W50") plus its UTC [Monday 00:00, next Monday) bounds."""
    cur = (now or datetime.now(timezone.utc)).astimezone(timezone.utc)
    start = (cur - timedelta(days=cur.weekday())).replace(hour=0, minute=0, second=0, microsecond=0)
    iso = start.isocalendar()
    return f"{iso[0]}-W{iso[1]:02d}", start, start + timedelta(days=7)


def iso_week_key(now: datetime | None = None) -> str:
    return iso_week_bounds(now)[0]


def validate_board_fen(fen: str) -> chess.Board:
    """Validate a strict 6-field FEN and return a legal chess.Board, or raise ApiError(422, INVALID_FEN)."""
    cleaned = fen.strip()
    if len(cleaned.split()) != 6:
        raise ApiError(422, "INVALID_FEN", "Invalid FEN: must contain 6 space-separated fields.")
    try:
        board = chess.Board(cleaned)
        if not board.is_valid():
            raise ValueError("Illegal board state")
        return board
    except Exception as exc:
        raise ApiError(422, "INVALID_FEN", f"Invalid FEN: {exc}") from exc


def sanitize_fts_query(raw: str | None) -> str | None:
    if not raw:
        return None
    tokens: list[str] = []
    for tok in TOKEN_RE.findall(raw):
        if tok.upper() in FTS_KEYWORDS:
            continue
        if len(tok) >= 4 and tok.startswith("ال"):
            base = tok[2:]
            tokens.append(f'("{tok}"* OR "{base}"*)')
        else:
            tokens.append(f'"{tok}"*')
    if not tokens:
        return None
    return " AND ".join(tokens[:6])


def normalize_theme_token(raw: str) -> str:
    txt = raw.strip()
    if not txt:
        return ""
    snake = CAMEL_SPLIT_RE.sub(r"\1_\2", txt).replace("-", "_").lower()
    snake = re.sub(r"_+", "_", snake).strip("_")
    compact = snake.replace("_", "")
    return THEME_COMPACT_MAP.get(compact, snake)


def expand_theme_query_tokens(raw_theme_param: str) -> list[str]:
    canonical_slugs: list[str] = []
    seen_slugs: set[str] = set()
    for part in raw_theme_param.split(","):
        slug = normalize_theme_token(part)
        if not slug:
            continue
        for expanded in THEME_EXPANSIONS.get(slug, (slug,)):
            if expanded not in seen_slugs:
                seen_slugs.add(expanded)
                canonical_slugs.append(expanded)

    fts_terms: list[str] = []
    seen_terms: set[str] = set()
    for slug in canonical_slugs:
        for alias in THEME_FTS_ALIASES.get(slug, (slug,)):
            if SAFE_THEME_TOKEN_RE.match(alias) and alias.upper() not in FTS_KEYWORDS and alias not in seen_terms:
                seen_terms.add(alias)
                fts_terms.append(alias)
    return fts_terms


def sanitize_puzzle_themes(raw_themes: list[str]) -> list[str]:
    canonical_out: list[str] = []
    seen: set[str] = set()
    fallback_out: list[str] = []
    seen_fb: set[str] = set()
    for raw in raw_themes:
        slug = normalize_theme_token(str(raw))
        if not slug:
            continue
        if slug in CANONICAL_36_THEMES:
            if slug not in seen:
                seen.add(slug)
                canonical_out.append(slug)
        elif slug not in seen_fb:
            seen_fb.add(slug)
            fallback_out.append(slug)
    return canonical_out if canonical_out else fallback_out


class Database(FriendPlayMixin):
    MAX_PENDING_FRIEND_REQUESTS = 50
    MAX_OWNED_CLUBS = 10

    def __init__(self, db_path: str, lichess_daily_url: str, *, session_ttl_days: int = 30) -> None:
        self._db_path = db_path
        self._lichess_daily_url = lichess_daily_url
        self._session_ttl_days = max(1, int(session_ttl_days))
        self._sync_lock = threading.Lock()
        self._has_popular_openings = False
        self._counts_cache: tuple[float, dict[str, int]] | None = None
        self._daily_lock: asyncio.Lock | None = None
        self._ensure_schema_exists()

    def connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self._db_path, timeout=15.0, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA busy_timeout=10000")
        conn.execute("PRAGMA synchronous=NORMAL")
        return conn

    def _ensure_schema_exists(self) -> None:
        conn = self.connect()
        try:
            conn.execute("PRAGMA journal_mode=WAL")
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS puzzles (
                    id TEXT PRIMARY KEY,
                    fen TEXT NOT NULL,
                    rating INTEGER NOT NULL,
                    moves_uci TEXT NOT NULL,
                    themes TEXT NOT NULL,
                    source TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_puzzles_rating ON puzzles(rating);
                CREATE VIRTUAL TABLE IF NOT EXISTS puzzles_fts USING fts5(id, themes, source, content='puzzles', content_rowid='rowid');
                CREATE TABLE IF NOT EXISTS openings (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    fen TEXT NOT NULL,
                    fen_key TEXT NOT NULL,
                    eco TEXT NOT NULL,
                    name_en TEXT NOT NULL,
                    name_ar TEXT NOT NULL,
                    elo_band TEXT NOT NULL,
                    white_wins INTEGER NOT NULL,
                    draws INTEGER NOT NULL,
                    black_wins INTEGER NOT NULL,
                    total_games INTEGER NOT NULL,
                    avg_elo INTEGER NOT NULL,
                    moves_uci TEXT NOT NULL,
                    top_moves_json TEXT NOT NULL,
                    search_aliases TEXT NOT NULL
                );
                CREATE VIRTUAL TABLE IF NOT EXISTS openings_fts USING fts5(eco, name_en, name_ar, search_aliases, content='openings', content_rowid='id');
                CREATE TABLE IF NOT EXISTS syzygy_cache (
                    fen_key TEXT PRIMARY KEY,
                    response_json TEXT NOT NULL,
                    cached_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS engine_eval_cache (
                    fen_key TEXT NOT NULL,
                    multipv INTEGER NOT NULL,
                    depth INTEGER NOT NULL,
                    response_json TEXT NOT NULL,
                    hit_count INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL,
                    PRIMARY KEY (fen_key, multipv)
                );
                CREATE TABLE IF NOT EXISTS ai_coach_cache (
                    cache_key TEXT PRIMARY KEY,
                    answer TEXT NOT NULL,
                    model TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    hit_count INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS ai_coach_usage (
                    user_id TEXT NOT NULL,
                    day_utc TEXT NOT NULL,
                    count INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY (user_id, day_utc)
                );
                CREATE TABLE IF NOT EXISTS daily_puzzles (
                    date_utc TEXT PRIMARY KEY,
                    puzzle_json TEXT NOT NULL,
                    source TEXT NOT NULL,
                    fetched_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS sync_states (
                    user_id TEXT PRIMARY KEY,
                    schema_version INTEGER NOT NULL,
                    server_updated_at TEXT NOT NULL,
                    state_json TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS users (
                    user_id TEXT PRIMARY KEY,
                    account_type TEXT NOT NULL,
                    email TEXT UNIQUE,
                    display_name TEXT,
                    password_hash TEXT,
                    recovery_code_hash TEXT,
                    device_id TEXT,
                    client_app TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_users_device_id ON users(device_id);
                CREATE TABLE IF NOT EXISTS auth_sessions (
                    token_hash TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    device_id TEXT,
                    client_app TEXT,
                    platform TEXT,
                    created_at TEXT NOT NULL,
                    last_used_at TEXT NOT NULL,
                    revoked_at TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_auth_sessions_user ON auth_sessions(user_id);
                CREATE TABLE IF NOT EXISTS mp_games (
                    game_id TEXT PRIMARY KEY,
                    room_code TEXT,
                    status TEXT NOT NULL,
                    white_user_id TEXT,
                    black_user_id TEXT,
                    white_name TEXT,
                    black_name TEXT,
                    time_control_ms INTEGER NOT NULL,
                    increment_ms INTEGER NOT NULL,
                    fen TEXT NOT NULL,
                    moves_uci_json TEXT NOT NULL,
                    result TEXT NOT NULL,
                    termination TEXT,
                    pgn TEXT,
                    white_elo_before INTEGER,
                    black_elo_before INTEGER,
                    white_elo_after INTEGER,
                    black_elo_after INTEGER,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_mp_games_users ON mp_games(white_user_id, black_user_id, updated_at);
                CREATE INDEX IF NOT EXISTS idx_mp_games_white ON mp_games(white_user_id, updated_at DESC);
                CREATE INDEX IF NOT EXISTS idx_mp_games_black ON mp_games(black_user_id, updated_at DESC);
                CREATE TABLE IF NOT EXISTS mp_ratings (
                    user_id TEXT PRIMARY KEY,
                    rating INTEGER NOT NULL DEFAULT 1200,
                    games_played INTEGER NOT NULL DEFAULT 0,
                    wins INTEGER NOT NULL DEFAULT 0,
                    losses INTEGER NOT NULL DEFAULT 0,
                    draws INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS daily_puzzle_attempts (
                    day_utc TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    solved INTEGER NOT NULL,
                    time_ms INTEGER NOT NULL,
                    mistakes INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    PRIMARY KEY (day_utc, user_id)
                );
                CREATE TABLE IF NOT EXISTS shared_games (
                    share_id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    white TEXT NOT NULL,
                    black TEXT NOT NULL,
                    result TEXT NOT NULL,
                    pgn TEXT NOT NULL,
                    white_accuracy REAL,
                    black_accuracy REAL,
                    created_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS friendships (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    requester_id TEXT NOT NULL,
                    addressee_id TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'pending',
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    UNIQUE(requester_id, addressee_id)
                );
                CREATE INDEX IF NOT EXISTS idx_friendships_pair ON friendships(requester_id, addressee_id);
                CREATE INDEX IF NOT EXISTS idx_friendships_addressee ON friendships(addressee_id);
                CREATE TABLE IF NOT EXISTS clubs (
                    club_id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    slug TEXT NOT NULL UNIQUE,
                    description TEXT NOT NULL DEFAULT '',
                    owner_user_id TEXT NOT NULL,
                    badge_color TEXT NOT NULL DEFAULT 'blue',
                    is_public INTEGER NOT NULL DEFAULT 1,
                    created_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS club_members (
                    club_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    role TEXT NOT NULL DEFAULT 'member',
                    joined_at TEXT NOT NULL,
                    PRIMARY KEY(club_id, user_id)
                );
                CREATE TABLE IF NOT EXISTS club_messages (
                    msg_id INTEGER PRIMARY KEY AUTOINCREMENT,
                    club_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    body TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_club_messages_club ON club_messages(club_id, msg_id DESC);
                CREATE TABLE IF NOT EXISTS oauth_identities (
                    provider TEXT NOT NULL,
                    provider_sub TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    email TEXT,
                    created_at TEXT NOT NULL,
                    PRIMARY KEY(provider, provider_sub)
                );
                CREATE TABLE IF NOT EXISTS password_reset_tokens (
                    token_hash TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    email TEXT NOT NULL,
                    expires_at REAL NOT NULL,
                    used_at REAL,
                    created_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS user_leaderboard_stats (
                    user_id TEXT PRIMARY KEY,
                    display_name TEXT NOT NULL DEFAULT '',
                    puzzle_elo INTEGER NOT NULL DEFAULT 1200,
                    xp INTEGER NOT NULL DEFAULT 0,
                    puzzles_solved INTEGER NOT NULL DEFAULT 0,
                    has_puzzle_elo INTEGER NOT NULL DEFAULT 0,
                    has_xp INTEGER NOT NULL DEFAULT 0,
                    updated_at INTEGER NOT NULL DEFAULT 0
                );
                """
            )
            mp_cols = {str(r["name"]) for r in conn.execute("PRAGMA table_info(mp_games)").fetchall()}
            if "variant" not in mp_cols:
                conn.execute("ALTER TABLE mp_games ADD COLUMN variant TEXT NOT NULL DEFAULT 'standard'")
            if "chess960_pos" not in mp_cols:
                conn.execute("ALTER TABLE mp_games ADD COLUMN chess960_pos INTEGER")
            if "initial_fen" not in mp_cols:
                conn.execute("ALTER TABLE mp_games ADD COLUMN initial_fen TEXT")
            pr_cols = {str(r["name"]) for r in conn.execute("PRAGMA table_info(password_reset_tokens)").fetchall()}
            if "attempts" not in pr_cols:
                conn.execute("ALTER TABLE password_reset_tokens ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0")
            if "created_ts" not in pr_cols:
                conn.execute("ALTER TABLE password_reset_tokens ADD COLUMN created_ts INTEGER NOT NULL DEFAULT 0")
            user_cols = {str(r["name"]) for r in conn.execute("PRAGMA table_info(users)").fetchall()}
            if "email_verified" not in user_cols:
                conn.execute("ALTER TABLE users ADD COLUMN email_verified INTEGER NOT NULL DEFAULT 0")
            if "device_secret_hash" not in user_cols:
                conn.execute("ALTER TABLE users ADD COLUMN device_secret_hash TEXT")
            if "recovery_failed_attempts" not in user_cols:
                conn.execute("ALTER TABLE users ADD COLUMN recovery_failed_attempts INTEGER NOT NULL DEFAULT 0")
            if "recovery_locked_until" not in user_cols:
                conn.execute("ALTER TABLE users ADD COLUMN recovery_locked_until INTEGER NOT NULL DEFAULT 0")
            sess_cols = {str(r["name"]) for r in conn.execute("PRAGMA table_info(auth_sessions)").fetchall()}
            if "expires_at" not in sess_cols:
                conn.execute("ALTER TABLE auth_sessions ADD COLUMN expires_at INTEGER")
            uls_cols = {str(r["name"]) for r in conn.execute("PRAGMA table_info(user_leaderboard_stats)").fetchall()}
            if "has_puzzle_elo" not in uls_cols:
                conn.execute("ALTER TABLE user_leaderboard_stats ADD COLUMN has_puzzle_elo INTEGER NOT NULL DEFAULT 1")
            if "has_xp" not in uls_cols:
                conn.execute("ALTER TABLE user_leaderboard_stats ADD COLUMN has_xp INTEGER NOT NULL DEFAULT 1")
            conn.execute(
                "CREATE INDEX IF NOT EXISTS idx_uls_puzzle_elo ON user_leaderboard_stats(has_puzzle_elo, puzzle_elo DESC, user_id ASC)"
            )
            conn.execute(
                "CREATE INDEX IF NOT EXISTS idx_uls_xp ON user_leaderboard_stats(has_xp, xp DESC, user_id ASC)"
            )
            # QA-D: weekly baselines for the Friends Rivalry challenge plus
            # indexes for per-user lookups that previously scanned tables
            # (account deletion, club lists, OAuth/reset joins, weekly stats).
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS weekly_stat_baselines (
                    user_id TEXT NOT NULL,
                    week_key TEXT NOT NULL,
                    puzzles_solved INTEGER NOT NULL DEFAULT 0,
                    xp INTEGER NOT NULL DEFAULT 0,
                    created_at INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY (user_id, week_key)
                );
                CREATE INDEX IF NOT EXISTS idx_club_members_user ON club_members(user_id);
                CREATE INDEX IF NOT EXISTS idx_club_messages_user ON club_messages(user_id);
                CREATE INDEX IF NOT EXISTS idx_clubs_owner ON clubs(owner_user_id);
                CREATE INDEX IF NOT EXISTS idx_oauth_identities_user ON oauth_identities(user_id);
                CREATE INDEX IF NOT EXISTS idx_password_reset_user ON password_reset_tokens(user_id);
                CREATE INDEX IF NOT EXISTS idx_shared_games_user ON shared_games(user_id);
                CREATE INDEX IF NOT EXISTS idx_daily_attempts_user ON daily_puzzle_attempts(user_id, day_utc);
                CREATE INDEX IF NOT EXISTS idx_mp_games_status_updated ON mp_games(status, updated_at);
                CREATE INDEX IF NOT EXISTS idx_mp_games_black_white ON mp_games(black_user_id, white_user_id, updated_at);
                """
            )
            # Friends play: boss challenges + puzzles sent between friends.
            conn.executescript(FRIEND_PLAY_SCHEMA)

            # Backfill leaderboard projection for any existing sync_states rows not yet projected
            missing_uls = conn.execute(
                """
                SELECT s.user_id, s.state_json, u.display_name
                FROM sync_states s
                LEFT JOIN users u ON u.user_id = s.user_id
                LEFT JOIN user_leaderboard_stats uls ON uls.user_id = s.user_id
                WHERE uls.user_id IS NULL
                """
            ).fetchall()
            for r in missing_uls:
                try:
                    st = json.loads(r["state_json"])
                except Exception:
                    continue
                if isinstance(st, dict):
                    self._upsert_leaderboard_stats_conn(conn, str(r["user_id"]), st, r["display_name"])

            conn.commit()
            has_pop = conn.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='openings_popular'"
            ).fetchone()
            if has_pop is not None:
                self._has_popular_openings = (
                    conn.execute("SELECT 1 FROM openings_popular LIMIT 1").fetchone() is not None
                )
        finally:
            conn.close()

    @staticmethod
    def _extract_leaderboard_metrics(
        state: dict[str, object],
        fallback_display_name: str | None = None,
    ) -> tuple[str, int, int, int, int, int]:
        profile_stats = state.get("profile_stats") if isinstance(state.get("profile_stats"), dict) else {}
        legacy_stats = state.get("stats") if isinstance(state.get("stats"), dict) else {}
        settings = state.get("settings") if isinstance(state.get("settings"), dict) else {}
        raw_name = (settings or {}).get("display_name") or fallback_display_name
        display_name = str(raw_name).strip()[:48] if raw_name else ""

        solved_list = state.get("solved_puzzles")
        if isinstance(solved_list, list):
            puzzles_solved = len(solved_list)
        else:
            raw_ps = legacy_stats.get("puzzlesSolved")
            puzzles_solved = int(raw_ps) if isinstance(raw_ps, (int, float)) and not isinstance(raw_ps, bool) and math.isfinite(float(raw_ps)) else 0
        puzzles_solved = max(0, min(2_000_000_000, puzzles_solved))

        elo_val = (
            profile_stats.get("puzzle_elo")
            if profile_stats.get("puzzle_elo") is not None
            else (
                legacy_stats.get("puzzleElo")
                if legacy_stats.get("puzzleElo") is not None
                else legacy_stats.get("puzzle_elo")
            )
        )
        has_puzzle_elo = 0 if (elo_val is None and not profile_stats and not legacy_stats) else 1
        if isinstance(elo_val, (int, float)) and not isinstance(elo_val, bool) and math.isfinite(float(elo_val)):
            puzzle_elo = max(0, min(4000, int(elo_val)))
        else:
            puzzle_elo = 200
        # The value is client-reported: bound it to what the app can produce.
        # The app clamps puzzle Elo to 100..2800 and each rated puzzle moves it
        # by at most 28 points, so a forged sync cannot top the board.
        puzzle_elo = min(puzzle_elo, 2800, 1200 + 28 * puzzles_solved)

        xp_val = state.get("xp") if state.get("xp") is not None else legacy_stats.get("xp")
        has_xp = 0 if (xp_val is None and not legacy_stats) else 1
        if isinstance(xp_val, (int, float)) and not isinstance(xp_val, bool) and math.isfinite(float(xp_val)):
            xp = max(0, min(2_000_000_000, int(xp_val)))
        else:
            xp = 0
        return display_name, puzzle_elo, xp, puzzles_solved, has_puzzle_elo, has_xp

    LEADERBOARD_XP_PER_DAY_CAP = 5000

    @classmethod
    def _max_plausible_xp(cls, created_at: object) -> int:
        days = 1
        if created_at:
            try:
                created = datetime.fromisoformat(str(created_at).replace("Z", "+00:00"))
                if created.tzinfo is None:
                    created = created.replace(tzinfo=timezone.utc)
                days = max(1, (datetime.now(timezone.utc) - created).days + 1)
            except ValueError:
                days = 1
        return cls.LEADERBOARD_XP_PER_DAY_CAP * days

    def _upsert_leaderboard_stats_conn(
        self,
        conn: sqlite3.Connection,
        user_id: str,
        state: dict[str, object],
        fallback_display_name: str | None = None,
    ) -> None:
        if fallback_display_name is None:
            urow = conn.execute("SELECT display_name FROM users WHERE user_id = ?", (user_id,)).fetchone()
            if urow is not None and urow["display_name"]:
                fallback_display_name = str(urow["display_name"])
        dname, p_elo, xp, p_solved, has_elo, has_xp = self._extract_leaderboard_metrics(state, fallback_display_name)
        # XP is client-reported too: cap it by the server-known account age.
        crow = conn.execute("SELECT created_at FROM users WHERE user_id = ?", (user_id,)).fetchone()
        xp = min(xp, self._max_plausible_xp(crow["created_at"] if crow is not None else None))
        now_epoch = int(time.time())
        # Weekly baseline (Friends Rivalry): the first sync of an ISO week
        # records the totals *before* this sync, so progress synced during the
        # week counts. A brand-new projection uses the incoming totals, so an
        # offline history uploaded for the first time is not counted as "this week".
        prev = conn.execute(
            "SELECT puzzles_solved, xp FROM user_leaderboard_stats WHERE user_id = ?",
            (user_id,),
        ).fetchone()
        base_solved = int(prev["puzzles_solved"]) if prev is not None else p_solved
        base_xp = int(prev["xp"]) if prev is not None else xp
        conn.execute(
            """
            INSERT OR IGNORE INTO weekly_stat_baselines (user_id, week_key, puzzles_solved, xp, created_at)
            VALUES (?, ?, ?, ?, ?)
            """,
            (user_id, iso_week_key(), base_solved, base_xp, now_epoch),
        )
        conn.execute(
            """
            INSERT INTO user_leaderboard_stats (
                user_id, display_name, puzzle_elo, xp, puzzles_solved, has_puzzle_elo, has_xp, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(user_id) DO UPDATE SET
                display_name = excluded.display_name,
                puzzle_elo = excluded.puzzle_elo,
                xp = excluded.xp,
                puzzles_solved = excluded.puzzles_solved,
                has_puzzle_elo = excluded.has_puzzle_elo,
                has_xp = excluded.has_xp,
                updated_at = excluded.updated_at
            """,
            (user_id, dname, p_elo, xp, p_solved, has_elo, has_xp, now_epoch),
        )

    def counts(self) -> dict[str, int]:
        now = time.monotonic()
        cached = self._counts_cache
        if cached is not None and (now - cached[0]) < 3600.0:
            return dict(cached[1])
        conn = self.connect()
        try:
            puz = conn.execute("SELECT COUNT(*) FROM puzzles").fetchone()[0]
            op = conn.execute("SELECT COUNT(*) FROM openings").fetchone()[0]
            syz = conn.execute("SELECT COUNT(*) FROM syzygy_cache").fetchone()[0]
            eval_c = conn.execute("SELECT COUNT(*) FROM engine_eval_cache").fetchone()[0]
            ai_c = conn.execute("SELECT COUNT(*) FROM ai_coach_cache").fetchone()[0]
            mp_c = conn.execute("SELECT COUNT(*) FROM mp_games").fetchone()[0]
            sh_c = conn.execute("SELECT COUNT(*) FROM shared_games").fetchone()[0]
            res = {
                "puzzles_count": int(puz),
                "openings_count": int(op),
                "syzygy_cached_count": int(syz),
                "eval_cached_count": int(eval_c),
                "ai_cached_count": int(ai_c),
                "mp_games_count": int(mp_c),
                "shared_games_count": int(sh_c),
            }
            self._counts_cache = (now, res)
            return dict(res)
        finally:
            conn.close()

    def has_opening_move(self, fen: str, uci: str) -> str | None:
        fk = fen_4_key(fen)
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT name_en, top_moves_json FROM openings WHERE fen_key = ? AND elo_band = 'all' LIMIT 1",
                (fk,),
            ).fetchone()
            if row is None:
                return None
            top_moves = json.loads(row["top_moves_json"])
            for mv in top_moves[:5]:
                if mv.get("uci") == uci and mv.get("total_games", 0) >= 5:
                    return str(row["name_en"])
            return None
        finally:
            conn.close()

    def get_opening_top_line(self, fen: str) -> tuple[str, str] | None:
        fk = fen_4_key(fen)
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT name_en, top_moves_json FROM openings WHERE fen_key = ? AND elo_band = 'all' LIMIT 1",
                (fk,),
            ).fetchone()
            if row is None:
                return None
            top_moves = json.loads(row["top_moves_json"])
            if top_moves:
                return str(row["name_en"]), str(top_moves[0]["uci"])
            return None
        finally:
            conn.close()

    def query_puzzles(
        self,
        *,
        theme: str | None,
        min_elo: int,
        max_elo: int,
        q: str | None,
        limit: int,
        offset: int,
        seed: int | None,
    ) -> PuzzleQueryResponse:
        if min_elo > max_elo:
            raise ApiError(422, "VALIDATION_ERROR", "min_elo must be <= max_elo.")

        where: list[str] = ["p.rating BETWEEN ? AND ?"]
        params: list[object] = [min_elo, max_elo]
        join_fts = False

        fts_parts: list[str] = []
        if theme:
            theme_terms = expand_theme_query_tokens(theme)
            if theme.strip() and not theme_terms:
                return PuzzleQueryResponse(total=0, limit=limit, offset=offset, items=[])
            if theme_terms:
                theme_or = " OR ".join(f'"{t}"' for t in theme_terms)
                fts_parts.append(f"({theme_or})")

        q_fts = sanitize_fts_query(q)
        if q is not None and q.strip() and q_fts is None:
            # Query contained only operators/punctuation -> sanitize to zero matches safely
            return PuzzleQueryResponse(total=0, limit=limit, offset=offset, items=[])
        if q_fts:
            fts_parts.append(f"({q_fts})")

        if fts_parts:
            join_fts = True
            where.append("puzzles_fts MATCH ?")
            params.append(" AND ".join(fts_parts))

        base_from = (
            "FROM puzzles p JOIN puzzles_fts ON puzzles_fts.rowid = p.rowid"
            if join_fts
            else "FROM puzzles p"
        )
        where_sql = " WHERE " + " AND ".join(where)

        order_sql = "ORDER BY p.rating ASC, p.id ASC"
        if seed is not None:
            order_sql = "ORDER BY ((p.rowid * 1103515245 + ?) & 2147483647) ASC"

        conn = self.connect()
        try:
            total = int(conn.execute(f"SELECT COUNT(*) {base_from}{where_sql}", params).fetchone()[0])
            select_params = list(params)
            if seed is not None:
                select_params.append(seed)
            select_params.extend([limit, offset])
            rows = conn.execute(
                f"SELECT p.id, p.fen, p.rating, p.moves_uci, p.themes, p.source {base_from}{where_sql} {order_sql} LIMIT ? OFFSET ?",
                select_params,
            ).fetchall()

            items = [
                PuzzleItem(
                    id=str(r["id"]),
                    fen=str(r["fen"]),
                    rating=int(r["rating"]),
                    moves_uci=str(r["moves_uci"]).split(),
                    themes=sanitize_puzzle_themes(str(r["themes"]).split()),
                    source=str(r["source"]),
                )
                for r in rows
            ]
            return PuzzleQueryResponse(total=total, limit=limit, offset=offset, items=items)
        finally:
            conn.close()

    async def get_daily_puzzle(self) -> DailyPuzzleResponse:
        if self._daily_lock is None:
            self._daily_lock = asyncio.Lock()
        async with self._daily_lock:
            today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
            now_dt = datetime.now(timezone.utc)

            def _read_cached_daily() -> tuple[DailyPuzzleResponse | None, PuzzleItem | None]:
                conn = self.connect()
                try:
                    row = conn.execute(
                        "SELECT puzzle_json, source, fetched_at FROM daily_puzzles WHERE date_utc = ?",
                        (today,),
                    ).fetchone()
                    if row is None:
                        return None, None
                    puz = PuzzleItem(**json.loads(row["puzzle_json"]))
                    puz = puz.model_copy(update={"themes": sanitize_puzzle_themes(puz.themes)})
                    src = "lichess" if row["source"] == "lichess" else "local_fallback"
                    if src == "lichess":
                        return DailyPuzzleResponse(date_utc=today, puzzle=puz, source=src), None
                    # Retry Lichess after 15 minutes when serving a local_fallback
                    fresh_fallback = False
                    try:
                        fetched_dt = datetime.strptime(str(row["fetched_at"]), "%Y-%m-%dT%H:%M:%SZ").replace(
                            tzinfo=timezone.utc
                        )
                        if (now_dt - fetched_dt).total_seconds() < 900.0:
                            fresh_fallback = True
                    except Exception:
                        fresh_fallback = False
                    if fresh_fallback:
                        return DailyPuzzleResponse(date_utc=today, puzzle=puz, source="local_fallback"), None
                    return None, puz
                finally:
                    conn.close()

            cached_resp, fallback_existing = await asyncio.to_thread(_read_cached_daily)
            if cached_resp is not None:
                return cached_resp

            # Fetch live Lichess daily puzzle and normalize to Frozen Canonical Puzzle Move Rule
            fetched_puzzle: PuzzleItem | None = None
            src_label: str = "lichess"
            try:
                async with httpx.AsyncClient(timeout=4.0) as client:
                    resp = await client.get(
                        self._lichess_daily_url,
                        headers={"User-Agent": "ChessMindBackend/1.0"},
                    )
                if resp.status_code == 200:
                    data = resp.json()
                    pgn_text = data.get("game", {}).get("pgn", "")
                    puz_data = data.get("puzzle", {})
                    initial_ply = int(puz_data.get("initialPly", 0))
                    solution = [str(m).strip().lower() for m in puz_data.get("solution", []) if str(m).strip()]
                    rating = int(puz_data.get("rating", 1500))
                    themes = sanitize_puzzle_themes([str(t) for t in puz_data.get("themes", [])]) or ["fork"]
                    pid = str(puz_data.get("id", f"lichess_daily_{today}"))

                    game = chess.pgn.read_game(io.StringIO(pgn_text))
                    if game is not None and initial_ply >= 1 and solution:
                        board = game.board()
                        all_moves = list(game.mainline_moves())
                        if len(all_moves) > initial_ply:
                            for idx in range(initial_ply):
                                board.push(all_moves[idx])
                            fen_before_setup = board.fen()
                            setup_uci = all_moves[initial_ply].uci()
                            board.push(all_moves[initial_ply])
                            valid = True
                            for s_uci in solution:
                                mv = chess.Move.from_uci(s_uci)
                                if mv not in board.legal_moves:
                                    valid = False
                                    break
                                board.push(mv)
                            if valid:
                                fetched_puzzle = PuzzleItem(
                                    id=f"lichess_daily_{pid}",
                                    fen=fen_before_setup,
                                    rating=max(200, min(3200, rating)),
                                    moves_uci=[setup_uci, *solution],
                                    themes=themes,
                                    source="lichess",
                                )
            except Exception:
                fetched_puzzle = None

            if fetched_puzzle is None:
                src_label = "local_fallback"
                if fallback_existing is not None:
                    fetched_puzzle = fallback_existing
                else:
                    def _pick_local_fallback() -> PuzzleItem:
                        conn = self.connect()
                        try:
                            cnt = int(
                                conn.execute(
                                    "SELECT COUNT(*) FROM puzzles WHERE rating BETWEEN 1100 AND 1900"
                                ).fetchone()[0]
                            )
                            if cnt <= 0:
                                raise ApiError(503, "UPSTREAM_ERROR", "No puzzles available for daily puzzle.")
                            digest = int(hashlib.sha256(today.encode("utf-8")).hexdigest()[:8], 16)
                            off = digest % cnt
                            r = conn.execute(
                                "SELECT id, fen, rating, moves_uci, themes, source FROM puzzles WHERE rating BETWEEN 1100 AND 1900 LIMIT 1 OFFSET ?",
                                (off,),
                            ).fetchone()
                            return PuzzleItem(
                                id=str(r["id"]),
                                fen=str(r["fen"]),
                                rating=int(r["rating"]),
                                moves_uci=str(r["moves_uci"]).split(),
                                themes=sanitize_puzzle_themes(str(r["themes"]).split()),
                                source=str(r["source"]),
                            )
                        finally:
                            conn.close()

                    fetched_puzzle = await asyncio.to_thread(_pick_local_fallback)

            def _store_daily_puzzle(puz_json: str, label: str, fetched_iso: str) -> None:
                with self._sync_lock:
                    conn = self.connect()
                    try:
                        conn.execute(
                            "INSERT OR REPLACE INTO daily_puzzles (date_utc, puzzle_json, source, fetched_at) VALUES (?, ?, ?, ?)",
                            (today, puz_json, label, fetched_iso),
                        )
                        conn.commit()
                    finally:
                        conn.close()

            await asyncio.to_thread(
                _store_daily_puzzle,
                fetched_puzzle.model_dump_json(),
                src_label,
                now_dt.strftime("%Y-%m-%dT%H:%M:%SZ"),
            )

            return DailyPuzzleResponse(
                date_utc=today,
                puzzle=fetched_puzzle,
                source="lichess" if src_label == "lichess" else "local_fallback",
            )

    def search_openings(
        self,
        *,
        q: str | None,
        fen: str | None,
        moves_uci: str | None,
        elo_band: str,
        limit: int,
        offset: int,
    ) -> OpeningSearchResponse:
        where: list[str] = ["o.elo_band = ?"]
        params: list[object] = [elo_band]
        has_exact_filter = False

        if fen is not None and fen.strip():
            board = validate_board_fen(fen)
            where.append("o.fen_key = ?")
            params.append(fen_4_key(board.fen()))
            has_exact_filter = True

        if moves_uci is not None and moves_uci.strip():
            where.append("o.moves_uci = ?")
            params.append(" ".join(moves_uci.strip().lower().split()))
            has_exact_filter = True

        q_fts = sanitize_fts_query(q)
        if q is not None and q.strip() and q_fts is None:
            return OpeningSearchResponse(total=0, limit=limit, offset=offset, items=[])

        conn = self.connect()
        try:
            total = 0
            rows: list[sqlite3.Row] = []

            if q_fts and not has_exact_filter:
                # Drive join from FTS5 (+ suppresses SQLite choosing elo_band/total_games index over FTS5).
                fts_candidates: list[tuple[str, str]] = []
                if self._has_popular_openings:
                    fts_candidates.append(("openings_popular", "openings_popular_fts"))
                fts_candidates.append(("openings", "openings_fts"))

                for tbl, fts_tbl in fts_candidates:
                    base_from = f"FROM {fts_tbl} CROSS JOIN {tbl} o ON o.id = {fts_tbl}.rowid"
                    where_sql = f" WHERE {fts_tbl} MATCH ? AND +o.elo_band = ?"
                    q_params: list[object] = [q_fts, elo_band]
                    total = int(conn.execute(f"SELECT COUNT(*) {base_from}{where_sql}", q_params).fetchone()[0])
                    if total > 0:
                        rows = conn.execute(
                            f"""
                            SELECT o.fen, o.eco, o.name_en, o.name_ar, o.elo_band,
                                   o.white_wins, o.draws, o.black_wins, o.total_games,
                                   o.avg_elo, o.moves_uci, o.top_moves_json
                            {base_from}{where_sql}
                            ORDER BY +o.total_games DESC, o.id ASC
                            LIMIT ? OFFSET ?
                            """,
                            [*q_params, limit, offset],
                        ).fetchall()
                        break
            else:
                if q_fts:
                    where.append("openings_fts MATCH ?")
                    params.append(q_fts)
                    base_from = "FROM openings o JOIN openings_fts ON openings_fts.rowid = o.id"
                else:
                    base_from = "FROM openings o"
                where_sql = " WHERE " + " AND ".join(where)
                total = int(conn.execute(f"SELECT COUNT(*) {base_from}{where_sql}", params).fetchone()[0])
                rows = conn.execute(
                    f"""
                    SELECT o.fen, o.eco, o.name_en, o.name_ar, o.elo_band,
                           o.white_wins, o.draws, o.black_wins, o.total_games,
                           o.avg_elo, o.moves_uci, o.top_moves_json
                    {base_from}{where_sql}
                    ORDER BY o.total_games DESC, o.id ASC
                    LIMIT ? OFFSET ?
                    """,
                    [*params, limit, offset],
                ).fetchall()

            items = [
                OpeningItem(
                    fen=str(r["fen"]),
                    eco=str(r["eco"]),
                    name_en=str(r["name_en"]),
                    name_ar=str(r["name_ar"]),
                    elo_band=str(r["elo_band"]),
                    white_wins=int(r["white_wins"]),
                    draws=int(r["draws"]),
                    black_wins=int(r["black_wins"]),
                    total_games=int(r["total_games"]),
                    avg_elo=int(r["avg_elo"]),
                    moves_uci=str(r["moves_uci"]).split(),
                    top_moves=[OpeningMoveStat(**m) for m in json.loads(r["top_moves_json"])],
                )
                for r in rows
            ]
            return OpeningSearchResponse(total=total, limit=limit, offset=offset, items=items)
        finally:
            conn.close()

    def get_syzygy_cache(self, fen_key: str) -> str | None:
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT response_json FROM syzygy_cache WHERE fen_key = ?",
                (fen_key,),
            ).fetchone()
            return str(row["response_json"]) if row is not None else None
        finally:
            conn.close()

    def put_syzygy_cache(self, fen_key: str, response_json: str, cached_at: str) -> None:
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute(
                    "INSERT OR REPLACE INTO syzygy_cache (fen_key, response_json, cached_at) VALUES (?, ?, ?)",
                    (fen_key, response_json, cached_at),
                )
                conn.commit()
            finally:
                conn.close()

    def get_cached_eval(self, fen: str, min_depth: int, multipv: int) -> dict[str, object] | None:
        fk = fen_4_key(fen)
        conn = self.connect()
        try:
            row = conn.execute(
                """
                SELECT depth, response_json FROM engine_eval_cache
                WHERE fen_key = ? AND multipv >= ? AND depth >= ?
                ORDER BY (multipv = ?) DESC, depth DESC
                LIMIT 1
                """,
                (fk, max(1, multipv), max(1, min_depth), max(1, multipv)),
            ).fetchone()
            if row is None:
                return None
            data = json.loads(str(row["response_json"]))
            if isinstance(data, dict):
                return data
            return None
        except Exception:
            return None
        finally:
            conn.close()

    def put_cached_eval(self, fen: str, depth: int, multipv: int, payload: dict[str, object]) -> None:
        fk = fen_4_key(fen)
        mpv = max(1, multipv)
        d = max(1, depth)
        now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        with self._sync_lock:
            conn = self.connect()
            try:
                row = conn.execute(
                    "SELECT depth FROM engine_eval_cache WHERE fen_key = ? AND multipv = ?",
                    (fk, mpv),
                ).fetchone()
                if row is not None and int(row["depth"]) > d:
                    return
                conn.execute(
                    """
                    INSERT INTO engine_eval_cache (fen_key, multipv, depth, response_json, hit_count, updated_at)
                    VALUES (?, ?, ?, ?, COALESCE((SELECT hit_count FROM engine_eval_cache WHERE fen_key = ? AND multipv = ?), 0), ?)
                    ON CONFLICT(fen_key, multipv) DO UPDATE SET
                        depth = excluded.depth,
                        response_json = excluded.response_json,
                        updated_at = excluded.updated_at
                    """,
                    (fk, mpv, d, json.dumps(payload, separators=(",", ":")), fk, mpv, now_utc),
                )
                conn.commit()
            finally:
                conn.close()

    def get_cached_ai_coach(self, cache_key: str) -> tuple[str, str] | None:
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT answer, model FROM ai_coach_cache WHERE cache_key = ?",
                (cache_key,),
            ).fetchone()
            if row is None:
                return None
            return str(row["answer"]), str(row["model"])
        finally:
            conn.close()

    def put_cached_ai_coach(self, cache_key: str, answer: str, model: str) -> None:
        now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute(
                    """
                    INSERT INTO ai_coach_cache (cache_key, answer, model, created_at, hit_count)
                    VALUES (?, ?, ?, ?, 0)
                    ON CONFLICT(cache_key) DO UPDATE SET
                        answer = excluded.answer,
                        model = excluded.model,
                        created_at = excluded.created_at
                    """,
                    (cache_key, answer, model, now_utc),
                )
                conn.commit()
            finally:
                conn.close()

    def consume_ai_quota(self, user_id: str, limit: int, day_utc: str | None = None) -> tuple[bool, int, int]:
        day = day_utc or datetime.now(timezone.utc).strftime("%Y-%m-%d")
        cap = max(1, limit)
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    "SELECT count FROM ai_coach_usage WHERE user_id = ? AND day_utc = ?",
                    (user_id, day),
                ).fetchone()
                used = int(row["count"]) if row is not None else 0
                if used >= cap:
                    conn.rollback()
                    return False, used, cap
                next_used = used + 1
                conn.execute(
                    """
                    INSERT INTO ai_coach_usage (user_id, day_utc, count)
                    VALUES (?, ?, ?)
                    ON CONFLICT(user_id, day_utc) DO UPDATE SET count = excluded.count
                    """,
                    (user_id, day, next_used),
                )
                conn.commit()
                return True, next_used, cap
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def refund_ai_quota(self, user_id: str, day_utc: str | None = None) -> None:
        day = day_utc or datetime.now(timezone.utc).strftime("%Y-%m-%d")
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                conn.execute(
                    "UPDATE ai_coach_usage SET count = MAX(0, count - 1) WHERE user_id = ? AND day_utc = ?",
                    (user_id, day),
                )
                conn.commit()
            except Exception:
                conn.rollback()
            finally:
                conn.close()

    def read_sync_state(self, user_id: str) -> tuple[bool, str | None, dict[str, object] | None]:
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT server_updated_at, state_json FROM sync_states WHERE user_id = ?",
                (user_id,),
            ).fetchone()
            if row is None:
                return False, None, None
            return True, str(row["server_updated_at"]), json.loads(row["state_json"])
        finally:
            conn.close()

    def transactional_merge_sync(self, user_id: str, merge_fn) -> tuple[str, dict[str, object], list[dict[str, object]]]:
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    "SELECT server_updated_at, state_json FROM sync_states WHERE user_id = ?",
                    (user_id,),
                ).fetchone()
                server_ts = str(row["server_updated_at"]) if row is not None else None
                server_state = json.loads(row["state_json"]) if row is not None else None
                new_ts, merged_state, conflicts = merge_fn(server_ts, server_state)
                conn.execute(
                    """
                    INSERT OR REPLACE INTO sync_states (user_id, schema_version, server_updated_at, state_json)
                    VALUES (?, 1, ?, ?)
                    """,
                    (user_id, new_ts, json.dumps(merged_state, ensure_ascii=False, separators=(",", ":"))),
                )
                self._upsert_leaderboard_stats_conn(conn, user_id, merged_state)
                conn.commit()
                return new_ts, merged_state, conflicts
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def _now_utc_iso(self) -> str:
        return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    def _session_expiry_ts(self) -> int:
        return int(time.time()) + self._session_ttl_days * 86400

    def _hash_token(self, raw_token: str) -> str:
        return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()

    def provision_guest(
        self,
        *,
        device_id: str,
        client_app: str,
        platform: str,
        device_secret: str | None = None,
    ) -> tuple[dict[str, str | None], str, str | None]:
        now = self._now_utc_iso()
        exp_ts = self._session_expiry_ts()
        clean_dev = device_id.strip()
        clean_secret = device_secret.strip() if isinstance(device_secret, str) and device_secret.strip() else None
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    """
                    SELECT user_id, account_type, email, display_name, created_at, device_secret_hash
                    FROM users
                    WHERE device_id = ? AND account_type = 'guest'
                    ORDER BY created_at ASC
                    LIMIT 1
                    """,
                    (clean_dev,),
                ).fetchone()

                returned_secret: str | None = None
                reuse_existing = False
                if row is not None:
                    stored_secret_hash = row["device_secret_hash"]
                    if stored_secret_hash:
                        if clean_secret is None or not hmac.compare_digest(
                            self._hash_token(clean_secret), str(stored_secret_hash)
                        ):
                            conn.rollback()
                            raise ApiError(
                                403,
                                "DEVICE_SECRET_MISMATCH",
                                "Invalid or missing device_secret for existing device_id.",
                            )
                        reuse_existing = True
                    else:
                        # Legacy row migrated without device_secret_hash: bind once
                        reuse_existing = True
                        returned_secret = clean_secret or secrets.token_urlsafe(32)
                        conn.execute(
                            "UPDATE users SET device_secret_hash = ?, updated_at = ? WHERE user_id = ?",
                            (self._hash_token(returned_secret), now, str(row["user_id"])),
                        )

                if reuse_existing and row is not None:
                    user_id = str(row["user_id"])
                    user = {
                        "user_id": user_id,
                        "account_type": "guest",
                        "email": None,
                        "display_name": row["display_name"],
                        "created_at": str(row["created_at"]),
                    }
                else:
                    user_id = f"gst_{secrets.token_hex(12)}"
                    returned_secret = secrets.token_urlsafe(32)
                    sec_hash = self._hash_token(returned_secret)
                    conn.execute(
                        """
                        INSERT INTO users (
                            user_id, account_type, email, display_name,
                            password_hash, recovery_code_hash, device_id, device_secret_hash, client_app,
                            created_at, updated_at
                        ) VALUES (?, 'guest', NULL, NULL, NULL, NULL, ?, ?, ?, ?, ?)
                        """,
                        (user_id, clean_dev, sec_hash, client_app, now, now),
                    )
                    user = {
                        "user_id": user_id,
                        "account_type": "guest",
                        "email": None,
                        "display_name": None,
                        "created_at": now,
                    }

                raw_token = f"cm_gst_{secrets.token_hex(24)}"
                tok_hash = self._hash_token(raw_token)
                conn.execute(
                    """
                    INSERT INTO auth_sessions (
                        token_hash, user_id, device_id, client_app, platform,
                        created_at, last_used_at, revoked_at, expires_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?)
                    """,
                    (tok_hash, user_id, clean_dev, client_app, platform, now, now, exp_ts),
                )
                conn.commit()
                return user, raw_token, returned_secret
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def lookup_session_user(self, raw_token: str) -> dict[str, str | None] | None:
        tok_hash = self._hash_token(raw_token)
        now_ts = int(time.time())
        conn = self.connect()
        try:
            row = conn.execute(
                """
                SELECT u.user_id, u.account_type, u.email, u.display_name, u.created_at
                FROM auth_sessions s
                JOIN users u ON u.user_id = s.user_id
                WHERE s.token_hash = ?
                  AND s.revoked_at IS NULL
                  AND (s.expires_at IS NULL OR s.expires_at > ?)
                LIMIT 1
                """,
                (tok_hash, now_ts),
            ).fetchone()
            if row is None:
                return None
            return {
                "user_id": str(row["user_id"]),
                "account_type": str(row["account_type"]),
                "email": str(row["email"]) if row["email"] is not None else None,
                "display_name": str(row["display_name"]) if row["display_name"] is not None else None,
                "created_at": str(row["created_at"]),
            }
        finally:
            conn.close()

    def register_user(
        self,
        *,
        email: str,
        password_hash: str,
        recovery_code_hash: str,
        display_name: str | None,
        device_id: str | None,
        client_app: str,
        platform: str,
    ) -> tuple[dict[str, str | None], str]:
        user, raw_token, _, _ = self.register_user_with_merge(
            email=email,
            password_hash=password_hash,
            recovery_code_hash=recovery_code_hash,
            display_name=display_name,
            device_id=device_id,
            client_app=client_app,
            platform=platform,
        )
        return user, raw_token

    def register_user_with_merge(
        self,
        *,
        email: str,
        password_hash: str,
        recovery_code_hash: str,
        display_name: str | None,
        device_id: str | None,
        client_app: str,
        platform: str,
        guest_raw_token: str | None = None,
        client_updated_at: str | None = None,
        client_state: dict[str, object] | None = None,
        merge_fn=None,
    ) -> tuple[dict[str, str | None], str, str | None, dict[str, object] | None]:
        now = self._now_utc_iso()
        exp_ts = self._session_expiry_ts()
        clean_name = (display_name or "").strip() or None
        clean_guest_tok = guest_raw_token.strip() if isinstance(guest_raw_token, str) and guest_raw_token.strip() else None
        now_epoch = int(time.time())
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                existing = conn.execute(
                    "SELECT user_id FROM users WHERE email = ? LIMIT 1",
                    (email,),
                ).fetchone()
                if existing is not None:
                    raise ApiError(409, "EMAIL_TAKEN", "An account with this email already exists.")
                user_id = f"usr_{secrets.token_hex(12)}"
                conn.execute(
                    """
                    INSERT INTO users (
                        user_id, account_type, email, display_name,
                        password_hash, recovery_code_hash, device_id, client_app,
                        email_verified, created_at, updated_at
                    ) VALUES (?, 'registered', ?, ?, ?, ?, ?, ?, 0, ?, ?)
                    """,
                    (
                        user_id,
                        email,
                        clean_name,
                        password_hash,
                        recovery_code_hash,
                        device_id,
                        client_app,
                        now,
                        now,
                    ),
                )
                raw_token = f"cm_usr_{secrets.token_hex(24)}"
                tok_hash = self._hash_token(raw_token)
                conn.execute(
                    """
                    INSERT INTO auth_sessions (
                        token_hash, user_id, device_id, client_app, platform,
                        created_at, last_used_at, revoked_at, expires_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?)
                    """,
                    (tok_hash, user_id, device_id, client_app, platform, now, now, exp_ts),
                )

                guest_user_id: str | None = None
                if clean_guest_tok:
                    g_tok_hash = self._hash_token(clean_guest_tok)
                    g_row = conn.execute(
                        """
                        SELECT u.user_id, u.account_type
                        FROM auth_sessions s
                        JOIN users u ON u.user_id = s.user_id
                        WHERE s.token_hash = ?
                          AND s.revoked_at IS NULL
                          AND (s.expires_at IS NULL OR s.expires_at > ?)
                        LIMIT 1
                        """,
                        (g_tok_hash, now_epoch),
                    ).fetchone()
                    if g_row is not None and str(g_row["account_type"]) == "guest":
                        guest_user_id = str(g_row["user_id"])
                        conn.execute(
                            "UPDATE auth_sessions SET revoked_at = ? WHERE token_hash = ? AND revoked_at IS NULL",
                            (now, g_tok_hash),
                        )

                cur_ts: str | None = None
                cur_state: dict[str, object] | None = None
                if merge_fn is not None and (guest_user_id or (isinstance(client_state, dict) and client_state)):
                    cur_ts, cur_state = self._merge_into_target_conn(
                        conn,
                        target_user_id=user_id,
                        guest_user_id=guest_user_id,
                        client_updated_at=client_updated_at,
                        client_state=client_state,
                        merge_fn=merge_fn,
                        now_iso=now,
                    )

                conn.commit()
                return (
                    {
                        "user_id": user_id,
                        "account_type": "registered",
                        "email": email,
                        "display_name": clean_name,
                        "created_at": now,
                    },
                    raw_token,
                    cur_ts,
                    cur_state,
                )
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def get_user_auth_by_email(self, email: str) -> dict[str, str | None] | None:
        conn = self.connect()
        try:
            row = conn.execute(
                """
                SELECT user_id, account_type, email, display_name,
                       password_hash, recovery_code_hash, created_at
                FROM users
                WHERE email = ? AND account_type = 'registered'
                LIMIT 1
                """,
                (email,),
            ).fetchone()
            if row is None:
                return None
            return {
                "user_id": str(row["user_id"]),
                "account_type": str(row["account_type"]),
                "email": str(row["email"]),
                "display_name": str(row["display_name"]) if row["display_name"] is not None else None,
                "password_hash": str(row["password_hash"]) if row["password_hash"] is not None else None,
                "recovery_code_hash": str(row["recovery_code_hash"]) if row["recovery_code_hash"] is not None else None,
                "created_at": str(row["created_at"]),
            }
        finally:
            conn.close()

    def get_user_auth_by_id(self, user_id: str) -> dict[str, str | None] | None:
        conn = self.connect()
        try:
            row = conn.execute(
                """
                SELECT user_id, account_type, email, display_name,
                       password_hash, recovery_code_hash, created_at
                FROM users
                WHERE user_id = ?
                LIMIT 1
                """,
                (user_id,),
            ).fetchone()
            if row is None:
                return None
            return {
                "user_id": str(row["user_id"]),
                "account_type": str(row["account_type"]),
                "email": str(row["email"]) if row["email"] is not None else None,
                "display_name": str(row["display_name"]) if row["display_name"] is not None else None,
                "password_hash": str(row["password_hash"]) if row["password_hash"] is not None else None,
                "recovery_code_hash": str(row["recovery_code_hash"]) if row["recovery_code_hash"] is not None else None,
                "created_at": str(row["created_at"]),
            }
        finally:
            conn.close()

    def create_session(
        self,
        *,
        user_id: str,
        device_id: str | None,
        client_app: str,
        platform: str,
        prefix: str = "cm_usr_",
    ) -> str:
        now = self._now_utc_iso()
        now_ts = int(time.time())
        exp_ts = self._session_expiry_ts()
        raw_token = f"{prefix}{secrets.token_hex(24)}"
        tok_hash = self._hash_token(raw_token)
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                conn.execute(
                    "DELETE FROM auth_sessions WHERE expires_at IS NOT NULL AND expires_at < ?",
                    (now_ts - 86400 * 7,),
                )
                conn.execute(
                    """
                    INSERT INTO auth_sessions (
                        token_hash, user_id, device_id, client_app, platform,
                        created_at, last_used_at, revoked_at, expires_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?)
                    """,
                    (tok_hash, user_id, device_id, client_app, platform, now, now, exp_ts),
                )
                conn.commit()
                return raw_token
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def update_user_credentials(
        self,
        *,
        user_id: str,
        new_password_hash: str,
        new_recovery_code_hash: str | None = None,
        revoke_other_sessions: bool = True,
        keep_raw_token: str | None = None,
    ) -> None:
        now = self._now_utc_iso()
        keep_hash = self._hash_token(keep_raw_token) if keep_raw_token else None
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                if new_recovery_code_hash is not None:
                    conn.execute(
                        "UPDATE users SET password_hash = ?, recovery_code_hash = ?, updated_at = ? WHERE user_id = ?",
                        (new_password_hash, new_recovery_code_hash, now, user_id),
                    )
                else:
                    conn.execute(
                        "UPDATE users SET password_hash = ?, updated_at = ? WHERE user_id = ?",
                        (new_password_hash, now, user_id),
                    )
                if revoke_other_sessions:
                    if keep_hash:
                        conn.execute(
                            "UPDATE auth_sessions SET revoked_at = ? WHERE user_id = ? AND token_hash != ? AND revoked_at IS NULL",
                            (now, user_id, keep_hash),
                        )
                    else:
                        conn.execute(
                            "UPDATE auth_sessions SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL",
                            (now, user_id),
                        )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def revoke_session(self, raw_token: str) -> None:
        now = self._now_utc_iso()
        tok_hash = self._hash_token(raw_token)
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute(
                    "UPDATE auth_sessions SET revoked_at = ? WHERE token_hash = ? AND revoked_at IS NULL",
                    (now, tok_hash),
                )
                conn.commit()
            finally:
                conn.close()

    def delete_user_account(self, user_id: str) -> None:
        """Permanently deletes a user and all personal data (store-policy
        account deletion). Finished multiplayer games are kept for the
        opponent's history but anonymised."""
        uid = user_id.strip()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                owned = [
                    str(r["club_id"])
                    for r in conn.execute("SELECT club_id FROM clubs WHERE owner_user_id = ?", (uid,)).fetchall()
                ]
                for club_id in owned:
                    conn.execute("DELETE FROM club_messages WHERE club_id = ?", (club_id,))
                    conn.execute("DELETE FROM club_members WHERE club_id = ?", (club_id,))
                    conn.execute("DELETE FROM clubs WHERE club_id = ?", (club_id,))
                for table in (
                    "auth_sessions",
                    "sync_states",
                    "user_leaderboard_stats",
                    "ai_coach_usage",
                    "mp_ratings",
                    "daily_puzzle_attempts",
                    "shared_games",
                    "club_members",
                    "club_messages",
                    "oauth_identities",
                    "password_reset_tokens",
                    "weekly_stat_baselines",
                ):
                    conn.execute(f"DELETE FROM {table} WHERE user_id = ?", (uid,))
                conn.execute(
                    "DELETE FROM friendships WHERE requester_id = ? OR addressee_id = ?",
                    (uid, uid),
                )
                for table, column in FRIEND_PLAY_TABLES:
                    conn.execute(f"DELETE FROM {table} WHERE {column} = ?", (uid,))
                conn.execute(
                    "UPDATE mp_games SET white_user_id = NULL, white_name = 'Deleted player' WHERE white_user_id = ?",
                    (uid,),
                )
                conn.execute(
                    "UPDATE mp_games SET black_user_id = NULL, black_name = 'Deleted player' WHERE black_user_id = ?",
                    (uid,),
                )
                conn.execute("DELETE FROM users WHERE user_id = ?", (uid,))
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def _merge_into_target_conn(
        self,
        conn: sqlite3.Connection,
        *,
        target_user_id: str,
        guest_user_id: str | None,
        client_updated_at: str | None,
        client_state: dict[str, object] | None,
        merge_fn,
        now_iso: str,
    ) -> tuple[str | None, dict[str, object] | None]:
        target_row = conn.execute(
            "SELECT server_updated_at, state_json FROM sync_states WHERE user_id = ?",
            (target_user_id,),
        ).fetchone()
        cur_ts: str | None = str(target_row["server_updated_at"]) if target_row is not None else None
        cur_state: dict[str, object] | None = (
            json.loads(target_row["state_json"]) if target_row is not None else None
        )
        changed = False

        if guest_user_id and guest_user_id != target_user_id:
            guest_row = conn.execute(
                "SELECT server_updated_at, state_json FROM sync_states WHERE user_id = ?",
                (guest_user_id,),
            ).fetchone()
            if guest_row is not None:
                g_ts = str(guest_row["server_updated_at"])
                g_state = json.loads(guest_row["state_json"])
                cur_ts, cur_state, _ = merge_fn(cur_ts, cur_state, g_ts, g_state)
                changed = True

        if isinstance(client_state, dict) and client_state:
            c_ts = client_updated_at or now_iso
            cur_ts, cur_state, _ = merge_fn(cur_ts, cur_state, c_ts, client_state)
            changed = True

        if changed and cur_ts is not None and cur_state is not None:
            conn.execute(
                """
                INSERT OR REPLACE INTO sync_states (user_id, schema_version, server_updated_at, state_json)
                VALUES (?, 1, ?, ?)
                """,
                (
                    target_user_id,
                    cur_ts,
                    json.dumps(cur_state, ensure_ascii=False, separators=(",", ":")),
                ),
            )
            self._upsert_leaderboard_stats_conn(conn, target_user_id, cur_state)
        return cur_ts, cur_state

    def merge_guest_and_client_into_account(
        self,
        *,
        target_user_id: str,
        guest_user_id: str | None,
        client_updated_at: str | None,
        client_state: dict[str, object] | None,
        merge_fn,
    ) -> tuple[str | None, dict[str, object] | None]:
        """Atomically union-merge guest server state + offline tablet client state into target_user_id."""
        now_iso = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                cur_ts, cur_state = self._merge_into_target_conn(
                    conn,
                    target_user_id=target_user_id,
                    guest_user_id=guest_user_id,
                    client_updated_at=client_updated_at,
                    client_state=client_state,
                    merge_fn=merge_fn,
                    now_iso=now_iso,
                )
                conn.commit()
                return cur_ts, cur_state
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def get_mp_rating(self, user_id: str) -> dict[str, int | str]:
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT user_id, rating, games_played, wins, losses, draws FROM mp_ratings WHERE user_id = ?",
                (user_id,),
            ).fetchone()
            if row is None:
                return {
                    "user_id": user_id,
                    "rating": 1200,
                    "games_played": 0,
                    "wins": 0,
                    "losses": 0,
                    "draws": 0,
                }
            return {
                "user_id": str(row["user_id"]),
                "rating": int(row["rating"]),
                "games_played": int(row["games_played"]),
                "wins": int(row["wins"]),
                "losses": int(row["losses"]),
                "draws": int(row["draws"]),
            }
        finally:
            conn.close()

    def record_mp_game_result_full(
        self,
        *,
        game_id: str,
        room_code: str | None,
        status: str,
        white_user_id: str | None,
        black_user_id: str | None,
        white_name: str,
        black_name: str,
        time_control_ms: int,
        increment_ms: int,
        fen: str,
        moves_uci: list[str],
        result: str,
        termination: str | None,
        pgn: str,
        created_at: str,
        variant: str = "standard",
        chess960_pos: int | None = None,
        initial_fen: str | None = None,
    ) -> tuple[int, int, int, int]:
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")

                def _read_rat(uid: str | None) -> tuple[int, int, int, int, int]:
                    if not uid:
                        return 1200, 0, 0, 0, 0
                    r = conn.execute(
                        "SELECT rating, games_played, wins, losses, draws FROM mp_ratings WHERE user_id = ?",
                        (uid,),
                    ).fetchone()
                    if r is None:
                        return 1200, 0, 0, 0, 0
                    return int(r["rating"]), int(r["games_played"]), int(r["wins"]), int(r["losses"]), int(r["draws"])

                w_elo, w_gp, w_w, w_l, w_d = _read_rat(white_user_id)
                b_elo, b_gp, b_w, b_l, b_d = _read_rat(black_user_id)
                w_after, b_after = w_elo, b_elo

                if (
                    len(moves_uci) >= 2
                    and result in ("1-0", "0-1", "1/2-1/2")
                    and white_user_id
                    and black_user_id
                    and white_user_id != black_user_id
                ):
                    s_w = 1.0 if result == "1-0" else (0.0 if result == "0-1" else 0.5)
                    s_b = 1.0 - s_w
                    e_w = 1.0 / (1.0 + 10.0 ** ((b_elo - w_elo) / 400.0))
                    e_b = 1.0 - e_w
                    w_after = max(400, int(round(w_elo + 32.0 * (s_w - e_w))))
                    b_after = max(400, int(round(b_elo + 32.0 * (s_b - e_b))))

                    conn.execute(
                        """
                        INSERT OR REPLACE INTO mp_ratings (user_id, rating, games_played, wins, losses, draws, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            white_user_id,
                            w_after,
                            w_gp + 1,
                            w_w + (1 if result == "1-0" else 0),
                            w_l + (1 if result == "0-1" else 0),
                            w_d + (1 if result == "1/2-1/2" else 0),
                            now,
                        ),
                    )
                    conn.execute(
                        """
                        INSERT OR REPLACE INTO mp_ratings (user_id, rating, games_played, wins, losses, draws, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            black_user_id,
                            b_after,
                            b_gp + 1,
                            b_w + (1 if result == "0-1" else 0),
                            b_l + (1 if result == "1-0" else 0),
                            b_d + (1 if result == "1/2-1/2" else 0),
                            now,
                        ),
                    )

                conn.execute(
                    """
                    INSERT OR REPLACE INTO mp_games (
                        game_id, room_code, status, white_user_id, black_user_id,
                        white_name, black_name, time_control_ms, increment_ms,
                        fen, moves_uci_json, result, termination, pgn,
                        white_elo_before, black_elo_before, white_elo_after, black_elo_after,
                        created_at, updated_at, variant, chess960_pos, initial_fen
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        game_id,
                        room_code,
                        status,
                        white_user_id,
                        black_user_id,
                        white_name,
                        black_name,
                        time_control_ms,
                        increment_ms,
                        fen,
                        json.dumps(moves_uci),
                        result,
                        termination,
                        pgn,
                        w_elo,
                        b_elo,
                        w_after,
                        b_after,
                        created_at,
                        now,
                        variant,
                        chess960_pos,
                        initial_fen or chess.STARTING_FEN,
                    ),
                )
                conn.commit()
                return w_elo, b_elo, w_after, b_after
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def record_mp_game_result(
        self,
        *,
        game_id: str,
        room_code: str | None,
        status: str,
        white_user_id: str | None,
        black_user_id: str | None,
        white_name: str,
        black_name: str,
        time_control_ms: int,
        increment_ms: int,
        fen: str,
        moves_uci: list[str],
        result: str,
        termination: str | None,
        pgn: str,
        created_at: str,
        variant: str = "standard",
        chess960_pos: int | None = None,
        initial_fen: str | None = None,
    ) -> tuple[int, int]:
        _, _, w_after, b_after = self.record_mp_game_result_full(
            game_id=game_id,
            room_code=room_code,
            status=status,
            white_user_id=white_user_id,
            black_user_id=black_user_id,
            white_name=white_name,
            black_name=black_name,
            time_control_ms=time_control_ms,
            increment_ms=increment_ms,
            fen=fen,
            moves_uci=moves_uci,
            result=result,
            termination=termination,
            pgn=pgn,
            created_at=created_at,
            variant=variant,
            chess960_pos=chess960_pos,
            initial_fen=initial_fen,
        )
        return w_after, b_after

    def _row_to_mp_game_dict(self, row: sqlite3.Row) -> dict[str, object]:
        w_before = row["white_elo_before"]
        b_before = row["black_elo_before"]
        w_after = row["white_elo_after"]
        b_after = row["black_elo_after"]
        moves_uci = json.loads(row["moves_uci_json"]) if row["moves_uci_json"] else []
        return {
            "game_id": str(row["game_id"]),
            "room_code": row["room_code"],
            "status": str(row["status"]),
            "white_user_id": row["white_user_id"],
            "black_user_id": row["black_user_id"],
            "white_name": str(row["white_name"] or "White"),
            "black_name": str(row["black_name"] or "Black"),
            "white_elo": int(w_after if w_after is not None else (w_before if w_before is not None else 1200)),
            "black_elo": int(b_after if b_after is not None else (b_before if b_before is not None else 1200)),
            "elo_delta_white": (int(w_after) - int(w_before)) if (w_after is not None and w_before is not None) else None,
            "elo_delta_black": (int(b_after) - int(b_before)) if (b_after is not None and b_before is not None) else None,
            "time_control_ms": int(row["time_control_ms"]),
            "increment_ms": int(row["increment_ms"]),
            "white_ms": int(row["time_control_ms"]),
            "black_ms": int(row["time_control_ms"]),
            "fen": str(row["fen"]),
            "initial_fen": str(row["initial_fen"] or chess.STARTING_FEN) if "initial_fen" in row.keys() else chess.STARTING_FEN,
            "variant": str(row["variant"] or "standard") if "variant" in row.keys() else "standard",
            "chess960_pos": int(row["chess960_pos"]) if ("chess960_pos" in row.keys() and row["chess960_pos"] is not None) else None,
            "turn": "w" if str(row["fen"]).split(" ")[1] == "w" else "b",
            "moves_uci": moves_uci,
            "moves_san": [],
            "pgn": str(row["pgn"] or ""),
            "result": str(row["result"]),
            "termination": row["termination"],
            "draw_offer_by": None,
            "created_at": str(row["created_at"]),
            "updated_at": str(row["updated_at"]),
        }

    def get_mp_game(self, game_id: str) -> dict[str, object] | None:
        conn = self.connect()
        try:
            row = conn.execute("SELECT * FROM mp_games WHERE game_id = ?", (game_id,)).fetchone()
            if row is None:
                return None
            return self._row_to_mp_game_dict(row)
        finally:
            conn.close()

    def list_mp_history(self, user_id: str, limit: int = 20) -> list[dict[str, object]]:
        conn = self.connect()
        try:
            rows = conn.execute(
                """
                SELECT * FROM mp_games
                WHERE white_user_id = ? OR black_user_id = ?
                ORDER BY updated_at DESC
                LIMIT ?
                """,
                (user_id, user_id, max(1, min(limit, 50))),
            ).fetchall()
            out: list[dict[str, object]] = []
            for r in rows:
                item = self._row_to_mp_game_dict(r)
                item["my_side"] = "white" if r["white_user_id"] == user_id else "black"
                out.append(item)
            return out
        finally:
            conn.close()

    def record_daily_attempt(
        self,
        day_utc: str,
        user_id: str,
        solved: bool,
        time_ms: int,
        mistakes: int = 0,
    ) -> dict[str, object]:
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                existing = conn.execute(
                    "SELECT solved FROM daily_puzzle_attempts WHERE day_utc = ? AND user_id = ?",
                    (day_utc, user_id),
                ).fetchone()
                if existing is None or (int(existing["solved"]) == 0 and solved):
                    conn.execute(
                        """
                        INSERT OR REPLACE INTO daily_puzzle_attempts (day_utc, user_id, solved, time_ms, mistakes, created_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                        (day_utc, user_id, 1 if solved else 0, max(100, int(time_ms)), max(0, int(mistakes)), now),
                    )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
        return self.get_daily_stats(day_utc, user_id)

    def get_daily_stats(self, day_utc: str, user_id: str | None = None) -> dict[str, object]:
        conn = self.connect()
        try:
            rows = conn.execute(
                "SELECT user_id, solved, time_ms, mistakes, created_at FROM daily_puzzle_attempts WHERE day_utc = ?",
                (day_utc,),
            ).fetchall()
            total_players = len(rows)
            solved_rows = sorted(
                [r for r in rows if int(r["solved"]) == 1],
                key=lambda r: (int(r["time_ms"]), int(r["mistakes"]), str(r["created_at"])),
            )
            solved_count = len(solved_rows)
            solve_rate = round((solved_count / total_players) * 100.0, 1) if total_players > 0 else 0.0
            median_ms = int(solved_rows[solved_count // 2]["time_ms"]) if solved_count > 0 else None

            my_time_ms: int | None = None
            user_rank: int | None = None
            faster_than_percent: int | None = None
            if user_id:
                for idx, r in enumerate(solved_rows):
                    if str(r["user_id"]) == user_id:
                        my_time_ms = int(r["time_ms"])
                        user_rank = idx + 1
                        if solved_count <= 1:
                            faster_than_percent = 100
                        else:
                            slower = sum(1 for other in solved_rows if int(other["time_ms"]) > my_time_ms)
                            faster_than_percent = int(round((slower / (solved_count - 1)) * 100.0))
                        break
                if my_time_ms is None:
                    for r in rows:
                        if str(r["user_id"]) == user_id:
                            my_time_ms = int(r["time_ms"])
                            break

            return {
                "day_utc": day_utc,
                "total_players": total_players,
                "solved_count": solved_count,
                "solve_rate_percent": solve_rate,
                "faster_than_percent": faster_than_percent,
                "user_rank": user_rank,
                "median_time_ms": median_ms,
                "my_time_ms": my_time_ms,
            }
        finally:
            conn.close()

    def create_shared_game(
        self,
        *,
        user_id: str,
        title: str,
        white: str,
        black: str,
        result: str,
        pgn: str,
        white_accuracy: float | None = None,
        black_accuracy: float | None = None,
    ) -> dict[str, object]:
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                share_id = ""
                for _ in range(8):
                    cand = re.sub(r"[^A-Za-z0-9]", "", secrets.token_urlsafe(9))[:10]
                    if len(cand) >= 8:
                        exists = conn.execute("SELECT 1 FROM shared_games WHERE share_id = ?", (cand,)).fetchone()
                        if exists is None:
                            share_id = cand
                            break
                if not share_id:
                    share_id = secrets.token_hex(5)
                conn.execute(
                    """
                    INSERT INTO shared_games (share_id, user_id, title, white, black, result, pgn, white_accuracy, black_accuracy, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (share_id, user_id, title, white, black, result, pgn, white_accuracy, black_accuracy, now),
                )
                conn.commit()
                return {
                    "share_id": share_id,
                    "title": title,
                    "white": white,
                    "black": black,
                    "result": result,
                    "pgn": pgn,
                    "white_accuracy": white_accuracy,
                    "black_accuracy": black_accuracy,
                    "created_at": now,
                }
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def get_shared_game(self, share_id: str) -> dict[str, object] | None:
        conn = self.connect()
        try:
            row = conn.execute("SELECT * FROM shared_games WHERE share_id = ?", (share_id,)).fetchone()
            if row is None:
                return None
            return {
                "share_id": str(row["share_id"]),
                "title": str(row["title"]),
                "white": str(row["white"]),
                "black": str(row["black"]),
                "result": str(row["result"]),
                "pgn": str(row["pgn"]),
                "white_accuracy": row["white_accuracy"],
                "black_accuracy": row["black_accuracy"],
                "created_at": str(row["created_at"]),
            }
        finally:
            conn.close()

    def _display_name_for_row(self, user_id: str, display_name: str | None) -> str:
        clean = (display_name or "").strip()
        if clean:
            return clean[:48]
        return f"Player-{user_id[-4:]}" if len(user_id) >= 4 else user_id

    @staticmethod
    def _escape_like(q: str) -> str:
        return q.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")

    # --- Friends ---

    def search_users(self, query: str, viewer_user_id: str, limit: int = 20) -> list[dict[str, object]]:
        q = query.strip()
        if not q:
            return []
        like = f"%{self._escape_like(q)}%"
        conn = self.connect()
        try:
            rows = conn.execute(
                """
                SELECT u.user_id, u.display_name, u.account_type,
                       COALESCE(r.rating, 1200) AS online_elo,
                       COALESCE(r.games_played, 0) AS games_played
                FROM users u
                LEFT JOIN mp_ratings r ON r.user_id = u.user_id
                WHERE u.user_id != ?
                  AND (LOWER(COALESCE(u.display_name, '')) LIKE LOWER(?) ESCAPE '\\' OR LOWER(u.user_id) = LOWER(?))
                ORDER BY CASE WHEN u.account_type = 'registered' THEN 0 ELSE 1 END, online_elo DESC
                LIMIT ?
                """,
                # user_id only matches exactly (sharing an id to add a friend
                # still works) so partial queries like "gst" cannot enumerate ids.
                (viewer_user_id, like, q, max(1, min(limit, 30))),
            ).fetchall()
            out: list[dict[str, object]] = []
            for r in rows:
                uid = str(r["user_id"])
                rel_row = conn.execute(
                    """
                    SELECT requester_id, addressee_id, status FROM friendships
                    WHERE (requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?)
                    LIMIT 1
                    """,
                    (viewer_user_id, uid, uid, viewer_user_id),
                ).fetchone()
                rel = "none"
                if rel_row is not None:
                    st = str(rel_row["status"])
                    if st == "accepted":
                        rel = "friend"
                    elif st == "pending":
                        rel = "outgoing_pending" if rel_row["requester_id"] == viewer_user_id else "incoming_pending"
                out.append(
                    {
                        "user_id": uid,
                        "display_name": self._display_name_for_row(uid, r["display_name"]),
                        "online_elo": int(r["online_elo"]),
                        "games_played": int(r["games_played"]),
                        "relation": rel,
                    }
                )
            return out
        finally:
            conn.close()

    def send_friend_request(self, from_id: str, to_id: str) -> dict[str, object]:
        if from_id == to_id:
            raise ApiError(400, "VALIDATION_ERROR", "Cannot add yourself as a friend.")
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                target = conn.execute("SELECT user_id, display_name FROM users WHERE user_id = ?", (to_id,)).fetchone()
                if target is None:
                    raise ApiError(404, "USER_NOT_FOUND", "Player account not found.")

                existing_direct = conn.execute(
                    "SELECT id, status FROM friendships WHERE requester_id = ? AND addressee_id = ?",
                    (from_id, to_id),
                ).fetchone()
                existing_rev = conn.execute(
                    "SELECT id, status FROM friendships WHERE requester_id = ? AND addressee_id = ?",
                    (to_id, from_id),
                ).fetchone()

                if (existing_direct and existing_direct["status"] == "accepted") or (
                    existing_rev and existing_rev["status"] == "accepted"
                ):
                    conn.commit()
                    return {"status": "accepted", "user_id": to_id}

                if existing_rev and existing_rev["status"] == "pending":
                    conn.execute(
                        "UPDATE friendships SET status = 'accepted', updated_at = ? WHERE id = ?",
                        (now, existing_rev["id"]),
                    )
                    conn.commit()
                    return {"status": "accepted", "user_id": to_id}

                if existing_direct and existing_direct["status"] == "pending":
                    conn.commit()
                    return {"status": "pending", "user_id": to_id}

                pending_out = conn.execute(
                    "SELECT COUNT(*) AS c FROM friendships WHERE requester_id = ? AND status = 'pending'",
                    (from_id,),
                ).fetchone()
                if pending_out is not None and int(pending_out["c"]) >= self.MAX_PENDING_FRIEND_REQUESTS:
                    raise ApiError(
                        429,
                        "TOO_MANY_FRIEND_REQUESTS",
                        "Too many pending friend requests; wait for some to be answered.",
                        retry_after_ms=60_000,
                    )

                conn.execute(
                    """
                    INSERT OR REPLACE INTO friendships (requester_id, addressee_id, status, created_at, updated_at)
                    VALUES (?, ?, 'pending', ?, ?)
                    """,
                    (from_id, to_id, now, now),
                )
                conn.commit()
                return {"status": "pending", "user_id": to_id}
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def respond_friend_request(self, user_id: str, requester_id: str, accept: bool) -> dict[str, object]:
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    "SELECT id FROM friendships WHERE requester_id = ? AND addressee_id = ? AND status = 'pending'",
                    (requester_id, user_id),
                ).fetchone()
                if row is None:
                    raise ApiError(404, "NOT_FOUND", "Pending friend request not found.")
                if accept:
                    conn.execute(
                        "UPDATE friendships SET status = 'accepted', updated_at = ? WHERE id = ?",
                        (now, row["id"]),
                    )
                else:
                    conn.execute("DELETE FROM friendships WHERE id = ?", (row["id"],))
                conn.commit()
                return {"status": "accepted" if accept else "declined", "user_id": requester_id}
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def remove_friend(self, user_id: str, other_id: str) -> dict[str, object]:
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                conn.execute(
                    """
                    DELETE FROM friendships
                    WHERE (requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?)
                    """,
                    (user_id, other_id, other_id, user_id),
                )
                conn.commit()
                return {"status": "removed", "user_id": other_id}
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def list_friends_and_requests(
        self,
        user_id: str,
        online_status_map: dict[str, str] | None = None,
    ) -> dict[str, object]:
        status_map = online_status_map or {}
        conn = self.connect()
        try:
            rows = conn.execute(
                """
                SELECT f.requester_id, f.addressee_id, f.status, f.updated_at
                FROM friendships f
                WHERE f.requester_id = ? OR f.addressee_id = ?
                ORDER BY f.updated_at DESC
                """,
                (user_id, user_id),
            ).fetchall()

            def _profile(uid: str) -> dict[str, object]:
                u = conn.execute(
                    """
                    SELECT u.user_id, u.display_name, COALESCE(r.rating, 1200) AS online_elo,
                           COALESCE(r.games_played, 0) AS games_played
                    FROM users u
                    LEFT JOIN mp_ratings r ON r.user_id = u.user_id
                    WHERE u.user_id = ?
                    """,
                    (uid,),
                ).fetchone()
                name = self._display_name_for_row(uid, u["display_name"] if u else None)
                elo = int(u["online_elo"]) if u else 1200
                gp = int(u["games_played"]) if u else 0
                return {
                    "user_id": uid,
                    "display_name": name,
                    "online_elo": elo,
                    "games_played": gp,
                    "presence": status_map.get(uid, "offline"),
                }

            friends: list[dict[str, object]] = []
            incoming: list[dict[str, object]] = []
            outgoing: list[dict[str, object]] = []
            for r in rows:
                req_id = str(r["requester_id"])
                add_id = str(r["addressee_id"])
                other = add_id if req_id == user_id else req_id
                prof = _profile(other)
                prof["since"] = str(r["updated_at"])
                if r["status"] == "accepted":
                    friends.append(prof)
                elif req_id == user_id:
                    outgoing.append(prof)
                else:
                    incoming.append(prof)

            if friends:
                h2h = self._h2h_tallies_conn(conn, user_id)
                for prof in friends:
                    w, d, l = h2h.get(str(prof["user_id"]), (0, 0, 0))
                    prof["h2h"] = {"wins": w, "draws": d, "losses": l, "games": w + d + l}

            presence_rank = {"online": 0, "queueing": 1, "playing": 2, "offline": 3}
            friends.sort(key=lambda item: (presence_rank.get(str(item["presence"]), 3), -int(item["online_elo"])))
            return {
                "friends": friends,
                "incoming_requests": incoming,
                "outgoing_requests": outgoing,
            }
        finally:
            conn.close()

    # --- Friends Rivalry (head-to-head + weekly friendly challenge) ---

    _H2H_RESULTS = ("1-0", "0-1", "1/2-1/2")

    @staticmethod
    def _outcome_for(user_id: str, white_id: object, result: str) -> str:
        if result == "1/2-1/2":
            return "draw"
        user_is_white = str(white_id or "") == user_id
        white_won = result == "1-0"
        return "win" if user_is_white == white_won else "loss"

    def _h2h_tallies_conn(self, conn: sqlite3.Connection, user_id: str) -> dict[str, tuple[int, int, int]]:
        """(wins, draws, losses) of ``user_id`` against every opponent."""
        rows = conn.execute(
            """
            SELECT white_user_id, black_user_id, result FROM mp_games
            WHERE status = 'finished' AND result IN ('1-0', '0-1', '1/2-1/2')
              AND (white_user_id = ? OR black_user_id = ?)
            """,
            (user_id, user_id),
        ).fetchall()
        out: dict[str, list[int]] = {}
        for r in rows:
            w_id, b_id = r["white_user_id"], r["black_user_id"]
            opp = b_id if str(w_id or "") == user_id else w_id
            if not opp or str(opp) == user_id:
                continue
            tally = out.setdefault(str(opp), [0, 0, 0])
            outcome = self._outcome_for(user_id, w_id, str(r["result"]))
            tally[0 if outcome == "win" else (1 if outcome == "draw" else 2)] += 1
        return {k: (v[0], v[1], v[2]) for k, v in out.items()}

    def are_friends(self, a: str, b: str) -> bool:
        conn = self.connect()
        try:
            row = conn.execute(
                """
                SELECT 1 FROM friendships
                WHERE status = 'accepted'
                  AND ((requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?))
                LIMIT 1
                """,
                (a, b, b, a),
            ).fetchone()
            return row is not None
        finally:
            conn.close()

    def get_rivalry(self, user_id: str, friend_id: str, *, now: datetime | None = None) -> dict[str, object]:
        """Head-to-head record and this week's friendly challenge between two friends."""
        if user_id == friend_id:
            raise ApiError(400, "VALIDATION_ERROR", "Pick a friend, not yourself.")
        conn = self.connect()
        try:
            people = {
                str(r["user_id"]): r
                for r in conn.execute(
                    """
                    SELECT u.user_id, u.display_name, COALESCE(r.rating, 1200) AS online_elo
                    FROM users u LEFT JOIN mp_ratings r ON r.user_id = u.user_id
                    WHERE u.user_id IN (?, ?)
                    """,
                    (user_id, friend_id),
                ).fetchall()
            }
            if friend_id not in people:
                raise ApiError(404, "USER_NOT_FOUND", "Player account not found.")
            friendship = conn.execute(
                """
                SELECT 1 FROM friendships
                WHERE status = 'accepted'
                  AND ((requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?))
                LIMIT 1
                """,
                (user_id, friend_id, friend_id, user_id),
            ).fetchone()
            if friendship is None:
                raise ApiError(403, "NOT_FRIENDS", "Rivalries are only available between friends.")

            def _person(uid: str) -> dict[str, object]:
                row = people.get(uid)
                return {
                    "user_id": uid,
                    "display_name": self._display_name_for_row(uid, row["display_name"] if row else None),
                    "online_elo": int(row["online_elo"]) if row else 1200,
                }

            games = conn.execute(
                """
                SELECT game_id, white_user_id, black_user_id, result, termination, moves_uci_json,
                       time_control_ms, increment_ms, variant, updated_at
                FROM mp_games
                WHERE status = 'finished' AND result IN ('1-0', '0-1', '1/2-1/2')
                  AND ((white_user_id = ? AND black_user_id = ?) OR (white_user_id = ? AND black_user_id = ?))
                ORDER BY updated_at DESC, rowid DESC
                """,
                (user_id, friend_id, friend_id, user_id),
            ).fetchall()

            wins = draws = losses = 0
            outcomes: list[str] = []
            last_games: list[dict[str, object]] = []
            for idx, g in enumerate(games):
                outcome = self._outcome_for(user_id, g["white_user_id"], str(g["result"]))
                outcomes.append(outcome)
                if outcome == "win":
                    wins += 1
                elif outcome == "draw":
                    draws += 1
                else:
                    losses += 1
                if idx < 10:
                    try:
                        plies = len(json.loads(g["moves_uci_json"] or "[]"))
                    except Exception:
                        plies = 0
                    last_games.append(
                        {
                            "game_id": str(g["game_id"]),
                            "played_at": str(g["updated_at"]),
                            "my_side": "white" if str(g["white_user_id"] or "") == user_id else "black",
                            "result": str(g["result"]),
                            "outcome": outcome,
                            "termination": g["termination"],
                            "plies": plies,
                            "time_control_ms": int(g["time_control_ms"]),
                            "increment_ms": int(g["increment_ms"]),
                            "variant": str(g["variant"] or "standard"),
                        }
                    )

            streak_holder: str | None = None
            streak_count = 0
            if outcomes and outcomes[0] != "draw":
                first = outcomes[0]
                for o in outcomes:
                    if o != first:
                        break
                    streak_count += 1
                streak_holder = "me" if first == "win" else "friend"

            my_score = wins + 0.5 * draws
            their_score = losses + 0.5 * draws
            leader = "tied" if my_score == their_score else ("me" if my_score > their_score else "friend")

            weekly = self._weekly_challenge_conn(conn, user_id, friend_id, now=now)
            return {
                "me": _person(user_id),
                "friend": _person(friend_id),
                "head_to_head": {
                    "games": len(games),
                    "wins": wins,
                    "draws": draws,
                    "losses": losses,
                    "my_score": my_score,
                    "friend_score": their_score,
                },
                "streak": {"holder": streak_holder, "count": streak_count},
                "leader": leader,
                "last_games": last_games,
                "weekly": weekly,
            }
        finally:
            conn.close()

    def _weekly_challenge_conn(
        self,
        conn: sqlite3.Connection,
        user_id: str,
        friend_id: str,
        *,
        now: datetime | None = None,
    ) -> dict[str, object]:
        week_key, start, end = iso_week_bounds(now)
        start_iso = start.strftime("%Y-%m-%dT%H:%M:%SZ")
        end_iso = end.strftime("%Y-%m-%dT%H:%M:%SZ")
        start_day = start.strftime("%Y-%m-%d")
        end_day = end.strftime("%Y-%m-%d")

        def _progress(uid: str) -> tuple[int, int]:
            cur = conn.execute(
                "SELECT puzzles_solved, xp FROM user_leaderboard_stats WHERE user_id = ?",
                (uid,),
            ).fetchone()
            base = conn.execute(
                "SELECT puzzles_solved, xp FROM weekly_stat_baselines WHERE user_id = ? AND week_key = ?",
                (uid, week_key),
            ).fetchone()
            if cur is None or base is None:
                return 0, 0
            return (
                max(0, int(cur["puzzles_solved"]) - int(base["puzzles_solved"])),
                max(0, int(cur["xp"]) - int(base["xp"])),
            )

        def _daily(uid: str) -> int:
            row = conn.execute(
                """
                SELECT COUNT(*) AS c FROM daily_puzzle_attempts
                WHERE user_id = ? AND solved = 1 AND day_utc >= ? AND day_utc < ?
                """,
                (uid, start_day, end_day),
            ).fetchone()
            return int(row["c"]) if row else 0

        week_games = conn.execute(
            """
            SELECT white_user_id, result FROM mp_games
            WHERE status = 'finished' AND result IN ('1-0', '0-1', '1/2-1/2')
              AND updated_at >= ? AND updated_at < ?
              AND ((white_user_id = ? AND black_user_id = ?) OR (white_user_id = ? AND black_user_id = ?))
            """,
            (start_iso, end_iso, user_id, friend_id, friend_id, user_id),
        ).fetchall()
        my_wins = sum(1 for g in week_games if self._outcome_for(user_id, g["white_user_id"], str(g["result"])) == "win")
        their_wins = sum(1 for g in week_games if self._outcome_for(friend_id, g["white_user_id"], str(g["result"])) == "win")

        my_puzzles, my_xp = _progress(user_id)
        their_puzzles, their_xp = _progress(friend_id)
        metrics_raw = [
            ("puzzles_solved", my_puzzles, their_puzzles),
            ("daily_puzzles", _daily(user_id), _daily(friend_id)),
            ("h2h_wins", my_wins, their_wins),
            ("xp_gained", my_xp, their_xp),
        ]
        metrics: list[dict[str, object]] = []
        my_points = their_points = 0
        for key, mine, theirs in metrics_raw:
            if mine > theirs:
                lead = "me"
                my_points += 1
            elif theirs > mine:
                lead = "friend"
                their_points += 1
            else:
                lead = "tied"
            metrics.append({"key": key, "me": mine, "friend": theirs, "leader": lead})
        overall = "tied" if my_points == their_points else ("me" if my_points > their_points else "friend")
        return {
            "week_key": week_key,
            "starts_at": start_iso,
            "ends_at": end_iso,
            "metrics": metrics,
            "my_points": my_points,
            "friend_points": their_points,
            "leader": overall,
            "h2h_games_this_week": len(week_games),
        }

    # --- Leaderboards ---

    def get_leaderboard(
        self,
        *,
        board: str,
        viewer_user_id: str,
        limit: int = 50,
    ) -> dict[str, object]:
        board_norm = board.strip().lower()
        if board_norm not in ("online_elo", "puzzle_elo", "xp", "weekly_wins"):
            raise ApiError(422, "VALIDATION_ERROR", "Unsupported leaderboard category.")
        cap = max(1, min(limit, 100))
        conn = self.connect()
        try:
            entries: list[dict[str, object]] = []
            viewer_entry: dict[str, object] | None = None
            total = 0
            if board_norm == "online_elo":
                total = int(conn.execute("SELECT COUNT(*) FROM mp_ratings").fetchone()[0])
                rows = conn.execute(
                    """
                    SELECT r.user_id, u.display_name, r.rating AS score, r.games_played, r.wins
                    FROM mp_ratings r
                    LEFT JOIN users u ON u.user_id = r.user_id
                    ORDER BY r.rating DESC, r.wins DESC, r.user_id ASC
                    LIMIT ?
                    """,
                    (cap,),
                ).fetchall()
                for idx, r in enumerate(rows):
                    uid = str(r["user_id"])
                    ranked = {
                        "rank": idx + 1,
                        "user_id": uid,
                        "display_name": self._display_name_for_row(uid, r["display_name"]),
                        "score": int(r["score"]),
                        "games_played": int(r["games_played"]),
                        "wins": int(r["wins"]),
                        "is_me": uid == viewer_user_id,
                    }
                    entries.append(ranked)
                    if uid == viewer_user_id:
                        viewer_entry = ranked
                if viewer_entry is None and viewer_user_id:
                    vr = conn.execute(
                        """
                        SELECT r.user_id, u.display_name, r.rating AS score, r.games_played, r.wins
                        FROM mp_ratings r
                        LEFT JOIN users u ON u.user_id = r.user_id
                        WHERE r.user_id = ?
                        """,
                        (viewer_user_id,),
                    ).fetchone()
                    if vr is not None:
                        v_score = int(vr["score"])
                        v_wins = int(vr["wins"])
                        v_rank = int(
                            conn.execute(
                                """
                                SELECT COUNT(*) + 1 FROM mp_ratings
                                WHERE rating > ?
                                   OR (rating = ? AND wins > ?)
                                   OR (rating = ? AND wins = ? AND user_id < ?)
                                """,
                                (v_score, v_score, v_wins, v_score, v_wins, viewer_user_id),
                            ).fetchone()[0]
                        )
                        viewer_entry = {
                            "rank": v_rank,
                            "user_id": viewer_user_id,
                            "display_name": self._display_name_for_row(viewer_user_id, vr["display_name"]),
                            "score": v_score,
                            "games_played": int(vr["games_played"]),
                            "wins": v_wins,
                            "is_me": True,
                        }
            elif board_norm in ("puzzle_elo", "xp"):
                order_col = "uls.puzzle_elo" if board_norm == "puzzle_elo" else "uls.xp"
                raw_col = "puzzle_elo" if board_norm == "puzzle_elo" else "xp"
                has_col = "uls.has_puzzle_elo" if board_norm == "puzzle_elo" else "uls.has_xp"
                raw_has = "has_puzzle_elo" if board_norm == "puzzle_elo" else "has_xp"
                count_sql = (
                    "SELECT COUNT(*) FROM user_leaderboard_stats WHERE has_puzzle_elo = 1"
                    if board_norm == "puzzle_elo"
                    else "SELECT COUNT(*) FROM user_leaderboard_stats WHERE has_xp = 1"
                )
                total = int(conn.execute(count_sql).fetchone()[0])
                rows = conn.execute(
                    f"""
                    SELECT uls.user_id, uls.display_name AS state_name, u.display_name AS user_name,
                           {order_col} AS score, uls.puzzles_solved
                    FROM user_leaderboard_stats uls
                    LEFT JOIN users u ON u.user_id = uls.user_id
                    WHERE {has_col} = 1
                    ORDER BY {order_col} DESC, uls.user_id ASC
                    LIMIT ?
                    """,
                    (cap,),
                ).fetchall()
                for idx, r in enumerate(rows):
                    uid = str(r["user_id"])
                    raw_name = r["state_name"] or r["user_name"]
                    p_solved = int(r["puzzles_solved"] or 0)
                    ranked = {
                        "rank": idx + 1,
                        "user_id": uid,
                        "display_name": self._display_name_for_row(uid, str(raw_name) if raw_name else None),
                        "score": int(r["score"] or 0),
                        "games_played": p_solved,
                        "wins": p_solved,
                        "is_me": uid == viewer_user_id,
                    }
                    entries.append(ranked)
                    if uid == viewer_user_id:
                        viewer_entry = ranked
                if viewer_entry is None and viewer_user_id:
                    vr = conn.execute(
                        f"""
                        SELECT uls.user_id, uls.display_name AS state_name, u.display_name AS user_name,
                               {order_col} AS score, uls.puzzles_solved
                        FROM user_leaderboard_stats uls
                        LEFT JOIN users u ON u.user_id = uls.user_id
                        WHERE uls.user_id = ? AND {has_col} = 1
                        """,
                        (viewer_user_id,),
                    ).fetchone()
                    if vr is not None:
                        v_score = int(vr["score"] or 0)
                        v_rank = int(
                            conn.execute(
                                f"""
                                SELECT COUNT(*) + 1 FROM user_leaderboard_stats
                                WHERE {raw_has} = 1
                                  AND ({raw_col} > ? OR ({raw_col} = ? AND user_id < ?))
                                """,
                                (v_score, v_score, viewer_user_id),
                            ).fetchone()[0]
                        )
                        raw_name = vr["state_name"] or vr["user_name"]
                        p_solved = int(vr["puzzles_solved"] or 0)
                        viewer_entry = {
                            "rank": v_rank,
                            "user_id": viewer_user_id,
                            "display_name": self._display_name_for_row(
                                viewer_user_id, str(raw_name) if raw_name else None
                            ),
                            "score": v_score,
                            "games_played": p_solved,
                            "wins": p_solved,
                            "is_me": True,
                        }
            else:
                all_rows: list[dict[str, object]] = []
                cutoff = (datetime.now(timezone.utc) - timedelta(days=7)).strftime("%Y-%m-%dT%H:%M:%SZ")
                win_counts: dict[str, int] = {}
                games_counts: dict[str, int] = {}
                rows = conn.execute(
                    """
                    SELECT white_user_id, black_user_id, result, moves_uci_json FROM mp_games
                    WHERE status = 'finished' AND updated_at >= ?
                    """,
                    (cutoff,),
                ).fetchall()
                for r in rows:
                    try:
                        mvs = json.loads(r["moves_uci_json"]) if r["moves_uci_json"] else []
                    except Exception:
                        mvs = []
                    if not isinstance(mvs, list) or len(mvs) < 2:
                        continue
                    w_id = r["white_user_id"]
                    b_id = r["black_user_id"]
                    res = str(r["result"])
                    if w_id:
                        w_key = str(w_id)
                        games_counts[w_key] = games_counts.get(w_key, 0) + 1
                        if res == "1-0":
                            win_counts[w_key] = win_counts.get(w_key, 0) + 1
                    if b_id:
                        b_key = str(b_id)
                        games_counts[b_key] = games_counts.get(b_key, 0) + 1
                        if res == "0-1":
                            win_counts[b_key] = win_counts.get(b_key, 0) + 1
                user_ids = sorted(set(win_counts.keys()) | set(games_counts.keys()))
                names_map: dict[str, str | None] = {}
                for i in range(0, len(user_ids), 500):
                    chunk = user_ids[i : i + 500]
                    placeholders = ",".join("?" for _ in chunk)
                    urows = conn.execute(
                        f"SELECT user_id, display_name FROM users WHERE user_id IN ({placeholders})",
                        chunk,
                    ).fetchall()
                    for ur in urows:
                        names_map[str(ur["user_id"])] = ur["display_name"]
                for uid in user_ids:
                    all_rows.append(
                        {
                            "user_id": uid,
                            "display_name": self._display_name_for_row(uid, names_map.get(uid)),
                            "score": win_counts.get(uid, 0),
                            "games_played": games_counts.get(uid, 0),
                            "wins": win_counts.get(uid, 0),
                        }
                    )
                all_rows.sort(key=lambda x: (-int(x["score"]), -int(x["games_played"]), str(x["user_id"])))
                total = len(all_rows)
                for idx, item in enumerate(all_rows):
                    ranked = {"rank": idx + 1, **item, "is_me": item["user_id"] == viewer_user_id}
                    if idx < cap:
                        entries.append(ranked)
                    if item["user_id"] == viewer_user_id:
                        viewer_entry = ranked

            return {
                "board": board_norm,
                "total": total,
                "entries": entries,
                "my_entry": viewer_entry,
            }
        finally:
            conn.close()

    # --- Clubs / Groups ---

    def create_club(
        self,
        *,
        owner_user_id: str,
        name: str,
        description: str,
        badge_color: str,
        is_public: bool,
    ) -> dict[str, object]:
        clean_name = name.strip()
        if len(clean_name) < 2:
            raise ApiError(422, "VALIDATION_ERROR", "Club name is too short.")
        now = self._now_utc_iso()
        base_slug = re.sub(r"[^a-z0-9]+", "-", clean_name.lower()).strip("-") or "club"
        club_id = f"clb_{secrets.token_hex(8)}"
        slug = f"{base_slug[:24]}-{secrets.token_hex(3)}"
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                owned = conn.execute(
                    "SELECT COUNT(*) AS c FROM clubs WHERE owner_user_id = ?",
                    (owner_user_id,),
                ).fetchone()
                if owned is not None and int(owned["c"]) >= self.MAX_OWNED_CLUBS:
                    raise ApiError(
                        409,
                        "TOO_MANY_CLUBS",
                        f"You can own at most {self.MAX_OWNED_CLUBS} clubs.",
                    )
                conn.execute(
                    """
                    INSERT INTO clubs (club_id, name, slug, description, owner_user_id, badge_color, is_public, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (club_id, clean_name, slug, description.strip(), owner_user_id, badge_color, 1 if is_public else 0, now),
                )
                conn.execute(
                    "INSERT INTO club_members (club_id, user_id, role, joined_at) VALUES (?, ?, 'owner', ?)",
                    (club_id, owner_user_id, now),
                )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
        return self.get_club_detail(club_id, viewer_user_id=owner_user_id)  # type: ignore[return-value]

    def list_clubs(self, viewer_user_id: str, q: str | None = None, limit: int = 40) -> list[dict[str, object]]:
        conn = self.connect()
        try:
            where = "WHERE (c.is_public = 1 OR EXISTS (SELECT 1 FROM club_members cm2 WHERE cm2.club_id = c.club_id AND cm2.user_id = ?))"
            params: list[object] = [viewer_user_id]
            if q and q.strip():
                like = f"%{self._escape_like(q.strip())}%"
                where += " AND (LOWER(c.name) LIKE LOWER(?) ESCAPE '\\' OR LOWER(c.description) LIKE LOWER(?) ESCAPE '\\')"
                params.extend([like, like])
            params.append(max(1, min(limit, 80)))
            rows = conn.execute(
                f"""
                SELECT c.*,
                       (SELECT COUNT(*) FROM club_members cm WHERE cm.club_id = c.club_id) AS member_count,
                       EXISTS (SELECT 1 FROM club_members cm3 WHERE cm3.club_id = c.club_id AND cm3.user_id = ?) AS is_member
                FROM clubs c
                {where}
                ORDER BY member_count DESC, c.created_at DESC
                LIMIT ?
                """,
                [viewer_user_id, *params],
            ).fetchall()
            return [
                {
                    "club_id": str(r["club_id"]),
                    "name": str(r["name"]),
                    "slug": str(r["slug"]),
                    "description": str(r["description"]),
                    "owner_user_id": str(r["owner_user_id"]),
                    "badge_color": str(r["badge_color"]),
                    "is_public": bool(r["is_public"]),
                    "member_count": int(r["member_count"]),
                    "is_member": bool(r["is_member"]),
                    "created_at": str(r["created_at"]),
                }
                for r in rows
            ]
        finally:
            conn.close()

    def get_club_detail(self, club_id: str, viewer_user_id: str) -> dict[str, object] | None:
        conn = self.connect()
        try:
            club = conn.execute("SELECT * FROM clubs WHERE club_id = ?", (club_id,)).fetchone()
            if club is None:
                return None
            viewer_mem = conn.execute(
                "SELECT role FROM club_members WHERE club_id = ? AND user_id = ?",
                (club_id, viewer_user_id),
            ).fetchone()
            is_member = viewer_mem is not None
            my_role: str | None = str(viewer_mem["role"]) if viewer_mem else None
            if not bool(club["is_public"]) and not is_member:
                raise ApiError(403, "FORBIDDEN", "This club is private.")
            mem_rows = conn.execute(
                """
                SELECT cm.user_id, cm.role, cm.joined_at, u.display_name, COALESCE(r.rating, 1200) AS online_elo
                FROM club_members cm
                LEFT JOIN users u ON u.user_id = cm.user_id
                LEFT JOIN mp_ratings r ON r.user_id = cm.user_id
                WHERE cm.club_id = ?
                ORDER BY online_elo DESC, cm.joined_at ASC
                LIMIT 100
                """,
                (club_id,),
            ).fetchall()
            members: list[dict[str, object]] = []
            for m in mem_rows:
                uid = str(m["user_id"])
                members.append(
                    {
                        "user_id": uid,
                        "display_name": self._display_name_for_row(uid, m["display_name"]),
                        "role": str(m["role"]),
                        "online_elo": int(m["online_elo"]),
                        "joined_at": str(m["joined_at"]),
                    }
                )
            total_members_row = conn.execute(
                "SELECT COUNT(*) AS c FROM club_members WHERE club_id = ?",
                (club_id,),
            ).fetchone()
            total_members = int(total_members_row["c"]) if total_members_row else len(members)
            msg_rows = conn.execute(
                """
                SELECT msg.msg_id, msg.user_id, msg.body, msg.created_at, u.display_name
                FROM club_messages msg
                LEFT JOIN users u ON u.user_id = msg.user_id
                WHERE msg.club_id = ?
                ORDER BY msg.msg_id DESC
                LIMIT 40
                """,
                (club_id,),
            ).fetchall()
            messages = [
                {
                    "msg_id": int(r["msg_id"]),
                    "user_id": str(r["user_id"]),
                    "display_name": self._display_name_for_row(str(r["user_id"]), r["display_name"]),
                    "body": str(r["body"]),
                    "created_at": str(r["created_at"]),
                }
                for r in reversed(msg_rows)
            ]
            return {
                "club_id": str(club["club_id"]),
                "name": str(club["name"]),
                "slug": str(club["slug"]),
                "description": str(club["description"]),
                "owner_user_id": str(club["owner_user_id"]),
                "badge_color": str(club["badge_color"]),
                "is_public": bool(club["is_public"]),
                "member_count": total_members,
                "is_member": is_member,
                "my_role": my_role,
                "created_at": str(club["created_at"]),
                "members": members,
                "messages": messages,
            }
        finally:
            conn.close()

    def join_club(self, club_id: str, user_id: str) -> dict[str, object]:
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                club = conn.execute(
                    "SELECT club_id, is_public FROM clubs WHERE club_id = ?",
                    (club_id,),
                ).fetchone()
                if club is None:
                    raise ApiError(404, "CLUB_NOT_FOUND", "Club not found.")
                existing_member = conn.execute(
                    "SELECT 1 FROM club_members WHERE club_id = ? AND user_id = ?",
                    (club_id, user_id),
                ).fetchone()
                if not bool(club["is_public"]) and existing_member is None:
                    raise ApiError(403, "FORBIDDEN", "Cannot join a private club without an invitation.")
                conn.execute(
                    "INSERT OR IGNORE INTO club_members (club_id, user_id, role, joined_at) VALUES (?, ?, 'member', ?)",
                    (club_id, user_id, now),
                )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
        return self.get_club_detail(club_id, viewer_user_id=user_id)  # type: ignore[return-value]

    def leave_club(self, club_id: str, user_id: str) -> dict[str, object]:
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                club = conn.execute(
                    "SELECT club_id, owner_user_id FROM clubs WHERE club_id = ?",
                    (club_id,),
                ).fetchone()
                if club is None:
                    raise ApiError(404, "CLUB_NOT_FOUND", "Club not found.")
                conn.execute(
                    "DELETE FROM club_members WHERE club_id = ? AND user_id = ?",
                    (club_id, user_id),
                )
                if str(club["owner_user_id"]) == user_id:
                    next_owner = conn.execute(
                        "SELECT user_id FROM club_members WHERE club_id = ? ORDER BY joined_at ASC LIMIT 1",
                        (club_id,),
                    ).fetchone()
                    if next_owner is not None:
                        new_owner_id = str(next_owner["user_id"])
                        conn.execute(
                            "UPDATE clubs SET owner_user_id = ? WHERE club_id = ?",
                            (new_owner_id, club_id),
                        )
                        conn.execute(
                            "UPDATE club_members SET role = 'owner' WHERE club_id = ? AND user_id = ?",
                            (club_id, new_owner_id),
                        )
                    else:
                        conn.execute("DELETE FROM club_messages WHERE club_id = ?", (club_id,))
                        conn.execute("DELETE FROM clubs WHERE club_id = ?", (club_id,))
                conn.commit()
                return {"status": "left", "club_id": club_id}
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def post_club_message(self, club_id: str, user_id: str, body: str) -> dict[str, object]:
        clean = body.strip()
        if not clean:
            raise ApiError(422, "VALIDATION_ERROR", "Message cannot be empty.")
        now = self._now_utc_iso()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                club = conn.execute("SELECT club_id FROM clubs WHERE club_id = ?", (club_id,)).fetchone()
                if club is None:
                    raise ApiError(404, "CLUB_NOT_FOUND", "Club not found.")
                member = conn.execute(
                    "SELECT 1 FROM club_members WHERE club_id = ? AND user_id = ?",
                    (club_id, user_id),
                ).fetchone()
                if member is None:
                    raise ApiError(403, "FORBIDDEN", "Join the club before posting messages.")
                cur = conn.execute(
                    "INSERT INTO club_messages (club_id, user_id, body, created_at) VALUES (?, ?, ?, ?)",
                    (club_id, user_id, clean[:400], now),
                )
                msg_id = int(cur.lastrowid or 0)
                u = conn.execute("SELECT display_name FROM users WHERE user_id = ?", (user_id,)).fetchone()
                conn.commit()
                return {
                    "msg_id": msg_id,
                    "user_id": user_id,
                    "display_name": self._display_name_for_row(user_id, u["display_name"] if u else None),
                    "body": clean[:400],
                    "created_at": now,
                }
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    # --- OAuth & Email Password Reset ---

    def oauth_login_or_register(
        self,
        *,
        provider: str,
        sub: str,
        email: str | None,
        email_verified: bool = False,
        display_name: str | None,
        device_id: str | None,
        client_app: str,
        platform: str,
    ) -> tuple[dict[str, str | None], str]:
        now = self._now_utc_iso()
        exp_ts = self._session_expiry_ts()
        clean_email = email.strip().lower() if (email_verified and email and email.strip()) else None
        clean_name = (display_name or "").strip() or None
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                existing_link = conn.execute(
                    "SELECT user_id FROM oauth_identities WHERE provider = ? AND provider_sub = ?",
                    (provider, sub),
                ).fetchone()
                user_id: str | None = str(existing_link["user_id"]) if existing_link else None

                if user_id is None and clean_email and email_verified:
                    existing_user = conn.execute(
                        "SELECT user_id, email_verified, password_hash FROM users WHERE email = ?",
                        (clean_email,),
                    ).fetchone()
                    if existing_user:
                        if int(existing_user["email_verified"] or 0) == 0 and existing_user["password_hash"] is not None:
                            raise ApiError(
                                409,
                                "EMAIL_REQUIRES_LOGIN",
                                "An account with this email already exists. Sign in with your password first.",
                            )
                        user_id = str(existing_user["user_id"])

                if user_id is None:
                    user_id = f"usr_{secrets.token_hex(12)}"
                    conn.execute(
                        """
                        INSERT INTO users (
                            user_id, account_type, email, display_name,
                            password_hash, recovery_code_hash, device_id, client_app,
                            email_verified, created_at, updated_at
                        ) VALUES (?, 'registered', ?, ?, NULL, NULL, ?, ?, ?, ?, ?)
                        """,
                        (user_id, clean_email, clean_name, device_id, client_app, 1 if email_verified else 0, now, now),
                    )
                elif email_verified:
                    conn.execute(
                        "UPDATE users SET email_verified = 1, updated_at = ? WHERE user_id = ? AND email_verified = 0",
                        (now, user_id),
                    )
                conn.execute(
                    """
                    INSERT OR IGNORE INTO oauth_identities (provider, provider_sub, user_id, email, created_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    (provider, sub, user_id, clean_email, now),
                )
                u = conn.execute(
                    "SELECT user_id, account_type, email, display_name, created_at FROM users WHERE user_id = ?",
                    (user_id,),
                ).fetchone()
                raw_token = f"cm_usr_{secrets.token_hex(24)}"
                tok_hash = self._hash_token(raw_token)
                conn.execute(
                    """
                    INSERT INTO auth_sessions (
                        token_hash, user_id, device_id, client_app, platform,
                        created_at, last_used_at, revoked_at, expires_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?)
                    """,
                    (tok_hash, user_id, device_id, client_app, platform, now, now, exp_ts),
                )
                conn.commit()
                return (
                    {
                        "user_id": user_id,
                        "account_type": str(u["account_type"]) if u else "registered",
                        "email": str(u["email"]) if (u and u["email"]) else clean_email,
                        "display_name": str(u["display_name"]) if (u and u["display_name"]) else clean_name,
                        "created_at": str(u["created_at"]) if u else now,
                    },
                    raw_token,
                )
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def create_password_reset_code(self, email: str) -> tuple[str, str] | None:
        now_ts = time.time()
        now_epoch = int(now_ts)
        now_iso = self._now_utc_iso()
        expires_at = now_ts + 900.0
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    "SELECT user_id FROM users WHERE email = ? AND account_type = 'registered' LIMIT 1",
                    (email,),
                ).fetchone()
                if row is None:
                    conn.rollback()
                    return None
                recent = conn.execute(
                    """
                    SELECT MAX(created_ts) AS created_ts FROM password_reset_tokens
                    WHERE email = ?
                    """,
                    (email,),
                ).fetchone()
                if recent is not None and recent["created_ts"] is not None and (now_epoch - int(recent["created_ts"] or 0)) < 60:
                    conn.rollback()
                    return None
                hourly_count_row = conn.execute(
                    """
                    SELECT COUNT(*) FROM password_reset_tokens
                    WHERE email = ? AND created_ts >= ?
                    """,
                    (email, now_epoch - 3600),
                ).fetchone()
                if hourly_count_row is not None and int(hourly_count_row[0] or 0) >= 5:
                    conn.rollback()
                    return None
                uid = str(row["user_id"])
                code = f"{secrets.randbelow(900000) + 100000}"
                tok_hash = hash_recovery_code(f"{email}:{code}")
                # Invalidate any prior unused reset codes for this email.
                conn.execute(
                    "UPDATE password_reset_tokens SET used_at = ? WHERE email = ? AND used_at IS NULL",
                    (now_ts, email),
                )
                conn.execute(
                    """
                    INSERT OR REPLACE INTO password_reset_tokens (
                        token_hash, user_id, email, expires_at, used_at, attempts, created_at, created_ts
                    ) VALUES (?, ?, ?, ?, NULL, 0, ?, ?)
                    """,
                    (tok_hash, uid, email, expires_at, now_iso, now_epoch),
                )
                conn.commit()
                return code, uid
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def consume_password_reset_code(
        self,
        email: str,
        code: str,
        new_password_hash: str | None = None,
        *,
        new_password: str | None = None,
    ) -> dict[str, str | None]:
        now_ts = time.time()
        now_iso = self._now_utc_iso()
        clean_code = code.strip()
        legacy_hash = hashlib.sha256(f"{email}:{clean_code}".encode("utf-8")).hexdigest()
        pw_hash = new_password_hash
        if pw_hash is None:
            if not new_password:
                raise ApiError(422, "VALIDATION_ERROR", "New password is required.")
            pw_hash = hash_password(new_password)
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                rows = conn.execute(
                    """
                    SELECT token_hash, user_id, expires_at, used_at, attempts FROM password_reset_tokens
                    WHERE email = ? AND used_at IS NULL AND expires_at >= ?
                    ORDER BY created_ts DESC
                    LIMIT 5
                    """,
                    (email, now_ts),
                ).fetchall()
                matched_row = None
                for cand in rows:
                    if int(cand["attempts"] or 0) >= 5:
                        continue
                    stored_th = str(cand["token_hash"])
                    if hmac.compare_digest(stored_th, legacy_hash) or verify_recovery_code(f"{email}:{clean_code}", stored_th):
                        matched_row = cand
                        break
                if matched_row is None:
                    # Increment attempt counter on active unexpired reset tokens for this email and lock after 5 tries.
                    conn.execute(
                        """
                        UPDATE password_reset_tokens
                        SET attempts = attempts + 1,
                            used_at = CASE WHEN attempts + 1 >= 5 THEN ? ELSE used_at END
                        WHERE email = ? AND used_at IS NULL AND expires_at >= ?
                        """,
                        (now_ts, email, now_ts),
                    )
                    conn.commit()
                    raise ApiError(401, "INVALID_CREDENTIALS", "Invalid or expired verification code.")
                uid = str(matched_row["user_id"])
                conn.execute(
                    "UPDATE password_reset_tokens SET used_at = ? WHERE token_hash = ?",
                    (now_ts, str(matched_row["token_hash"])),
                )
                conn.execute(
                    "UPDATE users SET password_hash = ?, email_verified = 1, updated_at = ? WHERE user_id = ?",
                    (pw_hash, now_iso, uid),
                )
                conn.execute(
                    "UPDATE auth_sessions SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL",
                    (now_iso, uid),
                )
                u = conn.execute(
                    "SELECT user_id, email, display_name, created_at FROM users WHERE user_id = ?",
                    (uid,),
                ).fetchone()
                conn.commit()
                return {
                    "user_id": uid,
                    "email": str(u["email"]) if (u and u["email"]) else email,
                    "display_name": str(u["display_name"]) if (u and u["display_name"]) else None,
                    "created_at": str(u["created_at"]) if u else now_iso,
                }
            except ApiError:
                raise
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def verify_and_consume_recovery_code(
        self,
        *,
        email: str,
        recovery_code: str,
        new_password_hash: str | None = None,
        new_password: str | None = None,
        next_recovery_code_hash: str,
    ) -> dict[str, str | None]:
        now_ts = int(time.time())
        now_iso = self._now_utc_iso()
        pw_hash = new_password_hash
        if pw_hash is None:
            if not new_password:
                raise ApiError(422, "VALIDATION_ERROR", "New password is required.")
            pw_hash = hash_password(new_password)
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    """
                    SELECT user_id, email, display_name, recovery_code_hash,
                           recovery_failed_attempts, recovery_locked_until, created_at
                    FROM users
                    WHERE email = ? AND account_type = 'registered'
                    LIMIT 1
                    """,
                    (email,),
                ).fetchone()
                if row is None or not row["recovery_code_hash"]:
                    conn.rollback()
                    raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or recovery code.")

                uid = str(row["user_id"])
                locked_until = int(row["recovery_locked_until"] or 0)
                if locked_until > now_ts:
                    conn.rollback()
                    raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or recovery code.")

                prev_fails = int(row["recovery_failed_attempts"] or 0)
                if locked_until > 0 and now_ts >= locked_until:
                    prev_fails = 0
                    conn.execute(
                        "UPDATE users SET recovery_failed_attempts = 0, recovery_locked_until = 0 WHERE user_id = ?",
                        (uid,),
                    )

                if not verify_recovery_code(recovery_code, str(row["recovery_code_hash"])):
                    fails = prev_fails + 1
                    new_locked = now_ts + 900 if fails >= 5 else 0
                    conn.execute(
                        "UPDATE users SET recovery_failed_attempts = ?, recovery_locked_until = ? WHERE user_id = ?",
                        (fails, new_locked, uid),
                    )
                    conn.commit()
                    raise ApiError(401, "INVALID_CREDENTIALS", "Invalid email or recovery code.")

                conn.execute(
                    """
                    UPDATE users
                    SET password_hash = ?, recovery_code_hash = ?,
                        recovery_failed_attempts = 0, recovery_locked_until = 0,
                        updated_at = ?
                    WHERE user_id = ?
                    """,
                    (pw_hash, next_recovery_code_hash, now_iso, uid),
                )
                conn.execute(
                    "UPDATE auth_sessions SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL",
                    (now_iso, uid),
                )
                conn.commit()
                return {
                    "user_id": uid,
                    "email": str(row["email"]) if row["email"] else email,
                    "display_name": str(row["display_name"]) if row["display_name"] else None,
                    "created_at": str(row["created_at"]),
                }
            except ApiError:
                raise
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
