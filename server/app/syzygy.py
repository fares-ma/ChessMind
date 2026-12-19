"""Syzygy 7-piece tablebase probe with strict validation and SQLite cache."""

from __future__ import annotations

import asyncio
from datetime import datetime, timezone
import json
import chess
import httpx

from .db import Database, fen_4_key, validate_board_fen
from .models import ApiError, SyzygyMove, SyzygyProbeResponse


class SyzygyService:
    def __init__(self, db: Database, upstream_url: str) -> None:
        self._db = db
        self._upstream = upstream_url.rstrip("/")

    async def probe(self, fen: str) -> SyzygyProbeResponse:
        board = validate_board_fen(fen)

        piece_count = len(board.piece_map())
        if piece_count > 7:
            raise ApiError(
                422,
                "TOO_MANY_PIECES",
                f"Syzygy supports <= 7 pieces; position has {piece_count}.",
                details={"piece_count": piece_count},
            )

        fk = fen_4_key(board.fen())
        cached_raw = await asyncio.to_thread(self._db.get_syzygy_cache, fk)
        if cached_raw is not None:
            data = json.loads(cached_raw)
            data["cached"] = True
            return SyzygyProbeResponse(**data)

        try:
            async with httpx.AsyncClient(timeout=4.5) as client:
                resp = await client.get(
                    self._upstream,
                    params={"fen": board.fen()},
                    headers={"User-Agent": "ChessMindBackend/1.0"},
                )
        except httpx.TimeoutException as exc:
            raise ApiError(
                504,
                "ENGINE_TIMEOUT",
                "Upstream Syzygy tablebase timed out.",
                retry_after_ms=1500,
            ) from exc
        except httpx.HTTPError as exc:
            raise ApiError(
                502,
                "UPSTREAM_ERROR",
                "Upstream Syzygy service unavailable.",
                retry_after_ms=2000,
            ) from exc

        if resp.status_code == 404:
            raise ApiError(404, "NOT_FOUND", "Position not found in Syzygy tablebase.")
        if resp.status_code == 429:
            raise ApiError(503, "UPSTREAM_ERROR", "Upstream Syzygy rate limited.", retry_after_ms=2000)
        if resp.status_code >= 400:
            raise ApiError(
                502,
                "UPSTREAM_ERROR",
                f"Upstream Syzygy returned HTTP {resp.status_code}.",
                retry_after_ms=2000,
            )

        try:
            payload = resp.json()
        except ValueError as exc:
            raise ApiError(
                502,
                "UPSTREAM_ERROR",
                "Upstream Syzygy returned invalid JSON.",
                retry_after_ms=2000,
            ) from exc
        if not isinstance(payload, dict):
            raise ApiError(
                502,
                "UPSTREAM_ERROR",
                "Upstream Syzygy returned unexpected response format.",
                retry_after_ms=2000,
            )
        raw_moves = payload.get("moves", [])
        moves_out: list[SyzygyMove] = []
        for mv in raw_moves[:20]:
            uci = str(mv.get("uci", ""))
            san = str(mv.get("san", ""))
            if not uci:
                continue
            moves_out.append(
                SyzygyMove(
                    uci=uci,
                    san=san or uci,
                    category=str(mv.get("category", "unknown")),
                    dtz=mv.get("dtz"),
                    dtm=mv.get("dtm"),
                )
            )

        best_uci = moves_out[0].uci if moves_out else None
        out = SyzygyProbeResponse(
            fen=board.fen(),
            category=str(payload.get("category", "unknown")),
            dtz=payload.get("dtz"),
            dtm=payload.get("dtm"),
            best_move_uci=best_uci,
            moves=moves_out,
            cached=False,
        )
        now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        await asyncio.to_thread(self._db.put_syzygy_cache, fk, out.model_dump_json(), now_iso)
        return out
