"""Check 3 (claims in comments): finds checkable statements in lesson /
puzzle comments and tests them against the position and Stockfish.

Claim families (English text; the Arabic is a translation of it):
  stalemate   "this position is (a) stalemate", "resulting in a draw" ...
  checkmate   "this position is (check)mate", "this is also a mate" ...
  mate_in     "mate in one / two / N"                       (engine)
  draw        "is a draw", "holds the draw", "drawn"        (engine, |eval| < 1.0)
  winning     "winning", "wins", "is lost", "win for Black" (engine sign)
  material    "+N" material advantage, "N-point advantage"  (piece count)
  engine_num  "the engine says +1.17"                       (engine)
  insufficient "draw ... insufficient material"             (rules)

Needs OUT/engine_lessons.json and OUT/engine_puzzles.json (check_engine.py).
Run:  venv/python tool/content_audit/check_claims.py
Writes OUT/claim_findings.json; rows with verdict != ok need a human look.
"""
from __future__ import annotations

import json
import re
import sys
from collections import Counter

import chess

from common import OUT, Engine, board_from_fen, fmt_cp, iter_snippets, load_courses, material_diff, write_json

WORDS = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5}

RX = dict(
    stalemate=re.compile(r"\b(is (also )?(a )?stalemate|stalemate\b.*\bdraw|draw by stalemate|is stalemated|"
                         r"no legal moves.*not in check|not (in )?check(ed)?.*(cannot|no) move|cannot move but is not)", re.I),
    checkmate=re.compile(r"\b(is (also )?(a )?(check)?mate\b|this is (check)?mate|delivers? (check)?mate|is checkmated|"
                         r"resulting in checkmate|that's (check)?mate)", re.I),
    mate_in=re.compile(r"\bmate in (one|two|three|four|five|\d+)\b", re.I),
    draw=re.compile(r"\b(is a draw|holds? the draw|hold a draw|drawn|draw is|leads? to a draw|results? in a draw|"
                    r"ends? in a draw|resulting in a draw|a draw\b)", re.I),
    winning=re.compile(r"\b(is winning|are winning|winning position|is lost|wins? the game|win for (white|black)|"
                       r"will win|is won|decisive)\b", re.I),
    material=re.compile(r"(material advantage is ([+-]\d)|(\d)-point (material )?advantage|up a (queen|rook|bishop|knight|pawn))", re.I),
    engine_num=re.compile(r"engine (says|shows)? ?([+-]?\d+\.\d\d|#-?\d+)", re.I),
)


def main():
    lessons = {r["loc"]: r for r in json.loads((OUT / "engine_lessons.json").read_text(encoding="utf-8"))}
    eng = Engine(workers=1, cache_name="engine_cache_claims.json")
    rows = []
    try:
        for file, course in load_courses().items():
            for loc, sn, data, i in iter_snippets(course, file):
                c = sn.get("comment", "")
                if not c:
                    continue
                b, kind = board_from_fen(sn["fen"])
                if b is None:
                    continue
                for fam, rx in RX.items():
                    m = rx.search(c)
                    if not m:
                        continue
                    row = dict(loc=loc, family=fam, comment=c, fen=sn["fen"], type=sn.get("type"),
                               next_comment=(data["snippets"][i + 1].get("comment", "") if i + 1 < len(data["snippets"]) else ""))
                    ev = lessons.get(loc)
                    verdict, evidence = "manual", ""
                    if fam == "stalemate":
                        st = b.is_stalemate() if kind == "standard" else None
                        # also the other side to move (diagrams often keep the mover's turn)
                        b2 = b.copy(stack=False)
                        b2.turn = not b2.turn
                        st2 = b2.is_stalemate() if b2.is_valid() else None
                        evidence = f"stalemate(side to move)={st} stalemate(other side)={st2}"
                        verdict = "ok" if (st or st2) else "check"
                    elif fam == "checkmate":
                        cm = b.is_checkmate() if kind == "standard" else None
                        b2 = b.copy(stack=False)
                        b2.turn = not b2.turn
                        cm2 = b2.is_checkmate() if b2.is_valid() else None
                        evidence = f"checkmate(side to move)={cm} checkmate(other side)={cm2}"
                        verdict = "ok" if (cm or cm2) else "check"
                    elif fam == "mate_in" and kind == "standard":
                        n = m.group(1).lower()
                        n = WORDS.get(n, int(n) if n.isdigit() else None)
                        r = eng.analyse(sn["fen"], time=2.0)[0]
                        evidence = f"Stockfish {fmt_cp(r['cp'])} best {r['move']}"
                        got = fmt_cp(r["cp"])
                        verdict = "ok" if got == f"#{n}" else "check"
                    elif fam in ("draw", "winning", "engine_num") and kind == "standard" and not b.is_game_over():
                        r = eng.analyse(sn["fen"], time=2.0)[0]
                        white_cp = r["cp"] if b.turn else -r["cp"]
                        evidence = f"Stockfish {fmt_cp(white_cp)} (White's view), side to move {'w' if b.turn else 'b'}, best {r['move']}"
                        row["white_cp"] = white_cp
                        if fam == "draw":
                            verdict = "ok" if abs(white_cp) < 100 else "check"
                        elif fam == "engine_num":
                            claimed = m.group(2)
                            row["claimed"] = claimed
                            verdict = "check"
                        else:
                            verdict = "check"  # sign depends on who the sentence talks about: human review
                    elif fam == "material":
                        d = material_diff(b)
                        evidence = f"material White-Black = {d:+d}"
                        verdict = "check"
                    elif kind != "standard":
                        evidence = f"tutorial diagram ({kind})"
                        verdict = "n/a"
                    row.update(verdict=verdict, evidence=evidence)
                    rows.append(row)
    finally:
        eng.close()
    write_json("claim_findings.json", rows)
    print("claims:", len(rows), dict(Counter((r["family"], r["verdict"]) for r in rows)))


if __name__ == "__main__":
    sys.exit(main())
