"""Pytest suite for ChessMind backend server."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import sqlite3
import tempfile

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


def _seed_test_db(db_path: str) -> None:
    conn = sqlite3.connect(db_path)
    conn.executescript(
        """
        CREATE TABLE puzzles (
            id TEXT PRIMARY KEY,
            fen TEXT NOT NULL,
            rating INTEGER NOT NULL,
            moves_uci TEXT NOT NULL,
            themes TEXT NOT NULL,
            source TEXT NOT NULL
        );
        CREATE VIRTUAL TABLE puzzles_fts USING fts5(id, themes, source, content='puzzles', content_rowid='rowid');

        CREATE TABLE openings (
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
        CREATE VIRTUAL TABLE openings_fts USING fts5(eco, name_en, name_ar, search_aliases, content='openings', content_rowid='id');

        CREATE TABLE syzygy_cache (
            fen_key TEXT PRIMARY KEY,
            response_json TEXT NOT NULL,
            cached_at TEXT NOT NULL
        );
        CREATE TABLE daily_puzzles (
            date_utc TEXT PRIMARY KEY,
            puzzle_json TEXT NOT NULL,
            source TEXT NOT NULL,
            fetched_at TEXT NOT NULL
        );
        CREATE TABLE sync_states (
            user_id TEXT PRIMARY KEY,
            schema_version INTEGER NOT NULL,
            server_updated_at TEXT NOT NULL,
            state_json TEXT NOT NULL
        );
        """
    )
    conn.execute(
        "INSERT INTO puzzles VALUES (?, ?, ?, ?, ?, ?)",
        (
            "puz_fork_1",
            "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3",
            1220,
            "f1b5 a7a6 b5a4",
            "fork opening",
            "lotus",
        ),
    )
    conn.execute(
        "INSERT INTO puzzles VALUES (?, ?, ?, ?, ?, ?)",
        (
            "puz_rook_eg_1",
            "8/8/4k3/8/4P3/4K3/8/4R3 w - - 0 1",
            1450,
            "e1e2 e6d6 e2d2",
            "rookEndgame rook_endgame crushing",
            "lotus",
        ),
    )
    conn.execute(
        "INSERT INTO puzzles VALUES (?, ?, ?, ?, ?, ?)",
        (
            "puz_adv_pawn_1",
            "8/4P1k1/8/8/8/8/6K1/8 w - - 0 1",
            1350,
            "g2f3 g7f7 e7e8q",
            "advancedPawn advanced_pawn",
            "lotus",
        ),
    )
    conn.execute(
        "INSERT INTO puzzles VALUES (?, ?, ?, ?, ?, ?)",
        (
            "puz_backrank_1",
            "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
            1100,
            "g1f1 g8f8 d1d8",
            "backRankMate back_rank_mate",
            "lichess",
        ),
    )
    conn.execute("INSERT INTO puzzles_fts(puzzles_fts) VALUES ('rebuild')")

    top_moves = json.dumps([{"uci": "g1f3", "san": "Nf3", "white_wins": 500, "draws": 200, "black_wins": 300, "total_games": 1000, "avg_elo": 1650}])
    conn.execute(
        """
        INSERT INTO openings (
            fen, fen_key, eco, name_en, name_ar, elo_band,
            white_wins, draws, black_wins, total_games, avg_elo,
            moves_uci, top_moves_json, search_aliases
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        (
            "rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2",
            "rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -",
            "B20",
            "Sicilian Defense",
            "الدفاع الصقلي",
            "1400_1900",
            450,
            200,
            350,
            1000,
            1650,
            "e2e4 c7c5",
            top_moves,
            "الدفاع الصقلي صقلي صقلية",
        ),
    )
    conn.execute("INSERT INTO openings_fts(openings_fts) VALUES ('rebuild')")

    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    conn.execute(
        "INSERT INTO daily_puzzles VALUES (?, ?, ?, ?)",
        (
            today,
            json.dumps(
                {
                    "id": "puz_daily_test",
                    "fen": "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3",
                    "rating": 1400,
                    "moves_uci": ["f1b5", "a7a6", "b5a4"],
                    "themes": ["exposedKing", "middlegame", "long", "mateIn3", "fork"],
                    "source": "lichess",
                }
            ),
            "lichess",
            f"{today}T00:00:00Z",
        ),
    )
    conn.execute(
        "INSERT INTO syzygy_cache VALUES (?, ?, ?)",
        (
            "8/8/8/8/8/4k3/4P3/4K3 w - -",
            json.dumps(
                {
                    "fen": "8/8/8/8/8/4k3/4P3/4K3 w - - 0 1",
                    "category": "win",
                    "dtz": 15,
                    "dtm": 27,
                    "best_move_uci": "e1d1",
                    "moves": [{"uci": "e1d1", "san": "Kd1", "category": "loss", "dtz": -14, "dtm": -26}],
                    "cached": False,
                }
            ),
            f"{today}T00:00:00Z",
        ),
    )
    conn.commit()
    conn.close()


def _make_client() -> tuple[TestClient, str]:
    tmp = tempfile.NamedTemporaryFile(suffix=".db", delete=False)
    tmp.close()
    _seed_test_db(tmp.name)
    sf_path = os.environ.get("STOCKFISH_PATH", "/usr/local/bin/stockfish")
    settings = Settings(
        db_path=tmp.name,
        key_u1="test-u1-Key",
        key_u2="test-u2-Key",
        key_u3="test-u3-Key",
        stockfish_path=sf_path,
        max_concurrent_analyses=2,
        max_engine_queue=8,
        stockfish_hash_mb=32,
        rate_limit_rpm=200,
        syzygy_upstream_url="https://tablebase.lichess.ovh/standard",
        lichess_daily_url="https://lichess.org/api/puzzle/daily",
        max_body_bytes=2 * 1024 * 1024,
    )
    app = create_app(settings)
    return TestClient(app), tmp.name


def test_auth_health_puzzles_openings_syzygy_and_sync():
    client, db_file = _make_client()
    try:
        with client:
            h = client.get("/v1/health")
            assert h.status_code == 200
            hj = h.json()
            assert hj["status"] == "ok"
            assert hj["stockfish_ready"] is True
            assert hj["puzzles_count"] == 4
            assert hj["openings_count"] == 1

            # Missing / invalid auth
            assert client.get("/v1/sync").status_code == 401
            assert client.get("/v1/sync", headers={"X-ChessMind-Key": "wrong"}).status_code == 403
            assert client.get("/v1/sync", headers={"X-ChessMind-Key": "test-u1-key"}).status_code == 403

            # Puzzles query + FTS5 special chars
            pq = client.get("/v1/puzzles/query?theme=fork&min_elo=1000&max_elo=1500", headers={"X-ChessMind-Key": "test-u1-Key"})
            assert pq.status_code == 200
            assert pq.json()["total"] == 1
            pq_bad = client.get('/v1/puzzles/query?q="***"--', headers={"X-ChessMind-Key": "test-u1-Key"})
            assert pq_bad.status_code == 200

            # Arabic opening search
            op = client.get("/v1/openings/search?q=صقلية&elo_band=1400_1900", headers={"X-ChessMind-Key": "test-u1-Key"})
            assert op.status_code == 200
            assert op.json()["total"] == 1
            assert op.json()["items"][0]["eco"] == "B20"

            # Syzygy >7 pieces rejected & cached hit works
            syz_8 = client.get(
                "/v1/syzygy/probe?fen=rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR%20w%20KQkq%20-%200%201",
                headers={"X-ChessMind-Key": "test-u1-Key"},
            )
            assert syz_8.status_code == 422
            syz_ok = client.get(
                "/v1/syzygy/probe?fen=8/8/8/8/8/4k3/4P3/4K3%20w%20-%20-%200%201",
                headers={"X-ChessMind-Key": "test-u1-Key"},
            )
            assert syz_ok.status_code == 200
            assert syz_ok.json()["cached"] is True

            # Sync cross-client merge & clock skew clamp & user isolation
            future_ts = (datetime.now(timezone.utc) + timedelta(days=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
            r1 = client.post(
                "/v1/sync",
                headers={"X-ChessMind-Key": "test-u1-Key"},
                json={
                    "schema_version": 1,
                    "client_app": "maui",
                    "device_id": "d1",
                    "platform": "android",
                    "client_updated_at": future_ts,
                    "state": {
                        "xp": 300,
                        "solved_puzzles": ["p1"],
                        "mistake_cards": {
                            "mc_1": {
                                "id": "mc_1",
                                "fen": "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
                                "best_move_uci": "c7c5",
                                "bucket": "unsure",
                                "repetitions": 1,
                                "updated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                            }
                        },
                    },
                },
            )
            assert r1.status_code == 200
            rj1 = r1.json()
            assert any(c["reason"] == "clock_skew_clamped" for c in rj1["conflict_resolutions"])

            r2 = client.post(
                "/v1/sync",
                headers={"X-ChessMind-Key": "test-u1-Key"},
                json={
                    "schema_version": 1,
                    "client_app": "flutter",
                    "device_id": "d2",
                    "platform": "android",
                    "client_updated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "state": {"xp": 100, "solved_puzzles": ["p2"]},
                },
            )
            assert r2.status_code == 200
            st = r2.json()["state"]
            assert st["xp"] == 300
            assert set(st["solved_puzzles"]) == {"p1", "p2"}
            canon_mc_key = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -|c7c5"
            assert canon_mc_key in st["mistake_cards"]
            assert any(c["reason"] == "rule_precedence" for c in rj1["conflict_resolutions"])

            # User 2 isolated
            u2 = client.get("/v1/sync", headers={"X-ChessMind-Key": "test-u2-Key"}).json()
            assert u2["initialized"] is False
            assert u2["state"]["xp"] == 0

            # Stockfish endpoints
            an = client.post(
                "/v1/engine/analyze",
                headers={"X-ChessMind-Key": "test-u1-Key"},
                json={"fen": "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1", "depth": 6, "multipv": 1},
            )
            assert an.status_code == 200
            assert an.json()["mate_in"] == 1
            assert an.json()["best_move_uci"] == "a1a8"

            gm = client.post(
                "/v1/engine/game",
                headers={"X-ChessMind-Key": "test-u1-Key"},
                json={"moves_uci": ["e2e4", "e7e5", "g1f3", "b8c6"], "depth": 4, "movetime_ms": 60},
            )
            assert gm.status_code == 200
            assert len(gm.json()["plies"]) == 4

            pl = client.post(
                "/v1/engine/playout",
                headers={"X-ChessMind-Key": "test-u1-Key"},
                json={"fen": "4k3/8/4K3/4P3/8/8/8/8 w - - 0 1", "skill_level": 10, "movetime_ms": 120, "explain": True},
            )
            assert pl.status_code == 200
            assert pl.json()["explanation_key"] is not None

            bt = client.post(
                "/v1/engine/bot",
                headers={"X-ChessMind-Key": "test-u1-Key"},
                json={"fen": "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", "elo": 1200, "movetime_ms": 120},
            )
            assert bt.status_code == 200
            assert bt.json()["applied_elo"] == 1200
    finally:
        Path(db_file).unlink(missing_ok=True)


def test_http_404_405_error_envelope():
    client, db_file = _make_client()
    try:
        with client:
            r404 = client.get("/v1/does_not_exist", headers={"X-Request-Id": "req_custom_404"})
            assert r404.status_code == 404
            assert r404.headers.get("X-Request-Id") == "req_custom_404"
            body = r404.json()
            assert body["error"]["code"] == "NOT_FOUND"
            assert body["error"]["request_id"] == "req_custom_404"

            r405 = client.delete("/v1/health", headers={"X-Request-Id": "req_custom_405"})
            assert r405.status_code == 405
            assert r405.headers.get("X-Request-Id") == "req_custom_405"
            body405 = r405.json()
            assert body405["error"]["code"] == "VALIDATION_ERROR"
            assert body405["error"]["request_id"] == "req_custom_405"
    finally:
        Path(db_file).unlink(missing_ok=True)


def test_themes_or_expansion_daily_sanitization_and_bounds():
    client, db_file = _make_client()
    headers = {"X-ChessMind-Key": "test-u1-Key"}
    try:
        with client:
            # Parent expansion: endgame -> rook_endgame; returns canonical snake_case only (strips crushing)
            r_eg = client.get("/v1/puzzles/query?theme=endgame", headers=headers)
            assert r_eg.status_code == 200
            items_eg = r_eg.json()["items"]
            assert any(i["id"] == "puz_rook_eg_1" for i in items_eg)
            eg_item = next(i for i in items_eg if i["id"] == "puz_rook_eg_1")
            assert eg_item["themes"] == ["rook_endgame"]

            # promotion <-> advanced_pawn expansion
            r_pr = client.get("/v1/puzzles/query?theme=promotion", headers=headers)
            assert r_pr.status_code == 200
            assert any(i["id"] == "puz_adv_pawn_1" for i in r_pr.json()["items"])

            # mate -> back_rank_mate expansion & backRank camelCase alias
            r_mt = client.get("/v1/puzzles/query?theme=mate", headers=headers)
            assert r_mt.status_code == 200
            assert any(i["id"] == "puz_backrank_1" for i in r_mt.json()["items"])
            r_br = client.get("/v1/puzzles/query?theme=backRank", headers=headers)
            assert r_br.status_code == 200
            assert any(i["id"] == "puz_backrank_1" for i in r_br.json()["items"])

            # Query bounds aligned to contract: theme len>64 (<=256), puzzles offset=100001, openings offset=50001
            long_theme = "fork,pin,skewer,deflection,attraction,clearance,interference,intermezzo,sacrifice"
            assert len(long_theme) > 64
            assert client.get(f"/v1/puzzles/query?theme={long_theme}", headers=headers).status_code == 200
            assert client.get("/v1/puzzles/query?offset=100001&limit=1", headers=headers).status_code == 200
            assert client.get("/v1/openings/search?offset=50001&limit=1", headers=headers).status_code == 200

            # Daily puzzle themes sanitized to canonical snake_case slugs
            r_daily = client.get("/v1/puzzles/daily", headers=headers)
            assert r_daily.status_code == 200
            assert r_daily.json()["puzzle"]["themes"] == ["exposed_king", "mate_in3", "fork"]
    finally:
        Path(db_file).unlink(missing_ok=True)


def test_settings_additional_properties_rejected_and_defaults_aligned():
    from app.models import ALLOWED_SETTINGS_KEYS

    client, db_file = _make_client()
    headers = {"X-ChessMind-Key": "test-u1-Key"}
    now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    try:
        with client:
            # Default sync state has exact 27 OpenAPI UserSettings keys
            g = client.get("/v1/sync", headers=headers)
            assert g.status_code == 200
            default_settings = g.json()["state"]["settings"]
            assert set(default_settings.keys()) == ALLOWED_SETTINGS_KEYS
            assert "active_online_platform" in default_settings
            assert "blindfold_training" in default_settings

            # Reject secrets & extra properties with 422 VALIDATION_ERROR
            for bad_key in ("ai_api_key", "lichess_api_token", "has_ai_key", "external_uci_path", "unknown_extra"):
                resp = client.post(
                    "/v1/sync",
                    headers=headers,
                    json={
                        "schema_version": 1,
                        "client_app": "flutter",
                        "device_id": "d1",
                        "platform": "android",
                        "client_updated_at": now_iso,
                        "state": {"settings": {"locale": "ar", bad_key: "secret_val"}},
                    },
                )
                assert resp.status_code == 422
                assert resp.json()["error"]["code"] == "VALIDATION_ERROR"
    finally:
        Path(db_file).unlink(missing_ok=True)


def test_boss_progress_monotonic_sync_merge():
    from app.sync_merge import merge_sync_state

    t1 = "2026-12-10T10:00:00Z"
    t2 = "2026-12-10T10:05:00Z"
    s0_payload = {
        "boss_progress": {
            "hex_king": {
                "unlocked": True,
                "easy_won": True,
                "medium_won": True,
                "hard_won": False,
                "best_turns": 18,
            },
            "alien_pawn": {
                "unlocked": True,
                "easy_won": False,
                "medium_won": False,
                "hard_won": False,
                "best_turns": 0,
            },
        }
    }
    _, s1, _ = merge_sync_state(None, None, t1, s0_payload)
    assert s1["boss_progress"]["hex_king"]["medium_won"] is True

    # Older/partial client has hard_won on hex_king in 14 turns and omits medium_won -> monotonic union keeps both
    c_payload = {
        "boss_progress": {
            "hex_king": {
                "unlocked": True,
                "easy_won": True,
                "medium_won": False,
                "hard_won": True,
                "best_turns": 14,
            }
        }
    }
    _, s2, _ = merge_sync_state(t1, s1, t2, c_payload)
    hk = s2["boss_progress"]["hex_king"]
    assert hk["easy_won"] is True
    assert hk["medium_won"] is True
    assert hk["hard_won"] is True
    assert hk["best_turns"] == 14
    assert s2["boss_progress"]["alien_pawn"]["unlocked"] is True


def test_sync_merge_8_rules_cross_app_preservation():
    from app.sync_merge import merge_sync_state

    base_dt = datetime(2026, 12, 1, 10, 0, 0, tzinfo=timezone.utc)
    t1 = base_dt.strftime("%Y-%m-%dT%H:%M:%SZ")
    t2 = (base_dt + timedelta(minutes=10)).strftime("%Y-%m-%dT%H:%M:%SZ")
    t3 = (base_dt + timedelta(minutes=20)).strftime("%Y-%m-%dT%H:%M:%SZ")

    # 1) MAUI Lotus + Flutter SM-2 cross-app preservation in learned_lines + independent line_notes mirroring
    maui_state = {
        "learned_lines": {
            "sicilian_najdorf": {
                "line_id": "sicilian_najdorf",
                "mastery_points": 8,
                "streak": 4,
                "next_due_utc": 1796120000,
                "mistake_count": 1,
                "bucket": 2,
                "mastered": True,
                "repetitions": 0,
                "interval_days": 0,
                "ease_factor": 2.5,
                "total_reviews": 0,
                "correct_reviews": 0,
                "lotus_updated_at": t2,
                "sm2_updated_at": None,
                "updated_at": t2,
                "deleted": False,
            }
        },
        "line_notes": {
            "sicilian_najdorf": {"text": "Watch Bg5!", "updated_at": t2, "deleted": False}
        },
        "rank_progress": {
            "current_rank": "expert",
            "rank_index": 5,
            "passed_rank_tests": 5,
            "completed_cups": ["cup_1"],
            "updated_at": t1,
        },
        "player_card_rarity": {
            "tier_key": "gold",
            "tier_index": 3,
            "updated_at": t1,
        },
    }
    ts_s, s1, _ = merge_sync_state(None, None, t2, maui_state)

    # Pure-Flutter SM-2 payload with newer timestamp + lower rank/rarity + note tombstone
    flutter_state = {
        "learned_lines": {
            "sicilian_najdorf": {
                "line_id": "sicilian_najdorf",
                "mastery_points": 0,
                "streak": 0,
                "next_due_utc": 1796199999,
                "mistake_count": 2,
                "bucket": 0,
                "mastered": False,
                "repetitions": 3,
                "interval_days": 14,
                "ease_factor": 2.6,
                "total_reviews": 5,
                "correct_reviews": 4,
                "lotus_updated_at": None,
                "sm2_updated_at": t3,
                "updated_at": t3,
                "deleted": False,
            }
        },
        "line_notes": {
            "sicilian_najdorf": {"text": "", "updated_at": t3, "deleted": True}
        },
        "rank_progress": {
            "current_rank": "novice",
            "rank_index": 1,
            "passed_rank_tests": 1,
            "completed_cups": ["cup_2"],
            "updated_at": t3,
        },
        "player_card_rarity": {
            "tier_key": "bronze",
            "tier_index": 1,
            "updated_at": t3,
        },
    }
    _, s2, conflicts2 = merge_sync_state(ts_s, s1, t3, flutter_state)
    ll = s2["learned_lines"]["sicilian_najdorf"]
    # Both Lotus and SM-2 preserved!
    assert ll["mastery_points"] == 8
    assert ll["mastered"] is True
    assert ll["repetitions"] == 3
    assert ll["interval_days"] == 14
    assert ll["total_reviews"] == 5
    assert ll["mistake_count"] == 2
    # Line note tombstone mirrored cleanly to learned_lines[id].note == None
    assert s2["line_notes"]["sicilian_najdorf"]["deleted"] is True
    assert ll["note"] is None
    assert any(c["reason"] == "tombstone_applied" for c in conflicts2)
    # Monotonic rank & rarity never regress even with newer client timestamp
    assert s2["rank_progress"]["rank_index"] == 5
    assert s2["rank_progress"]["current_rank"] == "expert"
    assert s2["rank_progress"]["completed_cups"] == ["cup_1", "cup_2"]
    assert s2["player_card_rarity"]["tier_index"] == 3
    assert s2["player_card_rarity"]["tier_key"] == "gold"

    # 2) Streak recompute_forgiving + project_side over >90-day unclamped union before 90-day cap
    d0 = datetime(2026, 8, 1, tzinfo=timezone.utc).date()
    dates_95 = [(d0 + timedelta(days=i)).isoformat() for i in range(95)]
    _, s3, conflicts3 = merge_sync_state(
        None,
        None,
        t2,
        {
            "trained_dates": dates_95,
            "last_trained_date": dates_95[-1],
            "streak_score": 10,
        },
    )
    assert len(s3["trained_dates"]) == 90
    assert s3["streak_score"] == 95
    assert any(c["field"] == "trained_dates" and c["reason"] == "cap_evicted" for c in conflicts3)


def test_stockfish_pool_reuses_workers_and_handles_crash_safely():
    import asyncio
    from unittest.mock import AsyncMock, MagicMock
    from app.engine_pool import StockfishPool

    async def _run():
        cfg = Settings(
            db_path=":memory:",
            key_u1="k1",
            key_u2="k2",
            key_u3="k3",
            stockfish_path=os.environ.get("STOCKFISH_PATH", "/usr/local/bin/stockfish"),
            max_concurrent_analyses=2,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="https://tablebase.lichess.ovh/standard",
            lichess_daily_url="https://lichess.org/api/puzzle/daily",
            max_body_bytes=1024 * 1024,
        )
        # 1) Live worker reuse check: returncode Future (not done) must NOT trigger respawn
        dummy_db = MagicMock()
        pool = StockfishPool(cfg, dummy_db)
        loop = asyncio.get_running_loop()

        def _fake_worker():
            w = MagicMock()
            w.returncode = loop.create_future()
            w.transport = MagicMock()
            w.transport.is_closing.return_value = False
            w.quit = AsyncMock()
            return w

        w1, w2 = _fake_worker(), _fake_worker()
        pool._workers.put_nowait(w1)
        pool._workers.put_nowait(w2)
        pool._ready = True
        spawn_mock = AsyncMock(side_effect=_fake_worker)
        pool._spawn_engine = spawn_mock  # type: ignore[method-assign]

        for _ in range(6):
            w = await pool._acquire_worker()
            assert w in (w1, w2)
            await pool._release_worker(w, crashed=False)
        assert spawn_mock.await_count == 0

        # 2) Crash recovery kills transport on quit failure & never depletes queue when respawn fails
        w_bad = await pool._acquire_worker()
        w_bad.quit = AsyncMock(side_effect=RuntimeError("stuck"))
        pool._spawn_engine = AsyncMock(side_effect=OSError("temporary spawn error"))  # type: ignore[method-assign]
        await pool._release_worker(w_bad, crashed=True)
        w_bad.transport.kill.assert_called_once()
        assert pool._workers.qsize() == 2  # sentinel None preserved slot -> no deadlock

        # Next acquire retries spawning on None sentinel cleanly
        w_new = _fake_worker()
        pool._spawn_engine = AsyncMock(return_value=w_new)  # type: ignore[method-assign]
        got_a = await pool._acquire_worker()
        got_b = await pool._acquire_worker()
        assert w_new in (got_a, got_b)
        await pool._release_worker(got_a, crashed=False)
        await pool._release_worker(got_b, crashed=False)

    asyncio.run(_run())


def test_guest_provisioning_account_register_login_merge_recover_and_logout():
    client, db_file = _make_client()
    try:
        with client:
            now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

            # 1) Auto-provision Guest on Phone
            g1 = client.post(
                "/v1/auth/guest",
                json={"device_id": "phone_dev_001", "client_app": "flutter", "platform": "android"},
            )
            assert g1.status_code == 200
            g1_data = g1.json()
            assert g1_data["account_type"] == "guest"
            guest_token = g1_data["session_token"]
            assert guest_token.startswith("cm_gst_")

            # Idempotent same device_id keeps same guest user_id (requires matching device_secret)
            g1_again = client.post(
                "/v1/auth/guest",
                json={
                    "device_id": "phone_dev_001",
                    "device_secret": g1_data["device_secret"],
                    "client_app": "flutter",
                    "platform": "android",
                },
            )
            assert g1_again.status_code == 200
            assert g1_again.json()["user_id"] == g1_data["user_id"]

            # Bearer token works for /v1/auth/me, /v1/puzzles/query, and /v1/sync without X-ChessMind-Key
            me_guest = client.get("/v1/auth/me", headers={"Authorization": f"Bearer {guest_token}"})
            assert me_guest.status_code == 200
            assert me_guest.json()["account_type"] == "guest"

            pq = client.get("/v1/puzzles/query?limit=2", headers={"Authorization": f"Bearer {guest_token}"})
            assert pq.status_code == 200

            sync_g = client.post(
                "/v1/sync",
                headers={"Authorization": f"Bearer {guest_token}"},
                json={
                    "schema_version": 1,
                    "client_app": "flutter",
                    "device_id": "phone_dev_001",
                    "platform": "android",
                    "client_updated_at": now_iso,
                    "state": {
                        "xp": 450,
                        "solved_puzzles": ["puz_phone_1", "puz_phone_2"],
                        "settings": {"updated_at": now_iso, "play_mode": "coaching", "display_name": "Fares"},
                    },
                },
            )
            assert sync_g.status_code == 200
            assert sync_g.json()["state"]["xp"] == 450

            # 2) Register Email + Password upgrading the Phone Guest Session seamlessly
            reg = client.post(
                "/v1/auth/register",
                json={
                    "email": "Fares@Example.com ",
                    "password": "StrongPassword123",
                    "display_name": "Fares GM",
                    "device_id": "phone_dev_001",
                    "client_app": "flutter",
                    "platform": "android",
                    "guest_token": guest_token,
                },
            )
            assert reg.status_code == 201
            reg_data = reg.json()
            assert reg_data["account_type"] == "registered"
            assert reg_data["email"] == "fares@example.com"
            assert reg_data["recovery_code"].startswith("CM-")
            assert reg_data["merged_state"]["xp"] == 450
            assert "puz_phone_1" in reg_data["merged_state"]["solved_puzzles"]
            recovery_code = reg_data["recovery_code"]
            phone_usr_token = reg_data["session_token"]

            # Duplicate email rejected with 409
            dup = client.post(
                "/v1/auth/register",
                json={"email": "fares@example.com", "password": "StrongPassword123"},
            )
            assert dup.status_code == 409
            assert dup.json()["error"]["code"] == "EMAIL_TAKEN"

            # 3) Play as Guest on Tablet (offline + guest server state), then Login -> lossless union merge!
            g_tab = client.post(
                "/v1/auth/guest",
                json={"device_id": "tablet_dev_999", "client_app": "maui", "platform": "android"},
            ).json()
            tab_guest_tok = g_tab["session_token"]
            client.post(
                "/v1/sync",
                headers={"Authorization": f"Bearer {tab_guest_tok}"},
                json={
                    "schema_version": 1,
                    "client_app": "maui",
                    "device_id": "tablet_dev_999",
                    "platform": "android",
                    "client_updated_at": now_iso,
                    "state": {
                        "xp": 720,
                        "solved_puzzles": ["puz_tablet_1"],
                    },
                },
            )

            bad_login = client.post(
                "/v1/auth/login",
                json={"email": "fares@example.com", "password": "WrongPassword"},
            )
            assert bad_login.status_code == 401

            login = client.post(
                "/v1/auth/login",
                json={
                    "email": "fares@example.com",
                    "password": "StrongPassword123",
                    "device_id": "tablet_dev_999",
                    "client_app": "maui",
                    "platform": "android",
                    "guest_token": tab_guest_tok,
                    "client_updated_at": now_iso,
                    "client_state": {"solved_puzzles": ["puz_tablet_offline_2"]},
                },
            )
            assert login.status_code == 200
            login_data = login.json()
            assert login_data["merged_state"]["xp"] == 720
            assert set(login_data["merged_state"]["solved_puzzles"]) == {
                "puz_phone_1",
                "puz_phone_2",
                "puz_tablet_1",
                "puz_tablet_offline_2",
            }
            tab_usr_token = login_data["session_token"]

            # Both Phone and Tablet user tokens remain valid (multi-device!)
            assert client.get("/v1/auth/me", headers={"Authorization": f"Bearer {phone_usr_token}"}).status_code == 200
            assert client.get("/v1/auth/me", headers={"Authorization": f"Bearer {tab_usr_token}"}).status_code == 200

            # 4) Recover password rotates recovery code & revokes old sessions
            rec = client.post(
                "/v1/auth/recover",
                json={
                    "email": "fares@example.com",
                    "recovery_code": recovery_code.lower().replace("-", ""),
                    "new_password": "NewPassword456",
                },
            )
            assert rec.status_code == 200
            new_rec_data = rec.json()
            assert new_rec_data["recovery_code"] != recovery_code
            fresh_tok = new_rec_data["session_token"]

            # Old recovery code cannot be reused & old session was revoked
            assert client.get("/v1/auth/me", headers={"Authorization": f"Bearer {phone_usr_token}"}).status_code == 403
            assert client.get("/v1/auth/me", headers={"Authorization": f"Bearer {fresh_tok}"}).status_code == 200

            # 5) Change password & Logout
            chg = client.post(
                "/v1/auth/change-password",
                headers={"Authorization": f"Bearer {fresh_tok}"},
                json={"current_password": "NewPassword456", "new_password": "FinalPassword789"},
            )
            assert chg.status_code == 200

            out = client.post("/v1/auth/logout", headers={"Authorization": f"Bearer {fresh_tok}"})
            assert out.status_code == 200
            assert client.get("/v1/auth/me", headers={"Authorization": f"Bearer {fresh_tok}"}).status_code == 403
    finally:
        Path(db_file).unlink(missing_ok=True)


def test_guest_and_email_account_lifecycle_and_lossless_merge():
    client, db_file = _make_client()
    try:
        with client:
            now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

            # 1) Zero-config guest auto-provisioning (idempotent user_id per device_id)
            g1 = client.post(
                "/v1/auth/guest",
                json={"device_id": "tablet-001", "client_app": "flutter", "platform": "android"},
            )
            assert g1.status_code == 200
            g1_data = g1.json()
            assert g1_data["account_type"] == "guest"
            assert g1_data["user_id"].startswith("gst_")
            assert g1_data["session_token"].startswith("cm_gst_")

            g1_again = client.post(
                "/v1/auth/guest",
                json={
                    "device_id": "tablet-001",
                    "device_secret": g1_data["device_secret"],
                    "client_app": "flutter",
                    "platform": "android",
                },
            )
            assert g1_again.status_code == 200
            assert g1_again.json()["user_id"] == g1_data["user_id"]

            # Guest bearer token works directly on protected endpoints without X-ChessMind-Key!
            g_headers = {"Authorization": f"Bearer {g1_data['session_token']}"}
            me_g = client.get("/v1/auth/me", headers=g_headers)
            assert me_g.status_code == 200
            assert me_g.json()["account_type"] == "guest"

            pq = client.get("/v1/puzzles/query?theme=fork", headers=g_headers)
            assert pq.status_code == 200
            assert pq.json()["total"] == 1

            # Save guest progress on server
            sync_g = client.post(
                "/v1/sync",
                headers=g_headers,
                json={
                    "schema_version": 1,
                    "client_app": "flutter",
                    "device_id": "tablet-001",
                    "platform": "android",
                    "client_updated_at": now_iso,
                    "state": {
                        "xp": 350,
                        "solved_puzzles": ["puz_fork_1"],
                        "settings": {"play_mode": "coaching", "display_name": "Fares"},
                    },
                },
            )
            assert sync_g.status_code == 200
            assert sync_g.json()["state"]["xp"] == 350

            # 2) Register email+password account merging guest state + extra offline client_state
            reg = client.post(
                "/v1/auth/register",
                json={
                    "email": "Fares@Example.com",
                    "password": "StrongPassword123",
                    "display_name": "Fares",
                    "device_id": "phone-001",
                    "client_app": "maui",
                    "platform": "android",
                    "guest_token": g1_data["session_token"],
                    "client_updated_at": now_iso,
                    "client_state": {"xp": 420, "solved_puzzles": ["puz_backrank_1"]},
                },
            )
            assert reg.status_code == 201
            reg_data = reg.json()
            assert reg_data["account_type"] == "registered"
            assert reg_data["email"] == "fares@example.com"
            assert reg_data["recovery_code"].startswith("CM-")
            assert reg_data["merged_state"]["xp"] == 420
            assert set(reg_data["merged_state"]["solved_puzzles"]) == {"puz_fork_1", "puz_backrank_1"}

            # Duplicate registration -> 409 EMAIL_TAKEN
            dup = client.post(
                "/v1/auth/register",
                json={"email": "fares@example.com", "password": "AnotherPassword1"},
            )
            assert dup.status_code == 409
            assert dup.json()["error"]["code"] == "EMAIL_TAKEN"

            # 3) Second device (Tablet guest) plays offline then logs into existing account -> lossless union merge!
            g2 = client.post(
                "/v1/auth/guest",
                json={"device_id": "tablet-002", "client_app": "flutter", "platform": "android"},
            ).json()
            login_bad = client.post(
                "/v1/auth/login",
                json={"email": "fares@example.com", "password": "WrongPassword"},
            )
            assert login_bad.status_code == 401

            login_ok = client.post(
                "/v1/auth/login",
                json={
                    "email": "fares@example.com",
                    "password": "StrongPassword123",
                    "device_id": "tablet-002",
                    "client_app": "flutter",
                    "platform": "android",
                    "guest_token": g2["session_token"],
                    "client_updated_at": now_iso,
                    "client_state": {"xp": 200, "solved_puzzles": ["puz_adv_pawn_1"]},
                },
            )
            assert login_ok.status_code == 200
            l_data = login_ok.json()
            # Max XP preserved (420) AND solved puzzles unioned across all 3 sources!
            assert l_data["merged_state"]["xp"] == 420
            assert set(l_data["merged_state"]["solved_puzzles"]) == {
                "puz_fork_1",
                "puz_backrank_1",
                "puz_adv_pawn_1",
            }

            # 4) Change password + verify old fails + recovery code resets & rotates
            u_headers = {"Authorization": f"Bearer {l_data['session_token']}"}
            ch = client.post(
                "/v1/auth/change-password",
                headers=u_headers,
                json={"current_password": "StrongPassword123", "new_password": "NewPassword456"},
            )
            assert ch.status_code == 200

            rec = client.post(
                "/v1/auth/recover",
                json={
                    "email": "fares@example.com",
                    "recovery_code": reg_data["recovery_code"],
                    "new_password": "RecoveredPassword789",
                },
            )
            assert rec.status_code == 200
            rec_data = rec.json()
            assert rec_data["recovery_code"] != reg_data["recovery_code"]

            # Old recovery code is now rejected
            rec_reuse = client.post(
                "/v1/auth/recover",
                json={
                    "email": "fares@example.com",
                    "recovery_code": reg_data["recovery_code"],
                    "new_password": "ShouldFail123",
                },
            )
            assert rec_reuse.status_code == 401

            # 5) Logout revokes current session token
            r_headers = {"Authorization": f"Bearer {rec_data['session_token']}"}
            assert client.get("/v1/auth/me", headers=r_headers).status_code == 200
            assert client.post("/v1/auth/logout", headers=r_headers).status_code == 200
            assert client.get("/v1/auth/me", headers=r_headers).status_code == 403
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_unified_full_release_manifest_redirects_cache_and_seo() -> None:
    from app.db import Database

    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    full_apk = db_file + ".full.apk"
    meta_file = db_file + ".meta.json"
    ext_meta_file = db_file + ".ext.meta.json"
    try:
        _seed_test_db(db_file)
        with open(full_apk, "wb") as f:
            f.write(b"PK\x03\x04full-apk-bytes")
        with open(meta_file, "w", encoding="utf-8") as f:
            json.dump(
                {
                    "version": "9.1.0",
                    "version_code": 19,
                    "updated_at": "2026-12-13",
                    "filename": "ChessMind-v9.1.0-arm64.apk",
                    "editions": {
                        "full": {"filename": "ChessMind-v9.1.0-arm64.apk"},
                    },
                },
                f,
            )

        cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
            apk_download_path=full_apk,
            apk_full_download_path=full_apk,
            apk_lite_download_path="",
            release_meta_path=meta_file,
        )
        client = TestClient(create_app(cfg))
        rel = client.get("/v1/release")
        assert rel.status_code == 200
        data = rel.json()
        assert data["version"] == "9.1.0"
        assert data["version_code"] == 19
        assert data["editions"]["full"]["available"] is True
        assert "lite" not in data["editions"]

        r_full = client.get("/download/chessmind-full.apk")
        assert r_full.status_code == 200
        assert r_full.content == b"PK\x03\x04full-apk-bytes"

        r_lite_fb = client.get("/download/chessmind-lite.apk")
        assert r_lite_fb.status_code == 200
        assert r_lite_fb.content == b"PK\x03\x04full-apk-bytes"

        html_resp = client.get("/")
        assert html_resp.status_code == 200
        assert 'rel="canonical" href="https://chess.digitbox.tech/"' in html_resp.text
        assert 'application/ld+json' in html_resp.text
        assert "s-maxage=600" in html_resp.headers.get("cache-control", "")
        assert "Lite Edition" not in html_resp.text
        assert "#0D1117" in html_resp.text
        assert "#10B981" in html_resp.text
        assert "Cairo" in html_resp.text
        assert "Self-Contained Offline APK" in html_resp.text

        # External GitHub Releases URL triggers 302 redirect on all APK download routes
        gh_url = "https://github.com/fares-ma/ChessMind/releases/download/v9.1.0/ChessMind-v9.1.0-arm64.apk"
        with open(ext_meta_file, "w", encoding="utf-8") as f:
            json.dump(
                {
                    "version": "9.1.0",
                    "version_code": 19,
                    "updated_at": "2026-12-13",
                    "filename": "ChessMind-v9.1.0-arm64.apk",
                    "download_url": gh_url,
                    "editions": {
                        "full": {
                            "filename": "ChessMind-v9.1.0-arm64.apk",
                            "download_path": gh_url,
                            "size_bytes": 188657302,
                            "size_mb": "179.9",
                        },
                    },
                },
                f,
            )
        ext_cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
            apk_download_path=full_apk,
            apk_full_download_path=full_apk,
            apk_lite_download_path="",
            release_meta_path=ext_meta_file,
        )
        ext_client = TestClient(create_app(ext_cfg))
        ext_rel = ext_client.get("/v1/release")
        assert ext_rel.status_code == 200
        ext_rel_json = ext_rel.json()
        assert ext_rel_json["size_mb"] == "179.9"
        assert ext_rel_json["editions"]["full"]["size_bytes"] == 188657302

        assert ext_client.head("/").status_code == 200
        assert ext_client.head("/v1/health").status_code == 200
        assert ext_client.head("/v1/release").status_code == 200
        r_head_dl = ext_client.head("/download/chessmind-latest.apk", follow_redirects=False)
        assert r_head_dl.status_code == 302
        assert r_head_dl.headers.get("location") == gh_url

        for ep in (
            "/download/chessmind-latest.apk",
            "/download/chessmind-full.apk",
            "/download/chessmind-lite.apk",
        ):
            r = ext_client.get(ep, follow_redirects=False)
            assert r.status_code == 302
            assert r.headers.get("location") == gh_url

        ext_html = ext_client.get("/")
        assert ext_html.status_code == 200
        assert gh_url in ext_html.text

        # db.counts() caches result for 1 hour (returns same values even after direct insert)
        db = Database(db_file, "http://127.0.0.1:9")
        first_counts = db.counts()
        conn = db.connect()
        try:
            conn.execute(
                "INSERT INTO puzzles(id, fen, moves_uci, rating, themes, source) VALUES('z99', '8/8/8/8/8/8/8/8 w - - 0 1', 'a1a2', 1200, 'mate', 'test')"
            )
            conn.commit()
        finally:
            conn.close()
        cached_counts = db.counts()
        assert cached_counts["puzzles_count"] == first_counts["puzzles_count"]
    finally:
        for p in (db_file, full_apk, meta_file, ext_meta_file):
            if os.path.exists(p):
                os.remove(p)


def test_wave1_persistent_caches_ai_quota_nnue_and_sync_fields() -> None:
    from app.db import Database

    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    nnue_file = db_file + ".nnue"
    try:
        _seed_test_db(db_file)
        with open(nnue_file, "wb") as f:
            f.write(b"NNUE-FAKE-BINARY-PAYLOAD")

        db = Database(db_file, "http://127.0.0.1:9")
        fen = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
        db.put_cached_eval(fen, 14, 2, {"fen": fen, "depth": 14, "eval_cp": 22, "lines": [{"rank": 1, "eval_cp": 22, "pv": ["e7e5"], "depth": 14}, {"rank": 2, "eval_cp": 15, "pv": ["c7c5"], "depth": 14}]})
        # Lower depth must not overwrite higher depth cache!
        db.put_cached_eval(fen, 8, 2, {"fen": fen, "depth": 8, "eval_cp": 5, "lines": []})
        hit = db.get_cached_eval(fen, 12, 2)
        assert hit is not None
        assert hit["depth"] == 14
        assert db.get_cached_eval(fen, 16, 2) is None

        db.put_cached_ai_coach("k1", "Cached explanation.", "SovereignEG/Qwen3.8-27B-FP8")
        ai_hit = db.get_cached_ai_coach("k1")
        assert ai_hit == ("Cached explanation.", "SovereignEG/Qwen3.8-27B-FP8")

        assert db.consume_ai_quota("u1", 2, day_utc="2026-12-08") == (True, 1, 2)
        assert db.consume_ai_quota("u1", 2, day_utc="2026-12-08") == (True, 2, 2)
        assert db.consume_ai_quota("u1", 2, day_utc="2026-12-08") == (False, 2, 2)

        cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
            ai_daily_quota_per_user=2,
            nnue_download_path=nnue_file,
        )
        client = TestClient(create_app(cfg))
        hdr = {"X-ChessMind-Key": "test-u1"}

        manifest = client.get("/v1/nnue/manifest")
        assert manifest.status_code == 200
        assert manifest.json()["available"] is True
        dl = client.get("/download/nnue/nn-1a298aa575a0.nnue")
        assert dl.status_code == 200
        assert dl.content == b"NNUE-FAKE-BINARY-PAYLOAD"

        # AI Coach SQLite cache hit serves even without ai_api_key and does not charge quota
        exact_key = f"{cfg.ai_model}|ar|{fen}||||why"
        db.put_cached_ai_coach(exact_key, "إجابة مخبأة.", "SovereignEG/Qwen3.8-27B-FP8")
        coach_exact = client.post(
            "/v1/ai/coach",
            headers=hdr,
            json={"fen": fen, "question": "Why", "locale": "ar"},
        )
        assert coach_exact.status_code == 200
        assert coach_exact.json()["cached"] is True

        # Rich AI Coach payload (Egyptian dialect, fen_after, pv_line, user_color, player_elo)
        fen_after = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
        bad_after = client.post(
            "/v1/ai/coach",
            headers=hdr,
            json={
                "fen": fen,
                "fen_after": "invalid-fen-value-here",
                "question": "Why",
                "locale": "ar",
            },
        )
        assert bad_after.status_code == 422

        rich_coach = client.post(
            "/v1/ai/coach",
            headers=hdr,
            json={
                "fen": fen,
                "fen_after": fen_after,
                "last_move": "e4",
                "best_move": "e4",
                "pv_line": "1. e4 e5 2. Nf3",
                "refutation_line": "1... d5",
                "user_color": "white",
                "dialect": "egyptian",
                "player_elo": 1250,
                "board_facts": "Central space control",
                "question": "ليه النقلة دي كويسة؟",
                "locale": "ar",
            },
        )
        # Reaches provider unavailable (503) rather than 422, confirming schema validation + separate cache key
        assert rich_coach.status_code == 503
        assert "HTTP " not in rich_coach.json()["error"]["message"]

        # Sync preserves accent_theme, app_icon, last_streak_recovery_date, preferred_moves
        sync_resp = client.post(
            "/v1/sync",
            headers=hdr,
            json={
                "schema_version": 1,
                "client_app": "flutter",
                "device_id": "dev-1",
                "platform": "android",
                "client_updated_at": "2026-12-08T12:00:00Z",
                "state": {
                    "last_streak_recovery_date": "2026-12-08",
                    "preferred_moves": {fen.split(" ")[0] + " w KQkq -": "g1f3"},
                    "accent_theme": "emerald",
                    "app_icon": "emerald",
                },
            },
        )
        assert sync_resp.status_code == 200
        st = sync_resp.json()["state"]
        assert st["last_streak_recovery_date"] == "2026-12-08"
        assert st["accent_theme"] == "emerald"
        assert st["app_icon"] == "emerald"
        assert len(st["settings"]) == 29
        assert st["preferred_moves"][fen.split(" ")[0] + " w KQkq -"] == "g1f3"
    finally:
        for p in (db_file, nnue_file):
            if os.path.exists(p):
                os.remove(p)


def test_wave2_multiplayer_daily_percentiles_and_web_share() -> None:
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="test-u2",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
        )
        client = TestClient(create_app(cfg))
        h1 = {"X-ChessMind-Key": "test-u1"}
        h2 = {"X-ChessMind-Key": "test-u2"}

        # 1) Friend Room + WebSocket live Scholar's Mate + Elo persistence
        room = client.post(
            "/v1/mp/rooms",
            headers=h1,
            json={"time_control_ms": 180000, "increment_ms": 2000, "preferred_side": "white", "display_name": "Fares"},
        )
        assert room.status_code == 200
        rj = room.json()
        assert rj["status"] == "waiting"
        code = rj["room_code"]
        gid = rj["game_id"]

        joined = client.post(f"/v1/mp/rooms/{code}/join", headers=h2, json={"display_name": "Omar"})
        assert joined.status_code == 200
        assert joined.json()["status"] == "playing"

        with client.websocket_connect(f"/v1/mp/ws/{gid}", headers=h1) as ws1, client.websocket_connect(
            f"/v1/mp/ws/{gid}", headers=h2
        ) as ws2:
            init1 = ws1.receive_json()
            init2 = ws2.receive_json()
            assert init1["type"] == "state"
            assert init1["game"]["my_side"] == "white"
            assert init2["game"]["my_side"] == "black"

            # Reject black moving out of turn
            ws2.send_json({"type": "move", "uci": "e7e5"})
            err = ws2.receive_json()
            assert err["type"] == "error"
            assert err["code"] == "NOT_YOUR_TURN"

            # Play Scholar's Mate
            seq = [
                (ws1, "e2e4"),
                (ws2, "e7e5"),
                (ws1, "d1h5"),
                (ws2, "b8c6"),
                (ws1, "f1c4"),
                (ws2, "g8f6"),
                (ws1, "h5f7"),
            ]
            last_state = None
            for ws_turn, uci in seq:
                ws_turn.send_json({"type": "move", "uci": uci})
                s1 = ws1.receive_json()
                s2 = ws2.receive_json()
                assert s1["type"] == "state"
                assert s2["type"] == "state"
                last_state = s1["game"]

            assert last_state is not None
            assert last_state["status"] == "finished"
            assert last_state["result"] == "1-0"
            assert last_state["termination"] == "checkmate"
            assert last_state["white_elo"] > 1200
            assert last_state["black_elo"] < 1200

        hist1 = client.get("/v1/mp/history", headers=h1)
        assert hist1.status_code == 200
        assert hist1.json()["rating"]["wins"] == 1
        assert len(hist1.json()["games"]) == 1

        # 2) Quick Matchmaking Queue + Draw Agreement
        q1 = client.post("/v1/mp/queue", headers=h1, json={"time_control_ms": 300000, "increment_ms": 0})
        assert q1.status_code == 200 and q1.json()["status"] == "queued"
        q2 = client.post("/v1/mp/queue", headers=h2, json={"time_control_ms": 300000, "increment_ms": 0})
        assert q2.status_code == 200 and q2.json()["status"] == "matched"
        matched_gid = q2.json()["game_id"]
        q1_poll = client.get("/v1/mp/queue/status", headers=h1)
        assert q1_poll.status_code == 200 and q1_poll.json()["game_id"] == matched_gid

        # 3) Daily Puzzle Percentiles
        today_utc = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        d1 = client.post("/v1/daily/attempt", headers=h1, json={"day_utc": today_utc, "solved": True, "time_ms": 12000, "mistakes": 0})
        d2 = client.post("/v1/daily/attempt", headers=h2, json={"day_utc": today_utc, "solved": True, "time_ms": 30000, "mistakes": 1})
        assert d1.status_code == 200 and d2.status_code == 200
        stats1 = client.get(f"/v1/daily/stats?day_utc={today_utc}", headers=h1)
        assert stats1.status_code == 200
        sj = stats1.json()
        assert sj["total_players"] == 2
        assert sj["solved_count"] == 2
        assert sj["user_rank"] == 1
        assert sj["faster_than_percent"] == 100

        # 4) Web Shareable Game Link + HTML5 Viewer
        sh = client.post(
            "/v1/games/share",
            headers=h1,
            json={
                "title": "Scholar's Mate Demo",
                "white": "Fares",
                "black": "Omar",
                "result": "1-0",
                "pgn": "1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0",
                "white_accuracy": 96.4,
                "black_accuracy": 61.2,
            },
        )
        assert sh.status_code == 200
        sid = sh.json()["share_id"]
        page = client.get(f"/g/{sid}")
        assert page.status_code == 200
        assert "ChessMind Interactive Replay" in page.text
        assert "96.4%" in page.text
        assert "Fares" in page.text
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_v89_cors_web_platform_live_lobby_and_partial_sync_settings() -> None:
    from datetime import datetime, timedelta, timezone
    from app.sync_merge import merge_sync_state

    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="test-u2",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
            allow_localhost_cors=True,
        )
        client = TestClient(create_app(cfg))
        h1 = {"X-ChessMind-Key": "test-u1"}

        # 1) CORS preflight & platform="web"
        preflight = client.options(
            "/v1/auth/guest",
            headers={
                "Origin": "http://127.0.0.1:8787",
                "Access-Control-Request-Method": "POST",
                "Access-Control-Request-Headers": "content-type",
            },
        )
        assert preflight.status_code == 200
        assert preflight.headers.get("access-control-allow-origin") == "http://127.0.0.1:8787"
        disallowed_preflight = client.options(
            "/v1/auth/guest",
            headers={
                "Origin": "https://evil.example",
                "Access-Control-Request-Method": "POST",
            },
        )
        assert disallowed_preflight.headers.get("access-control-allow-origin") is None

        # Production default (allow_localhost_cors=False) must reject localhost Origin
        prod_cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="test-u2",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
        )
        prod_client = TestClient(create_app(prod_cfg))
        prod_preflight = prod_client.options(
            "/v1/auth/guest",
            headers={
                "Origin": "http://127.0.0.1:8787",
                "Access-Control-Request-Method": "POST",
            },
        )
        assert prod_preflight.headers.get("access-control-allow-origin") is None

        guest = client.post(
            "/v1/auth/guest",
            json={"device_id": "web_test_device_01", "client_app": "flutter", "platform": "web"},
        )
        assert guest.status_code == 200

        # 2) Live Lobby presence & direct challenge -> match_found
        with client.websocket_connect("/v1/mp/lobby/ws?name=Fares", headers=h1) as l1:
            msg1 = l1.receive_json()
            assert msg1["type"] == "online_list"
            with client.websocket_connect("/v1/mp/lobby/ws?name=Omar", headers={"X-ChessMind-Key": "test-u2"}) as l2:
                _ = l2.receive_json()  # initial online_list for Omar
                updated_l1 = l1.receive_json()
                assert updated_l1["type"] == "online_list"
                assert any(p["display_name"] == "Omar" for p in updated_l1["players"])

                online_rest = client.get("/v1/mp/online", headers=h1)
                assert online_rest.status_code == 200
                assert online_rest.json()["count"] >= 1

                l1.send_json({
                    "type": "challenge",
                    "to_user_id": "u2",
                    "time_control_ms": 180000,
                    "increment_ms": 2000,
                    "preferred_side": "white",
                })
                sent = l1.receive_json()
                rec = l2.receive_json()
                assert sent["type"] == "challenge_sent"
                assert rec["type"] == "challenge_received"
                cid = rec["challenge"]["challenge_id"]

                l2.send_json({"type": "accept_challenge", "challenge_id": cid})
                m2 = l2.receive_json()
                assert m2["type"] == "match_found"
                assert m2["game"]["white_name"] == "Fares"
                assert m2["game"]["black_name"] == "Omar"

        # 3) Partial settings push preserves existing server settings
        t0 = datetime.now(timezone.utc) - timedelta(minutes=10)
        t1 = datetime.now(timezone.utc) - timedelta(minutes=5)
        s_state = {
            "settings": {
                "locale": "en",
                "theme_preference": "light",
                "has_completed_onboarding": True,
                "lichess_username": "MagnusTest",
                "updated_at": t0.strftime("%Y-%m-%dT%H:%M:%SZ"),
            }
        }
        c_state = {
            "settings": {
                "locale": "ar",
                "updated_at": t1.strftime("%Y-%m-%dT%H:%M:%SZ"),
            }
        }
        _, merged, _ = merge_sync_state(t0.strftime("%Y-%m-%dT%H:%M:%SZ"), s_state, t1.strftime("%Y-%m-%dT%H:%M:%SZ"), c_state)
        assert merged["settings"]["locale"] == "ar"
        assert merged["settings"]["theme_preference"] == "light"
        assert merged["settings"]["has_completed_onboarding"] is True
        assert merged["settings"]["lichess_username"] == "MagnusTest"
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_v89_social_chess960_and_auth_reset_endpoints() -> None:
    import chess

    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="test-u2",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
            expose_dev_reset_code=True,
        )
        client = TestClient(create_app(cfg))

        # 1) Register two real accounts + OAuth provider status + password reset flow
        r1 = client.post(
            "/v1/auth/register",
            json={
                "email": "fares_social@example.com",
                "password": "password123",
                "display_name": "FaresGM",
                "client_app": "flutter",
                "platform": "web",
            },
        )
        assert r1.status_code == 201
        u1_id = r1.json()["user_id"]
        h1 = {"Authorization": f"Bearer {r1.json()['session_token']}"}

        r2 = client.post(
            "/v1/auth/register",
            json={
                "email": "omar_social@example.com",
                "password": "password123",
                "display_name": "OmarTactician",
                "client_app": "flutter",
                "platform": "ios",
            },
        )
        assert r2.status_code == 201
        u2_id = r2.json()["user_id"]
        h2 = {"Authorization": f"Bearer {r2.json()['session_token']}"}

        prov = client.get("/v1/auth/providers")
        assert prov.status_code == 200
        assert prov.json() == {"google_enabled": False, "apple_enabled": False, "email_reset_enabled": False}

        oa_g = client.post("/v1/auth/oauth/google", json={"id_token": "dummy_token_123456"})
        assert oa_g.status_code == 503
        assert oa_g.json()["error"]["code"] == "OAUTH_NOT_CONFIGURED"

        oa_a = client.post("/v1/auth/oauth/apple", json={"identity_token": "dummy_token_123456"})
        assert oa_a.status_code == 503
        assert oa_a.json()["error"]["code"] == "OAUTH_NOT_CONFIGURED"

        forgot = client.post("/v1/auth/password/forgot", json={"email": "fares_social@example.com"})
        assert forgot.status_code == 200
        dev_code = forgot.json()["dev_code"]
        assert len(dev_code) == 6

        reset = client.post(
            "/v1/auth/password/reset",
            json={
                "email": "fares_social@example.com",
                "code": dev_code,
                "new_password": "new_password456",
            },
        )
        assert reset.status_code == 200
        h1 = {"Authorization": f"Bearer {reset.json()['session_token']}"}

        chg = client.post(
            "/v1/auth/password/change",
            headers=h1,
            json={"current_password": "new_password456", "new_password": "final_password789"},
        )
        assert chg.status_code == 200

        # 2) Social: Search Users, Friends Request/Accept/Remove
        srch = client.get("/v1/social/users/search?q=Omar", headers=h1)
        assert srch.status_code == 200
        assert any(it["user_id"] == u2_id for it in srch.json()["items"])

        fr_req = client.post("/v1/social/friends/request", headers=h1, json={"to_user_id": u2_id})
        assert fr_req.status_code == 200 and fr_req.json()["status"] == "pending"

        fr_list_u2 = client.get("/v1/social/friends", headers=h2).json()
        assert len(fr_list_u2["incoming_requests"]) == 1

        fr_acc = client.post(
            "/v1/social/friends/respond",
            headers=h2,
            json={"requester_user_id": u1_id, "accept": True},
        )
        assert fr_acc.status_code == 200 and fr_acc.json()["status"] == "accepted"

        fr_list_u1 = client.get("/v1/social/friends", headers=h1).json()
        assert len(fr_list_u1["friends"]) == 1

        # 3) Clubs: Create, List, Join, Post Message, Leave
        clb = client.post(
            "/v1/social/clubs",
            headers=h1,
            json={"name": "Cairo Knights", "description": "Egyptian Chess Club", "badge_color": "blue"},
        )
        assert clb.status_code == 201
        cid = clb.json()["club_id"]

        clubs = client.get("/v1/social/clubs", headers=h2).json()["items"]
        assert any(c["club_id"] == cid for c in clubs)

        # Non-member cannot post
        forb = client.post(f"/v1/social/clubs/{cid}/messages", headers=h2, json={"body": "Hi!"})
        assert forb.status_code == 403

        joined = client.post(f"/v1/social/clubs/{cid}/join", headers=h2)
        assert joined.status_code == 200 and joined.json()["member_count"] == 2

        posted = client.post(f"/v1/social/clubs/{cid}/messages", headers=h2, json={"body": "Ahlan!"})
        assert posted.status_code == 201 and posted.json()["body"] == "Ahlan!"

        detail = client.get(f"/v1/social/clubs/{cid}", headers=h1).json()
        assert len(detail["messages"]) == 1 and detail["messages"][0]["body"] == "Ahlan!"

        left = client.post(f"/v1/social/clubs/{cid}/leave", headers=h2)
        assert left.status_code == 200

        # 4) Chess960 Multiplayer: Queue isolation + Custom SP room + PGN headers
        # Standard queue & Chess960 queue must NOT cross-match!
        q_std = client.post(
            "/v1/mp/queue",
            headers=h1,
            json={"time_control_ms": 300000, "increment_ms": 0, "variant": "standard"},
        )
        assert q_std.status_code == 200 and q_std.json()["status"] == "queued"

        q_960 = client.post(
            "/v1/mp/queue",
            headers=h2,
            json={"time_control_ms": 300000, "increment_ms": 0, "variant": "chess960"},
        )
        assert q_960.status_code == 200 and q_960.json()["status"] == "queued"

        client.delete("/v1/mp/queue", headers=h1)
        client.delete("/v1/mp/queue", headers=h2)

        room960 = client.post(
            "/v1/mp/rooms",
            headers=h1,
            json={
                "time_control_ms": 300000,
                "increment_ms": 0,
                "preferred_side": "white",
                "variant": "chess960",
                "chess960_pos": 0,
            },
        )
        assert room960.status_code == 200
        rg = room960.json()
        assert rg["variant"] == "chess960"
        assert rg["chess960_pos"] == 0
        expected_fen0 = chess.Board.from_chess960_pos(0).fen()
        assert rg["fen"] == expected_fen0
        assert rg["initial_fen"] == expected_fen0
        assert '[Variant "Chess960"]' in rg["pgn"]

        # 5) Leaderboards (after >= 2 plies so rated result + weekly_wins count cleanly)
        client.post(f"/v1/mp/rooms/{rg['room_code']}/join", headers=h2, json={})
        with client.websocket_connect(f"/v1/mp/ws/{rg['game_id']}", headers=h1) as ws1, \
             client.websocket_connect(f"/v1/mp/ws/{rg['game_id']}", headers=h2) as ws2:
            _ = ws1.receive_json()
            _ = ws2.receive_json()
            ws1.send_json({"type": "move", "uci": "e2e4"})
            _ = ws1.receive_json()
            _ = ws2.receive_json()
            ws2.send_json({"type": "move", "uci": "e7e5"})
            _ = ws1.receive_json()
            _ = ws2.receive_json()
            ws1.send_json({"type": "resign"})
            end_msg = ws1.receive_json()
            _ = ws2.receive_json()
            assert end_msg["game"]["status"] == "finished"

        lb = client.get("/v1/social/leaderboard?board=online_elo", headers=h2)
        assert lb.status_code == 200
        assert len(lb.json()["entries"]) >= 2
        assert lb.json()["my_entry"] is not None

        lb_week = client.get("/v1/social/leaderboard?board=weekly_wins", headers=h2)
        assert lb_week.status_code == 200
        assert any(e["user_id"] == u2_id and e["wins"] >= 1 for e in lb_week.json()["entries"])

        rm = client.delete(f"/v1/social/friends/{u2_id}", headers=h1)
        assert rm.status_code == 200

        # 6) Stage 2 Regression Checks:
        # 6a) Standard chess king-onto-rook castling (e1h1 from dartchess normalizeMove)
        std_room = client.post(
            "/v1/mp/rooms",
            headers=h1,
            json={"time_control_ms": 300000, "increment_ms": 0, "preferred_side": "white", "variant": "standard"},
        ).json()
        client.post(f"/v1/mp/rooms/{std_room['room_code']}/join", headers=h2, json={})
        with client.websocket_connect(f"/v1/mp/ws/{std_room['game_id']}", headers=h1) as ws_w, \
             client.websocket_connect(f"/v1/mp/ws/{std_room['game_id']}", headers=h2) as ws_b:
            _ = ws_w.receive_json()
            _ = ws_b.receive_json()
            for uci in ("e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "e1h1"):
                sender = ws_w if uci in ("e2e4", "g1f3", "f1c4", "e1h1") else ws_b
                sender.send_json({"type": "move", "uci": uci})
                m_w = ws_w.receive_json()
                m_b = ws_b.receive_json()
                assert m_w["type"] == "state" and m_b["type"] == "state"
            assert m_w["game"]["moves_uci"][-1] == "e1g1"
            ws_w.send_json({"type": "resign"})
            _ = ws_w.receive_json()
            _ = ws_b.receive_json()

        # 6b) Private club IDOR prevention (403 on detail and join for non-member)
        priv_club = client.post(
            "/v1/social/clubs",
            headers=h1,
            json={"name": "Secret GM Lab", "description": "Private", "badge_color": "gold", "is_public": False},
        )
        assert priv_club.status_code == 201
        priv_cid = priv_club.json()["club_id"]
        assert client.get(f"/v1/social/clubs/{priv_cid}", headers=h2).status_code == 403
        assert client.post(f"/v1/social/clubs/{priv_cid}/join", headers=h2).status_code == 403

        # 6c) puzzle_elo and xp leaderboards read actual /v1/sync state (not legacy stats)
        sync_push = client.post(
            "/v1/sync",
            headers=h1,
            json={
                "schema_version": 1,
                "client_app": "flutter",
                "device_id": "test_dev_1",
                "platform": "web",
                "client_updated_at": "2026-12-09T12:00:00Z",
                "state": {
                    "xp": 1450,
                    # 20 solved puzzles: Elo 1680 is reachable (each rated
                    # puzzle moves it by at most 28 points).
                    "solved_puzzles": [f"p{i}" for i in range(1, 21)],
                    "profile_stats": {"puzzle_elo": 1680, "updated_at": "2026-12-09T12:00:00Z"},
                },
            },
        )
        assert sync_push.status_code == 200
        lb_puz = client.get("/v1/social/leaderboard?board=puzzle_elo", headers=h1)
        assert lb_puz.status_code == 200
        assert any(e["user_id"] == u1_id and e["score"] == 1680 for e in lb_puz.json()["entries"])
        lb_xp = client.get("/v1/social/leaderboard?board=xp", headers=h1)
        assert lb_xp.status_code == 200
        assert any(e["user_id"] == u1_id and e["score"] == 1450 for e in lb_xp.json()["entries"])

        # 6c-bis) Forged client values are clamped on the leaderboard.
        forged = client.post(
            "/v1/sync",
            headers=h1,
            json={
                "schema_version": 1,
                "client_app": "flutter",
                "device_id": "test_dev_1",
                "platform": "web",
                "client_updated_at": "2026-12-09T12:05:00Z",
                "state": {
                    "xp": 999999999,
                    "profile_stats": {"puzzle_elo": 3500, "updated_at": "2026-12-09T12:05:00Z"},
                },
            },
        )
        assert forged.status_code == 200
        lb_xp2 = client.get("/v1/social/leaderboard?board=xp", headers=h1).json()["entries"]
        assert all(e["score"] <= 5000 for e in lb_xp2 if e["user_id"] == u1_id)
        lb_puz2 = client.get("/v1/social/leaderboard?board=puzzle_elo", headers=h1).json()["entries"]
        assert all(e["score"] <= 2800 for e in lb_puz2 if e["user_id"] == u1_id)

        # 6d) Password reset 5-attempt lockout
        fg2 = client.post("/v1/auth/password/forgot", json={"email": "omar_social@example.com"}).json()
        real_code = fg2["dev_code"]
        for _ in range(5):
            bad = client.post(
                "/v1/auth/password/reset",
                json={"email": "omar_social@example.com", "code": "000000", "new_password": "password999"},
            )
            assert bad.status_code == 401
        locked = client.post(
            "/v1/auth/password/reset",
            json={"email": "omar_social@example.com", "code": real_code, "new_password": "password999"},
        )
        assert locked.status_code == 401

        # 6e) /auth/lichess callback route exists (not 404) & /v1/games/share rejects illegal PGN
        cb = client.get("/auth/lichess?code=abc123&state=xyz")
        assert cb.status_code == 200 and "abc123" in cb.text
        bad_share = client.post(
            "/v1/games/share",
            headers=h1,
            json={"title": "Bad", "white": "A", "black": "B", "result": "*", "pgn": "1. e4 e5 2. Qh5 Ke7 3. Qxe5# 4. Nc3"},
        )
        assert bad_share.status_code == 422
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_phase1_security_and_sync_regressions() -> None:
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        _seed_test_db(db_file)
        cfg = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="test-u2",
            key_u3="",
            stockfish_path="nonexistent-stockfish-for-test",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
        )
        with TestClient(create_app(cfg)) as client:
            # 1) Guest takeover blocked when device_secret is missing or wrong
            g1 = client.post(
                "/v1/auth/guest",
                json={"device_id": "sec_dev_01", "client_app": "flutter", "platform": "android"},
            )
            assert g1.status_code == 200
            assert g1.json().get("device_secret")
            missing_takeover = client.post(
                "/v1/auth/guest",
                json={"device_id": "sec_dev_01", "client_app": "flutter", "platform": "android"},
            )
            assert missing_takeover.status_code == 403
            bad_takeover = client.post(
                "/v1/auth/guest",
                json={"device_id": "sec_dev_01", "device_secret": "wrong_secret_value_012345"},
            )
            assert bad_takeover.status_code == 403

            # 2) Short password rejected (< 8 chars)
            weak_reg = client.post(
                "/v1/auth/register",
                json={"email": "short@example.com", "password": "123"},
            )
            assert weak_reg.status_code == 422

            # 3) Malformed sync container rejected cleanly with 422 INVALID_SYNC_STATE
            h1 = {"X-ChessMind-Key": "test-u1"}
            bad_sync = client.post(
                "/v1/sync",
                headers=h1,
                json={
                    "schema_version": 1,
                    "client_app": "flutter",
                    "device_id": "sec_dev_01",
                    "platform": "android",
                    "client_updated_at": "2026-12-10T00:00:00Z",
                    "state": {"learned_lines": ["not-a-dict"]},
                },
            )
            assert bad_sync.status_code == 422
            assert bad_sync.json()["error"]["code"] == "INVALID_SYNC_STATE"

            # 4) WS ?token= query param is rejected, duplicate auth frame is ignored cleanly,
            #    move-0 resign does NOT award rated wins, and rematch works
            h2 = {"X-ChessMind-Key": "test-u2"}
            room = client.post(
                "/v1/mp/rooms",
                headers=h1,
                json={"time_control_ms": 180000, "increment_ms": 0, "preferred_side": "white"},
            ).json()
            client.post(f"/v1/mp/rooms/{room['room_code']}/join", headers=h2, json={})

            import pytest
            from starlette.websockets import WebSocketDisconnect

            with client.websocket_connect(f"/v1/mp/ws/{room['game_id']}?token=test-u1") as bad_ws:
                with pytest.raises(WebSocketDisconnect) as exc_info:
                    bad_ws.receive_json()
                assert exc_info.value.code == 4401

            with client.websocket_connect(f"/v1/mp/ws/{room['game_id']}") as ws1, \
                 client.websocket_connect(f"/v1/mp/ws/{room['game_id']}", headers=h2) as ws2:
                ws1.send_json({"type": "auth", "token": "test-u1"})
                _ = ws1.receive_json()
                _ = ws2.receive_json()
                # Extra auth frame after header auth must be ignored without an error frame
                ws2.send_json({"type": "auth", "token": "test-u2"})
                ws2.send_json({"type": "ping"})
                pong = ws2.receive_json()
                assert pong["type"] == "pong"

                # Resign at 0 moves -> finished, no Elo/win awarded
                ws1.send_json({"type": "resign"})
                _ = ws1.receive_json()
                _ = ws2.receive_json()

                lb_week = client.get("/v1/social/leaderboard?board=weekly_wins", headers=h2)
                assert lb_week.status_code == 200
                assert not any(e["user_id"] == "u2" and e["wins"] > 0 for e in lb_week.json()["entries"])

                # Rematch flow
                ws1.send_json({"type": "offer_rematch"})
                _ = ws1.receive_json()
                _ = ws2.receive_json()
                ws2.send_json({"type": "accept_rematch"})
                r1_msg = ws1.receive_json()
                if r1_msg.get("type") == "state":
                    r1_msg = ws1.receive_json()
                r2_msg = ws2.receive_json()
                if r2_msg.get("type") == "state":
                    r2_msg = ws2.receive_json()
                assert r1_msg["type"] == "rematch_started"
                assert r2_msg["type"] == "rematch_started"
                assert r1_msg["game"]["game_id"] != room["game_id"]
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_wave1_deep_audit_security_and_edge_regressions() -> None:
    import sqlite3
    from datetime import datetime, timedelta, timezone
    import chess
    from app.auth import AuthManager
    from app.db import Database
    from app.multiplayer import _resolve_move
    from app.sync_merge import merge_sync_state

    # 1) Legacy DB migration without has_puzzle_elo / has_xp columns succeeds
    fd, db_file = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    try:
        conn = sqlite3.connect(db_file)
        conn.executescript(
            """
            CREATE TABLE user_leaderboard_stats (
                user_id TEXT PRIMARY KEY,
                display_name TEXT NOT NULL DEFAULT '',
                puzzle_elo INTEGER NOT NULL DEFAULT 1200,
                xp INTEGER NOT NULL DEFAULT 0,
                puzzles_solved INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL DEFAULT 0
            );
            """
        )
        conn.commit()
        conn.close()
        _seed_test_db(db_file)
        db = Database(db_file, "http://127.0.0.1:9")

        # 2) AuthManager CIDR trusted proxy + CF-Connecting-IP gating
        cfg_no_cf = Settings(
            db_path=db_file,
            key_u1="test-u1",
            key_u2="test-u2",
            key_u3="",
            stockfish_path="nonexistent",
            max_concurrent_analyses=1,
            max_engine_queue=4,
            stockfish_hash_mb=16,
            rate_limit_rpm=200,
            syzygy_upstream_url="http://127.0.0.1:9",
            lichess_daily_url="http://127.0.0.1:9",
            max_body_bytes=1024 * 1024,
            trusted_proxies=("172.28.0.0/24",),
            trust_cloudflare_headers=False,
        )
        am = AuthManager(cfg_no_cf, db)
        assert am._is_trusted_proxy("172.28.0.1") is True
        assert am._is_trusted_proxy("172.29.0.1") is False

        class _Req:
            def __init__(self, host: str, headers: dict[str, str]):
                self.client = type("C", (), {"host": host})()
                self.headers = headers

        ip_extracted = am.extract_client_ip(
            _Req("172.28.0.1", {"CF-Connecting-IP": "1.2.3.4", "X-Forwarded-For": "5.6.7.8"})
        )
        assert ip_extracted == "5.6.7.8"

        # 3) Chess960 off-rank king move is NOT converted into castling
        b960 = chess.Board.from_chess960_pos(518)
        assert _resolve_move(b960, "e1c5") is None
        assert _resolve_move(b960, "e1h5") is None

        # 4) Partial sync omitting accent_theme/app_icon preserves existing server values
        t0 = datetime.now(timezone.utc) - timedelta(minutes=10)
        t1 = datetime.now(timezone.utc) - timedelta(minutes=5)
        _, merged_app, _ = merge_sync_state(
            t0.strftime("%Y-%m-%dT%H:%M:%SZ"),
            {"accent_theme": "emerald", "app_icon": "emerald"},
            t1.strftime("%Y-%m-%dT%H:%M:%SZ"),
            {"xp": 50},
        )
        assert merged_app["accent_theme"] == "emerald"
        assert merged_app["app_icon"] == "emerald"

        # 5) Recovery code does NOT mark email_verified=1, private room GET returns 403,
        #    invalid day_utc / seed / malformed sync return 422 (never 500)
        with TestClient(create_app(cfg_no_cf)) as client:
            reg = client.post(
                "/v1/auth/register",
                json={"email": "victim@example.com", "password": "Password123"},
            )
            assert reg.status_code == 201
            rec = client.post(
                "/v1/auth/recover",
                json={
                    "email": "victim@example.com",
                    "recovery_code": reg.json()["recovery_code"],
                    "new_password": "Password456",
                },
            )
            assert rec.status_code == 200
            c2 = db.connect()
            try:
                ev = c2.execute("SELECT email_verified FROM users WHERE email = 'victim@example.com'").fetchone()[0]
                assert int(ev) == 0
            finally:
                c2.close()

            h1 = {"X-ChessMind-Key": "test-u1"}
            h2 = {"X-ChessMind-Key": "test-u2"}
            room = client.post("/v1/mp/rooms", headers=h1, json={"time_control_ms": 180000, "increment_ms": 0}).json()
            assert client.get(f"/v1/mp/games/{room['game_id']}", headers=h2).status_code == 403
            assert client.get(f"/v1/mp/games/{room['game_id']}", headers=h1).status_code == 200

            assert client.get("/v1/daily/stats?day_utc=not-a-date", headers=h1).status_code == 422
            assert client.get("/v1/puzzles/query?seed=99999999999999999999", headers=h1).status_code == 422

            for bad_state in (
                {"xp": "not-an-int"},
                {"endgame_progress": {"k1": "bad"}},
                {"custom_repertoire_moves": {"k1": "bad"}},
            ):
                resp = client.post(
                    "/v1/sync",
                    headers=h1,
                    json={
                        "schema_version": 1,
                        "client_app": "flutter",
                        "device_id": "d1",
                        "platform": "web",
                        "client_updated_at": t1.strftime("%Y-%m-%dT%H:%M:%SZ"),
                        "state": bad_state,
                    },
                )
                assert resp.status_code == 422
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)


def test_delete_account_removes_user_sessions_and_data() -> None:
    client, db_file = _make_client()
    try:
        with client:
            g = client.post(
                "/v1/auth/guest",
                json={"device_id": "fl_delete_me", "device_secret": "d" * 64, "platform": "android"},
            )
            assert g.status_code == 200
            tok = g.json()["session_token"]
            uid = g.json()["user_id"]
            hdr = {"Authorization": f"Bearer {tok}"}
            assert client.get("/v1/auth/me", headers=hdr).status_code == 200

            d = client.delete("/v1/account", headers=hdr)
            assert d.status_code == 200
            assert d.json()["status"] == "deleted"
            # The session is gone with the account.
            assert client.get("/v1/auth/me", headers=hdr).status_code in (401, 403)

        conn = sqlite3.connect(db_file)
        try:
            for table in ("users", "auth_sessions", "sync_states", "user_leaderboard_stats"):
                n = conn.execute(f"SELECT COUNT(*) FROM {table} WHERE user_id = ?", (uid,)).fetchone()[0]
                assert n == 0, table
        finally:
            conn.close()
    finally:
        if os.path.exists(db_file):
            os.remove(db_file)
