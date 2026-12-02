"""Pure Python 3 stdlib SQLite/FTS5 DB Builder & Verifier for ChessMind.

Consumes JSONL.GZ outputs from etl_puzzles.py and etl_openings.py to build an
atomic, WAL-checkpointed, ANALYZE'd SQLite/FTS5 database matching
shared/contracts/BACKEND_API_CONTRACT.md and openapi.json.

Features:
- Atomic swap (*.db.tmp -> WAL build -> FTS5 rebuild -> wal_checkpoint(TRUNCATE) -> ANALYZE -> unlink WAL/SHM -> os.replace)
- Covering puzzle_themes table (WITHOUT ROWID) for <5ms Elo-range + theme queries
- Pre-sorted openings insertion (total_games DESC) for <5ms FTS5 ORDER BY rowid ASC queries
- Built-in --verify integrity & latency benchmark suite
- Optional --export-fixtures <dir> exporting OpenAPI-exact sample fixtures & verification summary
"""

from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime, timezone
import gzip
import json
import os
from pathlib import Path
import sqlite3
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from etl_puzzles import CANONICAL_THEMES_36  # noqa: E402
from etl_openings import BANDS  # noqa: E402


VALID_ELO_BANDS = frozenset({"all", *BANDS})
VALID_PUZZLE_SOURCES = frozenset({"lotus", "lichess", "curated"})
REQUIRED_TOP_MOVE_KEYS = frozenset({"uci", "san", "white_wins", "draws", "black_wins", "total_games", "avg_elo"})

SCHEMA_SQL = """
CREATE TABLE puzzles (
    id TEXT PRIMARY KEY,
    fen TEXT NOT NULL,
    rating INTEGER NOT NULL,
    moves_uci TEXT NOT NULL,
    themes TEXT NOT NULL,
    source TEXT NOT NULL
);
CREATE INDEX idx_puzzles_rating ON puzzles(rating);
CREATE INDEX idx_puzzles_source ON puzzles(source);

CREATE TABLE puzzle_themes (
    theme TEXT NOT NULL,
    rating INTEGER NOT NULL,
    puzzle_rowid INTEGER NOT NULL,
    PRIMARY KEY (theme, rating, puzzle_rowid)
) WITHOUT ROWID;

CREATE VIRTUAL TABLE puzzles_fts USING fts5(
    id,
    themes,
    source,
    content='puzzles',
    content_rowid='rowid',
    tokenize='unicode61 remove_diacritics 2'
);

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
CREATE INDEX idx_openings_fen_band ON openings(fen_key, elo_band);
CREATE INDEX idx_openings_moves_band ON openings(moves_uci, elo_band);
CREATE INDEX idx_openings_band_games ON openings(elo_band, total_games DESC);

CREATE VIRTUAL TABLE openings_fts USING fts5(
    eco,
    name_en,
    name_ar,
    search_aliases,
    content='openings',
    content_rowid='id',
    tokenize='unicode61 remove_diacritics 2'
);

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

CREATE TABLE etl_meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""


def build_sqlite_db(
    *,
    puzzles_gz: Path,
    openings_gz: Path,
    out_db: Path,
) -> dict[str, object]:
    t0 = time.monotonic()
    if not puzzles_gz.is_file():
        raise FileNotFoundError(f"Puzzles file not found: {puzzles_gz}")
    if not openings_gz.is_file():
        raise FileNotFoundError(f"Openings file not found: {openings_gz}")

    out_db.parent.mkdir(parents=True, exist_ok=True)
    tmp_db = out_db.with_name(out_db.name + ".tmp")
    for p in (tmp_db, Path(str(tmp_db) + "-wal"), Path(str(tmp_db) + "-shm")):
        if p.exists():
            p.unlink()

    conn = sqlite3.connect(str(tmp_db))
    puz_by_source: Counter[str] = Counter()
    op_by_band: Counter[str] = Counter()

    try:
        conn.execute("PRAGMA page_size=4096")
        conn.execute("PRAGMA journal_mode=WAL")
        conn.execute("PRAGMA synchronous=NORMAL")
        conn.execute("PRAGMA temp_store=MEMORY")
        conn.execute("PRAGMA cache_size=-65536")
        conn.executescript(SCHEMA_SQL)

        # 1. Insert puzzles in batches
        batch: list[tuple[str, str, int, str, str, str]] = []
        puz_count = 0
        with gzip.open(puzzles_gz, "rt", encoding="utf-8") as fh:
            for line in fh:
                if not line.strip():
                    continue
                rec = json.loads(line)
                src = str(rec["source"])
                puz_by_source[src] += 1
                batch.append(
                    (
                        str(rec["id"]),
                        str(rec["fen"]),
                        int(rec["rating"]),
                        " ".join(rec["moves_uci"]),
                        " ".join(rec["themes"]),
                        src,
                    )
                )
                puz_count += 1
                if len(batch) >= 20_000:
                    conn.executemany(
                        "INSERT INTO puzzles (id, fen, rating, moves_uci, themes, source) VALUES (?, ?, ?, ?, ?, ?)",
                        batch,
                    )
                    batch.clear()
        if batch:
            conn.executemany(
                "INSERT INTO puzzles (id, fen, rating, moves_uci, themes, source) VALUES (?, ?, ?, ?, ?, ?)",
                batch,
            )
            batch.clear()

        # Populate puzzle_themes covering index table
        theme_rows: list[tuple[str, int, int]] = []
        for rowid, rating, themes_str in conn.execute("SELECT rowid, rating, themes FROM puzzles"):
            for th in str(themes_str).split():
                theme_rows.append((th, int(rating), int(rowid)))
            if len(theme_rows) >= 50_000:
                conn.executemany(
                    "INSERT INTO puzzle_themes (theme, rating, puzzle_rowid) VALUES (?, ?, ?)",
                    theme_rows,
                )
                theme_rows.clear()
        if theme_rows:
            conn.executemany(
                "INSERT INTO puzzle_themes (theme, rating, puzzle_rowid) VALUES (?, ?, ?)",
                theme_rows,
            )
            theme_rows.clear()

        conn.execute("INSERT INTO puzzles_fts(puzzles_fts) VALUES ('rebuild')")
        print(f"[sqlite-builder] Puzzles inserted & indexed: {puz_count} ({time.monotonic() - t0:.1f}s)", flush=True)

        # 2. Insert openings (already sorted total_games DESC by etl_openings.py)
        op_batch: list[tuple[object, ...]] = []
        op_count = 0
        with gzip.open(openings_gz, "rt", encoding="utf-8") as fh:
            for line in fh:
                if not line.strip():
                    continue
                rec = json.loads(line)
                band = str(rec["elo_band"])
                op_by_band[band] += 1
                op_batch.append(
                    (
                        str(rec["fen"]),
                        str(rec["fen_key"]),
                        str(rec["eco"]),
                        str(rec["name_en"]),
                        str(rec["name_ar"]),
                        band,
                        int(rec["white_wins"]),
                        int(rec["draws"]),
                        int(rec["black_wins"]),
                        int(rec["total_games"]),
                        int(rec["avg_elo"]),
                        " ".join(rec["moves_uci"]),
                        json.dumps(rec["top_moves"], ensure_ascii=False, separators=(",", ":")),
                        str(rec.get("search_aliases", "")),
                    )
                )
                op_count += 1
                if len(op_batch) >= 20_000:
                    conn.executemany(
                        """
                        INSERT INTO openings (
                            fen, fen_key, eco, name_en, name_ar, elo_band,
                            white_wins, draws, black_wins, total_games, avg_elo,
                            moves_uci, top_moves_json, search_aliases
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        op_batch,
                    )
                    op_batch.clear()
        if op_batch:
            conn.executemany(
                """
                INSERT INTO openings (
                    fen, fen_key, eco, name_en, name_ar, elo_band,
                    white_wins, draws, black_wins, total_games, avg_elo,
                    moves_uci, top_moves_json, search_aliases
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                op_batch,
            )
            op_batch.clear()

        conn.execute("INSERT INTO openings_fts(openings_fts) VALUES ('rebuild')")
        print(f"[sqlite-builder] Openings inserted & indexed: {op_count} ({time.monotonic() - t0:.1f}s)", flush=True)

        # 3. Record metadata
        built_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        meta_rows = [
            ("schema_version", "1"),
            ("contract_version", "M1.1-frozen"),
            ("built_at_utc", built_at),
            ("puzzles_count", str(puz_count)),
            ("openings_count", str(op_count)),
            ("puzzles_by_source", json.dumps(dict(sorted(puz_by_source.items())), sort_keys=True)),
            ("openings_by_band", json.dumps(dict(sorted(op_by_band.items())), sort_keys=True)),
        ]
        conn.executemany("INSERT OR REPLACE INTO etl_meta (key, value) VALUES (?, ?)", meta_rows)
        conn.commit()
        conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        conn.execute("ANALYZE")
        conn.commit()
    finally:
        conn.close()

    for suffix in ("-wal", "-shm"):
        p = Path(str(tmp_db) + suffix)
        if p.exists():
            p.unlink()

    os.replace(tmp_db, out_db)
    return {
        "db_path": str(out_db),
        "db_bytes": out_db.stat().st_size,
        "puzzles_count": puz_count,
        "openings_count": op_count,
        "puzzles_by_source": dict(sorted(puz_by_source.items())),
        "openings_by_band": dict(sorted(op_by_band.items())),
        "build_seconds": round(time.monotonic() - t0, 2),
    }


def _row_to_puzzle_item(r: sqlite3.Row) -> dict[str, object]:
    return {
        "id": str(r["id"]),
        "fen": str(r["fen"]),
        "rating": int(r["rating"]),
        "moves_uci": str(r["moves_uci"]).split(),
        "themes": str(r["themes"]).split(),
        "source": str(r["source"]),
    }


def _row_to_opening_item(r: sqlite3.Row) -> dict[str, object]:
    moves_raw = str(r["moves_uci"]).strip()
    return {
        "fen": str(r["fen"]),
        "eco": str(r["eco"]),
        "name_en": str(r["name_en"]),
        "name_ar": str(r["name_ar"]),
        "elo_band": str(r["elo_band"]),
        "white_wins": int(r["white_wins"]),
        "draws": int(r["draws"]),
        "black_wins": int(r["black_wins"]),
        "total_games": int(r["total_games"]),
        "avg_elo": int(r["avg_elo"]),
        "moves_uci": moves_raw.split() if moves_raw else [],
        "top_moves": json.loads(str(r["top_moves_json"])),
    }


def verify_sqlite_db(
    db_path: Path,
    *,
    min_puzzles: int = 150_000,
    min_openings: int = 250_000,
    export_fixtures_dir: Path | None = None,
) -> dict[str, object]:
    if not db_path.is_file():
        raise FileNotFoundError(f"SQLite DB not found: {db_path}")

    conn = sqlite3.connect(str(db_path))
    conn.row_factory = sqlite3.Row
    try:
        tables = sorted(
            r[0]
            for r in conn.execute(
                "SELECT name FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%'"
            ).fetchall()
        )
        puzzles_count = int(conn.execute("SELECT COUNT(*) FROM puzzles").fetchone()[0])
        openings_count = int(conn.execute("SELECT COUNT(*) FROM openings").fetchone()[0])
        puzzle_themes_count = int(conn.execute("SELECT COUNT(*) FROM puzzle_themes").fetchone()[0])

        assert puzzles_count >= min_puzzles, f"Expected >= {min_puzzles} puzzles, got {puzzles_count}"
        assert openings_count >= min_openings, f"Expected >= {min_openings} openings, got {openings_count}"

        # Source & band breakdowns
        puzzles_by_source = {
            str(r[0]): int(r[1])
            for r in conn.execute("SELECT source, COUNT(*) FROM puzzles GROUP BY source ORDER BY source").fetchall()
        }
        assert set(puzzles_by_source.keys()).issubset(VALID_PUZZLE_SOURCES), f"Invalid sources: {puzzles_by_source}"
        assert puzzles_by_source.get("lotus", 0) > 0, "Expected lotus puzzles"
        assert puzzles_by_source.get("lichess", 0) > 0, "Expected lichess puzzles"

        openings_by_band = {
            str(r[0]): int(r[1])
            for r in conn.execute("SELECT elo_band, COUNT(*) FROM openings GROUP BY elo_band ORDER BY elo_band").fetchall()
        }
        assert set(openings_by_band.keys()) == VALID_ELO_BANDS, f"Missing/extra Elo bands: {openings_by_band}"

        # Puzzle data invariants
        bad_rating = int(conn.execute("SELECT COUNT(*) FROM puzzles WHERE rating < 200 OR rating > 3200").fetchone()[0])
        assert bad_rating == 0, f"Found {bad_rating} puzzles outside rating [200, 3200]"

        bad_moves = 0
        bad_themes = 0
        empty_themes = 0
        distinct_themes: set[str] = set()
        for moves_str, themes_str in conn.execute("SELECT moves_uci, themes FROM puzzles"):
            if len(str(moves_str).split()) < 2:
                bad_moves += 1
            ths = str(themes_str).split()
            if not ths:
                empty_themes += 1
            for t in ths:
                distinct_themes.add(t)
                if t not in CANONICAL_THEMES_36:
                    bad_themes += 1
        assert bad_moves == 0, f"Found {bad_moves} puzzles with < 2 moves"
        assert empty_themes == 0, f"Found {empty_themes} puzzles with 0 themes"
        assert bad_themes == 0, f"Found {bad_themes} non-canonical theme tokens"

        # Opening data invariants
        bad_totals = int(
            conn.execute(
                "SELECT COUNT(*) FROM openings WHERE total_games != (white_wins + draws + black_wins) OR total_games <= 0"
            ).fetchone()[0]
        )
        assert bad_totals == 0, f"Found {bad_totals} openings with invalid total_games sum"

        bad_names = int(
            conn.execute(
                "SELECT COUNT(*) FROM openings WHERE TRIM(name_en) = '' OR TRIM(name_ar) = ''"
            ).fetchone()[0]
        )
        assert bad_names == 0, f"Found {bad_names} openings with empty name_en/name_ar"

        # Verify top_moves_json structure across a broad sample + extremes
        bad_top_moves = 0
        for (tm_json,) in conn.execute("SELECT top_moves_json FROM openings LIMIT 5000"):
            arr = json.loads(str(tm_json))
            if not isinstance(arr, list) or not arr:
                bad_top_moves += 1
                continue
            for mv in arr:
                if set(mv.keys()) != REQUIRED_TOP_MOVE_KEYS:
                    bad_top_moves += 1
                    break
                if mv["total_games"] != mv["white_wins"] + mv["draws"] + mv["black_wins"]:
                    bad_top_moves += 1
                    break
        assert bad_top_moves == 0, f"Found {bad_top_moves} invalid top_moves_json entries"

        # Timed live query benchmarks
        latencies_ms: dict[str, float] = {}

        t1 = time.perf_counter()
        fts_fork_rows = conn.execute(
            """
            SELECT p.id, p.fen, p.rating, p.moves_uci, p.themes, p.source
            FROM puzzles p
            JOIN puzzles_fts f ON f.rowid = p.rowid
            WHERE puzzles_fts MATCH '"fork"*' AND p.rating BETWEEN 1000 AND 1600
            LIMIT 20
            """
        ).fetchall()
        latencies_ms["puzzles_fts_fork_1000_1600_ms"] = round((time.perf_counter() - t1) * 1000.0, 3)
        assert len(fts_fork_rows) > 0, "puzzles_fts fork query returned 0 rows"

        t2 = time.perf_counter()
        pt_rows = conn.execute(
            """
            SELECT p.id, p.fen, p.rating, p.moves_uci, p.themes, p.source
            FROM puzzle_themes pt
            JOIN puzzles p ON p.rowid = pt.puzzle_rowid
            WHERE pt.theme = 'discovered_attack' AND pt.rating BETWEEN 1000 AND 1800
            LIMIT 20
            """
        ).fetchall()
        latencies_ms["puzzle_themes_discovered_attack_ms"] = round((time.perf_counter() - t2) * 1000.0, 3)
        assert len(pt_rows) > 0, "puzzle_themes discovered_attack query returned 0 rows"

        t3 = time.perf_counter()
        op_fen_rows = conn.execute(
            """
            SELECT fen, eco, name_en, name_ar, elo_band, white_wins, draws, black_wins,
                   total_games, avg_elo, moves_uci, top_moves_json
            FROM openings
            WHERE fen_key = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3' AND elo_band = 'all'
            LIMIT 1
            """
        ).fetchall()
        latencies_ms["openings_fen_key_lookup_ms"] = round((time.perf_counter() - t3) * 1000.0, 3)
        assert len(op_fen_rows) == 1, "1.e4 fen_key lookup failed"

        t4 = time.perf_counter()
        op_sicilian_en = conn.execute(
            """
            SELECT o.fen, o.eco, o.name_en, o.name_ar, o.elo_band, o.white_wins, o.draws, o.black_wins,
                   o.total_games, o.avg_elo, o.moves_uci, o.top_moves_json
            FROM openings_fts f
            JOIN openings o ON o.id = f.rowid
            WHERE openings_fts MATCH '"sicilian"*' AND o.elo_band = '1400_1900'
            ORDER BY f.rowid ASC
            LIMIT 25
            """
        ).fetchall()
        latencies_ms["openings_fts_sicilian_en_ms"] = round((time.perf_counter() - t4) * 1000.0, 3)
        assert len(op_sicilian_en) > 0, "openings_fts Sicilian EN query returned 0 rows"

        t5 = time.perf_counter()
        op_sicilian_ar = conn.execute(
            """
            SELECT o.fen, o.eco, o.name_en, o.name_ar, o.elo_band, o.white_wins, o.draws, o.black_wins,
                   o.total_games, o.avg_elo, o.moves_uci, o.top_moves_json
            FROM openings_fts f
            JOIN openings o ON o.id = f.rowid
            WHERE openings_fts MATCH '"صقلي"*' AND o.elo_band = 'all'
            ORDER BY f.rowid ASC
            LIMIT 25
            """
        ).fetchall()
        latencies_ms["openings_fts_sicilian_ar_ms"] = round((time.perf_counter() - t5) * 1000.0, 3)
        assert len(op_sicilian_ar) > 0, "openings_fts Arabic صقلي query returned 0 rows"

        t6 = time.perf_counter()
        op_b20 = conn.execute(
            """
            SELECT o.fen, o.eco, o.name_en, o.name_ar, o.elo_band, o.white_wins, o.draws, o.black_wins,
                   o.total_games, o.avg_elo, o.moves_uci, o.top_moves_json
            FROM openings_fts f
            JOIN openings o ON o.id = f.rowid
            WHERE openings_fts MATCH '"B20"*' AND o.elo_band = 'all'
            ORDER BY f.rowid ASC
            LIMIT 25
            """
        ).fetchall()
        latencies_ms["openings_fts_eco_b20_ms"] = round((time.perf_counter() - t6) * 1000.0, 3)
        assert len(op_b20) > 0, "openings_fts ECO B20 query returned 0 rows"

        meta_dict = {
            str(r[0]): str(r[1]) for r in conn.execute("SELECT key, value FROM etl_meta").fetchall()
        }

        summary: dict[str, object] = {
            "schema_version": 1,
            "verified_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "db_bytes": db_path.stat().st_size,
            "tables": tables,
            "puzzles_count": puzzles_count,
            "puzzle_themes_rows": puzzle_themes_count,
            "distinct_canonical_themes": len(distinct_themes),
            "canonical_themes_present": sorted(distinct_themes),
            "puzzles_by_source": puzzles_by_source,
            "openings_count": openings_count,
            "openings_by_elo_band": openings_by_band,
            "query_latencies_ms": latencies_ms,
            "invariants_passed": {
                "puzzles_ge_150k": puzzles_count >= 150_000,
                "openings_ge_250k": openings_count >= 250_000,
                "zero_non_canonical_themes": bad_themes == 0 and empty_themes == 0,
                "zero_short_moves": bad_moves == 0,
                "zero_out_of_range_ratings": bad_rating == 0,
                "zero_bad_opening_totals": bad_totals == 0,
                "zero_empty_opening_names": bad_names == 0,
                "zero_bad_top_moves": bad_top_moves == 0,
            },
            "etl_meta": meta_dict,
        }

        if export_fixtures_dir is not None:
            export_fixtures_dir.mkdir(parents=True, exist_ok=True)
            _export_fixtures(conn, export_fixtures_dir, summary)

        return summary
    finally:
        conn.close()


def _export_fixtures(
    conn: sqlite3.Connection,
    out_dir: Path,
    summary: dict[str, object],
) -> None:
    # 1. puzzles_sample.json (real rows from lotus & lichess across key canonical themes)
    lotus_rows = conn.execute(
        """
        SELECT id, fen, rating, moves_uci, themes, source
        FROM puzzles
        WHERE source = 'lotus' AND themes LIKE '%discovered_attack%'
        ORDER BY rating ASC, id ASC
        LIMIT 3
        """
    ).fetchall()
    lotus_more = conn.execute(
        """
        SELECT id, fen, rating, moves_uci, themes, source
        FROM puzzles
        WHERE source = 'lotus' AND (themes LIKE '%x_ray_attack%' OR themes LIKE '%mate%')
        ORDER BY rating ASC, id ASC
        LIMIT 3
        """
    ).fetchall()
    lichess_rows = conn.execute(
        """
        SELECT id, fen, rating, moves_uci, themes, source
        FROM puzzles
        WHERE source = 'lichess' AND (themes LIKE '%back_rank_mate%' OR themes LIKE '%mate_in1%' OR themes LIKE '%fork%')
        ORDER BY rating ASC, id ASC
        LIMIT 4
        """
    ).fetchall()
    sample_items = [_row_to_puzzle_item(r) for r in [*lotus_rows, *lotus_more, *lichess_rows]]
    daily_row = conn.execute(
        """
        SELECT id, fen, rating, moves_uci, themes, source
        FROM puzzles
        WHERE source = 'lichess' AND rating BETWEEN 1300 AND 1700
        ORDER BY id ASC
        LIMIT 1
        """
    ).fetchone()
    assert daily_row is not None
    puzzles_fixture = {
        "puzzle_query_response": {
            "total": int(summary["puzzles_count"]),  # type: ignore[arg-type]
            "limit": len(sample_items),
            "offset": 0,
            "items": sample_items,
        },
        "daily_puzzle_response": {
            "date_utc": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
            "puzzle": _row_to_puzzle_item(daily_row),
            "source": "local_fallback",
        },
    }
    (out_dir / "puzzles_sample.json").write_text(
        json.dumps(puzzles_fixture, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    # 2. openings_sample.json (OpeningSearchResponse across all 4 elo_band values)
    opening_items: list[dict[str, object]] = []
    # Pick startpos + Sicilian Defense (1.e4 c5) + Ruy Lopez + Queen's Gambit across all 4 bands
    target_fens = [
        "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -",
        "rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq c6",
        "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq -",
        "rnbqkbnr/ppp1pppp/8/3p4/2PP4/8/PP2PPPP/RNBQKBNR b KQkq c3",
    ]
    for fk in target_fens:
        for band in ("all", "under1400", "1400_1900", "1900_plus"):
            r = conn.execute(
                """
                SELECT fen, eco, name_en, name_ar, elo_band, white_wins, draws, black_wins,
                       total_games, avg_elo, moves_uci, top_moves_json
                FROM openings
                WHERE fen_key = ? AND elo_band = ?
                LIMIT 1
                """,
                (fk, band),
            ).fetchone()
            if r is not None:
                opening_items.append(_row_to_opening_item(r))

    openings_fixture = {
        "total": int(summary["openings_count"]),  # type: ignore[arg-type]
        "limit": len(opening_items),
        "offset": 0,
        "items": opening_items,
    }
    (out_dir / "openings_sample.json").write_text(
        json.dumps(openings_fixture, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    # 3. db_verification_summary.json
    (out_dir / "db_verification_summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Build & verify ChessMind SQLite/FTS5 database")
    parser.add_argument("--puzzles", type=Path, required=True, help="Path to puzzles.jsonl.gz")
    parser.add_argument("--openings", type=Path, required=True, help="Path to openings.jsonl.gz")
    parser.add_argument("--out", type=Path, required=True, help="Output SQLite DB path")
    parser.add_argument("--verify", action="store_true", help="Run post-build schema, invariant & FTS5 verification")
    parser.add_argument("--min-puzzles", type=int, default=150_000)
    parser.add_argument("--min-openings", type=int, default=250_000)
    parser.add_argument("--export-fixtures", type=Path, default=None, help="Directory to export sample fixtures")
    args = parser.parse_args()

    build_res = build_sqlite_db(puzzles_gz=args.puzzles, openings_gz=args.openings, out_db=args.out)
    result: dict[str, object] = {"build": build_res}
    if args.verify or args.export_fixtures is not None:
        verify_res = verify_sqlite_db(
            args.out,
            min_puzzles=args.min_puzzles,
            min_openings=args.min_openings,
            export_fixtures_dir=args.export_fixtures,
        )
        result["verify"] = verify_res
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
