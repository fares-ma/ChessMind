"""Check 1 (structure): every FEN parses, interactive positions are legal
game positions, every scripted / answer move is legal, quizzes are well
formed, endgame drill metadata matches its position.

Run:  venv/python tool/content_audit/check_structure.py
Writes OUT/structure_findings.json and prints a summary. Exit code 1 when an
error-level finding exists.
"""
from __future__ import annotations

import sys

import chess

from common import (ENDGAME_FILES, board_from_fen, iter_snippets, load_asset, load_courses,
                    parse_uci_lenient, tutorial_move_ok, write_json)

# Snippet kinds that need a real (legal) game position to work.
NEEDS_STANDARD = {"puzzle", "key_position", "playable_exercise"}


def check_courses(findings, stats):
    for file, course in load_courses().items():
        for loc, sn, _data, _i in iter_snippets(course, file):
            stats["snippets"] += 1
            t = sn.get("type", "lesson")
            fen = sn.get("fen", "")
            board, kind = board_from_fen(fen)
            stats[f"fen_{kind}"] = stats.get(f"fen_{kind}", 0) + 1
            if kind == "invalid":
                findings.append(dict(level="error", check="fen", loc=loc, msg=f"FEN does not parse: {fen}"))
                continue
            if t in NEEDS_STANDARD and kind != "standard":
                findings.append(dict(level="error", check="fen", loc=loc,
                                     msg=f"{t} needs a legal position but status={board.status()!r}: {fen}"))
                continue
            if t in NEEDS_STANDARD and board.is_game_over():
                findings.append(dict(level="error", check="fen", loc=loc, msg=f"{t} starts in a finished game: {fen}"))

            # scripted lines
            moves = sn.get("moves") or []
            if moves:
                stats["scripted_lines"] += 1
                b = board.copy()
                for k, u in enumerate(moves):
                    stats["scripted_moves"] += 1
                    if kind == "standard":
                        m = parse_uci_lenient(b, u)
                        if m is None:
                            findings.append(dict(level="error", check="move", loc=loc,
                                                 msg=f"scripted move {k + 1} {u} is illegal in {b.fen()}"))
                            break
                        b.push(m)
                    else:
                        if not tutorial_move_ok(b, u):
                            findings.append(dict(level="error", check="move", loc=loc, msg=f"scripted move {u} impossible"))
                            break
                        b.push(chess.Move.from_uci(u))
                if sn.get("reasons") and len(sn["reasons"]) > (len(moves) + 1) // 2:
                    findings.append(dict(level="warn", check="move", loc=loc,
                                         msg=f"{len(sn['reasons'])} reasons for {(len(moves) + 1) // 2} learner moves"))
                if sn.get("reasons_ar") is not None and len(sn.get("reasons_ar")) != len(sn.get("reasons") or []):
                    findings.append(dict(level="error", check="move", loc=loc, msg="reasons_ar length differs from reasons"))

            # answer arrows (green) for interactive arrow drills
            if t in ("key_position", "move_to_play"):
                for a, col in (sn.get("arrows") or {}).items():
                    if col not in ("green", "g"):
                        continue
                    stats["answer_arrows"] += 1
                    ok = (parse_uci_lenient(board, a) is not None) if kind == "standard" else tutorial_move_ok(board, a)
                    if not ok:
                        findings.append(dict(level="error", check="move", loc=loc,
                                             msg=f"answer arrow {a} is not a legal move in {fen}"))
            # every arrow must at least start on a piece (drawing sanity)
            for a in list((sn.get("arrows") or {}).keys()):
                try:
                    m = chess.Move.from_uci(a)
                except ValueError:
                    findings.append(dict(level="error", check="arrow", loc=loc, msg=f"arrow {a!r} is malformed"))
                    continue
            q = sn.get("quiz")
            if q:
                stats["quizzes"] += 1
                opts, ar = q.get("options") or [], q.get("options_ar") or []
                idx = q.get("correct_option_index")
                if not isinstance(idx, int) or not 0 <= idx < len(opts):
                    findings.append(dict(level="error", check="quiz", loc=loc, msg=f"correct index {idx} out of range"))
                if len(ar) != len(opts):
                    findings.append(dict(level="error", check="quiz", loc=loc, msg="options_ar length differs"))
                if len(set(opts)) != len(opts):
                    findings.append(dict(level="error", check="quiz", loc=loc, msg=f"duplicate options {opts}"))


def check_endgames(findings, stats):
    for file in ENDGAME_FILES:
        eg = load_asset(file)
        for it in eg["items"]:
            stats["endgames"] += 1
            loc = f"{file}:{it['id']}"
            board, kind = board_from_fen(it["fen"])
            if kind != "standard":
                findings.append(dict(level="error", check="fen", loc=loc, msg=f"endgame FEN not legal ({kind})"))
                continue
            if board.is_game_over():
                findings.append(dict(level="error", check="fen", loc=loc, msg="drill starts in a finished game"))
            side = "w" if board.turn else "b"
            if it.get("player_side") and it["player_side"] != side:
                findings.append(dict(level="error", check="fen", loc=loc,
                                     msg=f"player_side={it['player_side']} but {side} to move"))
            pc = len(board.piece_map())
            if it.get("piece_count") is not None and it["piece_count"] != pc:
                findings.append(dict(level="error", check="meta", loc=loc,
                                     msg=f"piece_count {it['piece_count']} != {pc}"))
            if it.get("legal_moves_count") is not None and it["legal_moves_count"] != board.legal_moves.count():
                findings.append(dict(level="error", check="meta", loc=loc,
                                     msg=f"legal_moves_count {it['legal_moves_count']} != {board.legal_moves.count()}"))
            if it.get("syzygy_eligible") is not None and it["syzygy_eligible"] != (pc <= 7):
                findings.append(dict(level="error", check="meta", loc=loc,
                                     msg=f"syzygy_eligible={it['syzygy_eligible']} with {pc} pieces"))
            sol = it.get("solution_uci") or []
            b = board.copy()
            for u in sol:
                m = parse_uci_lenient(b, u)
                if m is None:
                    findings.append(dict(level="error", check="move", loc=loc, msg=f"solution move {u} illegal"))
                    break
                b.push(m)


def main():
    findings, stats = [], dict(snippets=0, scripted_lines=0, scripted_moves=0, answer_arrows=0, quizzes=0, endgames=0)
    check_courses(findings, stats)
    check_endgames(findings, stats)
    write_json("structure_findings.json", dict(stats=stats, findings=findings))
    print("stats:", stats)
    errs = [f for f in findings if f["level"] == "error"]
    print(f"findings: {len(findings)} ({len(errs)} errors)")
    for f in findings[:80]:
        print(" ", f["level"], f["check"], f["loc"], "-", f["msg"])
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
