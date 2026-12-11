"""QA-D: server hardening, multiplayer resume/rematch over REST, Friends Rivalry."""

from __future__ import annotations

from datetime import datetime, timezone
import os
import sqlite3
import tempfile
import uuid

from fastapi.testclient import TestClient
import pytest

from app.config import Settings
from app.db import Database, iso_week_bounds, iso_week_key
from app.main import create_app
from tests.test_server import _seed_test_db


def _settings(db_file: str) -> Settings:
    return Settings(
        db_path=db_file,
        key_u1="test-u1",
        key_u2="test-u2",
        key_u3="test-u3",
        stockfish_path="nonexistent-stockfish-for-test",
        max_concurrent_analyses=1,
        max_engine_queue=4,
        stockfish_hash_mb=16,
        rate_limit_rpm=1000,
        syzygy_upstream_url="http://127.0.0.1:9",
        lichess_daily_url="http://127.0.0.1:9",
        max_body_bytes=1024 * 1024,
    )


@pytest.fixture()
def env():
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    _seed_test_db(db_file)
    client = TestClient(create_app(_settings(db_file)))
    try:
        yield client, db_file
    finally:
        client.close()
        for suffix in ("", "-wal", "-shm"):
            try:
                os.remove(db_file + suffix)
            except OSError:
                pass


def _guest(client: TestClient, name: str) -> tuple[str, dict[str, str]]:
    r = client.post(
        "/v1/auth/guest",
        json={"device_id": f"qa-d-{name}-{uuid.uuid4().hex[:8]}", "client_app": "flutter", "platform": "web"},
    )
    assert r.status_code == 200, r.text
    body = r.json()
    db_name_fix = {"Authorization": f"Bearer {body['session_token']}"}
    return str(body["user_id"]), db_name_fix


def _befriend(client: TestClient, a: tuple[str, dict], b: tuple[str, dict]) -> None:
    assert client.post("/v1/social/friends/request", headers=a[1], json={"to_user_id": b[0]}).json()["status"] == "pending"
    assert client.post(
        "/v1/social/friends/respond", headers=b[1], json={"requester_user_id": a[0], "accept": True}
    ).json()["status"] == "accepted"


def _room_game(client: TestClient, white: tuple[str, dict], black: tuple[str, dict], tc: int = 300_000) -> str:
    room = client.post(
        "/v1/mp/rooms", headers=white[1], json={"time_control_ms": tc, "increment_ms": 0, "preferred_side": "white"}
    )
    assert room.status_code == 200, room.text
    j = client.post(f"/v1/mp/rooms/{room.json()['room_code']}/join", headers=black[1], json={})
    assert j.status_code == 200, j.text
    return str(room.json()["game_id"])


def _act(client: TestClient, gid: str, who: tuple[str, dict], body: dict):
    return client.post(f"/v1/mp/games/{gid}/action", headers=who[1], json=body)


def _play(client: TestClient, gid: str, white, black, moves: list[str]) -> None:
    for i, mv in enumerate(moves):
        r = _act(client, gid, white if i % 2 == 0 else black, {"type": "move", "uci": mv})
        assert r.status_code == 200, r.text


def test_schema_indexes_and_weekly_table_created(env) -> None:
    _, db_file = env
    conn = sqlite3.connect(db_file)
    try:
        names = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type IN ('index','table')")}
    finally:
        conn.close()
    for expected in (
        "weekly_stat_baselines",
        "idx_club_members_user",
        "idx_clubs_owner",
        "idx_oauth_identities_user",
        "idx_password_reset_user",
        "idx_shared_games_user",
        "idx_daily_attempts_user",
        "idx_mp_games_status_updated",
        "idx_mp_games_black_white",
    ):
        assert expected in names, expected
    # Re-opening an existing DB is idempotent (migration safety).
    Database(db_file, "http://127.0.0.1:9")
    Database(db_file, "http://127.0.0.1:9")


def test_iso_week_helpers() -> None:
    key, start, end = iso_week_bounds(datetime(2026, 12, 10, 15, 0, tzinfo=timezone.utc))
    assert key == "2026-W50"
    assert start == datetime(2026, 12, 7, tzinfo=timezone.utc)
    assert (end - start).days == 7
    assert iso_week_key(datetime(2027, 1, 3, tzinfo=timezone.utc)) == "2026-W53"


def test_mp_active_resume_and_no_double_booking(env) -> None:
    client, _ = env
    a, b, c = _guest(client, "a"), _guest(client, "b"), _guest(client, "c")
    assert client.get("/v1/mp/active", headers=a[1]).json() == {"game": None}

    room = client.post("/v1/mp/rooms", headers=a[1], json={"time_control_ms": 180000}).json()
    act = client.get("/v1/mp/active", headers=a[1]).json()["game"]
    assert act["game_id"] == room["game_id"] and act["status"] == "waiting"

    client.post(f"/v1/mp/rooms/{room['room_code']}/join", headers=b[1], json={})
    act_b = client.get("/v1/mp/active", headers=b[1]).json()["game"]
    assert act_b["game_id"] == room["game_id"] and act_b["status"] == "playing" and act_b["my_side"]

    # Busy players cannot open a second room or join another one ...
    r = client.post("/v1/mp/rooms", headers=a[1], json={})
    assert r.status_code == 409 and r.json()["error"]["code"] == "ALREADY_IN_GAME"
    assert r.json()["error"]["details"]["game_id"] == room["game_id"]
    other = client.post("/v1/mp/rooms", headers=c[1], json={}).json()
    r = client.post(f"/v1/mp/rooms/{other['room_code']}/join", headers=b[1], json={})
    assert r.status_code == 409 and r.json()["error"]["code"] == "ALREADY_IN_GAME"
    # ... and quick-match hands back the running game instead of a second one.
    q = client.post("/v1/mp/queue", headers=a[1], json={"time_control_ms": 180000}).json()
    assert q["status"] == "matched" and q["game_id"] == room["game_id"]
    assert client.get("/v1/mp/queue/status", headers=a[1]).json()["status"] == "idle"

    # Once the game ends there is nothing to resume.
    _act(client, room["game_id"], a, {"type": "abort"})
    assert client.get("/v1/mp/active", headers=b[1]).json() == {"game": None}
    assert client.get("/v1/mp/active").status_code == 401


def test_mutual_draw_offer_is_agreement_and_rest_rematch(env) -> None:
    client, _ = env
    a, b = _guest(client, "a"), _guest(client, "b")
    gid = _room_game(client, a, b)
    _play(client, gid, a, b, ["e2e4", "e7e5"])
    assert _act(client, gid, a, {"type": "offer_draw"}).json()["draw_offer_by"] is not None
    st = _act(client, gid, b, {"type": "offer_draw"}).json()
    assert st["status"] == "finished" and st["result"] == "1/2-1/2" and st["termination"] == "agreement"
    assert st["rematch_game_id"] is None

    r = _act(client, gid, a, {"type": "accept_rematch"})
    assert r.status_code == 409 and r.json()["error"]["code"] == "NO_REMATCH_OFFER"
    assert _act(client, gid, a, {"type": "offer_rematch"}).json()["rematch_offer_by"] == "white"
    r = _act(client, gid, a, {"type": "accept_rematch"})
    assert r.status_code == 409  # cannot accept your own offer
    st = _act(client, gid, b, {"type": "accept_rematch"}).json()
    new_gid = st["rematch_game_id"]
    assert new_gid and new_gid != gid
    # Both players see the follow-up game id on the old game (REST pollers follow it).
    assert client.get(f"/v1/mp/games/{gid}", headers=a[1]).json()["rematch_game_id"] == new_gid
    g2 = client.get(f"/v1/mp/games/{new_gid}", headers=a[1]).json()
    assert g2["status"] == "playing" and g2["my_side"] == "black"  # colours swapped
    assert client.get("/v1/mp/active", headers=b[1]).json()["game"]["game_id"] == new_gid
    r = _act(client, gid, b, {"type": "offer_rematch"})
    assert r.status_code == 409 and r.json()["error"]["code"] == "REMATCH_ALREADY_STARTED"

    # Both histories contain the drawn game.
    for who in (a, b):
        hist = client.get("/v1/mp/history", headers=who[1]).json()["games"]
        assert any(g["game_id"] == gid and g["result"] == "1/2-1/2" for g in hist)


def test_social_limits_friend_requests_clubs_and_messages(env) -> None:
    client, db_file = env
    a, b = _guest(client, "a"), _guest(client, "b")
    # Club ownership cap.
    db = Database(db_file, "http://127.0.0.1:9")
    for i in range(Database.MAX_OWNED_CLUBS):
        db.create_club(owner_user_id=a[0], name=f"Club {i}", description="", badge_color="blue", is_public=True)
    r = client.post("/v1/social/clubs", headers=a[1], json={"name": "One too many"})
    assert r.status_code == 409 and r.json()["error"]["code"] == "TOO_MANY_CLUBS"

    club = client.post("/v1/social/clubs", headers=b[1], json={"name": "Chat Club"}).json()
    for i in range(8):
        assert client.post(f"/v1/social/clubs/{club['club_id']}/messages", headers=b[1], json={"body": f"m{i}"}).status_code == 201
    r = client.post(f"/v1/social/clubs/{club['club_id']}/messages", headers=b[1], json={"body": "spam"})
    assert r.status_code == 429 and r.json()["error"]["code"] == "RATE_LIMITED"
    assert int(r.headers["Retry-After"]) >= 1
    # Non-members still get the membership error (not the limiter).
    r = client.post(f"/v1/social/clubs/{club['club_id']}/messages", headers=a[1], json={"body": "hi"})
    assert r.status_code == 403
    assert client.get("/v1/social/clubs", headers=a[1], params={"q": "x" * 65}).status_code == 422

    # Pending friend-request cap.
    conn = sqlite3.connect(db_file)
    now = "2026-12-10T00:00:00Z"
    for i in range(Database.MAX_PENDING_FRIEND_REQUESTS):
        uid = f"usr_fake_{i}"
        conn.execute(
            "INSERT INTO users (user_id, account_type, created_at, updated_at) VALUES (?, 'guest', ?, ?)",
            (uid, now, now),
        )
        conn.execute(
            "INSERT INTO friendships (requester_id, addressee_id, status, created_at, updated_at) VALUES (?, ?, 'pending', ?, ?)",
            (a[0], uid, now, now),
        )
    conn.commit()
    conn.close()
    r = client.post("/v1/social/friends/request", headers=a[1], json={"to_user_id": b[0]})
    assert r.status_code == 429 and r.json()["error"]["code"] == "TOO_MANY_FRIEND_REQUESTS"
    # An incoming request can still be accepted by sending one back (no new row needed).
    assert client.post("/v1/social/friends/request", headers=b[1], json={"to_user_id": a[0]}).json()["status"] == "pending"
    assert client.post("/v1/social/friends/request", headers=a[1], json={"to_user_id": b[0]}).json()["status"] == "accepted"


def test_friends_rivalry_head_to_head_streak_and_weekly_challenge(env) -> None:
    client, db_file = env
    a, b, c = _guest(client, "a"), _guest(client, "b"), _guest(client, "c")

    r = client.get(f"/v1/social/rivalry/{b[0]}", headers=a[1])
    assert r.status_code == 403 and r.json()["error"]["code"] == "NOT_FRIENDS"
    assert client.get("/v1/social/rivalry/usr_missing", headers=a[1]).status_code == 404
    assert client.get(f"/v1/social/rivalry/{a[0]}", headers=a[1]).status_code == 400
    _befriend(client, a, b)

    empty = client.get(f"/v1/social/rivalry/{b[0]}", headers=a[1]).json()
    assert empty["head_to_head"]["games"] == 0 and empty["leader"] == "tied"
    assert empty["streak"] == {"holder": None, "count": 0}
    assert empty["weekly"]["week_key"] == iso_week_key()
    assert {m["key"] for m in empty["weekly"]["metrics"]} == {"puzzles_solved", "daily_puzzles", "h2h_wins", "xp_gained"}

    # Game 1: A (white) wins by resignation. Game 2: draw. Games 3+4: B wins twice.
    g1 = _room_game(client, a, b)
    _play(client, g1, a, b, ["e2e4", "e7e5"])
    _act(client, g1, b, {"type": "resign"})
    g2 = _room_game(client, b, a)
    _play(client, g2, b, a, ["d2d4", "d7d5"])
    _act(client, g2, b, {"type": "offer_draw"})
    _act(client, g2, a, {"type": "accept_draw"})
    for _ in range(2):
        g = _room_game(client, a, b)
        _play(client, g, a, b, ["e2e4", "e7e5"])
        _act(client, g, a, {"type": "resign"})
    # An aborted game and a game against someone else do not count.
    g_ab = _room_game(client, a, b)
    _act(client, g_ab, a, {"type": "abort"})
    _befriend(client, a, c)
    g_c = _room_game(client, a, c)
    _play(client, g_c, a, c, ["e2e4", "e7e5"])
    _act(client, g_c, c, {"type": "resign"})

    riv = client.get(f"/v1/social/rivalry/{b[0]}", headers=a[1]).json()
    h2h = riv["head_to_head"]
    assert (h2h["games"], h2h["wins"], h2h["draws"], h2h["losses"]) == (4, 1, 1, 2)
    assert riv["leader"] == "friend"
    assert riv["streak"] == {"holder": "friend", "count": 2}
    assert [g["outcome"] for g in riv["last_games"]] == ["loss", "loss", "draw", "win"]
    assert riv["last_games"][2]["my_side"] == "black"
    # Mirror view from B.
    riv_b = client.get(f"/v1/social/rivalry/{a[0]}", headers=b[1]).json()
    assert (riv_b["head_to_head"]["wins"], riv_b["head_to_head"]["losses"]) == (2, 1)
    assert riv_b["leader"] == "me" and riv_b["streak"] == {"holder": "me", "count": 2}
    wk = {m["key"]: m for m in riv_b["weekly"]["metrics"]}
    assert wk["h2h_wins"]["me"] == 2 and wk["h2h_wins"]["friend"] == 1 and wk["h2h_wins"]["leader"] == "me"

    # Friends list carries a compact head-to-head per friend.
    friends = {f["user_id"]: f for f in client.get("/v1/social/friends", headers=a[1]).json()["friends"]}
    assert friends[b[0]]["h2h"] == {"wins": 1, "draws": 1, "losses": 2, "games": 4}
    assert friends[c[0]]["h2h"] == {"wins": 1, "draws": 0, "losses": 0, "games": 1}

    # Weekly puzzles: the first sync sets the baseline, later syncs count.
    def _sync(who, solved: list[str], xp: int):
        r = client.post(
            "/v1/sync",
            headers=who[1],
            json={
                "client_app": "flutter",
                "device_id": "dev",
                "platform": "web",
                "client_updated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "state": {"solved_puzzles": solved, "xp": xp},
            },
        )
        assert r.status_code == 200, r.text

    _sync(a, [f"p{i}" for i in range(30)], 400)  # offline history: baseline, not "this week"
    _sync(a, [f"p{i}" for i in range(35)], 450)
    _sync(b, [f"q{i}" for i in range(2)], 100)
    assert client.post("/v1/daily/attempt", headers=b[1], json={"solved": True, "time_ms": 5000}).status_code == 200
    riv = client.get(f"/v1/social/rivalry/{b[0]}", headers=a[1]).json()
    wk = {m["key"]: m for m in riv["weekly"]["metrics"]}
    assert wk["puzzles_solved"]["me"] == 5 and wk["puzzles_solved"]["friend"] == 0
    assert wk["puzzles_solved"]["leader"] == "me"
    assert wk["xp_gained"]["me"] == 50
    assert wk["daily_puzzles"]["friend"] == 1 and wk["daily_puzzles"]["leader"] == "friend"
    assert wk["h2h_wins"]["leader"] == "friend"
    assert riv["weekly"]["my_points"] == 2 and riv["weekly"]["friend_points"] == 2
    assert riv["weekly"]["leader"] == "tied"

    # Removing the friendship hides the rivalry again.
    client.delete(f"/v1/social/friends/{b[0]}", headers=a[1])
    assert client.get(f"/v1/social/rivalry/{b[0]}", headers=a[1]).status_code == 403


def test_weekly_baseline_resets_next_week(env) -> None:
    _, db_file = env
    db = Database(db_file, "http://127.0.0.1:9")
    conn = db.connect()
    try:
        now = "2026-12-01T00:00:00Z"
        for uid in ("u_a", "u_b"):
            conn.execute(
                "INSERT INTO users (user_id, account_type, created_at, updated_at) VALUES (?, 'guest', ?, ?)",
                (uid, now, now),
            )
        conn.execute(
            "INSERT INTO friendships (requester_id, addressee_id, status, created_at, updated_at) VALUES ('u_a','u_b','accepted',?,?)",
            (now, now),
        )
        db._upsert_leaderboard_stats_conn(conn, "u_a", {"solved_puzzles": ["x"] * 3, "xp": 10})
        db._upsert_leaderboard_stats_conn(conn, "u_a", {"solved_puzzles": [str(i) for i in range(9)], "xp": 20})
        conn.commit()
    finally:
        conn.close()
    this_week = db.get_rivalry("u_a", "u_b")["weekly"]
    assert {m["key"]: m["me"] for m in this_week["metrics"]}["puzzles_solved"] == 9 - 3
    # A future week has no baseline yet -> zero progress until the next sync.
    future = db.get_rivalry("u_a", "u_b", now=datetime(2027, 6, 1, tzinfo=timezone.utc))["weekly"]
    assert future["week_key"] == "2027-W22"
    assert all(m["me"] == 0 and m["friend"] == 0 for m in future["metrics"])


def test_delete_account_forfeits_live_game(env) -> None:
    client, db_file = env
    a, b = _guest(client, "a"), _guest(client, "b")
    gid = _room_game(client, a, b)
    _play(client, gid, a, b, ["e2e4", "e7e5"])
    assert client.request("DELETE", "/v1/account", headers=b[1]).status_code == 200
    st = client.get(f"/v1/mp/games/{gid}", headers=a[1]).json()
    assert st["status"] == "finished" and st["result"] == "1-0" and st["termination"] == "resignation"
    hist = client.get("/v1/mp/history", headers=a[1]).json()
    assert any(g["game_id"] == gid for g in hist["games"])
    conn = sqlite3.connect(db_file)
    try:
        assert conn.execute("SELECT COUNT(*) FROM mp_ratings WHERE user_id = ?", (b[0],)).fetchone()[0] == 0
        row = conn.execute("SELECT black_user_id, black_name FROM mp_games WHERE game_id = ?", (gid,)).fetchone()
        assert row == (None, "Deleted player")
    finally:
        conn.close()
    assert client.get("/v1/mp/active", headers=a[1]).json() == {"game": None}


def test_websocket_game_flow_reconnect_draw_rematch(env) -> None:
    client, _ = env
    a, b = _guest(client, "a"), _guest(client, "b")
    gid = _room_game(client, a, b, tc=60_000)
    tok_a = a[1]["Authorization"].split(" ", 1)[1]
    tok_b = b[1]["Authorization"].split(" ", 1)[1]

    def _wait(ws, pred):
        for _ in range(20):
            msg = ws.receive_json()
            if pred(msg):
                return msg
        raise AssertionError("expected message not received")

    with client.websocket_connect(f"/v1/mp/ws/{gid}") as wa:
        wa.send_json({"type": "auth", "token": tok_a})
        assert wa.receive_json()["type"] == "state"
        with client.websocket_connect(f"/v1/mp/ws/{gid}") as wb:
            wb.send_json({"type": "auth", "token": tok_b})
            assert wb.receive_json()["game"]["my_side"] == "black"
            wa.send_json({"type": "move", "uci": "e2e4"})
            _wait(wb, lambda m: m.get("type") == "state" and m["game"]["moves_uci"] == ["e2e4"])
        # B dropped: A is told, with the grace window.
        st = _wait(wa, lambda m: m.get("type") == "opponent_status")
        assert st["connected"] is False and st["grace_seconds"] > 0
        with client.websocket_connect(f"/v1/mp/ws/{gid}") as wb:
            wb.send_json({"type": "auth", "token": tok_b})
            snap = wb.receive_json()
            assert snap["game"]["moves_uci"] == ["e2e4"]  # reconnect restores the position
            assert _wait(wa, lambda m: m.get("type") == "opponent_status")["connected"] is True
            wb.send_json({"type": "offer_draw"})
            _wait(wa, lambda m: m.get("type") == "state" and m["game"]["draw_offer_by"] == "black")
            wa.send_json({"type": "offer_draw"})  # mutual offer = agreement
            # (Starlette's TestClient delivers frames cooperatively: drain the
            # actor's socket first, then the opponent's.)
            _wait(wa, lambda m: m.get("type") == "state" and m["game"]["status"] == "finished")
            fin = _wait(wb, lambda m: m.get("type") == "state" and m["game"]["status"] == "finished")
            assert fin["game"]["termination"] == "agreement"
            wb.send_json({"type": "offer_rematch"})
            _wait(wb, lambda m: m.get("type") == "state" and m["game"]["rematch_offer_by"] == "black")
            _wait(wa, lambda m: m.get("type") == "state" and m["game"]["rematch_offer_by"] == "black")
            wa.send_json({"type": "accept_rematch"})
            ra = _wait(wa, lambda m: m.get("type") == "rematch_started")
            rb = _wait(wb, lambda m: m.get("type") == "rematch_started")
            assert ra["game"]["game_id"] == rb["game"]["game_id"]
            assert ra["game"]["my_side"] == "black" and rb["game"]["my_side"] == "white"
