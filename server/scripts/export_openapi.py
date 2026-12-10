#!/usr/bin/env python3
"""Exports the live FastAPI OpenAPI 3.1 schema to shared/contracts/openapi.json."""

from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path

SERVER_ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = SERVER_ROOT.parent
if str(SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(SERVER_ROOT))


def main() -> int:
    tmp_db_path: str | None = None
    if not os.environ.get("CHESSMIND_DB_PATH"):
        fd, tmp_db_path = tempfile.mkstemp(suffix=".db")
        os.close(fd)
        os.environ["CHESSMIND_DB_PATH"] = tmp_db_path

    try:
        from app.main import create_app

        app = create_app()
        schema = app.openapi()
        out_path = REPO_ROOT / "shared" / "contracts" / "openapi.json"
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(
            json.dumps(schema, indent=2, sort_keys=True, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        print(f"Exported OpenAPI schema ({len(schema.get('paths', {}))} paths) -> {out_path}")
        return 0
    finally:
        if tmp_db_path and os.path.exists(tmp_db_path):
            try:
                os.remove(tmp_db_path)
            except OSError:
                pass


if __name__ == "__main__":
    raise SystemExit(main())
