"""Seed a local server DB with the puzzles bundled in the Flutter app.

A fresh personal server starts with an empty ``puzzles`` table, so
``/v1/puzzles/query`` returns nothing and the daily puzzle has no local
fallback. The app ships ~180k Lichess puzzles in
``chessmind/assets/data/chessmind_local.db.gz`` (same column layout), so this
copies them in. Safe to re-run: existing ids are skipped.

Usage (from server/):
    python scripts/import_local_content.py --dst data/chessmind.db
    python scripts/import_local_content.py --src ../chessmind/assets/data/chessmind_local.db.gz --dst data/chessmind.db
"""

from __future__ import annotations

import argparse
import gzip
import os
import shutil
import sqlite3
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER_DIR = os.path.dirname(HERE)
DEFAULT_SRC = os.path.join(SERVER_DIR, "..", "chessmind", "assets", "data", "chessmind_local.db.gz")


def _open_source(path: str) -> tuple[str, str | None]:
    """Returns (sqlite path, temp file to delete)."""
    if not path.endswith(".gz"):
        return path, None
    fd, tmp = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    with gzip.open(path, "rb") as src, open(tmp, "wb") as dst:
        shutil.copyfileobj(src, dst, length=1024 * 1024)
    return tmp, tmp


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=DEFAULT_SRC, help="app content DB (.db or .db.gz)")
    ap.add_argument("--dst", required=True, help="server SQLite DB (created if missing)")
    args = ap.parse_args(argv)

    if not os.path.isfile(args.src):
        print(f"source not found: {args.src}", file=sys.stderr)
        return 2
    os.makedirs(os.path.dirname(os.path.abspath(args.dst)) or ".", exist_ok=True)

    # Create/migrate the server schema exactly as the app server does.
    sys.path.insert(0, SERVER_DIR)
    from app.db import Database  # noqa: E402

    Database(args.dst, "https://lichess.org/api/puzzle/daily")

    src_path, tmp = _open_source(args.src)
    try:
        src = sqlite3.connect(f"file:{src_path}?mode=ro", uri=True)
        dst = sqlite3.connect(args.dst, timeout=30)
        try:
            before = dst.execute("SELECT COUNT(*) FROM puzzles").fetchone()[0]
            rows = src.execute("SELECT id, fen, rating, moves_uci, themes FROM puzzles")
            batch: list[tuple] = []
            for r in rows:
                batch.append((str(r[0]), str(r[1]), int(r[2]), str(r[3]), str(r[4] or ""), "lichess"))
                if len(batch) >= 5000:
                    dst.executemany("INSERT OR IGNORE INTO puzzles VALUES (?, ?, ?, ?, ?, ?)", batch)
                    batch.clear()
            if batch:
                dst.executemany("INSERT OR IGNORE INTO puzzles VALUES (?, ?, ?, ?, ?, ?)", batch)
            dst.execute("INSERT INTO puzzles_fts(puzzles_fts) VALUES('rebuild')")
            dst.commit()
            after = dst.execute("SELECT COUNT(*) FROM puzzles").fetchone()[0]
        finally:
            src.close()
            dst.close()
    finally:
        if tmp:
            os.remove(tmp)
    print(f"puzzles: {before} -> {after} (+{after - before})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
