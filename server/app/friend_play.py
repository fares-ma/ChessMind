"""Friends play: "beat my boss result" challenges and puzzles sent between friends.

Both features only work between accepted friends.  Results are compared from
data the server can check:

* Boss challenges compare each player's *best record* on the stage (stars
  won = easy/medium/hard victories, fewest moves in a win).  A record comes
  from the player's own report (the app sends its local boss progress) and
  from the synced ``boss_progress`` state; the better of the two counts, so a
  record can only improve.
* A shared puzzle is validated with python-chess (legal FEN, every move of
  the line legal) before it is stored, and only the recipient can report the
  single result of their attempt.
"""

from __future__ import annotations

import json
import secrets
import sqlite3

import chess

from .models import ApiError

BOSS_STAGE_IDS: tuple[str, ...] = ("hex_king", "alien_pawn", "arcane_boss", "alien_ufo", "the_wall")
MAX_OPEN_BOSS_CHALLENGES = 30
MAX_PENDING_PUZZLE_SHARES = 30
LIST_LIMIT = 40

FRIEND_PLAY_SCHEMA = """
CREATE TABLE IF NOT EXISTS friend_boss_challenges (
    challenge_id TEXT PRIMARY KEY,
    from_user_id TEXT NOT NULL,
    to_user_id TEXT NOT NULL,
    stage_id TEXT NOT NULL,
    created_at TEXT NOT NULL,
    from_stars INTEGER NOT NULL DEFAULT 0,
    from_best_turns INTEGER NOT NULL DEFAULT 0,
    to_stars INTEGER NOT NULL DEFAULT 0,
    to_best_turns INTEGER NOT NULL DEFAULT 0,
    to_reported_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_fbc_from ON friend_boss_challenges(from_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_fbc_to ON friend_boss_challenges(to_user_id, created_at DESC);
CREATE TABLE IF NOT EXISTS friend_puzzle_shares (
    share_id TEXT PRIMARY KEY,
    from_user_id TEXT NOT NULL,
    to_user_id TEXT NOT NULL,
    puzzle_id TEXT NOT NULL,
    fen TEXT NOT NULL,
    moves_uci_json TEXT NOT NULL,
    rating INTEGER NOT NULL DEFAULT 0,
    themes_json TEXT NOT NULL DEFAULT '[]',
    created_at TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    wrong_moves INTEGER NOT NULL DEFAULT 0,
    revealed INTEGER NOT NULL DEFAULT 0,
    time_ms INTEGER NOT NULL DEFAULT 0,
    finished_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_fps_to ON friend_puzzle_shares(to_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_fps_from ON friend_puzzle_shares(from_user_id, created_at DESC);
"""

FRIEND_PLAY_TABLES: tuple[tuple[str, str], ...] = (
    ("friend_boss_challenges", "from_user_id"),
    ("friend_boss_challenges", "to_user_id"),
    ("friend_puzzle_shares", "from_user_id"),
    ("friend_puzzle_shares", "to_user_id"),
)


def validate_puzzle_line(fen: str, moves_uci: list[str]) -> None:
    """Raise ApiError(422) unless [fen] is legal and every move of the line is legal in order."""
    cleaned = fen.strip()
    if len(cleaned.split()) != 6:
        raise ApiError(422, "INVALID_FEN", "Invalid FEN: must contain 6 space-separated fields.")
    try:
        board = chess.Board(cleaned)
    except Exception as exc:  # pragma: no cover - python-chess message varies
        raise ApiError(422, "INVALID_FEN", f"Invalid FEN: {exc}") from exc
    if not board.is_valid():
        raise ApiError(422, "INVALID_FEN", "Invalid FEN: illegal position.")
    if len(moves_uci) < 2:
        raise ApiError(422, "VALIDATION_ERROR", "A puzzle needs at least two moves.")
    for raw in moves_uci:
        try:
            move = chess.Move.from_uci(raw.strip().lower())
        except ValueError as exc:
            raise ApiError(422, "VALIDATION_ERROR", f"Invalid move: {raw!r}.") from exc
        if move not in board.legal_moves:
            raise ApiError(422, "VALIDATION_ERROR", f"Illegal move in puzzle line: {raw!r}.")
        board.push(move)


def _better_record(a: tuple[int, int], b: tuple[int, int]) -> tuple[int, int]:
    """Merges two best records (stars, best_turns): most stars, fewest moves (0 = no win yet)."""
    stars = max(a[0], b[0])
    turns = [t for t in (a[1], b[1]) if t > 0]
    return stars, (min(turns) if turns else 0)


def compare_records(me: tuple[int, int], friend: tuple[int, int]) -> str:
    """'me' | 'friend' | 'tied' | 'none' (nobody has won the stage yet)."""
    if me[0] == 0 and friend[0] == 0:
        return "none"
    if me[0] != friend[0]:
        return "me" if me[0] > friend[0] else "friend"
    if me[1] > 0 and friend[1] > 0 and me[1] != friend[1]:
        return "me" if me[1] < friend[1] else "friend"
    return "tied"


class FriendPlayMixin:
    """Mixed into :class:`app.db.Database` (uses ``connect``, ``_sync_lock``...)."""

    # Provided by Database.
    _sync_lock: object

    def connect(self) -> sqlite3.Connection:  # pragma: no cover - overridden
        raise NotImplementedError

    def _now_utc_iso(self) -> str:  # pragma: no cover - overridden
        raise NotImplementedError

    def _display_name_for_row(self, user_id: str, display_name: str | None) -> str:  # pragma: no cover
        raise NotImplementedError

    # --- shared helpers ---

    @staticmethod
    def _require_friends_conn(conn: sqlite3.Connection, a: str, b: str) -> None:
        if a == b:
            raise ApiError(400, "VALIDATION_ERROR", "Pick a friend, not yourself.")
        row = conn.execute(
            """
            SELECT 1 FROM friendships
            WHERE status = 'accepted'
              AND ((requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?))
            LIMIT 1
            """,
            (a, b, b, a),
        ).fetchone()
        if row is None:
            raise ApiError(403, "NOT_FRIENDS", "This is only available between friends.")

    def _names_conn(self, conn: sqlite3.Connection, ids: set[str]) -> dict[str, str]:
        if not ids:
            return {}
        marks = ",".join("?" for _ in ids)
        rows = conn.execute(
            f"SELECT user_id, display_name FROM users WHERE user_id IN ({marks})", tuple(ids)
        ).fetchall()
        found = {str(r["user_id"]): self._display_name_for_row(str(r["user_id"]), r["display_name"]) for r in rows}
        return {uid: found.get(uid) or self._display_name_for_row(uid, None) for uid in ids}

    @staticmethod
    def _synced_boss_record_conn(conn: sqlite3.Connection, user_id: str, stage_id: str) -> tuple[int, int]:
        row = conn.execute("SELECT state_json FROM sync_states WHERE user_id = ?", (user_id,)).fetchone()
        if row is None:
            return 0, 0
        try:
            state = json.loads(row["state_json"])
        except Exception:
            return 0, 0
        prog = state.get("boss_progress") if isinstance(state, dict) else None
        entry = prog.get(stage_id) if isinstance(prog, dict) else None
        if not isinstance(entry, dict):
            return 0, 0

        def _flag(*keys: str) -> bool:
            return any(entry.get(k) is True for k in keys)

        stars = sum(
            1
            for won in (
                _flag("easy_won", "easyWon"),
                _flag("medium_won", "mediumWon"),
                _flag("hard_won", "hardWon"),
            )
            if won
        )
        raw_turns = entry.get("best_turns", entry.get("bestTurns", 0))
        turns = int(raw_turns) if isinstance(raw_turns, (int, float)) and 0 < raw_turns < 1000 else 0
        return stars, (turns if stars > 0 else 0)

    # --- boss challenges ---

    def _boss_challenge_view(
        self, conn: sqlite3.Connection, row: sqlite3.Row, viewer: str, names: dict[str, str]
    ) -> dict[str, object]:
        from_id, to_id, stage = str(row["from_user_id"]), str(row["to_user_id"]), str(row["stage_id"])
        sent = from_id == viewer
        friend_id = to_id if sent else from_id
        from_rec = _better_record(
            (int(row["from_stars"]), int(row["from_best_turns"])),
            self._synced_boss_record_conn(conn, from_id, stage),
        )
        to_rec = _better_record(
            (int(row["to_stars"]), int(row["to_best_turns"])),
            self._synced_boss_record_conn(conn, to_id, stage),
        )
        mine, theirs = (from_rec, to_rec) if sent else (to_rec, from_rec)
        return {
            "challenge_id": str(row["challenge_id"]),
            "stage_id": stage,
            "direction": "sent" if sent else "received",
            "friend_user_id": friend_id,
            "friend_name": names.get(friend_id, friend_id),
            "created_at": str(row["created_at"]),
            # The recipient has answered once they have a win on the stage.
            "answered": to_rec[0] > 0,
            "me": {"stars": mine[0], "best_turns": mine[1]},
            "friend": {"stars": theirs[0], "best_turns": theirs[1]},
            "leader": compare_records(mine, theirs),
        }

    def create_boss_challenge(
        self, user_id: str, *, to_user_id: str, stage_id: str, stars: int, best_turns: int
    ) -> dict[str, object]:
        if stage_id not in BOSS_STAGE_IDS:
            raise ApiError(422, "VALIDATION_ERROR", "Unknown boss stage.")
        now = self._now_utc_iso()
        with self._sync_lock:  # type: ignore[attr-defined]
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                self._require_friends_conn(conn, user_id, to_user_id)
                existing = conn.execute(
                    """
                    SELECT challenge_id FROM friend_boss_challenges
                    WHERE from_user_id = ? AND to_user_id = ? AND stage_id = ?
                    """,
                    (user_id, to_user_id, stage_id),
                ).fetchone()
                clean_turns = best_turns if stars > 0 else 0
                if existing is not None:
                    challenge_id = str(existing["challenge_id"])
                    conn.execute(
                        """
                        UPDATE friend_boss_challenges
                        SET from_stars = MAX(from_stars, ?),
                            from_best_turns = CASE
                                WHEN ? > 0 AND (from_best_turns = 0 OR ? < from_best_turns) THEN ?
                                ELSE from_best_turns END
                        WHERE challenge_id = ?
                        """,
                        (stars, clean_turns, clean_turns, clean_turns, challenge_id),
                    )
                else:
                    open_count = conn.execute(
                        "SELECT COUNT(*) AS c FROM friend_boss_challenges WHERE from_user_id = ?",
                        (user_id,),
                    ).fetchone()
                    if open_count is not None and int(open_count["c"]) >= MAX_OPEN_BOSS_CHALLENGES:
                        raise ApiError(409, "TOO_MANY_CHALLENGES", "Too many boss challenges; remove an old one first.")
                    challenge_id = f"bch_{secrets.token_hex(8)}"
                    conn.execute(
                        """
                        INSERT INTO friend_boss_challenges
                            (challenge_id, from_user_id, to_user_id, stage_id, created_at, from_stars, from_best_turns)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """,
                        (challenge_id, user_id, to_user_id, stage_id, now, stars, clean_turns),
                    )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
        return self.get_boss_challenge(user_id, challenge_id)

    def get_boss_challenge(self, user_id: str, challenge_id: str) -> dict[str, object]:
        conn = self.connect()
        try:
            row = conn.execute(
                "SELECT * FROM friend_boss_challenges WHERE challenge_id = ?", (challenge_id,)
            ).fetchone()
            if row is None or user_id not in (str(row["from_user_id"]), str(row["to_user_id"])):
                raise ApiError(404, "NOT_FOUND", "Challenge not found.")
            names = self._names_conn(conn, {str(row["from_user_id"]), str(row["to_user_id"])})
            return self._boss_challenge_view(conn, row, user_id, names)
        finally:
            conn.close()

    def list_boss_challenges(self, user_id: str, friend_user_id: str | None = None) -> list[dict[str, object]]:
        conn = self.connect()
        try:
            if friend_user_id:
                rows = conn.execute(
                    """
                    SELECT * FROM friend_boss_challenges
                    WHERE (from_user_id = ? AND to_user_id = ?) OR (from_user_id = ? AND to_user_id = ?)
                    ORDER BY created_at DESC, rowid DESC LIMIT ?
                    """,
                    (user_id, friend_user_id, friend_user_id, user_id, LIST_LIMIT),
                ).fetchall()
            else:
                rows = conn.execute(
                    """
                    SELECT * FROM friend_boss_challenges
                    WHERE from_user_id = ? OR to_user_id = ?
                    ORDER BY created_at DESC, rowid DESC LIMIT ?
                    """,
                    (user_id, user_id, LIST_LIMIT),
                ).fetchall()
            ids = {str(r["from_user_id"]) for r in rows} | {str(r["to_user_id"]) for r in rows}
            names = self._names_conn(conn, ids)
            return [self._boss_challenge_view(conn, r, user_id, names) for r in rows]
        finally:
            conn.close()

    def report_boss_record(self, user_id: str, *, stage_id: str, stars: int, best_turns: int) -> dict[str, int]:
        """Stores the caller's best record on [stage_id] in every challenge they take part in.

        Records only improve (most stars, fewest moves in a win)."""
        if stage_id not in BOSS_STAGE_IDS:
            raise ApiError(422, "VALIDATION_ERROR", "Unknown boss stage.")
        turns = best_turns if stars > 0 else 0
        now = self._now_utc_iso()
        with self._sync_lock:  # type: ignore[attr-defined]
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                cur_from = conn.execute(
                    """
                    UPDATE friend_boss_challenges
                    SET from_stars = MAX(from_stars, ?),
                        from_best_turns = CASE
                            WHEN ? > 0 AND (from_best_turns = 0 OR ? < from_best_turns) THEN ?
                            ELSE from_best_turns END
                    WHERE from_user_id = ? AND stage_id = ?
                    """,
                    (stars, turns, turns, turns, user_id, stage_id),
                )
                cur_to = conn.execute(
                    """
                    UPDATE friend_boss_challenges
                    SET to_stars = MAX(to_stars, ?),
                        to_best_turns = CASE
                            WHEN ? > 0 AND (to_best_turns = 0 OR ? < to_best_turns) THEN ?
                            ELSE to_best_turns END,
                        to_reported_at = ?
                    WHERE to_user_id = ? AND stage_id = ?
                    """,
                    (stars, turns, turns, turns, now, user_id, stage_id),
                )
                conn.commit()
                return {"updated": int(cur_from.rowcount or 0) + int(cur_to.rowcount or 0)}
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

    def delete_boss_challenge(self, user_id: str, challenge_id: str) -> dict[str, object]:
        with self._sync_lock:  # type: ignore[attr-defined]
            conn = self.connect()
            try:
                cur = conn.execute(
                    """
                    DELETE FROM friend_boss_challenges
                    WHERE challenge_id = ? AND (from_user_id = ? OR to_user_id = ?)
                    """,
                    (challenge_id, user_id, user_id),
                )
                conn.commit()
                if not cur.rowcount:
                    raise ApiError(404, "NOT_FOUND", "Challenge not found.")
                return {"status": "deleted"}
            finally:
                conn.close()

    # --- puzzles sent between friends ---

    @staticmethod
    def _puzzle_share_view(row: sqlite3.Row, viewer: str, names: dict[str, str]) -> dict[str, object]:
        from_id, to_id = str(row["from_user_id"]), str(row["to_user_id"])
        sent = from_id == viewer
        friend_id = to_id if sent else from_id
        try:
            moves = [str(m) for m in json.loads(row["moves_uci_json"] or "[]")]
        except Exception:
            moves = []
        try:
            themes = [str(t) for t in json.loads(row["themes_json"] or "[]")]
        except Exception:
            themes = []
        status = str(row["status"])
        return {
            "share_id": str(row["share_id"]),
            "direction": "sent" if sent else "received",
            "friend_user_id": friend_id,
            "friend_name": names.get(friend_id, friend_id),
            "puzzle_id": str(row["puzzle_id"]),
            "fen": str(row["fen"]),
            "moves_uci": moves,
            "rating": int(row["rating"]),
            "themes": themes,
            "created_at": str(row["created_at"]),
            "status": status,
            "result": None
            if status == "pending"
            else {
                "solved": status == "solved",
                "wrong_moves": int(row["wrong_moves"]),
                "revealed": bool(row["revealed"]),
                "time_ms": int(row["time_ms"]),
                "finished_at": row["finished_at"],
            },
        }

    def create_puzzle_share(
        self,
        user_id: str,
        *,
        to_user_id: str,
        puzzle_id: str,
        fen: str,
        moves_uci: list[str],
        rating: int,
        themes: list[str],
    ) -> dict[str, object]:
        validate_puzzle_line(fen, moves_uci)
        clean_moves = [m.strip().lower() for m in moves_uci]
        clean_themes = [t.strip() for t in themes if t.strip()][:8]
        now = self._now_utc_iso()
        with self._sync_lock:  # type: ignore[attr-defined]
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                self._require_friends_conn(conn, user_id, to_user_id)
                existing = conn.execute(
                    """
                    SELECT share_id FROM friend_puzzle_shares
                    WHERE from_user_id = ? AND to_user_id = ? AND puzzle_id = ? AND status = 'pending'
                    """,
                    (user_id, to_user_id, puzzle_id),
                ).fetchone()
                if existing is not None:
                    share_id = str(existing["share_id"])
                else:
                    pending = conn.execute(
                        """
                        SELECT COUNT(*) AS c FROM friend_puzzle_shares
                        WHERE from_user_id = ? AND to_user_id = ? AND status = 'pending'
                        """,
                        (user_id, to_user_id),
                    ).fetchone()
                    if pending is not None and int(pending["c"]) >= MAX_PENDING_PUZZLE_SHARES:
                        raise ApiError(
                            409, "TOO_MANY_PUZZLES", "Your friend has too many unsolved puzzles from you already."
                        )
                    share_id = f"pzs_{secrets.token_hex(8)}"
                    conn.execute(
                        """
                        INSERT INTO friend_puzzle_shares
                            (share_id, from_user_id, to_user_id, puzzle_id, fen, moves_uci_json, rating,
                             themes_json, created_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            share_id,
                            user_id,
                            to_user_id,
                            puzzle_id,
                            fen.strip(),
                            json.dumps(clean_moves),
                            rating,
                            json.dumps(clean_themes, ensure_ascii=False),
                            now,
                        ),
                    )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
        return self._get_puzzle_share(user_id, share_id)

    def _get_puzzle_share(self, user_id: str, share_id: str) -> dict[str, object]:
        conn = self.connect()
        try:
            row = conn.execute("SELECT * FROM friend_puzzle_shares WHERE share_id = ?", (share_id,)).fetchone()
            if row is None or user_id not in (str(row["from_user_id"]), str(row["to_user_id"])):
                raise ApiError(404, "NOT_FOUND", "Puzzle not found.")
            names = self._names_conn(conn, {str(row["from_user_id"]), str(row["to_user_id"])})
            return self._puzzle_share_view(row, user_id, names)
        finally:
            conn.close()

    def list_puzzle_shares(self, user_id: str) -> dict[str, list[dict[str, object]]]:
        conn = self.connect()
        try:
            received = conn.execute(
                """
                SELECT * FROM friend_puzzle_shares WHERE to_user_id = ?
                ORDER BY (status = 'pending') DESC, created_at DESC, rowid DESC LIMIT ?
                """,
                (user_id, LIST_LIMIT),
            ).fetchall()
            sent = conn.execute(
                """
                SELECT * FROM friend_puzzle_shares WHERE from_user_id = ?
                ORDER BY created_at DESC, rowid DESC LIMIT ?
                """,
                (user_id, LIST_LIMIT),
            ).fetchall()
            ids = {str(r["from_user_id"]) for r in [*received, *sent]} | {
                str(r["to_user_id"]) for r in [*received, *sent]
            }
            names = self._names_conn(conn, ids)
            return {
                "received": [self._puzzle_share_view(r, user_id, names) for r in received],
                "sent": [self._puzzle_share_view(r, user_id, names) for r in sent],
            }
        finally:
            conn.close()

    def finish_puzzle_share(
        self, user_id: str, share_id: str, *, solved: bool, wrong_moves: int, revealed: bool, time_ms: int
    ) -> dict[str, object]:
        now = self._now_utc_iso()
        with self._sync_lock:  # type: ignore[attr-defined]
            conn = self.connect()
            try:
                conn.execute("BEGIN IMMEDIATE")
                row = conn.execute(
                    "SELECT to_user_id, status FROM friend_puzzle_shares WHERE share_id = ?", (share_id,)
                ).fetchone()
                if row is None or str(row["to_user_id"]) != user_id:
                    raise ApiError(404, "NOT_FOUND", "Puzzle not found.")
                if str(row["status"]) != "pending":
                    raise ApiError(409, "ALREADY_FINISHED", "This puzzle already has a result.")
                # A revealed solution never counts as solved.
                status = "solved" if solved and not revealed else "failed"
                conn.execute(
                    """
                    UPDATE friend_puzzle_shares
                    SET status = ?, wrong_moves = ?, revealed = ?, time_ms = ?, finished_at = ?
                    WHERE share_id = ?
                    """,
                    (status, wrong_moves, 1 if revealed else 0, time_ms, now, share_id),
                )
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()
        return self._get_puzzle_share(user_id, share_id)
