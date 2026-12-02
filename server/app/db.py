"""SQLite + FTS5 query layer for puzzles, openings, daily puzzle, Syzygy cache, and sync."""

from __future__ import annotations

from datetime import datetime, timezone
import hashlib
import json
import re
import secrets
import sqlite3
import threading
import chess
import chess.pgn
import httpx
import io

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


class Database:
    def __init__(self, db_path: str, lichess_daily_url: str) -> None:
        self._db_path = db_path
        self._lichess_daily_url = lichess_daily_url
        self._sync_lock = threading.Lock()
        self._has_popular_openings = False
        self._ensure_schema_exists()

    def connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self._db_path, timeout=15.0, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA busy_timeout=10000")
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
                CREATE TABLE IF NOT EXISTS syzygy_cache (
                    fen_key TEXT PRIMARY KEY,
                    response_json TEXT NOT NULL,
                    cached_at TEXT NOT NULL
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
                """
            )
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

    def counts(self) -> dict[str, int]:
        conn = self.connect()
        try:
            puz = conn.execute("SELECT COUNT(*) FROM puzzles").fetchone()[0]
            op = conn.execute("SELECT COUNT(*) FROM openings").fetchone()[0]
            syz = conn.execute("SELECT COUNT(*) FROM syzygy_cache").fetchone()[0]
            return {"puzzles_count": int(puz), "openings_count": int(op), "syzygy_cached_count": int(syz)}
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
        today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT puzzle_json, source FROM daily_puzzles WHERE date_utc = ?",
                (today,),
            ).fetchone()
            if row is not None:
                puz = PuzzleItem(**json.loads(row["puzzle_json"]))
                puz = puz.model_copy(update={"themes": sanitize_puzzle_themes(puz.themes)})
                src = "lichess" if row["source"] == "lichess" else "local_fallback"
                return DailyPuzzleResponse(date_utc=today, puzzle=puz, source=src)
        finally:
            conn.close()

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
                        # Verify solution legality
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
            conn = self.connect()
            try:
                cnt = int(conn.execute("SELECT COUNT(*) FROM puzzles WHERE rating BETWEEN 1100 AND 1900").fetchone()[0])
                if cnt <= 0:
                    raise ApiError(503, "UPSTREAM_ERROR", "No puzzles available for daily puzzle.")
                digest = int(hashlib.sha256(today.encode("utf-8")).hexdigest()[:8], 16)
                off = digest % cnt
                r = conn.execute(
                    "SELECT id, fen, rating, moves_uci, themes, source FROM puzzles WHERE rating BETWEEN 1100 AND 1900 LIMIT 1 OFFSET ?",
                    (off,),
                ).fetchone()
                fetched_puzzle = PuzzleItem(
                    id=str(r["id"]),
                    fen=str(r["fen"]),
                    rating=int(r["rating"]),
                    moves_uci=str(r["moves_uci"]).split(),
                    themes=sanitize_puzzle_themes(str(r["themes"]).split()),
                    source=str(r["source"]),
                )
            finally:
                conn.close()

        conn = self.connect()
        try:
            conn.execute(
                "INSERT OR REPLACE INTO daily_puzzles (date_utc, puzzle_json, source, fetched_at) VALUES (?, ?, ?, ?)",
                (
                    today,
                    fetched_puzzle.model_dump_json(),
                    src_label,
                    datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                ),
            )
            conn.commit()
        finally:
            conn.close()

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
        conn = self.connect()
        try:
            conn.execute(
                "INSERT OR REPLACE INTO syzygy_cache (fen_key, response_json, cached_at) VALUES (?, ?, ?)",
                (fen_key, response_json, cached_at),
            )
            conn.commit()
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
                conn.commit()
                return new_ts, merged_state, conflicts
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def _now_utc_iso(self) -> str:
        return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    def _hash_token(self, raw_token: str) -> str:
        return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()

    def provision_guest(
        self,
        *,
        device_id: str,
        client_app: str,
        platform: str,
    ) -> tuple[dict[str, str | None], str]:
        now = self._now_utc_iso()
        clean_dev = device_id.strip()
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    """
                    SELECT user_id, account_type, email, display_name, created_at
                    FROM users
                    WHERE device_id = ? AND account_type = 'guest'
                    LIMIT 1
                    """,
                    (clean_dev,),
                ).fetchone()
                if row is not None:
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
                    conn.execute(
                        """
                        INSERT INTO users (
                            user_id, account_type, email, display_name,
                            password_hash, recovery_code_hash, device_id, client_app,
                            created_at, updated_at
                        ) VALUES (?, 'guest', NULL, NULL, NULL, NULL, ?, ?, ?, ?)
                        """,
                        (user_id, clean_dev, client_app, now, now),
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
                        created_at, last_used_at, revoked_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL)
                    """,
                    (tok_hash, user_id, clean_dev, client_app, platform, now, now),
                )
                conn.commit()
                return user, raw_token
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def lookup_session_user(self, raw_token: str) -> dict[str, str | None] | None:
        tok_hash = self._hash_token(raw_token)
        conn = self.connect()
        try:
            row = conn.execute(
                """
                SELECT u.user_id, u.account_type, u.email, u.display_name, u.created_at
                FROM auth_sessions s
                JOIN users u ON u.user_id = s.user_id
                WHERE s.token_hash = ? AND s.revoked_at IS NULL
                LIMIT 1
                """,
                (tok_hash,),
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
        now = self._now_utc_iso()
        clean_name = (display_name or "").strip() or None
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
                        created_at, updated_at
                    ) VALUES (?, 'registered', ?, ?, ?, ?, ?, ?, ?, ?)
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
                        created_at, last_used_at, revoked_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL)
                    """,
                    (tok_hash, user_id, device_id, client_app, platform, now, now),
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
        raw_token = f"{prefix}{secrets.token_hex(24)}"
        tok_hash = self._hash_token(raw_token)
        with self._sync_lock:
            conn = self.connect()
            try:
                conn.execute(
                    """
                    INSERT INTO auth_sessions (
                        token_hash, user_id, device_id, client_app, platform,
                        created_at, last_used_at, revoked_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL)
                    """,
                    (tok_hash, user_id, device_id, client_app, platform, now, now),
                )
                conn.commit()
                return raw_token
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
                conn.commit()
                return cur_ts, cur_state
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
