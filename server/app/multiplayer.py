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
    if board.chess960 and len(uci) == 4:
        piece = board.piece_at(mv.from_square)
        if piece is not None and piece.piece_type == chess.KING:
            df = chess.square_file(mv.to_square) - chess.square_file(mv.from_square)
            if abs(df) == 2:
                want_kingside = df > 0
                for legal in board.legal_moves:
                    if board.is_castling(legal):
                        if board.is_kingside_castling(legal) == want_kingside:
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
            "my_side": self.side_for_user(viewer_user_id),
            "server_time_ms": int(time.time() * 1000),
        }


class MultiplayerHub:
    def __init__(self, db: Database) -> None:
        self._db = db
        self._lock = asyncio.Lock()
        self._games: dict[str, LiveGame] = {}
        self._room_codes: dict[str, str] = {}
        self._queue: dict[tuple[int, int, str], list[dict[str, str]]] = {}
        self._matched_by_user: dict[str, str] = {}
        self._sockets: dict[str, dict[WebSocket, str | None]] = {}
        self._lobby_sockets: dict[str, set[WebSocket]] = {}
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

    async def run_watchdog_tick(self, now_mono: float | None = None) -> None:
        now = time.monotonic() if now_mono is None else now_mono
        games_to_broadcast: list[LiveGame] = []
        expired_challenges: list[LiveChallenge] = []
        status_changed = False

        async with self._lock:
            for gid, game in list(self._games.items()):
                if game.status == "playing":
                    w_ms, b_ms = game.current_clocks_ms(now)
                    if len(game.moves_uci) >= 2 and (w_ms <= 0 or b_ms <= 0):
                        game.white_ms, game.black_ms = w_ms, b_ms
                        game.status = "finished"
                        game.result = "0-1" if w_ms <= 0 else "1-0"
                        game.termination = "timeout"
                        game.draw_offer_by = None
                        self._finalize_locked(game)
                        games_to_broadcast.append(game)
                        status_changed = True
                        continue

                    for uid_opt in (game.white_user_id, game.black_user_id):
                        if not uid_opt:
                            continue
                        deadline = self._disconnect_grace_until.get((gid, uid_opt))
                        if deadline is not None and now >= deadline:
                            self._disconnect_grace_until.pop((gid, uid_opt), None)
                            loser_is_white = game.white_user_id == uid_opt
                            game.white_ms, game.black_ms = w_ms, b_ms
                            game.status = "finished"
                            game.result = "0-1" if loser_is_white else "1-0"
                            game.termination = "abandoned"
                            game.draw_offer_by = None
                            self._finalize_locked(game)
                            games_to_broadcast.append(game)
                            status_changed = True
                            break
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

        for g in games_to_broadcast:
            await self.broadcast_state(g)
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
        rat = int(self._db.get_mp_rating(user_id)["rating"])
        name = self._safe_name(user_id, display_name)
        async with self._lock:
            self._lobby_sockets.setdefault(user_id, set()).add(ws)
            self._online_users[user_id] = OnlinePlayer(
                user_id=user_id,
                display_name=name,
                elo=rat,
                status=self._compute_user_status_locked(user_id),
            )
        await self.broadcast_online_list()

    async def unregister_lobby_socket(self, user_id: str, ws: WebSocket) -> None:
        removed_user = False
        cancelled: list[LiveChallenge] = []
        async with self._lock:
            sockets = self._lobby_sockets.get(user_id)
            if sockets is not None:
                sockets.discard(ws)
                if not sockets:
                    self._lobby_sockets.pop(user_id, None)
                    self._online_users.pop(user_id, None)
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
        if removed_user:
            await self.broadcast_online_list()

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
            sockets = list(self._lobby_sockets.get(user_id, set()))
        if not sockets:
            return
        raw = json.dumps(payload, ensure_ascii=False)
        dead: list[WebSocket] = []
        for ws in sockets:
            try:
                await ws.send_text(raw)
            except Exception:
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
                try:
                    await ws.send_text(raw)
                except Exception:
                    dead.append((uid, ws))
        for uid, ws in dead:
            await self.unregister_lobby_socket(uid, ws)

    async def handle_lobby_action(
        self,
        *,
        user_id: str,
        payload: dict[str, object],
    ) -> dict[str, object] | None:
        action = str(payload.get("type") or "").strip().lower()
        if action == "ping":
            return {"type": "pong", "server_time_ms": int(time.time() * 1000)}
        if action == "list_online":
            players = await self.list_online_players(exclude_user_id=user_id)
            return {"type": "online_list", "count": len(players), "players": players}

        if action == "challenge":
            to_uid = str(payload.get("to_user_id") or "").strip()
            if not to_uid or to_uid == user_id:
                return {"type": "error", "code": "INVALID_TARGET", "message": "Select another online player."}
            tc_ms = int(payload.get("time_control_ms") or 300000)
            inc_ms = int(payload.get("increment_ms") or 0)
            pref = str(payload.get("preferred_side") or "random").strip().lower()
            if pref not in ("random", "white", "black"):
                pref = "random"
            variant = "chess960" if str(payload.get("variant") or "standard").strip().lower() == "chess960" else "standard"
            raw_sp = payload.get("chess960_pos")
            sp: int | None = None
            if variant == "chess960" and isinstance(raw_sp, int):
                sp = raw_sp % 960

            async with self._lock:
                sender = self._online_users.get(user_id)
                target = self._online_users.get(to_uid)
                if target is None:
                    return {"type": "error", "code": "PLAYER_OFFLINE", "message": "Player is no longer online."}
                if sender is None:
                    rat = int(self._db.get_mp_rating(user_id)["rating"])
                    sender = OnlinePlayer(user_id=user_id, display_name=self._safe_name(user_id, None), elo=rat)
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
            game: LiveGame | None = None
            ch: LiveChallenge | None = None
            async with self._lock:
                ch = self._challenges.get(cid)
                if ch is None or ch.to_user_id != user_id:
                    return {"type": "error", "code": "CHALLENGE_NOT_FOUND", "message": "Challenge expired or unavailable."}
                self._challenges.pop(cid, None)
                from_rat = int(self._db.get_mp_rating(ch.from_user_id)["rating"])
                to_rat = int(self._db.get_mp_rating(ch.to_user_id)["rating"])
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
        rat = int(self._db.get_mp_rating(user_id)["rating"])
        name = self._safe_name(user_id, display_name)
        board, norm_var, sp_num, init_fen = _create_initial_board(variant, chess960_pos)
        async with self._lock:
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
        rat = int(self._db.get_mp_rating(user_id)["rating"])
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
        rat = int(self._db.get_mp_rating(user_id)["rating"])
        name = self._safe_name(user_id, display_name)
        norm_var = "chess960" if str(variant).strip().lower() == "chess960" else "standard"
        key = (time_control_ms, increment_ms, norm_var)
        matched = False
        async with self._lock:
            self._remove_user_from_queues(user_id)
            self._matched_by_user.pop(user_id, None)
            bucket = self._queue.setdefault(key, [])
            if bucket:
                opp = bucket.pop(0)
                if not bucket:
                    self._queue.pop(key, None)
                opp_uid = opp["user_id"]
                opp_rat = int(self._db.get_mp_rating(opp_uid)["rating"])
                opp_is_white = secrets.randbelow(2) == 0
                board, g_var, sp_num, init_fen = _create_initial_board(norm_var, None)
                game_id = f"mp_{uuid.uuid4().hex[:12]}"
                game = LiveGame(
                    game_id=game_id,
                    room_code=None,
                    status="playing",
                    white_user_id=opp_uid if opp_is_white else user_id,
                    black_user_id=user_id if opp_is_white else opp_uid,
                    white_name=opp["name"] if opp_is_white else name,
                    black_name=name if opp_is_white else opp["name"],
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
                    turn_started_mono=time.monotonic(),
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
                bucket.append({"user_id": user_id, "name": name})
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
                if any(entry["user_id"] == user_id for entry in bucket):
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

    async def get_game_state(self, game_id: str, viewer_user_id: str | None = None) -> dict[str, object] | None:
        async with self._lock:
            game = self._games.get(game_id)
            if game is not None:
                return game.to_dict(viewer_user_id)
        db_row = self._db.get_mp_game(game_id)
        if db_row is not None and viewer_user_id:
            if db_row.get("white_user_id") == viewer_user_id:
                db_row["my_side"] = "white"
            elif db_row.get("black_user_id") == viewer_user_id:
                db_row["my_side"] = "black"
            else:
                db_row["my_side"] = None
        return db_row

    def register_socket(self, game_id: str, ws: WebSocket, user_id: str | None = None) -> bool:
        self._sockets.setdefault(game_id, {})[ws] = user_id
        if user_id:
            return self._disconnect_grace_until.pop((game_id, user_id), None) is not None
        return False

    def unregister_socket(self, game_id: str, ws: WebSocket) -> str | None:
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

    async def broadcast_opponent_status(
        self,
        game_id: str,
        user_id: str,
        *,
        connected: bool,
        grace_seconds: int = int(DISCONNECT_GRACE_SEC),
    ) -> None:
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
        for ws, uid in sockets:
            if uid != user_id:
                try:
                    await ws.send_text(raw)
                except Exception:
                    pass

    async def broadcast_state(self, game: LiveGame) -> None:
        sockets = list(self._sockets.get(game.game_id, {}).items())
        if not sockets:
            return
        dead: list[WebSocket] = []
        for ws, uid in sockets:
            payload = json.dumps({"type": "state", "game": game.to_dict(uid)}, ensure_ascii=False)
            try:
                await ws.send_text(payload)
            except Exception:
                dead.append(ws)
        for ws in dead:
            self.unregister_socket(game.game_id, ws)

    def _finalize_locked(self, game: LiveGame) -> None:
        game.finished_at_mono = time.monotonic()
        if game.room_code:
            self._room_codes.pop(game.room_code, None)
        self._disconnect_grace_until.pop((game.game_id, game.white_user_id or ""), None)
        self._disconnect_grace_until.pop((game.game_id, game.black_user_id or ""), None)
        if game.white_user_id and self._matched_by_user.get(game.white_user_id) == game.game_id:
            self._matched_by_user.pop(game.white_user_id, None)
        if game.black_user_id and self._matched_by_user.get(game.black_user_id) == game.game_id:
            self._matched_by_user.pop(game.black_user_id, None)

        pgn_text = game.build_pgn()
        w_after, b_after = self._db.record_mp_game_result(
            game_id=game.game_id,
            room_code=game.room_code,
            status=game.status,
            white_user_id=game.white_user_id,
            black_user_id=game.black_user_id,
            white_name=game.white_name,
            black_name=game.black_name,
            time_control_ms=game.time_control_ms,
            increment_ms=game.increment_ms,
            fen=game.board.fen(),
            moves_uci=game.moves_uci,
            result=game.result,
            termination=game.termination,
            pgn=pgn_text,
            created_at=game.created_at,
            variant=game.variant,
            chess960_pos=game.chess960_pos,
            initial_fen=game.initial_fen,
        )
        if game.result in ("1-0", "0-1", "1/2-1/2") and game.white_user_id != game.black_user_id:
            game.elo_delta_white = w_after - game.white_elo
            game.elo_delta_black = b_after - game.black_elo
            game.white_elo = w_after
            game.black_elo = b_after

    async def handle_ws_action(
        self,
        *,
        game_id: str,
        user_id: str,
        payload: dict[str, object],
    ) -> dict[str, object] | None:
        action = str(payload.get("type") or "").strip().lower()
        if action == "ping":
            return {"type": "pong", "server_time_ms": int(time.time() * 1000)}

        broadcast_target: LiveGame | None = None
        direct_error: dict[str, object] | None = None
        status_changed = False

        async with self._lock:
            game = self._games.get(game_id)
            if game is None:
                return {"type": "error", "code": "NOT_FOUND", "message": "Game no longer active."}

            my_side = game.side_for_user(user_id)
            if my_side is None:
                return {"type": "error", "code": "FORBIDDEN", "message": "Spectators cannot perform actions."}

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
                    game.result = "0-1" if turn_side == "white" else "1-0"
                    game.termination = "timeout"
                    game.draw_offer_by = None
                    self._finalize_locked(game)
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
                    game.result = "0-1" if turn_side == "white" else "1-0"
                    game.termination = "timeout"
                    game.draw_offer_by = None
                    self._finalize_locked(game)
                    self._refresh_online_statuses_locked()
                    broadcast_target = game
                    status_changed = True
                else:
                    uci = str(payload.get("uci") or "").strip().lower()
                    mv = _resolve_move(game.board, uci)
                    if mv is None:
                        return {"type": "error", "code": "ILLEGAL_MOVE", "message": f"Illegal move: {uci}"}

                    canonical_uci = mv.uci()
                    san = game.board.san(mv)
                    game.board.push(mv)
                    game.moves_uci.append(canonical_uci)
                    game.moves_san.append(san)
                    if turn_side == "white":
                        game.white_ms = w_ms + (game.increment_ms if len(game.moves_uci) >= 2 else 0)
                        game.black_ms = b_ms
                    else:
                        game.black_ms = b_ms + (game.increment_ms if len(game.moves_uci) >= 2 else 0)
                        game.white_ms = w_ms
                    game.turn_started_mono = now_mono
                    game.draw_offer_by = None

                    if game.board.is_checkmate():
                        game.status = "finished"
                        game.result = "1-0" if turn_side == "white" else "0-1"
                        game.termination = "checkmate"
                        self._finalize_locked(game)
                        self._refresh_online_statuses_locked()
                        status_changed = True
                    elif (
                        game.board.is_stalemate()
                        or game.board.is_insufficient_material()
                        or game.board.can_claim_fifty_moves()
                        or game.board.is_repetition(3)
                    ):
                        game.status = "finished"
                        game.result = "1/2-1/2"
                        game.termination = "stalemate" if game.board.is_stalemate() else "draw_rule"
                        self._finalize_locked(game)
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
                self._finalize_locked(game)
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
                self._finalize_locked(game)
                self._refresh_online_statuses_locked()
                broadcast_target = game
                status_changed = True

            elif action == "offer_draw":
                if game.status != "playing":
                    return {"type": "error", "code": "GAME_NOT_ACTIVE", "message": "Game is not playing."}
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
                    self._finalize_locked(game)
                    self._refresh_online_statuses_locked()
                    broadcast_target = game
                    status_changed = True
                else:
                    direct_error = {"type": "error", "code": "NO_DRAW_OFFER", "message": "No pending draw offer."}

            elif action == "decline_draw":
                if game.draw_offer_by and game.draw_offer_by != my_side:
                    game.draw_offer_by = None
                    broadcast_target = game

            else:
                direct_error = {"type": "error", "code": "UNKNOWN_ACTION", "message": f"Unknown action: {action}"}

        if broadcast_target is not None:
            await self.broadcast_state(broadcast_target)
        if status_changed and self._lobby_sockets:
            await self.broadcast_online_list()
        return direct_error
