"""Check 2b (demonstrated lines): consecutive lesson snippets often replay a
line move by move. Reconstruct each demonstrated move (the one legal move
that turns snippet i's board into snippet i+1's) and flag moves that change
the result (win -> draw, draw -> loss) per Stockfish. Flags are re-checked
at 10 s per position before they are reported.

Run:  venv/python tool/content_audit/check_lines.py
Writes OUT/line_findings.json.
"""
from __future__ import annotations

import chess

from common import OUT, Engine, board_from_fen, fmt_cp, iter_snippets, load_courses, write_json

DEEP = 10.0


def outcome(cp):
    return "win" if cp >= 200 else "loss" if cp <= -200 else "draw"


def main():
    cands = []
    total = 0
    for file, course in load_courses().items():
        prev = None
        for loc, sn, data, i in iter_snippets(course, file):
            b, kind = board_from_fen(sn["fen"])
            if i == 0:
                prev = None
            if prev is not None and kind == "standard":
                pb, ploc, pcomment = prev
                found = None
                for m in pb.legal_moves:
                    pb.push(m)
                    same = pb.board_fen() == b.board_fen() and pb.turn == b.turn
                    pb.pop()
                    if same:
                        found = m
                        break
                if found is not None:
                    total += 1
                    cands.append(dict(loc=ploc, fen=pb.fen(), move=found.uci(), san=pb.san(found),
                                      mover="White" if pb.turn else "Black", comment=pcomment,
                                      next_loc=loc, next_comment=sn.get("comment", "")))
            prev = (b.copy(), loc, sn.get("comment", "")) if kind == "standard" and not b.is_game_over() else None
    eng = Engine(workers=2, cache_name="engine_cache_lines.json")

    def run(c):
        best = eng.analyse(c["fen"], time=1.0)[0]
        mine = eng.analyse(c["fen"], time=1.0, moves=[c["move"]])[0]
        c.update(best=best["move"], best_cp=best["cp"], cp=mine["cp"])
        if best["move"] != c["move"] and outcome(best["cp"]) != outcome(mine["cp"]):
            best = eng.analyse(c["fen"], time=DEEP)[0]
            mine = eng.analyse(c["fen"], time=DEEP, moves=[c["move"]])[0]
            c.update(best=best["move"], best_cp=best["cp"], cp=mine["cp"], deep=True)
        c["best_eval"], c["eval"] = fmt_cp(c["best_cp"]), fmt_cp(c["cp"])
        b = chess.Board(c["fen"])
        c["best_san"] = b.san(chess.Move.from_uci(c["best"]))
        c["flag"] = c["best"] != c["move"] and outcome(c["best_cp"]) != outcome(c["cp"])
        return c

    try:
        res = eng.map(run, cands)
    finally:
        eng.close()
    write_json("line_findings.json", res)
    flagged = [r for r in res if r["flag"]]
    print(f"demonstrated moves: {len(res)}, result-changing: {len(flagged)}")
    for r in flagged:
        print(f"- {r['loc'][13:95]} {r['mover']} {r['san']} {r['eval']} (best {r['best_san']} {r['best_eval']}) "
              f"| {r['comment'][:70]} -> {r['next_comment'][:70]}")


if __name__ == "__main__":
    main()
