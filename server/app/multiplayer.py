"""Authoritative real-time multiplayer room, matchmaking, live lobby presence, challenges, clock & WebSocket hub."""

from __future__ import annotations

import asyncio
from dataclasses import dataclass, field
from datetime import datetime, timezone
import json
import secrets
import time
import uuid

import chess
import chess.pgn
from fastapi import WebSocket

from .db import Database
from .models import ApiError


ROOM_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
CHALLENGE_TTL_SEC = 60.0
DISCONNECT_GRACE_SEC = 45.0
FINISHED_GAME_TTL_SEC = 600.0
MOVE1_ABORT_SEC = 45.0
WAITING_ROOM_TTL_SEC = 900.0
QUEUE_TTL_SEC = 120.0
MAX_OUTGOING_CHALLENGES = 3
MAX_WAITING_ROOMS_PER_USER = 3
WS_SEND_TIMEOUT_SEC = 2.0
MAX_LOBBY_SOCKETS_PER_USER = 4
MAX_GAME_SOCKETS_PER_USER = 4


@dataclass
class OnlinePlayer:
    user_id: str
    display_name: str
    elo: int
    status: str = "online"  # "online" | "queueing" | "playing"
    connected_at_mono: float = field(default_factory=time.monotonic)

    def to_dict(self) -> dict[str, object]:
        return {
            "user_id": self.user_id,
            "display_name": self.display_name,
            "elo": self.elo,
            "status": self.status,
        }


@dataclass
class LiveChallenge:
    challenge_id: str
    from_user_id: str
    from_name: str
    from_elo: int
    to_user_id: str
    to_name: str
    time_control_ms: int
    increment_ms: int
    preferred_side: str = "random"
    variant: str = "standard"
    chess960_pos: int | None = None
    created_at_mono: float = field(default_factory=time.monotonic)

    def to_dict(self) -> dict[str, object]:
        return {
            "challenge_id": self.challenge_id,
            "from_user_id": self.from_user_id,
            "from_name": self.from_name,
            "from_elo": self.from_elo,
            "to_user_id": self.to_user_id,
            "to_name": self.to_name,
            "time_control_ms": self.time_control_ms,
            "increment_ms": self.increment_ms,
            "preferred_side": self.preferred_side,
            "variant": self.variant,
            "chess960_pos": self.chess960_pos,
        }


def _create_initial_board(variant: str, chess960_pos: int | None) -> tuple[chess.Board, str, int | None, str]:
    norm_var = "chess960" if str(variant).strip().lower() == "chess960" else "standard"
    if norm_var == "chess960":
        sp = int(chess960_pos) % 960 if chess960_pos is not None else secrets.randbelow(960)
        b = chess.Board.from_chess960_pos(sp)
        return b, "chess960", sp, b.fen()
    b = chess.Board()
    return b, "standard", None, b.fen()


def _resolve_move(board: chess.Board, uci: str) -> chess.Move | None:
    try:
        mv = chess.Move.from_uci(uci)
    except ValueError:
        return None
    if mv in board.legal_moves:
        return mv
    if len(uci) == 4:
        piece = board.piece_at(mv.from_square)
        if piece is not None and piece.piece_type == chess.KING:
            from_rank = chess.square_rank(mv.from_square)
            to_rank = chess.square_rank(mv.to_square)
            expected_rank = 0 if piece.color == chess.WHITE else 7
            if from_rank == expected_rank and to_rank == expected_rank:
                target = board.piece_at(mv.to_square)
                # Flutter dartchess normalizeMove() emits king-onto-rook UCI (e.g. e1h1)
                # even in standard chess; map same-rank own-rook targets to legal castling.
                if target is not None and target.color == piece.color and target.piece_type == chess.ROOK:
                    want_kingside = chess.square_file(mv.to_square) > chess.square_file(mv.from_square)
                    for legal in board.legal_moves:
                        if board.is_castling(legal) and board.is_kingside_castling(legal) == want_kingside:
                            return legal
                if board.chess960:
                    to_file = chess.square_file(mv.to_square)
                    if to_file in (2, 6):
                        want_kingside = to_file == 6
                        for legal in board.legal_moves:
                            if board.is_castling(legal) and board.is_kingside_castling(legal) == want_kingside:
                                return legal
    return None


@dataclass
class LiveGame:
    game_id: str
    room_code: str | None
    status: str  # "waiting" | "playing" | "finished" | "aborted"
    white_user_id: str | None
    black_user_id: str | None
    white_name: str
    black_name: str
    white_elo: int
    black_elo: int
    time_control_ms: int
    increment_ms: int
    white_ms: int
    black_ms: int
    preferred_side: str = "random"
    variant: str = "standard"
    chess960_pos: int | None = None
    initial_fen: str = chess.STARTING_FEN
    turn_started_mono: float | None = None
    finished_at_mono: float | None = None
    board: chess.Board = field(default_factory=chess.Board)
    moves_uci: list[str] = field(default_factory=list)
    moves_san: list[str] = field(default_factory=list)
    result: str = "*"
    termination: str | None = None
    draw_offer_by: str | None = None
    rematch_offer_by: str | None = None
    rematch_game_id: str | None = None
    created_at_mono: float = field(default_factory=time.monotonic)
    created_at: str = field(default_factory=lambda: datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    elo_delta_white: int | None = None
    elo_delta_black: int | None = None

    def side_for_user(self, user_id: str | None) -> str | None:
        if not user_id:
            return None
        if self.white_user_id == user_id:
            return "white"
        if self.black_user_id == user_id:
            return "black"
        return None

    def current_clocks_ms(self, now_mono: float | None = None) -> tuple[int, int]:
        w, b = self.white_ms, self.black_ms
        if self.status == "playing" and self.turn_started_mono is not None and len(self.moves_uci) >= 2:
            cur = time.monotonic() if now_mono is None else now_mono
            elapsed = max(0, int((cur - self.turn_started_mono) * 1000))
            if self.board.turn == chess.WHITE:
                w = max(0, w - elapsed)
            else:
                b = max(0, b - elapsed)
        return w, b

    def build_pgn(self) -> str:
        pgn_game = chess.pgn.Game()
        pgn_game.headers["Event"] = "ChessMind Live"
        pgn_game.headers["White"] = self.white_name
        pgn_game.headers["Black"] = self.black_name
        pgn_game.headers["WhiteElo"] = str(self.white_elo)
        pgn_game.headers["BlackElo"] = str(self.black_elo)
        pgn_game.headers["Result"] = self.result
        is960 = self.variant == "chess960"
        temp_board = chess.Board(self.initial_fen, chess960=is960)
        if is960:
            pgn_game.headers["Variant"] = "Chess960"
            pgn_game.setup(temp_board)
        node: chess.pgn.GameNode = pgn_game
        for uci in self.moves_uci:
            mv = _resolve_move(temp_board, uci)
            if mv is None:
                break
            node = node.add_variation(mv)
            temp_board.push(mv)
        exporter = chess.pgn.StringExporter(headers=True, variations=False, comments=False)
        return pgn_game.accept(exporter)

    def to_dict(self, viewer_user_id: str | None = None) -> dict[str, object]:
        w_ms, b_ms = self.current_clocks_ms()
        return {
            "game_id": self.game_id,
            "room_code": self.room_code,
            "status": self.status,
            "white_user_id": self.white_user_id,
            "black_user_id": self.black_user_id,
            "white_name": self.white_name,
            "black_name": self.black_name,
            "white_elo": self.white_elo,
            "black_elo": self.black_elo,
            "elo_delta_white": self.elo_delta_white,
            "elo_delta_black": self.elo_delta_black,
            "time_control_ms": self.time_control_ms,
            "increment_ms": self.increment_ms,
            "white_ms": w_ms,
            "black_ms": b_ms,
            "fen": self.board.fen(),
            "initial_fen": self.initial_fen,
            "variant": self.variant,
            "chess960_pos": self.chess960_pos,
            "turn": "w" if self.board.turn == chess.WHITE else "b",
            "moves_uci": list(self.moves_uci),
            "moves_san": list(self.moves_san),
            "pgn": self.build_pgn(),
            "result": self.result,
            "termination": self.termination,
            "draw_offer_by": self.draw_offer_by,
            "rematch_offer_by": self.rematch_offer_by,
            "rematch_game_id": self.rematch_game_id,
            "my_side": self.side_for_user(viewer_user_id),
            "server_time_ms": int(time.time() * 1000),
        }


class MultiplayerHub:
    def __init__(self, db: Database) -> None:
        self._db = db
        self._lock = asyncio.Lock()
        self._games: dict[str, LiveGame] = {}
        self._room_codes: dict[str, str] = {}
        self._queue: dict[tuple[int, int, str], list[dict[str, object]]] = {}
        self._matched_by_user: dict[str, str] = {}
        self._sockets: dict[str, dict[WebSocket, str | None]] = {}
        self._lobby_sockets: dict[str, dict[WebSocket, None]] = {}
        self._online_users: dict[str, OnlinePlayer] = {}
        self._challenges: dict[str, LiveChallenge] = {}
        self._disconnect_grace_until: dict[tuple[str, str], float] = {}
        self._watchdog_task: asyncio.Task[None] | None = None

    @property
    def active_games_count(self) -> int:
        return sum(1 for g in self._games.values() if g.status in ("waiting", "playing"))

    def start_watchdog(self) -> None:
        if self._watchdog_task is None or self._watchdog_task.done():
            self._watchdog_task = asyncio.create_task(self._watchdog_loop())

    async def stop_watchdog(self) -> None:
        task = self._watchdog_task
        self._watchdog_task = None
        if task is not None and not task.done():
            task.cancel()
            try:
                await task
            except asyncio.CancelledError:
                pass

    async def _watchdog_loop(self) -> None:
        while True:
            try:
                await asyncio.sleep(1.0)
                await self.run_watchdog_tick()
            except asyncio.CancelledError:
                raise
            except Exception:
                pass

    @staticmethod
    async def _safe_send_text(ws: WebSocket, payload: str) -> bool:
        try:
            await asyncio.wait_for(ws.send_text(payload), timeout=WS_SEND_TIMEOUT_SEC)
            return True
        except Exception:
            return False

    @staticmethod
    async def _safe_close_ws(ws: WebSocket, code: int = 1000) -> None:
        try:
            await asyncio.wait_for(ws.close(code=code), timeout=WS_SEND_TIMEOUT_SEC)
        except Exception:
            pass

    async def run_watchdog_tick(self, now_mono: float | None = None) -> None:
        now = time.monotonic() if now_mono is None else now_mono
        games_to_broadcast: list[LiveGame] = []
        finalized_jobs: list[tuple[LiveGame, dict[str, object]]] = []
        expired_challenges: list[LiveChallenge] = []
        expired_room_sockets: list[tuple[str, WebSocket]] = []
        status_changed = False

        async with self._lock:
            for q_key in list(self._queue.keys()):
                fresh = [
                    entry
                    for entry in self._queue[q_key]
                    if (now - float(entry.get("queued_at_mono", now))) < QUEUE_TTL_SEC
                ]
                if len(fresh) != len(self._queue[q_key]):
                    status_changed = True
                if fresh:
                    self._queue[q_key] = fresh
                else:
                    self._queue.pop(q_key, None)

            for gid, game in list(self._games.items()):
                if game.status == "waiting":
                    if (now - game.created_at_mono) >= WAITING_ROOM_TTL_SEC:
                        self._games.pop(gid, None)
                        dropped = self._sockets.pop(gid, None)
                        if dropped:
                            for ws in dropped.keys():
                                expired_room_sockets.append((gid, ws))
                        if game.room_code:
                            self._room_codes.pop(game.room_code, None)
                    continue
                if game.status == "playing":
                    if (
                        len(game.moves_uci) < 2
                        and game.turn_started_mono is not None
                        and (now - game.turn_started_mono) >= MOVE1_ABORT_SEC
                    ):
                        w_ms, b_ms = game.current_clocks_ms(now)
                        game.white_ms, game.black_ms = w_ms, b_ms
                        game.status = "aborted"
                        game.result = "*"
                        game.termination = "aborted"
                        game.draw_offer_by = None
                        job = self._prepare_finalize_locked(game)
                        if job is not None:
                            finalized_jobs.append((game, job))
                        games_to_broadcast.append(game)
                        status_changed = True
                        continue

                    w_ms, b_ms = game.current_clocks_ms(now)
                    if len(game.moves_uci) >= 2 and (w_ms <= 0 or b_ms <= 0):
                        game.white_ms, game.black_ms = w_ms, b_ms
                        game.status = "finished"
                        winner_color = chess.BLACK if w_ms <= 0 else chess.WHITE
                        if game.board.has_insufficient_material(winner_color):
                            game.result = "1/2-1/2"
                            game.termination = "insufficient_material"
                        else:
                            game.result = "0-1" if w_ms <= 0 else "1-0"
                            game.termination = "timeout"
                        game.draw_offer_by = None
                        job = self._prepare_finalize_locked(game)
                        if job is not None:
                            finalized_jobs.append((game, job))
                        games_to_broadcast.append(game)
                        status_changed = True
                        continue

                    expired_graces: list[tuple[float, str]] = []
                    for uid_opt in (game.white_user_id, game.black_user_id):
                        if not uid_opt:
                            continue
                        deadline = self._disconnect_grace_until.get((gid, uid_opt))
                        if deadline is not None and now >= deadline:
                            expired_graces.append((deadline, uid_opt))
                    if expired_graces:
                        expired_graces.sort(key=lambda item: item[0])
                        for _, uid_opt in expired_graces:
                            self._disconnect_grace_until.pop((gid, uid_opt), None)
                        game.white_ms, game.black_ms = w_ms, b_ms
                        game.status = "finished"
                        game.termination = "abandoned"
                        game.draw_offer_by = None
                        if len(expired_graces) == 2 and abs(expired_graces[0][0] - expired_graces[1][0]) < 1e-6:
                            game.result = "1/2-1/2"
                        else:
                            first_loser_uid = expired_graces[0][1]
                            loser_is_white = game.white_user_id == first_loser_uid
                            game.result = "0-1" if loser_is_white else "1-0"
                        job = self._prepare_finalize_locked(game)
                        if job is not None:
                            finalized_jobs.append((game, job))
                        games_to_broadcast.append(game)
                        status_changed = True
                elif game.status in ("finished", "aborted"):
                    if (
                        game.finished_at_mono is not None
                        and (now - game.finished_at_mono) > FINISHED_GAME_TTL_SEC
                    ):
                        self._games.pop(gid, None)
                        self._sockets.pop(gid, None)
                        for u_key, matched_gid in list(self._matched_by_user.items()):
                            if matched_gid == gid:
                                self._matched_by_user.pop(u_key, None)

            for cid, ch in list(self._challenges.items()):
                if (now - ch.created_at_mono) >= CHALLENGE_TTL_SEC:
                    self._challenges.pop(cid, None)
                    expired_challenges.append(ch)

            if status_changed:
                self._refresh_online_statuses_locked()

        for g_fin, job in finalized_jobs:
            await self._persist_finalized_game(g_fin, job)
        for g in games_to_broadcast:
            await self.broadcast_state(g)
        for gid, ws in expired_room_sockets:
            await self._safe_send_text(
                ws,
                json.dumps({"type": "room_expired", "game_id": gid}, ensure_ascii=False),
            )
            await self._safe_close_ws(ws, code=4000)
        for ch in expired_challenges:
            msg = {"type": "challenge_cancelled", "challenge_id": ch.challenge_id, "reason": "expired"}
            await self._send_to_user_lobby(ch.from_user_id, msg)
            await self._send_to_user_lobby(ch.to_user_id, msg)
        if status_changed:
            await self.broadcast_online_list()

    def _safe_name(self, user_id: str, display_name: str | None) -> str:
        clean = (display_name or "").strip()
        if clean:
            return clean[:48]
        return f"Player-{user_id[-4:]}" if len(user_id) >= 4 else user_id

    def _new_room_code(self) -> str:
        for _ in range(16):
            code = "".join(secrets.choice(ROOM_ALPHABET) for _ in range(6))
            if code not in self._room_codes:
                return code
        return uuid.uuid4().hex[:6].upper()

    def _remove_user_from_queues(self, user_id: str) -> None:
        for key in list(self._queue.keys()):
            bucket = [entry for entry in self._queue[key] if entry["user_id"] != user_id]
            if bucket:
                self._queue[key] = bucket
            else:
                self._queue.pop(key, None)

    def _active_game_for_user_locked(self, user_id: str, *, include_waiting: bool = False) -> LiveGame | None:
        waiting: LiveGame | None = None
        for g in self._games.values():
            if g.side_for_user(user_id) is None:
                continue
            if g.status == "playing":
                return g
            if include_waiting and g.status == "waiting" and waiting is None:
                waiting = g
        return waiting

    async def get_active_game(self, user_id: str) -> dict[str, object] | None:
        """The caller's live game (playing first, else an open waiting room) so a
        client that lost its state (page refresh, app restart) can resume it."""
        async with self._lock:
            game = self._active_game_for_user_locked(user_id, include_waiting=True)
            return game.to_dict(user_id) if game is not None else None

    async def forfeit_user(self, user_id: str) -> None:
        """Ends every live game/room of a user (account deletion): games with
        moves are resigned, the rest aborted; queue/challenges are dropped."""
        jobs: list[tuple[LiveGame, dict[str, object]]] = []
        touched: list[LiveGame] = []
        async with self._lock:
            self._remove_user_from_queues(user_id)
            self._matched_by_user.pop(user_id, None)
            for cid, ch in list(self._challenges.items()):
                if user_id in (ch.from_user_id, ch.to_user_id):
                    self._challenges.pop(cid, None)
            for gid, g in list(self._games.items()):
                side = g.side_for_user(user_id)
                if side is None or g.status not in ("waiting", "playing"):
                    continue
                w_ms, b_ms = g.current_clocks_ms()
                g.white_ms, g.black_ms = w_ms, b_ms
                if g.status == "playing" and len(g.moves_uci) >= 2:
                    g.status = "finished"
                    g.result = "0-1" if side == "white" else "1-0"
                    g.termination = "resignation"
                else:
                    g.status = "aborted"
                    g.result = "*"
                    g.termination = "aborted"
                g.draw_offer_by = None
                job = self._prepare_finalize_locked(g)
                if job is not None:
                    jobs.append((g, job))
                touched.append(g)
            self._refresh_online_statuses_locked()
        for g, job in jobs:
            await self._persist_finalized_game(g, job)
        for g in touched:
            await self.broadcast_state(g)

    def _compute_user_status_locked(self, user_id: str) -> str:
        for g in self._games.values():
            if g.status == "playing" and g.side_for_user(user_id) is not None:
                return "playing"
        for bucket in self._queue.values():
            if any(entry["user_id"] == user_id for entry in bucket):
                return "queueing"
        return "online"

    def _refresh_online_statuses_locked(self) -> None:
        for uid, player in self._online_users.items():
            player.status = self._compute_user_status_locked(uid)

    async def register_lobby_socket(
        self,
        *,
        user_id: str,
        display_name: str | None,
        ws: WebSocket,
    ) -> None:
        rat = int((await asyncio.to_thread(self._db.get_mp_rating, user_id))["rating"])
        name = self._safe_name(user_id, display_name)
        evicted: list[WebSocket] = []
        async with self._lock:
            user_socks = self._lobby_sockets.setdefault(user_id, {})
            user_socks[ws] = None
            while len(user_socks) > MAX_LOBBY_SOCKETS_PER_USER:
                oldest_ws = next(iter(user_socks))
                user_socks.pop(oldest_ws, None)
                evicted.append(oldest_ws)
            self._online_users[user_id] = OnlinePlayer(
                user_id=user_id,
                display_name=name,
                elo=rat,
                status=self._compute_user_status_locked(user_id),
            )
        for old_ws in evicted:
            await self._safe_close_ws(old_ws, code=4008)
        await self.broadcast_online_list()

    async def unregister_lobby_socket(
        self,
        user_id: str,
        ws: WebSocket,
        *,
        _broadcast: bool = True,
    ) -> bool:
        removed_user = False
        cancelled: list[LiveChallenge] = []
        async with self._lock:
            sockets = self._lobby_sockets.get(user_id)
            if sockets is not None:
                sockets.pop(ws, None)
                if not sockets:
                    self._lobby_sockets.pop(user_id, None)
                    self._online_users.pop(user_id, None)
                    self._remove_user_from_queues(user_id)
                    removed_user = True
                    for cid, ch in list(self._challenges.items()):
                        if ch.from_user_id == user_id or ch.to_user_id == user_id:
                            self._challenges.pop(cid, None)
                            cancelled.append(ch)
        for ch in cancelled:
            other = ch.to_user_id if ch.from_user_id == user_id else ch.from_user_id
            await self._send_to_user_lobby(
                other,
                {"type": "challenge_cancelled", "challenge_id": ch.challenge_id, "reason": "disconnected"},
            )
        if removed_user and _broadcast:
            await self.broadcast_online_list()
        return removed_user

    async def list_online_players(self, exclude_user_id: str | None = None) -> list[dict[str, object]]:
        async with self._lock:
            self._refresh_online_statuses_locked()
            players = [
                p.to_dict()
                for uid, p in self._online_users.items()
                if exclude_user_id is None or uid != exclude_user_id
            ]
        order = {"online": 0, "queueing": 1, "playing": 2}
        players.sort(key=lambda p: (order.get(str(p["status"]), 3), -int(p["elo"])))
        return players

    async def get_online_status_map(self) -> dict[str, str]:
        async with self._lock:
            self._refresh_online_statuses_locked()
            return {uid: p.status for uid, p in self._online_users.items()}

    async def _send_to_user_lobby(self, user_id: str, payload: dict[str, object]) -> None:
        async with self._lock:
            sockets = list(self._lobby_sockets.get(user_id, ()))
        if not sockets:
            return
        raw = json.dumps(payload, ensure_ascii=False)
        dead: list[WebSocket] = []
        for ws in sockets:
            if not await self._safe_send_text(ws, raw):
                dead.append(ws)
        for ws in dead:
            await self.unregister_lobby_socket(user_id, ws)

    async def broadcast_online_list(self) -> None:
        async with self._lock:
            self._refresh_online_statuses_locked()
            all_players = list(self._online_users.values())
            socket_items = [
                (uid, list(socks))
                for uid, socks in self._lobby_sockets.items()
            ]
        order = {"online": 0, "queueing": 1, "playing": 2}
        dead: list[tuple[str, WebSocket]] = []
        for uid, socks in socket_items:
            visible = [p.to_dict() for p in all_players if p.user_id != uid]
            visible.sort(key=lambda p: (order.get(str(p["status"]), 3), -int(p["elo"])))
            raw = json.dumps(
                {"type": "online_list", "count": len(visible), "players": visible},
                ensure_ascii=False,
            )
            for ws in socks:
                if not await self._safe_send_text(ws, raw):
                    dead.append((uid, ws))
        any_removed = False
        for uid, ws in dead:
            if await self.unregister_lobby_socket(uid, ws, _broadcast=False):
                any_removed = True
        if any_removed and self._lobby_sockets:
            await self.broadcast_online_list()

    async def handle_lobby_action(
        self,
        *,
        user_id: str,
        payload: dict[str, object],
    ) -> dict[str, object] | None:
        action = str(payload.get("type") or "").strip().lower()
        if action == "auth":
            return None
        if action == "ping":
            return {"type": "pong", "server_time_ms": int(time.time() * 1000)}
        if action == "list_online":
            players = await self.list_online_players(exclude_user_id=user_id)
            return {"type": "online_list", "count": len(players), "players": players}

        if action == "challenge":
            to_uid = str(payload.get("to_user_id") or "").strip()
            if not to_uid or to_uid == user_id:
                return {"type": "error", "code": "INVALID_TARGET", "message": "Select another online player."}
            try:
                tc_ms = int(payload.get("time_control_ms") or 300000)
                inc_ms = int(payload.get("increment_ms") or 0)
            except (ValueError, TypeError):
                return {"type": "error", "code": "VALIDATION_ERROR", "message": "Invalid time control parameters."}
            pref = str(payload.get("preferred_side") or "random").strip().lower()
            if pref not in ("random", "white", "black"):
                pref = "random"
            variant = "chess960" if str(payload.get("variant") or "standard").strip().lower() == "chess960" else "standard"
            raw_sp = payload.get("chess960_pos")
            sp: int | None = None
            if variant == "chess960" and raw_sp is not None:
                try:
                    sp = int(raw_sp) % 960
                except (ValueError, TypeError):
                    return {"type": "error", "code": "VALIDATION_ERROR", "message": "Invalid chess960_pos."}

            fallback_rat = int((await asyncio.to_thread(self._db.get_mp_rating, user_id))["rating"])
            async with self._lock:
                sender = self._online_users.get(user_id)
                target = self._online_users.get(to_uid)
                if target is None:
                    return {"type": "error", "code": "PLAYER_OFFLINE", "message": "Player is no longer online."}
                outgoing_count = sum(1 for c in self._challenges.values() if c.from_user_id == user_id)
                if outgoing_count >= MAX_OUTGOING_CHALLENGES:
                    return {
                        "type": "error",
                        "code": "TOO_MANY_CHALLENGES",
                        "message": "Maximum outgoing challenges reached.",
                    }
                if sender is None:
                    sender = OnlinePlayer(user_id=user_id, display_name=self._safe_name(user_id, None), elo=fallback_rat)
                ch = LiveChallenge(
                    challenge_id=f"ch_{uuid.uuid4().hex[:10]}",
                    from_user_id=user_id,
                    from_name=sender.display_name,
                    from_elo=sender.elo,
                    to_user_id=to_uid,
                    to_name=target.display_name,
                    time_control_ms=max(30000, min(3600000, tc_ms)),
                    increment_ms=max(0, min(60000, inc_ms)),
                    preferred_side=pref,
                    variant=variant,
                    chess960_pos=sp,
                )
                self._challenges[ch.challenge_id] = ch
                ch_dict = ch.to_dict()

            await self._send_to_user_lobby(to_uid, {"type": "challenge_received", "challenge": ch_dict})
            return {"type": "challenge_sent", "challenge": ch_dict}

        if action == "accept_challenge":
            cid = str(payload.get("challenge_id") or "").strip()
            async with self._lock:
                ch = self._challenges.get(cid)
                if ch is None or ch.to_user_id != user_id:
                    return {"type": "error", "code": "CHALLENGE_NOT_FOUND", "message": "Challenge expired or unavailable."}
                if self._compute_user_status_locked(ch.from_user_id) == "playing" or self._compute_user_status_locked(ch.to_user_id) == "playing":
                    return {"type": "error", "code": "PLAYER_BUSY", "message": "One of the players is already in an active game."}
                from_id, to_id = ch.from_user_id, ch.to_user_id

            from_rat = int((await asyncio.to_thread(self._db.get_mp_rating, from_id))["rating"])
            to_rat = int((await asyncio.to_thread(self._db.get_mp_rating, to_id))["rating"])

            cancelled_other: list[LiveChallenge] = []
            async with self._lock:
                ch = self._challenges.get(cid)
                if ch is None or ch.to_user_id != user_id:
                    return {"type": "error", "code": "CHALLENGE_NOT_FOUND", "message": "Challenge expired or unavailable."}
                if self._compute_user_status_locked(ch.from_user_id) == "playing" or self._compute_user_status_locked(ch.to_user_id) == "playing":
                    return {"type": "error", "code": "PLAYER_BUSY", "message": "One of the players is already in an active game."}
                self._challenges.pop(cid, None)
                for other_cid, other_ch in list(self._challenges.items()):
                    if (
                        other_ch.from_user_id in (ch.from_user_id, ch.to_user_id)
                        or other_ch.to_user_id in (ch.from_user_id, ch.to_user_id)
                    ):
                        self._challenges.pop(other_cid, None)
                        cancelled_other.append(other_ch)
                side = ch.preferred_side
                if side == "random":
                    side = "white" if secrets.randbelow(2) == 0 else "black"
                from_is_white = side == "white"
                board, norm_var, sp_num, init_fen = _create_initial_board(ch.variant, ch.chess960_pos)
                game_id = f"mp_{uuid.uuid4().hex[:12]}"
                game = LiveGame(
                    game_id=game_id,
                    room_code=None,
                    status="playing",
                    white_user_id=ch.from_user_id if from_is_white else ch.to_user_id,
                    black_user_id=ch.to_user_id if from_is_white else ch.from_user_id,
                    white_name=ch.from_name if from_is_white else ch.to_name,
                    black_name=ch.to_name if from_is_white else ch.from_name,
                    white_elo=from_rat if from_is_white else to_rat,
                    black_elo=to_rat if from_is_white else from_rat,
                    time_control_ms=ch.time_control_ms,
                    increment_ms=ch.increment_ms,
                    white_ms=ch.time_control_ms,
                    black_ms=ch.time_control_ms,
                    preferred_side=side,
                    variant=norm_var,
                    chess960_pos=sp_num,
                    initial_fen=init_fen,
                    board=board,
                    turn_started_mono=time.monotonic(),
                )
                self._games[game_id] = game
                self._remove_user_from_queues(ch.from_user_id)
                self._remove_user_from_queues(ch.to_user_id)
                self._refresh_online_statuses_locked()
                from_payload = {"type": "match_found", "challenge_id": cid, "game": game.to_dict(ch.from_user_id)}
                to_payload = {"type": "match_found", "challenge_id": cid, "game": game.to_dict(ch.to_user_id)}

            for oc in cancelled_other:
                msg = {"type": "challenge_cancelled", "challenge_id": oc.challenge_id, "reason": "busy"}
                await self._send_to_user_lobby(oc.from_user_id, msg)
                await self._send_to_user_lobby(oc.to_user_id, msg)
            await self._send_to_user_lobby(ch.from_user_id, from_payload)
            await self._send_to_user_lobby(ch.to_user_id, to_payload)
            await self.broadcast_online_list()
            return None

        if action in ("decline_challenge", "cancel_challenge"):
            cid = str(payload.get("challenge_id") or "").strip()
            async with self._lock:
                ch = self._challenges.get(cid)
                if ch is None:
                    return None
                if action == "decline_challenge" and ch.to_user_id != user_id:
                    return None
                if action == "cancel_challenge" and ch.from_user_id != user_id:
                    return None
                self._challenges.pop(cid, None)
            if action == "decline_challenge":
                await self._send_to_user_lobby(
                    ch.from_user_id,
                    {"type": "challenge_declined", "challenge_id": cid, "by_name": ch.to_name},
                )
                return {"type": "challenge_cancelled", "challenge_id": cid}
            await self._send_to_user_lobby(
                ch.to_user_id,
                {"type": "challenge_cancelled", "challenge_id": cid},
            )
            return {"type": "challenge_cancelled", "challenge_id": cid}

        return {"type": "error", "code": "UNKNOWN_ACTION", "message": f"Unknown lobby action: {action}"}

    async def create_room(
        self,
        *,
        user_id: str,
        display_name: str | None,
        time_control_ms: int,
        increment_ms: int,
        preferred_side: str = "random",
        variant: str = "standard",
        chess960_pos: int | None = None,
    ) -> dict[str, object]:
        rat = int((await asyncio.to_thread(self._db.get_mp_rating, user_id))["rating"])
        name = self._safe_name(user_id, display_name)
        board, norm_var, sp_num, init_fen = _create_initial_board(variant, chess960_pos)
        async with self._lock:
            busy = self._active_game_for_user_locked(user_id)
            if busy is not None:
                raise ApiError(
                    409,
                    "ALREADY_IN_GAME",
                    "Finish or resign your current game first.",
                    details={"game_id": busy.game_id},
                )
            waiting_owned = sum(
                1
                for g in self._games.values()
                if g.status == "waiting" and g.side_for_user(user_id) is not None
            )
            if waiting_owned >= MAX_WAITING_ROOMS_PER_USER:
                raise ApiError(429, "TOO_MANY_ROOMS", "Too many open waiting rooms; close or use an existing room.")
            game_id = f"mp_{uuid.uuid4().hex[:12]}"
            room_code = self._new_room_code()
            side = preferred_side
            if side == "random":
                side = "white" if secrets.randbelow(2) == 0 else "black"
            game = LiveGame(
                game_id=game_id,
                room_code=room_code,
                status="waiting",
                white_user_id=user_id if side == "white" else None,
                black_user_id=user_id if side == "black" else None,
                white_name=name if side == "white" else "Waiting...",
                black_name=name if side == "black" else "Waiting...",
                white_elo=rat if side == "white" else 1200,
                black_elo=rat if side == "black" else 1200,
                time_control_ms=time_control_ms,
                increment_ms=increment_ms,
                white_ms=time_control_ms,
                black_ms=time_control_ms,
                preferred_side=side,
                variant=norm_var,
                chess960_pos=sp_num,
                initial_fen=init_fen,
                board=board,
            )
            self._games[game_id] = game
            self._room_codes[room_code] = game_id
            return game.to_dict(user_id)

    async def join_room(
        self,
        *,
        room_code: str,
        user_id: str,
        display_name: str | None,
    ) -> dict[str, object]:
        norm_code = room_code.strip().upper()
        rat = int((await asyncio.to_thread(self._db.get_mp_rating, user_id))["rating"])
        name = self._safe_name(user_id, display_name)
        game_to_broadcast: LiveGame | None = None
        async with self._lock:
            gid = self._room_codes.get(norm_code)
            if not gid or gid not in self._games:
                raise ApiError(404, "ROOM_NOT_FOUND", "Room code not found or expired.")
            game = self._games[gid]
            if game.side_for_user(user_id) is not None:
                if game.status in ("waiting", "playing"):
                    return game.to_dict(user_id)
                raise ApiError(409, "SELF_MATCH_NOT_ALLOWED", "Cannot join your own finished room.")
            if game.status != "waiting" or (game.white_user_id and game.black_user_id):
                raise ApiError(409, "ROOM_FULL", "This room already has two players.")
            busy = self._active_game_for_user_locked(user_id)
            if busy is not None:
                raise ApiError(
                    409,
                    "ALREADY_IN_GAME",
                    "Finish or resign your current game first.",
                    details={"game_id": busy.game_id},
                )
            creator_id = game.white_user_id or game.black_user_id
            if creator_id and self._active_game_for_user_locked(creator_id) is not None:
                raise ApiError(
                    409,
                    "CREATOR_BUSY",
                    "The room host is currently in another game.",
                )

            if game.white_user_id is None:
                game.white_user_id = user_id
                game.white_name = name
                game.white_elo = rat
            else:
                game.black_user_id = user_id
                game.black_name = name
                game.black_elo = rat
            game.status = "playing"
            game.turn_started_mono = time.monotonic()
            self._refresh_online_statuses_locked()
            game_to_broadcast = game
            snap = game.to_dict(user_id)

        if game_to_broadcast is not None:
            await self.broadcast_state(game_to_broadcast)
            await self.broadcast_online_list()
        return snap

    async def enqueue(
        self,
        *,
        user_id: str,
        display_name: str | None,
        time_control_ms: int,
        increment_ms: int,
        variant: str = "standard",
    ) -> dict[str, object]:
        rat = int((await asyncio.to_thread(self._db.get_mp_rating, user_id))["rating"])
        name = self._safe_name(user_id, display_name)
        norm_var = "chess960" if str(variant).strip().lower() == "chess960" else "standard"
        key = (time_control_ms, increment_ms, norm_var)
        matched = False
        now_mono = time.monotonic()
        async with self._lock:
            busy = self._active_game_for_user_locked(user_id)
            if busy is not None:
                # Already in a live game: hand it back instead of starting a
                # second simultaneous game.
                return {
                    "status": "matched",
                    "game_id": busy.game_id,
                    "my_side": busy.side_for_user(user_id),
                    "queue_size": 0,
                    "game": busy.to_dict(user_id),
                }
            self._remove_user_from_queues(user_id)
            self._matched_by_user.pop(user_id, None)
            bucket = self._queue.setdefault(key, [])
            while bucket and (now_mono - float(bucket[0].get("queued_at_mono", now_mono))) >= QUEUE_TTL_SEC:
                bucket.pop(0)
            if bucket:
                opp = bucket.pop(0)
                if not bucket:
                    self._queue.pop(key, None)
                opp_uid = str(opp["user_id"])
                opp_name = str(opp["name"])
                opp_rat = int(opp.get("elo") or 1200)
                opp_is_white = secrets.randbelow(2) == 0
                board, g_var, sp_num, init_fen = _create_initial_board(norm_var, None)
                game_id = f"mp_{uuid.uuid4().hex[:12]}"
                game = LiveGame(
                    game_id=game_id,
                    room_code=None,
                    status="playing",
                    white_user_id=opp_uid if opp_is_white else user_id,
                    black_user_id=user_id if opp_is_white else opp_uid,
                    white_name=opp_name if opp_is_white else name,
                    black_name=name if opp_is_white else opp_name,
                    white_elo=opp_rat if opp_is_white else rat,
                    black_elo=rat if opp_is_white else opp_rat,
                    time_control_ms=time_control_ms,
                    increment_ms=increment_ms,
                    white_ms=time_control_ms,
                    black_ms=time_control_ms,
                    variant=g_var,
                    chess960_pos=sp_num,
                    initial_fen=init_fen,
                    board=board,
                    turn_started_mono=now_mono,
                )
                self._games[game_id] = game
                self._matched_by_user[opp_uid] = game_id
                self._matched_by_user[user_id] = game_id
                self._refresh_online_statuses_locked()
                matched = True
                res = {
                    "status": "matched",
                    "game_id": game_id,
                    "my_side": game.side_for_user(user_id),
                    "queue_size": 0,
                    "game": game.to_dict(user_id),
                }
            else:
                bucket.append({"user_id": user_id, "name": name, "queued_at_mono": now_mono, "elo": rat})
                self._refresh_online_statuses_locked()
                res = {
                    "status": "queued",
                    "game_id": None,
                    "my_side": None,
                    "queue_size": len(bucket),
                    "game": None,
                }
        if matched or self._lobby_sockets:
            await self.broadcast_online_list()
        return res

    async def queue_status(self, user_id: str) -> dict[str, object]:
        async with self._lock:
            gid = self._matched_by_user.get(user_id)
            if gid:
                game = self._games.get(gid)
                if game is not None and game.status in ("waiting", "playing"):
                    return {
                        "status": "matched",
                        "game_id": gid,
                        "my_side": game.side_for_user(user_id),
                        "queue_size": 0,
                        "game": game.to_dict(user_id),
                    }
                self._matched_by_user.pop(user_id, None)
            for key, bucket in self._queue.items():
                for entry in bucket:
                    if entry["user_id"] == user_id:
                        entry["queued_at_mono"] = time.monotonic()
                        return {
                            "status": "queued",
                            "game_id": None,
                            "my_side": None,
                            "queue_size": len(bucket),
                            "game": None,
                        }
            return {
                "status": "idle",
                "game_id": None,
                "my_side": None,
                "queue_size": 0,
                "game": None,
            }

    async def leave_queue(self, user_id: str) -> dict[str, object]:
        async with self._lock:
            self._remove_user_from_queues(user_id)
            self._matched_by_user.pop(user_id, None)
            self._refresh_online_statuses_locked()
        if self._lobby_sockets:
            await self.broadcast_online_list()
        return {"status": "idle"}

    def _refresh_disconnect_grace_locked(self, game_id: str, user_id: str | None) -> None:
        if not user_id:
            return
        key = (game_id, user_id)
        if key not in self._disconnect_grace_until:
            return
        game = self._games.get(game_id)
        if game is not None and game.status == "playing" and game.side_for_user(user_id):
            self._disconnect_grace_until[key] = time.monotonic() + DISCONNECT_GRACE_SEC

    async def get_game_state(self, game_id: str, viewer_user_id: str | None = None) -> dict[str, object] | None:
        async with self._lock:
            game = self._games.get(game_id)
            if game is not None:
                self._refresh_disconnect_grace_locked(game_id, viewer_user_id)
                return game.to_dict(viewer_user_id)
        db_row = await asyncio.to_thread(self._db.get_mp_game, game_id)
        if db_row is not None and viewer_user_id:
            if db_row.get("white_user_id") == viewer_user_id:
                db_row["my_side"] = "white"
            elif db_row.get("black_user_id") == viewer_user_id:
                db_row["my_side"] = "black"
            else:
                db_row["my_side"] = None
        return db_row

    async def register_socket(self, game_id: str, ws: WebSocket, user_id: str | None = None) -> bool:
        evicted: list[WebSocket] = []
        was_disconnected = False
        async with self._lock:
            game_socks = self._sockets.setdefault(game_id, {})
            game_socks[ws] = user_id
            if user_id:
                user_game_socks = [s for s, uid in game_socks.items() if uid == user_id]
                while len(user_game_socks) > MAX_GAME_SOCKETS_PER_USER:
                    oldest_ws = user_game_socks.pop(0)
                    game_socks.pop(oldest_ws, None)
                    evicted.append(oldest_ws)
                was_disconnected = self._disconnect_grace_until.pop((game_id, user_id), None) is not None
        for old_ws in evicted:
            await self._safe_close_ws(old_ws, code=4008)
        return was_disconnected

    def _unregister_socket_locked(self, game_id: str, ws: WebSocket) -> str | None:
        s = self._sockets.get(game_id)
        removed_uid: str | None = None
        if s is not None:
            removed_uid = s.pop(ws, None)
            if not s:
                self._sockets.pop(game_id, None)
        if removed_uid:
            still_connected = any(uid == removed_uid for uid in (self._sockets.get(game_id) or {}).values())
            game = self._games.get(game_id)
            if not still_connected and game is not None and game.status == "playing" and game.side_for_user(removed_uid):
                self._disconnect_grace_until[(game_id, removed_uid)] = time.monotonic() + DISCONNECT_GRACE_SEC
                return removed_uid
        return None

    async def unregister_socket(self, game_id: str, ws: WebSocket) -> str | None:
        async with self._lock:
            return self._unregister_socket_locked(game_id, ws)

    async def broadcast_opponent_status(
        self,
        game_id: str,
        user_id: str,
        *,
        connected: bool,
        grace_seconds: int = int(DISCONNECT_GRACE_SEC),
    ) -> None:
        async with self._lock:
            sockets = list(self._sockets.get(game_id, {}).items())
        if not sockets:
            return
        raw = json.dumps(
            {
                "type": "opponent_status",
                "user_id": user_id,
                "connected": connected,
                "grace_seconds": grace_seconds if not connected else 0,
            },
            ensure_ascii=False,
        )
        dead: list[WebSocket] = []
        for ws, uid in sockets:
            if uid != user_id:
                if not await self._safe_send_text(ws, raw):
                    dead.append(ws)
        if dead:
            async with self._lock:
                for ws in dead:
                    self._unregister_socket_locked(game_id, ws)

    async def broadcast_state(self, game: LiveGame) -> None:
        async with self._lock:
            sockets = list(self._sockets.get(game.game_id, {}).items())
            if not sockets:
                return
            base = game.to_dict(None)
            payloads: list[tuple[WebSocket, str]] = []
            for ws, uid in sockets:
                snap = dict(base)
                snap["my_side"] = game.side_for_user(uid)
                payloads.append((ws, json.dumps({"type": "state", "game": snap}, ensure_ascii=False)))
        dead: list[WebSocket] = []
        for ws, payload in payloads:
            if not await self._safe_send_text(ws, payload):
                dead.append(ws)
        if dead:
            async with self._lock:
                for ws in dead:
                    self._unregister_socket_locked(game.game_id, ws)

    def _prepare_finalize_locked(self, game: LiveGame) -> dict[str, object] | None:
        game.finished_at_mono = time.monotonic()
        if game.room_code:
            self._room_codes.pop(game.room_code, None)
        self._disconnect_grace_until.pop((game.game_id, game.white_user_id or ""), None)
        self._disconnect_grace_until.pop((game.game_id, game.black_user_id or ""), None)
        if game.white_user_id and self._matched_by_user.get(game.white_user_id) == game.game_id:
            self._matched_by_user.pop(game.white_user_id, None)
        if game.black_user_id and self._matched_by_user.get(game.black_user_id) == game.game_id:
            self._matched_by_user.pop(game.black_user_id, None)

        # Do not pollute mp_games history with aborted solo waiting rooms
        if game.status == "aborted" and not (game.white_user_id and game.black_user_id):
            return None

        return {
            "game_id": game.game_id,
            "room_code": game.room_code,
            "status": game.status,
            "white_user_id": game.white_user_id,
            "black_user_id": game.black_user_id,
            "white_name": game.white_name,
            "black_name": game.black_name,
            "time_control_ms": game.time_control_ms,
            "increment_ms": game.increment_ms,
            "fen": game.board.fen(),
            "moves_uci": list(game.moves_uci),
            "result": game.result,
            "termination": game.termination,
            "pgn": game.build_pgn(),
            "created_at": game.created_at,
            "variant": game.variant,
            "chess960_pos": game.chess960_pos,
            "initial_fen": game.initial_fen,
        }

    async def _persist_finalized_game(self, game: LiveGame, job: dict[str, object]) -> None:
        w_before, b_before, w_after, b_after = await asyncio.to_thread(
            self._db.record_mp_game_result_full,
            **job,
        )
        async with self._lock:
            if (
                len(game.moves_uci) >= 2
                and game.result in ("1-0", "0-1", "1/2-1/2")
                and game.white_user_id
                and game.black_user_id
                and game.white_user_id != game.black_user_id
            ):
                game.elo_delta_white = w_after - w_before
                game.elo_delta_black = b_after - b_before
                game.white_elo = w_after
                game.black_elo = b_after
                if game.white_user_id in self._online_users:
                    self._online_users[game.white_user_id].elo = w_after
                if game.black_user_id in self._online_users:
                    self._online_users[game.black_user_id].elo = b_after
            elif game.result in ("1-0", "0-1", "1/2-1/2"):
                game.elo_delta_white = 0
                game.elo_delta_black = 0

    async def handle_ws_action(
        self,
        *,
        game_id: str,
        user_id: str,
        payload: dict[str, object],
    ) -> dict[str, object] | None:
        action = str(payload.get("type") or "").strip().lower()
        if action == "auth":
            return None
        if action == "ping":
            return {"type": "pong", "server_time_ms": int(time.time() * 1000)}

        broadcast_target: LiveGame | None = None
        finalize_job: dict[str, object] | None = None
        rematch_pair: tuple[str, str, str, str, str, int, int, str, str] | None = None
        rematch_payloads: list[tuple[WebSocket, str]] = []
        rematch_lobby_msgs: list[tuple[str, dict[str, object]]] = []
        direct_error: dict[str, object] | None = None
        status_changed = False

        async with self._lock:
            game = self._games.get(game_id)
            if game is None:
                return {"type": "error", "code": "NOT_FOUND", "message": "Game no longer active."}

            my_side = game.side_for_user(user_id)
            if my_side is None:
                return {"type": "error", "code": "FORBIDDEN", "message": "Spectators cannot perform actions."}
            self._refresh_disconnect_grace_locked(game_id, user_id)

            if action == "claim_timeout":
                if game.status != "playing":
                    return None
                now_mono = time.monotonic()
                w_ms, b_ms = game.current_clocks_ms(now_mono)
                turn_side = "white" if game.board.turn == chess.WHITE else "black"
                turn_ms = w_ms if turn_side == "white" else b_ms
                if len(game.moves_uci) >= 2 and turn_ms <= 0:
                    game.white_ms, game.black_ms = w_ms, b_ms
                    game.status = "finished"
                    winner_color = chess.BLACK if turn_side == "white" else chess.WHITE
                    if game.board.has_insufficient_material(winner_color):
                        game.result = "1/2-1/2"
                        game.termination = "insufficient_material"
                    else:
                        game.result = "0-1" if turn_side == "white" else "1-0"
                        game.termination = "timeout"
                    game.draw_offer_by = None
                    finalize_job = self._prepare_finalize_locked(game)
                    self._refresh_online_statuses_locked()
                    broadcast_target = game
                    status_changed = True

            elif action == "move":
                if game.status != "playing":
                    return {"type": "error", "code": "GAME_NOT_ACTIVE", "message": "Game is not playing."}
                turn_side = "white" if game.board.turn == chess.WHITE else "black"
                if my_side != turn_side:
                    return {"type": "error", "code": "NOT_YOUR_TURN", "message": "Not your turn."}

                now_mono = time.monotonic()
                w_ms, b_ms = game.current_clocks_ms(now_mono)
                mover_ms = w_ms if turn_side == "white" else b_ms
                if mover_ms <= 0:
                    game.white_ms, game.black_ms = w_ms, b_ms
                    game.status = "finished"
                    winner_color = chess.BLACK if turn_side == "white" else chess.WHITE
                    if game.board.has_insufficient_material(winner_color):
                        game.result = "1/2-1/2"
                        game.termination = "insufficient_material"
                    else:
                        game.result = "0-1" if turn_side == "white" else "1-0"
                        game.termination = "timeout"
                    game.draw_offer_by = None
                    finalize_job = self._prepare_finalize_locked(game)
                    self._refresh_online_statuses_locked()
                    broadcast_target = game
                    status_changed = True
                else:
                    uci = str(payload.get("uci") or "").strip().lower()
                    mv = _resolve_move(game.board, uci)
                    if mv is None:
                        return {"type": "error", "code": "ILLEGAL_MOVE", "message": f"Illegal move: {uci}"}

                    pre_plies = len(game.moves_uci)
                    canonical_uci = game.board.uci(mv)
                    san = game.board.san(mv)
                    game.board.push(mv)
                    game.moves_uci.append(canonical_uci)
                    game.moves_san.append(san)
                    if turn_side == "white":
                        game.white_ms = w_ms + (game.increment_ms if pre_plies >= 2 else 0)
                        game.black_ms = b_ms
                    else:
                        game.black_ms = b_ms + (game.increment_ms if pre_plies >= 2 else 0)
                        game.white_ms = w_ms
                    game.turn_started_mono = now_mono
                    game.draw_offer_by = None

                    if game.board.is_checkmate():
                        game.status = "finished"
                        game.result = "1-0" if turn_side == "white" else "0-1"
                        game.termination = "checkmate"
                        finalize_job = self._prepare_finalize_locked(game)
                        self._refresh_online_statuses_locked()
                        status_changed = True
                    elif (
                        game.board.is_stalemate()
                        or game.board.is_insufficient_material()
                        or game.board.is_fifty_moves()
                        or game.board.is_repetition(3)
                    ):
                        game.status = "finished"
                        game.result = "1/2-1/2"
                        game.termination = "stalemate" if game.board.is_stalemate() else "draw_rule"
                        finalize_job = self._prepare_finalize_locked(game)
                        self._refresh_online_statuses_locked()
                        status_changed = True

                    broadcast_target = game

            elif action == "resign":
                if game.status != "playing":
                    return {"type": "error", "code": "GAME_NOT_ACTIVE", "message": "Game is not playing."}
                w_ms, b_ms = game.current_clocks_ms()
                game.white_ms, game.black_ms = w_ms, b_ms
                game.status = "finished"
                game.result = "0-1" if my_side == "white" else "1-0"
                game.termination = "resignation"
                game.draw_offer_by = None
                finalize_job = self._prepare_finalize_locked(game)
                self._refresh_online_statuses_locked()
                broadcast_target = game
                status_changed = True

            elif action == "abort":
                if game.status not in ("waiting", "playing"):
                    return {"type": "error", "code": "GAME_NOT_ACTIVE", "message": "Game cannot be aborted."}
                if len(game.moves_uci) >= 2 and game.status == "playing":
                    return {"type": "error", "code": "CANNOT_ABORT", "message": "Resign instead after move 1."}
                game.status = "aborted"
                game.result = "*"
                game.termination = "aborted"
                game.draw_offer_by = None
                finalize_job = self._prepare_finalize_locked(game)
                self._refresh_online_statuses_locked()
                broadcast_target = game
                status_changed = True

            elif action == "offer_draw":
                if game.status != "playing":
                    return {"type": "error", "code": "GAME_NOT_ACTIVE", "message": "Game is not playing."}
                if game.draw_offer_by and game.draw_offer_by != my_side:
                    # Both players offered: that is an agreed draw.
                    w_ms, b_ms = game.current_clocks_ms()
                    game.white_ms, game.black_ms = w_ms, b_ms
                    game.status = "finished"
                    game.result = "1/2-1/2"
                    game.termination = "agreement"
                    game.draw_offer_by = None
                    finalize_job = self._prepare_finalize_locked(game)
                    self._refresh_online_statuses_locked()
                    status_changed = True
                else:
                    game.draw_offer_by = my_side
                broadcast_target = game

            elif action == "accept_draw":
                if game.status != "playing":
                    return {"type": "error", "code": "GAME_NOT_ACTIVE", "message": "Game is not playing."}
                if game.draw_offer_by and game.draw_offer_by != my_side:
                    w_ms, b_ms = game.current_clocks_ms()
                    game.white_ms, game.black_ms = w_ms, b_ms
                    game.status = "finished"
                    game.result = "1/2-1/2"
                    game.termination = "agreement"
                    game.draw_offer_by = None
                    finalize_job = self._prepare_finalize_locked(game)
                    self._refresh_online_statuses_locked()
                    broadcast_target = game
                    status_changed = True
                else:
                    direct_error = {"type": "error", "code": "NO_DRAW_OFFER", "message": "No pending draw offer."}

            elif action == "decline_draw":
                if game.draw_offer_by and game.draw_offer_by != my_side:
                    game.draw_offer_by = None
                    broadcast_target = game

            elif action == "offer_rematch":
                if game.status not in ("finished", "aborted"):
                    return {"type": "error", "code": "GAME_ACTIVE", "message": "Rematch is only available after the game ends."}
                if game.rematch_game_id is not None:
                    return {"type": "error", "code": "REMATCH_ALREADY_STARTED", "message": "A rematch was already started."}
                if not game.white_user_id or not game.black_user_id:
                    return {"type": "error", "code": "PLAYER_MISSING", "message": "Both players are required for rematch."}
                game.rematch_offer_by = my_side
                broadcast_target = game

            elif action == "accept_rematch":
                if game.status not in ("finished", "aborted"):
                    return {"type": "error", "code": "GAME_ACTIVE", "message": "Game is still in progress."}
                if game.rematch_game_id is not None:
                    return {"type": "error", "code": "REMATCH_ALREADY_STARTED", "message": "A rematch was already started."}
                if not game.rematch_offer_by or game.rematch_offer_by == my_side:
                    return {"type": "error", "code": "NO_REMATCH_OFFER", "message": "No pending rematch offer."}
                if not game.white_user_id or not game.black_user_id:
                    return {"type": "error", "code": "PLAYER_MISSING", "message": "Opponent unavailable."}
                if (
                    self._compute_user_status_locked(game.white_user_id) == "playing"
                    or self._compute_user_status_locked(game.black_user_id) == "playing"
                ):
                    return {"type": "error", "code": "PLAYER_BUSY", "message": "One of the players is already in another game."}
                new_gid = f"mp_{uuid.uuid4().hex[:12]}"
                prev_rematch_offer_by = game.rematch_offer_by
                game.rematch_offer_by = None
                rematch_pair = (
                    new_gid,
                    game.black_user_id,
                    game.white_user_id,
                    game.black_name,
                    game.white_name,
                    game.time_control_ms,
                    game.increment_ms,
                    game.variant,
                    prev_rematch_offer_by,
                )

            else:
                direct_error = {"type": "error", "code": "UNKNOWN_ACTION", "message": f"Unknown action: {action}"}

        if finalize_job is not None and broadcast_target is not None:
            await self._persist_finalized_game(broadcast_target, finalize_job)

        if rematch_pair is not None:
            new_gid, new_w_uid, new_b_uid, new_w_name, new_b_name, tc_ms, inc_ms, g_var, prev_offer_by = rematch_pair
            new_w_rat = int((await asyncio.to_thread(self._db.get_mp_rating, new_w_uid))["rating"])
            new_b_rat = int((await asyncio.to_thread(self._db.get_mp_rating, new_b_uid))["rating"])
            board, norm_var, sp_num, init_fen = _create_initial_board(g_var, None)
            async with self._lock:
                if game.rematch_game_id is not None:
                    direct_error = {
                        "type": "error",
                        "code": "REMATCH_ALREADY_STARTED",
                        "message": "A rematch was already started.",
                    }
                elif (
                    self._compute_user_status_locked(new_w_uid) == "playing"
                    or self._compute_user_status_locked(new_b_uid) == "playing"
                ):
                    if game.rematch_offer_by is None:
                        game.rematch_offer_by = prev_offer_by
                    direct_error = {
                        "type": "error",
                        "code": "PLAYER_BUSY",
                        "message": "One of the players is already in another game.",
                    }
                else:
                    rematch_game = LiveGame(
                        game_id=new_gid,
                        room_code=None,
                        status="playing",
                        white_user_id=new_w_uid,
                        black_user_id=new_b_uid,
                        white_name=new_w_name,
                        black_name=new_b_name,
                        white_elo=new_w_rat,
                        black_elo=new_b_rat,
                        time_control_ms=tc_ms,
                        increment_ms=inc_ms,
                        white_ms=tc_ms,
                        black_ms=tc_ms,
                        preferred_side="random",
                        variant=norm_var,
                        chess960_pos=sp_num,
                        initial_fen=init_fen,
                        board=board,
                        turn_started_mono=time.monotonic(),
                    )
                    self._games[new_gid] = rematch_game
                    game.rematch_game_id = new_gid
                    broadcast_target = game
                    status_changed = True
                    self._refresh_online_statuses_locked()
                    old_socks = list(self._sockets.get(game_id, {}).items())
                    base_rematch = rematch_game.to_dict(None)
                    for ws, uid in old_socks:
                        snap = dict(base_rematch)
                        snap["my_side"] = rematch_game.side_for_user(uid)
                        rematch_payloads.append(
                            (ws, json.dumps({"type": "rematch_started", "game": snap}, ensure_ascii=False))
                        )
                    if new_w_uid:
                        snap_w = dict(base_rematch)
                        snap_w["my_side"] = rematch_game.side_for_user(new_w_uid)
                        rematch_lobby_msgs.append((new_w_uid, {"type": "rematch_started", "game": snap_w}))
                    if new_b_uid and new_b_uid != new_w_uid:
                        snap_b = dict(base_rematch)
                        snap_b["my_side"] = rematch_game.side_for_user(new_b_uid)
                        rematch_lobby_msgs.append((new_b_uid, {"type": "rematch_started", "game": snap_b}))

        if broadcast_target is not None:
            await self.broadcast_state(broadcast_target)
        for ws, raw in rematch_payloads:
            await self._safe_send_text(ws, raw)
        for uid, msg in rematch_lobby_msgs:
            await self._send_to_user_lobby(uid, msg)
        if status_changed and self._lobby_sockets:
            await self.broadcast_online_list()
        return direct_error
