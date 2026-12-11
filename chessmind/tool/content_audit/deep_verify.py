"""Deep re-check (20 s per position) of every goal flagged by
check_engine.py's `goals` stage, so a short search cannot cause a false
alarm. Run after check_engine.py goals.

Run:  venv/python tool/content_audit/deep_verify.py
Writes OUT/deep_goals.json.
"""
from __future__ import annotations

import json

from common import OUT, Engine, fmt_cp, write_json

DEEP_TIME = 20.0


def main():
    goals = json.loads((OUT / "engine_goals.json").read_text(encoding="utf-8"))
    flagged = [g for g in goals if g["problems"]]
    eng = Engine(workers=2, hash_mb=256)

    def run(g):
        r = eng.analyse(g["fen"], time=DEEP_TIME, multipv=1)[0]
        return dict(loc=g["loc"], fen=g["fen"], goal=g["goal"], target=g["target"], quick=g["eval"],
                    deep=fmt_cp(r["cp"]), cp=r["cp"], depth=r.get("depth"), pv=r["pv"][:10], problems=g["problems"])

    try:
        res = eng.map(run, flagged)
    finally:
        eng.close()
    write_json("deep_goals.json", res)
    for r in res:
        print(r["loc"][:70], r["goal"], r["target"], "quick", r["quick"], "deep", r["deep"], "d", r["depth"])


if __name__ == "__main__":
    main()
