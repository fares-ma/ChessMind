"""Bounded Stockfish 19 NNUE UCI worker pool."""

from __future__ import annotations

import asyncio
from collections import OrderedDict
import io
import math
import random
import time
import chess
import chess.engine
import chess.pgn

from .config import Settings
from .db import Database, validate_board_fen
from .models import (
    AnalyzedPly,
    ApiError,
    EngineAnalyzeResponse,
    EngineBotResponse,
    EngineGameRequest,
    EngineGameResponse,
    EnginePlayoutResponse,
    EnginePvLine,
    InitialEval,
    TheoryDeviation,
)


class StockfishPool:
    def __init__(self, settings: Settings, db: Database) -> None:
        self._settings = settings
        self._db = db
        self._max_workers = settings.max_concurrent_analyses
        self._max_queue = settings.max_engine_queue
        self._sem = asyncio.Semaphore(self._max_workers)
        self._workers: asyncio.Queue[chess.engine.UciProtocol | None] = asyncio.Queue()
        self._live_workers: set[chess.engine.UciProtocol] = set()
        self._active_count = 0
        self._pending_waiters = 0
        self._stockfish_version = "Stockfish 19 NNUE"
        self._ready = False
        self._eval_cache: OrderedDict[tuple[str, int, int, int], EngineAnalyzeResponse] = OrderedDict()

    @property
    def ready(self) -> bool:
        return self._ready

    @property
    def version(self) -> str:
        return self._stockfish_version

    @property
    def active_analyses(self) -> int:
        return self._active_count

    async def start(self) -> None:
        for _ in range(self._max_workers):
            eng = await self._spawn_engine()
            await self._workers.put(eng)
        self._ready = True

    async def stop(self) -> None:
        self._ready = False
        seen: list[chess.engine.UciProtocol] = []
        while not self._workers.empty():
            eng = await self._workers.get()
            if eng is not None:
                seen.append(eng)
        for eng in list(self._live_workers):
            if eng not in seen:
                seen.append(eng)
        for eng in seen:
            await self._terminate_worker(eng)
        self._live_workers.clear()

    @staticmethod
    def _is_worker_dead(worker: chess.engine.UciProtocol) -> bool:
        rc = getattr(worker, "returncode", None)
        if isinstance(rc, asyncio.Future):
            if rc.done():
                return True
        elif rc is not None:
            return True
        transport = getattr(worker, "transport", None)
        if transport is not None and transport.is_closing():
            return True
        return False

    async def _terminate_worker(self, worker: chess.engine.UciProtocol) -> None:
        self._live_workers.discard(worker)
        try:
            await asyncio.wait_for(worker.quit(), timeout=1.5)
        except Exception:
            pass
        finally:
            transport = getattr(worker, "transport", None)
            if transport is not None:
                try:
                    if not transport.is_closing():
                        transport.kill()
                    transport.close()
                except Exception:
                    pass

    async def _spawn_engine(self) -> chess.engine.UciProtocol:
        _, engine = await chess.engine.popen_uci(self._settings.stockfish_path)
        self._live_workers.add(engine)
        if engine.id.get("name"):
            self._stockfish_version = str(engine.id["name"])
        try:
            await engine.configure({"Threads": 1, "Hash": self._settings.stockfish_hash_mb})
        except Exception:
            pass
        return engine

    async def _acquire_worker(self) -> chess.engine.UciProtocol:
        if not self._ready:
            raise ApiError(503, "ENGINE_BUSY", "Engine pool is initializing.", retry_after_ms=1500)
        if self._pending_waiters >= self._max_queue:
            raise ApiError(
                503,
                "ENGINE_BUSY",
                "Engine worker queue is full; retry shortly.",
                details={"active_analyses": self._active_count, "queue_depth": self._pending_waiters},
                retry_after_ms=1500,
            )
        self._pending_waiters += 1
        try:
            await self._sem.acquire()
        finally:
            self._pending_waiters -= 1
        self._active_count += 1
        slot: chess.engine.UciProtocol | None = None
        popped = False
        try:
            slot = await self._workers.get()
            popped = True
            if slot is None or self._is_worker_dead(slot):
                if slot is not None:
                    await self._terminate_worker(slot)
                    slot = None
                slot = await self._spawn_engine()
            self._live_workers.add(slot)
            return slot
        except BaseException:
            if slot is not None:
                try:
                    await self._terminate_worker(slot)
                except Exception:
                    pass
            if popped:
                self._workers.put_nowait(None)
            self._active_count = max(0, self._active_count - 1)
            self._sem.release()
            raise

    async def _release_worker(self, worker: chess.engine.UciProtocol, crashed: bool = False) -> None:
        replacement: chess.engine.UciProtocol | None = worker
        try:
            if crashed or self._is_worker_dead(worker):
                replacement = None
                await self._terminate_worker(worker)
                try:
                    replacement = await self._spawn_engine()
                except Exception:
                    replacement = None
        finally:
            self._workers.put_nowait(replacement)
            self._active_count = max(0, self._active_count - 1)
            self._sem.release()

    @staticmethod
    def _validate_fen(fen: str) -> chess.Board:
        return validate_board_fen(fen)

    @staticmethod
    def _extract_white_score(score_obj: chess.engine.PovScore | None) -> tuple[int | None, int | None]:
        if score_obj is None:
            return None, None
        ws = score_obj.white()
        if ws.is_mate():
            return None, ws.mate()
        return ws.score(), None

    @staticmethod
    def _effective_cp(cp: int | None, mate: int | None) -> int:
        if mate is not None:
            if mate == 0:
                return cp if cp is not None else 0
            return (10000 - min(99, abs(mate)) * 10) if mate > 0 else (-10000 + min(99, abs(mate)) * 10)
        return cp if cp is not None else 0

    @staticmethod
    def _win_prob(eff_cp: int) -> float:
        clamped = max(-1500, min(1500, eff_cp))
        return 1.0 / (1.0 + math.exp(-0.00368208 * clamped))

    async def analyze(self, fen: str, depth: int, movetime_ms: int, multipv: int) -> EngineAnalyzeResponse:
        t0 = time.monotonic()
        board = self._validate_fen(fen)
        norm_fen = board.fen()

        legal_count = board.legal_moves.count()
        if legal_count == 0:
            mate_val: int | None = 0 if board.is_check() else None
            cp_val: int | None = None if mate_val is not None else 0
            return EngineAnalyzeResponse(
                fen=norm_fen,
                depth=0,
                eval_cp=cp_val,
                mate_in=mate_val,
                best_move_uci=None,
                pv=[],
                lines=[],
                cached=False,
                elapsed_ms=int((time.monotonic() - t0) * 1000),
            )

        actual_mpv = min(multipv, legal_count)
        cache_key = (norm_fen, depth, movetime_ms, actual_mpv)
        cached = self._eval_cache.get(cache_key)
        if cached is not None:
            self._eval_cache.move_to_end(cache_key)
            return cached.model_copy(update={"cached": True, "elapsed_ms": int((time.monotonic() - t0) * 1000)})

        db_cached = await asyncio.to_thread(self._db.get_cached_eval, norm_fen, depth, actual_mpv)
        if db_cached is not None:
            try:
                raw_lines = db_cached.get("lines") or []
                trimmed_lines = [EnginePvLine(**ln) for ln in raw_lines[:actual_mpv]]
                if trimmed_lines:
                    top = trimmed_lines[0]
                    hydrated = EngineAnalyzeResponse(
                        fen=norm_fen,
                        depth=top.depth,
                        eval_cp=top.eval_cp,
                        mate_in=top.mate_in,
                        best_move_uci=top.pv[0] if top.pv else db_cached.get("best_move_uci"),
                        pv=top.pv,
                        lines=trimmed_lines,
                        cached=True,
                        elapsed_ms=int((time.monotonic() - t0) * 1000),
                    )
                    self._eval_cache[cache_key] = hydrated
                    if len(self._eval_cache) > 512:
                        self._eval_cache.popitem(last=False)
                    return hydrated
            except Exception:
                pass

        worker = await self._acquire_worker()
        crashed = False
        try:
            await worker.configure({"UCI_LimitStrength": False, "Skill Level": 20})
            limit = chess.engine.Limit(depth=depth, time=movetime_ms / 1000.0)
            infos = await asyncio.wait_for(worker.analyse(board, limit, multipv=actual_mpv), timeout=7.5)
            if not isinstance(infos, list):
                infos = [infos]
            lines: list[EnginePvLine] = []
            for rank_idx, info in enumerate(infos, start=1):
                if not isinstance(info, dict):
                    continue
                pv_moves = [m.uci() for m in info.get("pv", [])]
                cp, mate = self._extract_white_score(info.get("score"))
                d = int(info.get("depth", depth))
                lines.append(EnginePvLine(rank=rank_idx, eval_cp=cp, mate_in=mate, pv=pv_moves, depth=d))
            if not lines:
                mv_fallback = next(iter(board.legal_moves))
                lines.append(EnginePvLine(rank=1, eval_cp=0, mate_in=None, pv=[mv_fallback.uci()], depth=0))
            top = lines[0]
            resp = EngineAnalyzeResponse(
                fen=norm_fen,
                depth=top.depth,
                eval_cp=top.eval_cp,
                mate_in=top.mate_in,
                best_move_uci=top.pv[0] if top.pv else None,
                pv=top.pv,
                lines=lines,
                cached=False,
                elapsed_ms=int((time.monotonic() - t0) * 1000),
            )
            self._eval_cache[cache_key] = resp
            if len(self._eval_cache) > 512:
                self._eval_cache.popitem(last=False)
            try:
                await asyncio.to_thread(self._db.put_cached_eval, norm_fen, resp.depth, actual_mpv, resp.model_dump())
            except Exception:
                pass
            return resp
        except asyncio.TimeoutError as exc:
            crashed = True
            raise ApiError(504, "ENGINE_TIMEOUT", "Stockfish analysis timed out.", retry_after_ms=1500) from exc
        except chess.engine.EngineTerminatedError as exc:
            crashed = True
            raise ApiError(503, "ENGINE_BUSY", "Engine worker restarted.", retry_after_ms=1500) from exc
        except BaseException:
            crashed = True
            raise
        finally:
            await self._release_worker(worker, crashed=crashed)

    async def playout(
        self, fen: str, skill_level: int, movetime_ms: int, explain: bool, mode: str
    ) -> EnginePlayoutResponse:
        t0 = time.monotonic()
        board = self._validate_fen(fen)
        if board.legal_moves.count() == 0:
            raise ApiError(422, "INVALID_FEN", "Position has no legal moves for playout.")

        worker = await self._acquire_worker()
        crashed = False
        try:
            await worker.configure({"UCI_LimitStrength": False, "Skill Level": skill_level})
            limit = chess.engine.Limit(time=movetime_ms / 1000.0, depth=14)
            play_res = await asyncio.wait_for(
                worker.play(board, limit, info=chess.engine.INFO_SCORE | chess.engine.INFO_PV),
                timeout=7.5,
            )
            info = play_res.info if isinstance(play_res.info, dict) else {}
            chosen = play_res.move if (play_res.move is not None and play_res.move in board.legal_moves) else next(iter(board.legal_moves))
            pv_objs = list(info.get("pv", [])) or [chosen]
            san = board.san(chosen)
            cp, mate = self._extract_white_score(info.get("score"))
            pv_ucis = [m.uci() for m in pv_objs]

            exp_key: str | None = None
            exp_params: dict[str, object] | None = None
            if explain:
                exp_key, exp_params = self._classify_playout_explanation(board, chosen, san, cp, mate)

            return EnginePlayoutResponse(
                move_uci=chosen.uci(),
                move_san=san,
                eval_cp=cp,
                mate_in=mate,
                pv=pv_ucis,
                explanation_key=exp_key,
                explanation_params=exp_params,
                elapsed_ms=int((time.monotonic() - t0) * 1000),
            )
        except asyncio.TimeoutError as exc:
            crashed = True
            raise ApiError(504, "ENGINE_TIMEOUT", "Playout engine timed out.", retry_after_ms=1500) from exc
        except chess.engine.EngineTerminatedError as exc:
            crashed = True
            raise ApiError(503, "ENGINE_BUSY", "Engine worker restarted.", retry_after_ms=1500) from exc
        except BaseException:
            crashed = True
            raise
        finally:
            await self._release_worker(worker, crashed=crashed)

    def _classify_playout_explanation(
        self,
        board: chess.Board,
        move: chess.Move,
        san: str,
        cp: int | None,
        mate: int | None,
    ) -> tuple[str, dict[str, object]]:
        b_after = board.copy(stack=False)
        b_after.push(move)
        params: dict[str, object] = {
            "best_san": san,
            "best_uci": move.uci(),
            "target_square": chess.square_name(move.to_square),
        }
        piece = board.piece_at(move.from_square)
        if piece:
            params["piece_role"] = chess.piece_name(piece.piece_type)
        if mate is not None:
            params["mate_in"] = mate

        if b_after.is_checkmate():
            return "checkmate", params
        if mate is not None and abs(mate) <= 5:
            return "forcing_check", params
        if board.is_castling(move):
            return "king_safety_castle", params
        if b_after.is_check():
            return "forcing_check", params
        # Check fork: moved piece attacks >= 2 opponent pieces of value >= knight or undefended
        attacked_high = 0
        for sq in b_after.attacks(move.to_square):
            target = b_after.piece_at(sq)
            if target and target.color == b_after.turn and target.piece_type in (chess.QUEEN, chess.ROOK, chess.BISHOP, chess.KNIGHT):
                attacked_high += 1
        if attacked_high >= 2:
            return "fork_attack", params
        if board.is_capture(move):
            return "win_material" if len(board.piece_map()) > 8 else "solid_capture", params
        if piece and piece.piece_type == chess.PAWN and (
            (piece.color == chess.WHITE and chess.square_rank(move.to_square) >= 4)
            or (piece.color == chess.BLACK and chess.square_rank(move.to_square) <= 3)
        ) and len(board.piece_map()) <= 12:
            return "passed_pawn_push", params
        if len(board.piece_map()) <= 8 and piece and piece.piece_type == chess.KING:
            return "endgame_opposition", params
        if move.to_square in (chess.D4, chess.E4, chess.D5, chess.E5):
            return "best_central_control", params
        if piece and piece.piece_type in (chess.KNIGHT, chess.BISHOP) and board.fullmove_number <= 10:
            return "development", params
        return "positional_control", params

    async def bot_move(self, fen: str, elo: int, movetime_ms: int | None) -> EngineBotResponse:
        t0 = time.monotonic()
        board = self._validate_fen(fen)
        legal_count = board.legal_moves.count()
        if legal_count == 0:
            raise ApiError(422, "INVALID_FEN", "Position has no legal moves.")

        if movetime_ms is None:
            ratio = (elo - 400) / 2450.0
            movetime_ms = int(120 + ratio * 980)

        worker = await self._acquire_worker()
        crashed = False
        try:
            if elo < 1320:
                skill = max(0, min(10, round((elo - 400) / 100)))
                await worker.configure({"UCI_LimitStrength": False, "Skill Level": skill})
                mpv = min(4, legal_count)
                limit = chess.engine.Limit(time=movetime_ms / 1000.0, depth=8)
                infos = await asyncio.wait_for(worker.analyse(board, limit, multipv=mpv), timeout=7.5)
                if not isinstance(infos, list):
                    infos = [infos]
                turn_sign = 1 if board.turn == chess.WHITE else -1
                scored: list[tuple[chess.Move, int, int | None, int | None]] = []
                for info in infos:
                    pv = info.get("pv", [])
                    if not pv:
                        continue
                    cp, mate = self._extract_white_score(info.get("score"))
                    eff = self._effective_cp(cp, mate) * turn_sign
                    scored.append((pv[0], eff, cp, mate))
                if not scored:
                    chosen = next(iter(board.legal_moves))
                    chosen_cp, chosen_mate = 0, None
                else:
                    best_eff = scored[0][1]
                    if elo >= 1100:
                        filtered = [s for s in scored if (best_eff - s[1]) <= 350]
                        if filtered:
                            scored = filtered
                    temp = max(18.0, (2050 - elo) * 0.11)
                    weights = [math.exp((s[1] - best_eff) / temp) for s in scored]
                    total_w = sum(weights)
                    r = random.random() * total_w
                    upto = 0.0
                    picked = scored[0]
                    for s_item, w_val in zip(scored, weights):
                        upto += w_val
                        if upto >= r:
                            picked = s_item
                            break
                    chosen, _, chosen_cp, chosen_mate = picked
            else:
                clamped_elo = max(1320, min(2850, elo))
                cfg: dict[str, object] = {
                    "UCI_LimitStrength": elo < 2850,
                    "UCI_Elo": clamped_elo,
                    "Skill Level": 20,
                }
                await worker.configure(cfg)
                limit = chess.engine.Limit(time=movetime_ms / 1000.0, depth=15)
                play_res = await asyncio.wait_for(
                    worker.play(board, limit, info=chess.engine.INFO_SCORE | chess.engine.INFO_PV),
                    timeout=7.5,
                )
                info = play_res.info if isinstance(play_res.info, dict) else {}
                chosen = play_res.move if (play_res.move is not None and play_res.move in board.legal_moves) else next(iter(board.legal_moves))
                chosen_cp, chosen_mate = self._extract_white_score(info.get("score"))

            san = board.san(chosen)
            return EngineBotResponse(
                move_uci=chosen.uci(),
                move_san=san,
                eval_cp=chosen_cp,
                mate_in=chosen_mate,
                applied_elo=elo,
                elapsed_ms=int((time.monotonic() - t0) * 1000),
            )
        except asyncio.TimeoutError as exc:
            crashed = True
            raise ApiError(504, "ENGINE_TIMEOUT", "Bot search timed out.", retry_after_ms=1500) from exc
        except chess.engine.EngineTerminatedError as exc:
            crashed = True
            raise ApiError(503, "ENGINE_BUSY", "Engine worker restarted.", retry_after_ms=1500) from exc
        except BaseException:
            crashed = True
            raise
        finally:
            await self._release_worker(worker, crashed=crashed)

    async def analyze_game(self, req: EngineGameRequest) -> EngineGameResponse:
        t0 = time.monotonic()
        init_fen = req.initial_fen.strip() if req.initial_fen else chess.STARTING_FEN
        board = self._validate_fen(init_fen)
        norm_init_fen = board.fen()

        white_name = "White"
        black_name = "Black"
        result_str: str = "*"
        move_objs: list[chess.Move] = []

        if req.moves_uci is not None:
            for uci in req.moves_uci:
                try:
                    mv = chess.Move.from_uci(uci.strip().lower())
                    if mv not in board.legal_moves:
                        raise ValueError(f"Illegal move {uci}")
                    move_objs.append(mv)
                    board.push(mv)
                except Exception as exc:
                    raise ApiError(422, "INVALID_PGN", f"Invalid UCI sequence: {exc}") from exc
        else:
            assert req.pgn is not None
            game = chess.pgn.read_game(io.StringIO(req.pgn))
            if game is None or game.errors:
                raise ApiError(422, "INVALID_PGN", "Malformed PGN.")
            if not req.initial_fen and "FEN" in game.headers:
                board = self._validate_fen(game.headers["FEN"])
                norm_init_fen = board.fen()
            else:
                board = self._validate_fen(norm_init_fen)
            white_name = game.headers.get("White", "White") or "White"
            black_name = game.headers.get("Black", "Black") or "Black"
            raw_res = game.headers.get("Result", "*")
            result_str = raw_res if raw_res in ("1-0", "0-1", "1/2-1/2", "*") else "*"
            for mv in game.mainline_moves():
                if mv not in board.legal_moves:
                    raise ApiError(422, "INVALID_PGN", f"Illegal move in PGN: {mv.uci()}")
                move_objs.append(mv)
                board.push(mv)

        if not move_objs or len(move_objs) > 300:
            raise ApiError(422, "INVALID_PGN", "Game must contain 1..300 plies.")

        depth = req.depth or 10
        movetime_ms = req.movetime_ms or 120
        sample_rate = req.sample_rate or 1

        worker = await self._acquire_worker()
        crashed = False
        try:
            await worker.configure({"UCI_LimitStrength": False, "Skill Level": 20})
            replay_board = chess.Board(norm_init_fen)
            limit = chess.engine.Limit(depth=depth, time=movetime_ms / 1000.0)
            init_info = await asyncio.wait_for(worker.analyse(replay_board, limit), timeout=6.0)
            init_cp, init_mate = self._extract_white_score(init_info.get("score"))
            init_pv = init_info.get("pv", [])
            initial_eval = InitialEval(
                eval_cp=init_cp,
                mate_in=init_mate,
                best_move_uci=init_pv[0].uci() if init_pv else None,
                depth=int(init_info.get("depth", depth)),
            )

            prev_cp, prev_mate = init_cp, init_mate
            prev_best_uci = initial_eval.best_move_uci
            plies_out: list[AnalyzedPly] = []
            first_dev: TheoryDeviation | None = None

            w_acc_list: list[float] = []
            b_acc_list: list[float] = []
            phase_scores: dict[tuple[str, str], list[float]] = {
                ("w", "op"): [], ("w", "mg"): [], ("w", "eg"): [],
                ("b", "op"): [], ("b", "mg"): [], ("b", "eg"): [],
            }

            for idx, mv in enumerate(move_objs, start=1):
                if (time.monotonic() - t0) > 27.0:
                    raise ApiError(504, "ENGINE_TIMEOUT", "Game analysis deadline exceeded.", retry_after_ms=2000)

                fen_before = replay_board.fen()
                mover = "w" if replay_board.turn == chess.WHITE else "b"
                san = replay_board.san(mv)
                uci = mv.uci()
                piece_count = len(replay_board.piece_map())
                in_book = idx <= 16 and (await asyncio.to_thread(self._db.has_opening_move, fen_before, uci)) is not None
                if first_dev is None and idx <= 16 and not in_book:
                    expected = await asyncio.to_thread(self._db.get_opening_top_line, fen_before)
                    if expected is not None and expected[1] != uci:
                        first_dev = TheoryDeviation(
                            ply=idx,
                            expected_uci=expected[1],
                            played_uci=uci,
                            line_name=expected[0],
                        )

                sampled = (idx % sample_rate == 0) or (idx == len(move_objs))
                if sampled and idx > 1 and not plies_out[-1].sampled:
                    info_b = await asyncio.wait_for(worker.analyse(replay_board, limit), timeout=5.0)
                    prev_cp, prev_mate = self._extract_white_score(info_b.get("score"))
                    bpv = info_b.get("pv", [])
                    prev_best_uci = bpv[0].uci() if bpv else None
                replay_board.push(mv)
                fen_after = replay_board.fen()
                if replay_board.legal_moves.count() == 0:
                    if replay_board.is_check():
                        after_mate = 0
                        after_cp = 10000 if replay_board.turn == chess.BLACK else -10000
                    else:
                        after_mate = None
                        after_cp = 0
                    next_best_uci = None
                elif sampled:
                    cached_after = await asyncio.to_thread(self._db.get_cached_eval, fen_after, depth, 1)
                    if cached_after is not None:
                        after_cp = cached_after.get("eval_cp")  # type: ignore[assignment]
                        after_mate = cached_after.get("mate_in")  # type: ignore[assignment]
                        next_best_uci = cached_after.get("best_move_uci")  # type: ignore[assignment]
                    else:
                        info = await asyncio.wait_for(worker.analyse(replay_board, limit), timeout=5.0)
                        after_cp, after_mate = self._extract_white_score(info.get("score"))
                        npv = info.get("pv", [])
                        npv_uci = [m.uci() for m in npv]
                        next_best_uci = npv_uci[0] if npv_uci else None
                        d_after = int(info.get("depth", depth))
                        try:
                            await asyncio.to_thread(
                                self._db.put_cached_eval,
                                fen_after,
                                d_after,
                                1,
                                {
                                    "fen": fen_after,
                                    "depth": d_after,
                                    "eval_cp": after_cp,
                                    "mate_in": after_mate,
                                    "best_move_uci": next_best_uci,
                                    "pv": npv_uci,
                                    "lines": [
                                        {
                                            "rank": 1,
                                            "eval_cp": after_cp,
                                            "mate_in": after_mate,
                                            "pv": npv_uci,
                                            "depth": d_after,
                                        }
                                    ],
                                    "cached": False,
                                    "elapsed_ms": 0,
                                },
                            )
                        except Exception:
                            pass
                else:
                    after_cp, after_mate = prev_cp, prev_mate
                    next_best_uci = None

                eff_before = self._effective_cp(prev_cp, prev_mate)
                eff_after = self._effective_cp(after_cp, after_mate)
                sign = 1 if mover == "w" else -1
                cp_loss = max(0, (eff_before - eff_after) * sign)

                wp_before = self._win_prob(eff_before)
                wp_after = self._win_prob(eff_after)
                wp_drop = max(0.0, (wp_before - wp_after) * 100.0 * sign)
                move_acc = max(0.0, min(100.0, 103.1668 * math.exp(-0.04354 * wp_drop) - 3.1669))

                if in_book and cp_loss <= 35:
                    cls = "book"
                elif prev_best_uci == uci and cp_loss <= 15:
                    cls = "best"
                elif cp_loss <= 25:
                    cls = "good"
                elif cp_loss <= 80:
                    cls = "inaccuracy"
                elif cp_loss <= 200:
                    cls = "mistake"
                else:
                    cls = "blunder"

                plies_out.append(
                    AnalyzedPly(
                        ply=idx,
                        san=san,
                        uci=uci,
                        fen_before=fen_before,
                        fen_after=fen_after,
                        mover_side=mover,
                        eval_before_cp=prev_cp,
                        mate_before=prev_mate,
                        eval_after_cp=after_cp,
                        mate_after=after_mate,
                        best_move_uci=prev_best_uci,
                        centipawn_loss=cp_loss,
                        classification=cls,
                        sampled=sampled,
                    )
                )
                if sampled:
                    if mover == "w":
                        w_acc_list.append(move_acc)
                    else:
                        b_acc_list.append(move_acc)
                    ph = "op" if idx <= 16 else ("eg" if piece_count <= 12 else "mg")
                    phase_scores[(mover, ph)].append(move_acc)

                prev_cp, prev_mate, prev_best_uci = after_cp, after_mate, next_best_uci

            def avg(xs: list[float], default: float | None = None) -> float | None:
                return round(sum(xs) / len(xs), 1) if xs else default

            acc_white = avg(w_acc_list, 100.0)
            acc_black = avg(b_acc_list, 100.0)

            return EngineGameResponse(
                white_name=white_name,
                black_name=black_name,
                result=result_str,  # type: ignore[arg-type]
                initial_fen=norm_init_fen,
                initial_eval=initial_eval,
                plies=plies_out,
                accuracy_white=acc_white if acc_white is not None else 100.0,
                accuracy_black=acc_black if acc_black is not None else 100.0,
                white_opening_accuracy=avg(phase_scores[("w", "op")]),
                white_middlegame_accuracy=avg(phase_scores[("w", "mg")]),
                white_endgame_accuracy=avg(phase_scores[("w", "eg")]),
                black_opening_accuracy=avg(phase_scores[("b", "op")]),
                black_middlegame_accuracy=avg(phase_scores[("b", "mg")]),
                black_endgame_accuracy=avg(phase_scores[("b", "eg")]),
                first_theory_deviation=first_dev,
                elapsed_ms=int((time.monotonic() - t0) * 1000),
            )
        except ApiError:
            raise
        except asyncio.TimeoutError as exc:
            crashed = True
            raise ApiError(504, "ENGINE_TIMEOUT", "Game analysis timed out.", retry_after_ms=2000) from exc
        except chess.engine.EngineTerminatedError as exc:
            crashed = True
            raise ApiError(503, "ENGINE_BUSY", "Engine worker restarted.", retry_after_ms=1500) from exc
        except BaseException:
            crashed = True
            raise
        finally:
            await self._release_worker(worker, crashed=crashed)
