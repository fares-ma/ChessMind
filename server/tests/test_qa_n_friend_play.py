"""QA-N: friends play — "beat my boss result" challenges and puzzles sent to a friend."""

from __future__ import annotations

import json
import os
import sqlite3
import tempfile
import uuid

from fastapi.testclient import TestClient
import pytest

from app.config import Settings
from app.friend_play import compare_records, validate_puzzle_line
from app.main import create_app
from app.models import ApiError
from tests.test_server import _seed_test_db

# Lichess-style puzzle: moves[0] is the opponent's setup move.
PUZZLE_FEN = "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3"
PUZZLE_MOVES = ["g8f6", "h5f7"]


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
        json={"device_id": f"qa-n-{name}-{uuid.uuid4().hex[:8]}", "client_app": "flutter", "platform": "web"},
    )
    assert r.status_code == 200, r.text
    body = r.json()
    return str(body["user_id"]), {"Authorization": f"Bearer {body['session_token']}"}


def _befriend(client: TestClient, a, b) -> None:
    assert client.post("/v1/social/friends/request", headers=a[1], json={"to_user_id": b[0]}).status_code == 200
    r = client.post("/v1/social/friends/respond", headers=b[1], json={"requester_user_id": a[0], "accept": True})
    assert r.json()["status"] == "accepted"


def _pair(client: TestClient):
    a, b = _guest(client, "a"), _guest(client, "b")
    _befriend(client, a, b)
    return a, b


# --- pure helpers ---


def test_compare_records_rules():
    assert compare_records((0, 0), (0, 0)) == "none"
    assert compare_records((2, 30), (1, 10)) == "me"  # more stars wins
    assert compare_records((1, 30), (1, 20)) == "friend"  # same stars: fewer moves wins
    assert compare_records((1, 20), (1, 20)) == "tied"
    assert compare_records((1, 0), (1, 20)) == "tied"  # unknown move count is never a win


def test_validate_puzzle_line_rejects_bad_input():
    validate_puzzle_line(PUZZLE_FEN, PUZZLE_MOVES)
    with pytest.raises(ApiError):
        validate_puzzle_line("not a fen", PUZZLE_MOVES)
    with pytest.raises(ApiError):
        validate_puzzle_line(PUZZLE_FEN, ["g8f6", "h5h8"])  # blocked by the h7 pawn
    with pytest.raises(ApiError):
        validate_puzzle_line(PUZZLE_FEN, ["e2e4", "h5f7"])  # wrong side to move
    with pytest.raises(ApiError):
        validate_puzzle_line(PUZZLE_FEN, ["g8f6"])  # too short


# --- boss challenges ---


def test_boss_challenge_flow_and_result_comparison(env):
    client, _ = env
    a, b = _pair(client)
    r = client.post(
        "/v1/social/boss-challenges",
        headers=a[1],
        json={"to_user_id": b[0], "stage_id": "alien_pawn", "stars": 2, "best_turns": 24},
    )
    assert r.status_code == 201, r.text
    ch = r.json()
    assert ch["challenge_id"].startswith("bch_")
    assert ch["direction"] == "sent" and ch["stage_id"] == "alien_pawn"
    assert ch["me"] == {"stars": 2, "best_turns": 24}
    assert ch["friend"] == {"stars": 0, "best_turns": 0}
    assert ch["answered"] is False and ch["leader"] == "me"

    # Friend sees it as received, filtered by friend id.
    items = client.get(f"/v1/social/boss-challenges?friend_user_id={a[0]}", headers=b[1]).json()["items"]
    assert len(items) == 1 and items[0]["direction"] == "received"
    assert items[0]["friend_name"] and items[0]["me"]["stars"] == 0

    # Friend reports a better record: same stars, fewer moves.
    rep = client.post(
        "/v1/social/boss-records", headers=b[1], json={"stage_id": "alien_pawn", "stars": 2, "best_turns": 18}
    )
    assert rep.status_code == 200 and rep.json()["updated"] == 1
    seen_by_a = client.get("/v1/social/boss-challenges", headers=a[1]).json()["items"][0]
    assert seen_by_a["answered"] is True
    assert seen_by_a["friend"] == {"stars": 2, "best_turns": 18}
    assert seen_by_a["leader"] == "friend"

    # Records only improve: a worse report changes nothing.
    client.post("/v1/social/boss-records", headers=b[1], json={"stage_id": "alien_pawn", "stars": 1, "best_turns": 40})
    again = client.get("/v1/social/boss-challenges", headers=a[1]).json()["items"][0]
    assert again["friend"] == {"stars": 2, "best_turns": 18}

    # The sender improves too and takes the lead back with a third star.
    client.post("/v1/social/boss-records", headers=a[1], json={"stage_id": "alien_pawn", "stars": 3, "best_turns": 30})
    final = client.get("/v1/social/boss-challenges", headers=b[1]).json()["items"][0]
    assert final["friend"] == {"stars": 3, "best_turns": 24}
    assert final["leader"] == "friend"  # from b's point of view a leads

    # Re-challenging the same stage is idempotent.
    r2 = client.post(
        "/v1/social/boss-challenges", headers=a[1], json={"to_user_id": b[0], "stage_id": "alien_pawn"}
    )
    assert r2.status_code == 201 and r2.json()["challenge_id"] == ch["challenge_id"]

    # Either side can remove it.
    assert client.delete(f"/v1/social/boss-challenges/{ch['challenge_id']}", headers=b[1]).status_code == 200
    assert client.get("/v1/social/boss-challenges", headers=a[1]).json()["items"] == []
    assert client.delete(f"/v1/social/boss-challenges/{ch['challenge_id']}", headers=a[1]).status_code == 404


def test_boss_challenge_uses_synced_progress(env):
    client, db_file = env
    a, b = _pair(client)
    ch = client.post(
        "/v1/social/boss-challenges", headers=a[1], json={"to_user_id": b[0], "stage_id": "hex_king"}
    ).json()
    # The friend's synced state shows two stars on the stage (no explicit report).
    conn = sqlite3.connect(db_file)
    state = {
        "boss_progress": {
            "hex_king": {"unlocked": True, "easy_won": True, "medium_won": True, "hard_won": False, "best_turns": 21}
        }
    }
    conn.execute(
        "INSERT OR REPLACE INTO sync_states (user_id, schema_version, server_updated_at, state_json) VALUES (?, 1, ?, ?)",
        (b[0], "2026-12-11T10:00:00Z", json.dumps(state)),
    )
    conn.commit()
    conn.close()
    got = client.get("/v1/social/boss-challenges", headers=a[1]).json()["items"][0]
    assert got["challenge_id"] == ch["challenge_id"]
    assert got["friend"] == {"stars": 2, "best_turns": 21}
    assert got["answered"] is True and got["leader"] == "friend"


def test_boss_challenge_validation(env):
    client, _ = env
    a, b = _pair(client)
    stranger = _guest(client, "c")
    bad_stage = client.post(
        "/v1/social/boss-challenges", headers=a[1], json={"to_user_id": b[0], "stage_id": "dragon"}
    )
    assert bad_stage.status_code == 422
    bad_stars = client.post(
        "/v1/social/boss-challenges", headers=a[1], json={"to_user_id": b[0], "stage_id": "the_wall", "stars": 4}
    )
    assert bad_stars.status_code == 422
    bad_turns = client.post(
        "/v1/social/boss-challenges",
        headers=a[1],
        json={"to_user_id": b[0], "stage_id": "the_wall", "stars": 1, "best_turns": -1},
    )
    assert bad_turns.status_code == 422
    bad_report = client.post("/v1/social/boss-records", headers=a[1], json={"stage_id": "the_wall"})
    assert bad_report.status_code == 422  # stars are required
    not_friend = client.post(
        "/v1/social/boss-challenges", headers=a[1], json={"to_user_id": stranger[0], "stage_id": "the_wall"}
    )
    assert not_friend.status_code == 403 and not_friend.json()["error"]["code"] == "NOT_FRIENDS"
    myself = client.post("/v1/social/boss-challenges", headers=a[1], json={"to_user_id": a[0], "stage_id": "the_wall"})
    assert myself.status_code == 400
    assert client.post("/v1/social/boss-challenges", json={"to_user_id": b[0], "stage_id": "the_wall"}).status_code == 401
    # A stranger cannot delete someone else's challenge.
    ch = client.post(
        "/v1/social/boss-challenges", headers=a[1], json={"to_user_id": b[0], "stage_id": "the_wall"}
    ).json()
    assert client.delete(f"/v1/social/boss-challenges/{ch['challenge_id']}", headers=stranger[1]).status_code == 404
    assert client.delete("/v1/social/boss-challenges/evil", headers=a[1]).status_code == 404


# --- puzzles sent to a friend ---


def test_puzzle_share_flow(env):
    client, _ = env
    a, b = _pair(client)
    r = client.post(
        "/v1/social/puzzle-shares",
        headers=a[1],
        json={
            "to_user_id": b[0],
            "puzzle_id": "lotus_00042",
            "fen": PUZZLE_FEN,
            "moves_uci": PUZZLE_MOVES,
            "rating": 900,
            "themes": ["mateIn1"],
        },
    )
    assert r.status_code == 201, r.text
    share = r.json()
    assert share["share_id"].startswith("pzs_") and share["status"] == "pending" and share["result"] is None
    assert share["direction"] == "sent" and share["moves_uci"] == PUZZLE_MOVES

    # Sending the same puzzle again while pending returns the same share.
    dup = client.post(
        "/v1/social/puzzle-shares",
        headers=a[1],
        json={"to_user_id": b[0], "puzzle_id": "lotus_00042", "fen": PUZZLE_FEN, "moves_uci": PUZZLE_MOVES},
    )
    assert dup.json()["share_id"] == share["share_id"]

    inbox = client.get("/v1/social/puzzle-shares", headers=b[1]).json()
    assert [s["share_id"] for s in inbox["received"]] == [share["share_id"]]
    assert inbox["received"][0]["direction"] == "received" and inbox["sent"] == []

    # Only the recipient may report, and only once.
    assert (
        client.post(
            f"/v1/social/puzzle-shares/{share['share_id']}/result", headers=a[1], json={"solved": True}
        ).status_code
        == 404
    )
    done = client.post(
        f"/v1/social/puzzle-shares/{share['share_id']}/result",
        headers=b[1],
        json={"solved": True, "wrong_moves": 1, "revealed": False, "time_ms": 15000},
    )
    assert done.status_code == 200, done.text
    assert done.json()["status"] == "solved"
    assert done.json()["result"]["wrong_moves"] == 1
    again = client.post(f"/v1/social/puzzle-shares/{share['share_id']}/result", headers=b[1], json={"solved": False})
    assert again.status_code == 409

    # The sender sees the result.
    sent = client.get("/v1/social/puzzle-shares", headers=a[1]).json()["sent"][0]
    assert sent["status"] == "solved" and sent["result"]["solved"] is True and sent["result"]["time_ms"] == 15000


def test_puzzle_share_revealed_never_counts_as_solved(env):
    client, _ = env
    a, b = _pair(client)
    share = client.post(
        "/v1/social/puzzle-shares",
        headers=a[1],
        json={"to_user_id": b[0], "puzzle_id": "p1", "fen": PUZZLE_FEN, "moves_uci": PUZZLE_MOVES},
    ).json()
    res = client.post(
        f"/v1/social/puzzle-shares/{share['share_id']}/result",
        headers=b[1],
        json={"solved": True, "revealed": True},
    ).json()
    assert res["status"] == "failed" and res["result"]["solved"] is False and res["result"]["revealed"] is True


def test_puzzle_share_validation(env):
    client, _ = env
    a, b = _pair(client)
    stranger = _guest(client, "c")
    base = {"to_user_id": b[0], "puzzle_id": "p1", "fen": PUZZLE_FEN, "moves_uci": PUZZLE_MOVES}
    assert client.post("/v1/social/puzzle-shares", headers=a[1], json={**base, "fen": "8/8/8/8/8/8/8/8 w - - 0 1"}).status_code == 422
    assert client.post("/v1/social/puzzle-shares", headers=a[1], json={**base, "moves_uci": ["g8f6", "a1a8"]}).status_code == 422
    assert client.post("/v1/social/puzzle-shares", headers=a[1], json={**base, "moves_uci": ["g8f6", "zz99"]}).status_code == 422
    assert client.post("/v1/social/puzzle-shares", headers=a[1], json={**base, "puzzle_id": "bad id!"}).status_code == 422
    assert client.post("/v1/social/puzzle-shares", headers=a[1], json={**base, "rating": -5}).status_code == 422
    r = client.post("/v1/social/puzzle-shares", headers=a[1], json={**base, "to_user_id": stranger[0]})
    assert r.status_code == 403
    assert client.post("/v1/social/puzzle-shares/pzs_nope/result", headers=b[1], json={"solved": True}).status_code == 404
    assert client.post("/v1/social/puzzle-shares/x/result", headers=b[1], json={"solved": True}).status_code == 404
    assert client.get("/v1/social/puzzle-shares").status_code == 401


def test_account_deletion_removes_friend_play_rows(env):
    client, db_file = env
    a, b = _pair(client)
    client.post("/v1/social/boss-challenges", headers=a[1], json={"to_user_id": b[0], "stage_id": "hex_king"})
    client.post(
        "/v1/social/puzzle-shares",
        headers=b[1],
        json={"to_user_id": a[0], "puzzle_id": "p1", "fen": PUZZLE_FEN, "moves_uci": PUZZLE_MOVES},
    )
    r = client.delete("/v1/account", headers=a[1])
    assert r.status_code in (200, 204), r.text
    conn = sqlite3.connect(db_file)
    try:
        for table in ("friend_boss_challenges", "friend_puzzle_shares"):
            n = conn.execute(
                f"SELECT COUNT(*) FROM {table} WHERE from_user_id = ? OR to_user_id = ?", (a[0], a[0])
            ).fetchone()[0]
            assert n == 0, table
    finally:
        conn.close()
    assert client.get("/v1/social/puzzle-shares", headers=b[1]).json() == {"received": [], "sent": []}


def test_boss_challenge_zero_stars_clears_best_turns(env):
    client, _ = env
    a, b = _pair(client)
    first = client.post(
        "/v1/social/boss-challenges",
        headers=a[1],
        json={"to_user_id": b[0], "stage_id": "hex_king", "stars": 0, "best_turns": 15},
    )
    assert first.status_code == 201
    assert first.json()["me"] == {"stars": 0, "best_turns": 0}
    # Re-sending with 0 stars and non-zero turns still does not record bogus turns.
    second = client.post(
        "/v1/social/boss-challenges",
        headers=a[1],
        json={"to_user_id": b[0], "stage_id": "hex_king", "stars": 0, "best_turns": 9},
    )
    assert second.status_code == 201
    assert second.json()["me"] == {"stars": 0, "best_turns": 0}
