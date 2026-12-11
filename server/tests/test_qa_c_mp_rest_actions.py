"""QA-C: REST fallback for multiplayer in-game actions (no WebSocket)."""

from __future__ import annotations

import asyncio
import os
import tempfile
import time

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from tests.test_server import _seed_test_db


def _client(db_file: str) -> TestClient:
    cfg = Settings(
        db_path=db_file,
        key_u1="test-u1",
        key_u2="test-u2",
        key_u3="test-u3",
        stockfish_path="nonexistent-stockfish-for-test",
        max_concurrent_analyses=1,
        max_engine_queue=4,
        stockfish_hash_mb=16,
        rate_limit_rpm=400,
        syzygy_upstream_url="http://127.0.0.1:9",
        lichess_daily_url="http://127.0.0.1:9",
        max_body_bytes=1024 * 1024,
    )
    return TestClient(create_app(cfg))


def test_mp_rest_actions_move_promotion_draw_and_resign() -> None:
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        client = _client(db_file)
        h1 = {"X-ChessMind-Key": "test-u1"}
        h2 = {"X-ChessMind-Key": "test-u2"}
        h3 = {"X-ChessMind-Key": "test-u3"}

        room = client.post(
            "/v1/mp/rooms",
            headers=h1,
            json={"time_control_ms": 300000, "increment_ms": 0, "preferred_side": "white"},
        ).json()
        gid = room["game_id"]
        assert client.post(f"/v1/mp/rooms/{room['room_code']}/join", headers=h2, json={}).status_code == 200

        def act(h: dict[str, str], body: dict[str, object]):
            return client.post(f"/v1/mp/games/{gid}/action", headers=h, json=body)

        # Out-of-turn and malformed requests are rejected.
        r = act(h2, {"type": "move", "uci": "e7e5"})
        assert r.status_code == 409
        assert r.json()["error"]["code"] == "NOT_YOUR_TURN"
        assert act(h1, {"type": "move"}).status_code == 422
        assert act(h1, {"type": "move", "uci": "e2e9"}).status_code == 422
        # Rematch actions are accepted over REST too (QA-D), but only after the game ends.
        r_rm = act(h1, {"type": "accept_rematch"})
        assert r_rm.status_code == 409 and r_rm.json()["error"]["code"] == "GAME_ACTIVE"
        assert act(h1, {"type": "rematch_now"}).status_code == 422
        # Spectators cannot act.
        assert act(h3, {"type": "resign"}).status_code == 403

        # Illegal move rejected, legal sequence accepted; underpromotion works.
        assert act(h1, {"type": "move", "uci": "e2e5"}).json()["error"]["code"] == "ILLEGAL_MOVE"
        seq = [
            (h1, "h2h4"), (h2, "g7g5"), (h1, "h4g5"), (h2, "h7h5"),
            (h1, "g5g6"), (h2, "h5h4"), (h1, "g6g7"), (h2, "h4h3"),
            (h1, "g7h8n"),
        ]
        st = None
        for h, uci in seq:
            r = act(h, {"type": "move", "uci": uci})
            assert r.status_code == 200, (uci, r.text)
            st = r.json()
        assert st is not None
        assert st["moves_uci"][-1] == "g7h8n"
        assert st["moves_san"][-1] == "gxh8=N"
        assert st["my_side"] == "white"

        # The opponent's REST snapshot reflects the same game.
        snap = client.get(f"/v1/mp/games/{gid}", headers=h2).json()
        assert snap["moves_uci"] == st["moves_uci"]

        # Draw offer / decline, then resignation finishes the game.
        assert act(h2, {"type": "offer_draw"}).json()["draw_offer_by"] == "black"
        assert act(h1, {"type": "decline_draw"}).json()["draw_offer_by"] is None
        fin = act(h2, {"type": "resign"}).json()
        assert fin["status"] == "finished"
        assert fin["result"] == "1-0"
        assert act(h1, {"type": "move", "uci": "a2a3"}).json()["error"]["code"] == "GAME_NOT_ACTIVE"
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_mp_rest_fallback_refreshes_disconnect_grace_timer() -> None:
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        client = _client(db_file)
        h1 = {"X-ChessMind-Key": "test-u1"}
        h2 = {"X-ChessMind-Key": "test-u2"}

        room = client.post(
            "/v1/mp/rooms",
            headers=h1,
            json={"time_control_ms": 300000, "increment_ms": 0, "preferred_side": "white"},
        ).json()
        gid = room["game_id"]
        assert client.post(f"/v1/mp/rooms/{room['room_code']}/join", headers=h2, json={}).status_code == 200

        hub = client.app.state.mp_hub
        # Simulate u1's WebSocket dropping with an almost-expired grace deadline.
        hub._disconnect_grace_until[(gid, "u1")] = time.monotonic() - 1.0

        # Polling over REST refreshes the grace deadline so the watchdog does NOT forfeit.
        r_poll = client.get(f"/v1/mp/games/{gid}", headers=h1)
        assert r_poll.status_code == 200
        assert r_poll.json()["status"] == "playing"
        asyncio.run(hub.run_watchdog_tick())
        assert client.get(f"/v1/mp/games/{gid}", headers=h1).json()["status"] == "playing"

        # Submitting a move over REST also keeps the grace deadline alive.
        hub._disconnect_grace_until[(gid, "u1")] = time.monotonic() - 1.0
        r_move = client.post(f"/v1/mp/games/{gid}/action", headers=h1, json={"type": "move", "uci": "e2e4"})
        assert r_move.status_code == 200
        assert r_move.json()["status"] == "playing"
        asyncio.run(hub.run_watchdog_tick())
        assert client.get(f"/v1/mp/games/{gid}", headers=h1).json()["status"] == "playing"

        # Without any REST activity, an expired grace timer does mark the game abandoned.
        hub._disconnect_grace_until[(gid, "u1")] = time.monotonic() - 1.0
        asyncio.run(hub.run_watchdog_tick())
        fin = client.get(f"/v1/mp/games/{gid}", headers=h1).json()
        assert fin["status"] == "finished"
        assert fin["termination"] == "abandoned"
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_mp_rest_abort_waiting_room() -> None:
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        client = _client(db_file)
        h1 = {"X-ChessMind-Key": "test-u1"}
        room = client.post("/v1/mp/rooms", headers=h1, json={}).json()
        r = client.post(f"/v1/mp/games/{room['game_id']}/action", headers=h1, json={"type": "abort"})
        assert r.status_code == 200
        assert r.json()["status"] == "aborted"
        assert client.post(
            "/v1/mp/games/mp_doesnotexist/action", headers=h1, json={"type": "resign"}
        ).status_code == 404
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_mp_rest_fallback_refreshes_disconnect_grace_timer() -> None:
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        client = _client(db_file)
        h1 = {"X-ChessMind-Key": "test-u1"}
        h2 = {"X-ChessMind-Key": "test-u2"}

        room = client.post(
            "/v1/mp/rooms",
            headers=h1,
            json={"time_control_ms": 300000, "increment_ms": 0, "preferred_side": "white"},
        ).json()
        gid = room["game_id"]
        assert client.post(f"/v1/mp/rooms/{room['room_code']}/join", headers=h2, json={}).status_code == 200

        hub = client.app.state.mp_hub
        # Simulate u1's WebSocket dropping with an almost-expired grace deadline.
        hub._disconnect_grace_until[(gid, "u1")] = time.monotonic() - 1.0

        # Polling over REST refreshes the grace deadline so the watchdog does NOT forfeit.
        r_poll = client.get(f"/v1/mp/games/{gid}", headers=h1)
        assert r_poll.status_code == 200
        assert r_poll.json()["status"] == "playing"
        asyncio.run(hub.run_watchdog_tick())
        assert client.get(f"/v1/mp/games/{gid}", headers=h1).json()["status"] == "playing"

        # Submitting a move over REST also keeps the grace deadline alive.
        hub._disconnect_grace_until[(gid, "u1")] = time.monotonic() - 1.0
        r_move = client.post(f"/v1/mp/games/{gid}/action", headers=h1, json={"type": "move", "uci": "e2e4"})
        assert r_move.status_code == 200
        assert r_move.json()["status"] == "playing"
        asyncio.run(hub.run_watchdog_tick())
        assert client.get(f"/v1/mp/games/{gid}", headers=h1).json()["status"] == "playing"

        # Without any REST activity, an expired grace timer does mark the game abandoned.
        hub._disconnect_grace_until[(gid, "u1")] = time.monotonic() - 1.0
        asyncio.run(hub.run_watchdog_tick())
        fin = client.get(f"/v1/mp/games/{gid}", headers=h1).json()
        assert fin["status"] == "finished"
        assert fin["termination"] == "abandoned"
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)
