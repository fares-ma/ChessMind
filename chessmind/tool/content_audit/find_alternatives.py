"""Finds every move that is as good as the accepted answer of a
`key_position` (owner decision: a correct move must never be rejected).

Equally good = the same mate distance or faster when the answer mates, else
within 30 cp of the best accepted answer with the same result class
(win / draw / loss). Each candidate from an all-moves multipv search is
re-checked with a restricted search; both must agree.

Needs OUT/engine_answers.json (check_engine.py answers).
Run:  venv/python tool/content_audit/find_alternatives.py
Writes tool/content_audit/fixes_alternatives.json (read by apply_fixes.py).
"""
from __future__ import annotations

import json
from pathlib import Path

import chess

from check_engine import MARGIN, is_mate_win, outcome
from common import OUT, Engine, fmt_cp, write_json

MULTI_TIME = 4.0
CHECK_TIME = 2.0
DEST = Path(__file__).with_name("fixes_alternatives.json")


def good_enough(ref: int, cp: int) -> bool:
    if is_mate_win(ref):
        return is_mate_win(cp) and cp >= ref
    return cp >= ref - MARGIN and outcome(cp) == outcome(ref)


def main():
    answers = json.loads((OUT / "engine_answers.json").read_text(encoding="utf-8"))
    jobs = [a for a in answers if a["type"] == "key_position" and a["alternatives"]]
    eng = Engine(workers=4, cache_name="engine_cache_alts.json")

    def run(a):
        fen = a["fen"]
        b = chess.Board(fen)
        claimed = {}
        for u in a["claimed"]:
            claimed[u] = eng.analyse(fen, time=CHECK_TIME, moves=[u])[0]["cp"]
        multi = eng.analyse(fen, time=MULTI_TIME, multipv=b.legal_moves.count())
        for r in multi:
            if r["move"] in claimed:
                claimed[r["move"]] = max(claimed[r["move"]], r["cp"])
        ref = max(claimed.values())
        accepted = []
        for r in multi:
            u = r["move"]
            if u in claimed or not good_enough(ref, r["cp"]):
                continue
            cp2 = eng.analyse(fen, time=CHECK_TIME, moves=[u])[0]["cp"]
            if good_enough(ref, cp2):
                accepted.append(dict(move=u, san=b.san(chess.Move.from_uci(u)), eval=fmt_cp(min(r["cp"], cp2))))
        return dict(loc=a["loc"], fen=fen, claimed={u: fmt_cp(c) for u, c in claimed.items()},
                    reference=fmt_cp(ref), add=accepted)

    try:
        res = eng.map(run, jobs)
    finally:
        eng.close()
    res = [r for r in res if r["add"]]
    DEST.write_text(json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")
    write_json("alternatives.json", res)
    print(f"{len(res)} key positions get {sum(len(r['add']) for r in res)} extra accepted moves -> {DEST}")


if __name__ == "__main__":
    main()
