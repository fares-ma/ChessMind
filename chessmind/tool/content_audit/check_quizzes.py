"""Check 4 (quizzes): recompute the answer of every quiz from the position
(rules, material, notation) or with Stockfish (good move? wins material?),
and compare with `correct_option_index`.

Run:  venv/python tool/content_audit/check_quizzes.py
Writes OUT/quiz_findings.json (one row per quiz with the computed answer,
evidence and a verdict: ok / mismatch / ambiguous / manual).
"""
from __future__ import annotations

import re
import sys
from collections import Counter

import chess

from common import (MATE_CP, Engine, board_from_fen, fmt_cp, iter_snippets, load_courses, material,
                    material_diff, pseudo_moves, write_json)

QUIZ_TIME = 1.5


def arrow_moves(sn, colors=None):
    out = []
    for a, c in (sn.get("arrows") or {}).items():
        if colors and c not in colors:
            continue
        try:
            out.append(chess.Move.from_uci(a))
        except ValueError:
            pass
    return out


def board_for_mover(b: chess.Board, mv: chess.Move):
    """Board with the side owning the moving piece to move (the data shows
    some 'indicated move' quizzes from the opponent's point of view)."""
    p = b.piece_at(mv.from_square)
    if p is None or p.color == b.turn:
        return b
    b2 = b.copy(stack=False)
    b2.turn = p.color
    b2.ep_square = None
    return b2 if b2.is_valid() else b


def possible(b: chess.Board, kind: str, mv: chess.Move) -> bool:
    bb = board_for_mover(b, mv)
    if kind == "standard" and bb.is_valid():
        if mv in bb.legal_moves:
            return True
        return any(m.from_square == mv.from_square and m.to_square == mv.to_square for m in bb.legal_moves)
    return any(m.from_square == mv.from_square and m.to_square == mv.to_square for m in pseudo_moves(bb))


def material_outcome(eng: Engine, b: chess.Board, mv: chess.Move):
    """Material swing (pawn units, mover's view) after mv and the engine's
    best play until the position is quiet (max 10 plies)."""
    mover = b.turn
    before = material(b, mover) - material(b, not mover)
    b2 = b.copy()
    b2.push(mv)
    if b2.is_game_over():
        return (material(b2, mover) - material(b2, not mover)) - before, [mv.uci()], None
    res = eng.analyse(b2.fen(), time=QUIZ_TIME)
    pv = [chess.Move.from_uci(u) for u in res[0]["pv"]] if res else []
    line = [mv.uci()]
    quiet = 0
    for m in pv[:10]:
        cap = b2.is_capture(m) or m.promotion
        b2.push(m)
        line.append(m.uci())
        quiet = 0 if cap else quiet + 1
        if quiet >= 2:
            break
    after = material(b2, mover) - material(b2, not mover)
    return after - before, line, -res[0]["cp"] if res else None


def move_quality(eng: Engine, b: chess.Board, mv: chess.Move):
    best = eng.analyse(b.fen(), time=QUIZ_TIME)[0]
    mine = eng.analyse(b.fen(), time=QUIZ_TIME, moves=[mv.uci()])[0]
    return best, mine


QUESTION_KINDS = [
    ("square", re.compile(r"name of the highlighted square", re.I)),
    ("notation", re.compile(r"How is it written", re.I)),
    ("castling_possible", re.compile(r"^Is castling possible", re.I)),
    ("possible", re.compile(r"(possible|legal\??$|Can you play|an option\?)", re.I)),
    ("material_diff", re.compile(r"material difference", re.I)),
    ("material_who", re.compile(r"Who has a material advantage", re.I)),
    ("insufficient", re.compile(r"insufficient material", re.I)),
    ("mate_status", re.compile(r"(mate, stalemate|position checkmate)", re.I)),
    ("count", re.compile(r"How many times", re.I)),
    ("engine_eval", re.compile(r"engine says|engine say", re.I)),
    ("material_win", re.compile(r"(win or lose|lose or win|winning material|win material|save your)", re.I)),
    ("good", re.compile(r"(good|recommended|reasonable|Should you|Which piece|best for capturing)", re.I)),
]


def classify(q: str) -> str:
    for k, rx in QUESTION_KINDS:
        if rx.search(q):
            return k
    return "manual"


def main():
    eng = Engine(workers=1, cache_name="engine_cache_quiz.json")
    rows = []
    try:
        for file, course in load_courses().items():
            for loc, sn, data, i in iter_snippets(course, file):
                q = sn.get("quiz")
                if not q:
                    continue
                question = sn.get("comment", "")
                if not question:
                    # untitled quiz: inherit the previous question text
                    for j in range(i - 1, -1, -1):
                        if data["snippets"][j].get("quiz") and data["snippets"][j].get("comment"):
                            question = data["snippets"][j]["comment"]
                            break
                opts, idx = q["options"], q["correct_option_index"]
                kind = classify(question)
                b, bkind = board_from_fen(sn["fen"])
                row = dict(loc=loc, question=question, options=opts, marked=opts[idx], kind=kind, fen=sn["fen"],
                           arrows=sn.get("arrows"), circles=sn.get("circles"))
                nxt = data["snippets"][i + 1] if i + 1 < len(data["snippets"]) else {}
                row["resolution"] = nxt.get("comment", "") if nxt.get("is_resolution") else ""
                computed, evidence, verdict = None, "", "manual"
                arrows = arrow_moves(sn)
                try:
                    if kind == "square":
                        sq = list((sn.get("circles") or {}).keys())
                        computed = sq[0] if len(sq) == 1 else None
                    elif kind == "notation":
                        greens = arrow_moves(sn, ("green", "g")) or arrows
                        mv = greens[0]
                        sans = [b.san(m) for m in b.legal_moves
                                if m.from_square == mv.from_square and m.to_square == mv.to_square]
                        hits = [o for o in opts if o in sans]
                        computed = hits[0] if len(hits) == 1 else None
                        evidence = f"legal SAN for {mv.uci()}: {sans}; options matching: {hits}"
                    elif kind == "castling_possible":
                        castles = [m for m in b.legal_moves if b.is_castling(m)]
                        if arrows:
                            ok = any(m.from_square == arrows[0].from_square and m.to_square in (arrows[0].to_square,)
                                     for m in castles) or any(b.is_castling(m) and m.from_square == arrows[0].from_square
                                                              and chess.square_file(m.to_square) in (
                                                                  (6,) if chess.square_file(arrows[0].to_square) >= 6
                                                                  else (2,)) for m in castles)
                        else:
                            ok = bool(castles)
                        computed = "Yes" if ok else "No"
                        evidence = f"legal castling moves: {[b.san(m) for m in castles]}"
                    elif kind == "possible":
                        ok = all(possible(b, bkind, m) for m in arrows) if arrows else None
                        computed = None if ok is None else ("Yes" if ok else "No")
                        evidence = f"arrows {[m.uci() for m in arrows]} on a {bkind} board"
                    elif kind in ("material_diff", "material_who"):
                        d = material_diff(b)
                        evidence = f"White {material(b, True)} - Black {material(b, False)} = {d:+d}"
                        if kind == "material_who":
                            computed = "White" if d > 0 else "Black" if d < 0 else "Neither"
                        else:
                            computed = "±0" if d == 0 else f"{d:+d}"
                    elif kind == "insufficient":
                        computed = "Yes" if b.is_insufficient_material() else "No"
                        evidence = f"python-chess is_insufficient_material={b.is_insufficient_material()}"
                    elif kind == "mate_status":
                        st = "Checkmate" if b.is_checkmate() else "Stalemate" if b.is_stalemate() else "Neither"
                        if "Mate" in opts:
                            st = "Mate" if st == "Checkmate" else st
                        if opts == ["No", "Yes"]:
                            st = "Yes" if b.is_checkmate() else "No"
                        computed = st
                        evidence = f"checkmate={b.is_checkmate()} stalemate={b.is_stalemate()}"
                    elif kind == "count":
                        knights = [s for s in b.pieces(chess.KNIGHT, b.turn)]
                        sq = knights[0] if len(knights) == 1 else None
                        if sq is not None:
                            att = len(b.attackers(not b.turn, sq))
                            dfn = len(b.attackers(b.turn, sq))
                            computed = str(dfn if "defended" in question else att)
                            evidence = f"knight on {chess.square_name(sq)}: attacked {att}x, defended {dfn}x"
                    elif kind in ("material_win", "good", "engine_eval"):
                        if kind == "engine_eval":
                            r = eng.analyse(b.fen(), time=3.0)[0]
                            cp = r["cp"] if b.turn else -r["cp"]
                            evidence = f"Stockfish: {fmt_cp(cp)} (White's view), best {r['move']}"
                            computed = None
                        else:
                            mv = arrows[0] if arrows else None
                            if mv is not None:
                                bb = board_for_mover(b, mv)
                                legal = [] if not bb.is_valid() else [m for m in bb.legal_moves if m.from_square == mv.from_square and m.to_square == mv.to_square]
                                if legal:
                                    mv = legal[0]
                                    best, mine = move_quality(eng, bb, mv)
                                    swing, line, _ = material_outcome(eng, bb, mv)
                                    loss = best["cp"] - mine["cp"]
                                    evidence = (f"{bb.san(mv)}: {fmt_cp(mine['cp'])} vs best {bb.san(chess.Move.from_uci(best['move']))} "
                                                f"{fmt_cp(best['cp'])} (loss {loss} cp); material after line {line}: {swing:+d}")
                                    row["loss_cp"] = loss
                                    row["swing"] = swing
                                    if kind == "material_win":
                                        if "Neither" in opts:
                                            computed = "Win" if swing >= 1 else "Lose" if swing <= -1 else "Neither"
                                        else:
                                            computed = "Yes" if swing >= 1 else "No"
                                        if "save" in question.lower():
                                            computed = "Yes" if swing >= 0 else "No"
                                    else:
                                        if opts == ["No", "Yes"]:
                                            if loss <= 50 or (mine["cp"] >= MATE_CP - 1000):
                                                computed = "Yes"
                                            elif loss >= 100:
                                                computed = "No"
                                            else:
                                                computed = None
                                                evidence += " [grey zone 50-100 cp]"
                except Exception as exc:  # noqa: BLE001
                    evidence = f"could not compute: {exc!r}"
                row["computed"] = computed
                row["evidence"] = evidence
                if computed is None:
                    verdict = "manual"
                elif computed == row["marked"]:
                    verdict = "ok"
                else:
                    verdict = "mismatch"
                row["verdict"] = verdict
                rows.append(row)
    finally:
        eng.close()
    write_json("quiz_findings.json", rows)
    print("quizzes:", len(rows), dict(Counter(r["verdict"] for r in rows)))
    print("by kind:", dict(Counter((r["kind"], r["verdict"]) for r in rows)))
    for r in rows:
        if r["verdict"] != "ok":
            print(f"- {r['verdict']} {r['loc']} | {r['question']} | marked={r['marked']} computed={r['computed']} | {r['evidence']}")


if __name__ == "__main__":
    sys.exit(main())
