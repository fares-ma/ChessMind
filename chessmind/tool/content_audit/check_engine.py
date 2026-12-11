"""Checks 2, 3 and 5 with Stockfish: claimed best moves, puzzle lines,
evaluation of every legal lesson position, playable-exercise / endgame goal
feasibility. Results go to OUT/engine_<stage>.json; the engine cache makes
re-runs cheap.

Run:  venv/python tool/content_audit/check_engine.py [stage ...]
Stages: answers (key_position / move_to_play green arrows), puzzles,
        lessons (every legal lesson position + its green arrows),
        goals (playable exercises + endgame drills)
"""
from __future__ import annotations

import sys
import time as _time

import chess

from common import (ENDGAME_FILES, MATE_CP, Engine, board_from_fen, fmt_cp, iter_snippets, load_asset,
                    load_courses, material_diff, parse_uci_lenient, write_json)

ANSWER_TIME = 1.5     # s per position, multipv search
PUZZLE_TIME = 1.5
LESSON_TIME = 0.3
GOAL_TIME = 3.0
MARGIN = 30           # cp: "equivalent" margin


def outcome(cp: int) -> str:
    if cp >= 200:
        return "win"
    if cp <= -200:
        return "loss"
    return "draw"


def is_mate_win(cp):
    return cp >= MATE_CP - 1000


def mate_n(cp):
    """Mate distance in moves (positive) for side to move, else None."""
    if cp >= MATE_CP - 1000:
        plies = MATE_CP - cp  # we store mate-in-N moves as MATE_CP - N
        return plies
    return None


def judge(best_cp: int, move_cp: int) -> str:
    """ok / same_outcome / mistake for a claimed move vs the engine best."""
    if is_mate_win(best_cp) and is_mate_win(move_cp):
        return "ok"
    if best_cp - move_cp <= MARGIN:
        return "ok"
    if outcome(best_cp) == outcome(move_cp):
        return "same_outcome"  # e.g. a slower mate or +9 instead of +12: still winning
    return "mistake"


def eval_moves(eng: Engine, fen: str, ucis: list[str], t: float):
    """Exact score of each given root move (restricted search)."""
    out = {}
    for u in ucis:
        r = eng.analyse(fen, time=t, moves=[u])
        out[u] = r[0]["cp"] if r else None
    return out


def all_alternatives(eng: Engine, fen: str, t: float, best_cp: int, claimed: set[str]):
    """Engine moves (multipv) that are as good as the best within MARGIN
    (or also mate), excluding the claimed ones."""
    b = chess.Board(fen)
    n = min(b.legal_moves.count(), 8)
    res = eng.analyse(fen, time=t, multipv=n)
    alts = []
    for r in res:
        if r["move"] in claimed:
            continue
        if (is_mate_win(best_cp) and is_mate_win(r["cp"]) and r["cp"] >= best_cp) or \
                (not is_mate_win(best_cp) and best_cp - r["cp"] <= MARGIN):
            alts.append({"move": r["move"], "cp": r["cp"], "eval": fmt_cp(r["cp"])})
    return res, alts


# ---------------------------------------------------------------- answers
def stage_answers(eng: Engine):
    jobs = []
    for file, course in load_courses().items():
        for loc, sn, _d, _i in iter_snippets(course, file):
            if sn.get("type") not in ("key_position", "move_to_play"):
                continue
            b, kind = board_from_fen(sn["fen"])
            if kind != "standard":
                continue
            greens = [a for a, c in (sn.get("arrows") or {}).items() if c in ("green", "g")]
            legal = []
            for a in greens:
                m = parse_uci_lenient(b, a)
                if m is not None:
                    legal.append(m.uci())
            if legal:
                jobs.append((loc, sn["type"], sn["fen"], legal))

    def run(job):
        loc, typ, fen, claimed = job
        b = chess.Board(fen)
        n = min(b.legal_moves.count(), 8)
        res = eng.analyse(fen, time=ANSWER_TIME, multipv=n)
        best = res[0]
        scores = eval_moves(eng, fen, claimed, ANSWER_TIME)
        # The restricted search and the multipv search can disagree by search
        # noise: use the better of the two numbers for a claimed move.
        for r in res:
            if r["move"] in scores and scores[r["move"]] is not None:
                scores[r["move"]] = max(scores[r["move"]], r["cp"])
        verdicts = {u: ("ok" if u == best["move"] else judge(best["cp"], s)) for u, s in scores.items()}
        alts = []
        for r in res:
            if r["move"] in claimed:
                continue
            top_claim = max(scores.values())
            if is_mate_win(top_claim):
                if is_mate_win(r["cp"]) and r["cp"] >= top_claim:
                    alts.append(r)
            elif top_claim - r["cp"] <= MARGIN and outcome(r["cp"]) == outcome(top_claim):
                alts.append(r)
        return dict(loc=loc, type=typ, fen=fen, claimed=claimed, best=best["move"], best_eval=fmt_cp(best["cp"]),
                    best_pv=best["pv"][:8],
                    claimed_eval={u: fmt_cp(s) for u, s in scores.items()}, verdict=verdicts,
                    alternatives=[{"move": a["move"], "eval": fmt_cp(a["cp"])} for a in alts],
                    multipv=[{"move": r["move"], "eval": fmt_cp(r["cp"])} for r in res])

    return eng.map(run, jobs)


# ---------------------------------------------------------------- puzzles
def stage_puzzles(eng: Engine):
    jobs = []
    for file, course in load_courses().items():
        for loc, sn, _d, _i in iter_snippets(course, file):
            if sn.get("type") == "puzzle" or (sn.get("type") == "playable_exercise" and sn.get("moves")):
                jobs.append((loc, sn))

    def run(job):
        loc, sn = job
        b = chess.Board(sn["fen"])
        plies = []
        for k, u in enumerate(sn["moves"]):
            m = parse_uci_lenient(b, u)
            if m is None:
                plies.append(dict(ply=k, move=u, error="illegal"))
                break
            if k % 2 == 0:  # learner move
                fen = b.fen()
                n = min(b.legal_moves.count(), 6)
                res = eng.analyse(fen, time=PUZZLE_TIME, multipv=n)
                best = res[0]
                sc = eval_moves(eng, fen, [m.uci()], PUZZLE_TIME)[m.uci()]
                alts = [dict(move=r["move"], eval=fmt_cp(r["cp"])) for r in res
                        if r["move"] != m.uci() and ((is_mate_win(sc) and is_mate_win(r["cp"]) and r["cp"] >= sc)
                                                     or (not is_mate_win(sc) and sc - r["cp"] <= MARGIN))]
                plies.append(dict(ply=k, fen=fen, move=m.uci(), san=b.san(m), eval=fmt_cp(sc), cp=sc,
                                  best=best["move"], best_san=b.san(chess.Move.from_uci(best["move"])),
                                  best_eval=fmt_cp(best["cp"]), best_cp=best["cp"], verdict=judge(best["cp"], sc),
                                  alternatives=alts))
            else:  # opponent reply: is it the engine's best defence?
                fen = b.fen()
                res = eng.analyse(fen, time=PUZZLE_TIME / 2)
                best = res[0]
                sc = eval_moves(eng, fen, [m.uci()], PUZZLE_TIME / 2)[m.uci()]
                plies.append(dict(ply=k, fen=fen, move=m.uci(), san=b.san(m), eval=fmt_cp(sc), cp=sc,
                                  best=best["move"], best_eval=fmt_cp(best["cp"]), best_cp=best["cp"],
                                  verdict=judge(best["cp"], sc), defender=True))
            b.push(m)
        final = dict(fen=b.fen(), checkmate=b.is_checkmate(), stalemate=b.is_stalemate(),
                     material_white_minus_black=material_diff(b))
        return dict(loc=loc, type=sn["type"], fen=sn["fen"], moves=sn["moves"], comment=sn.get("comment", ""),
                    plies=plies, final=final)

    return eng.map(run, jobs)


# ---------------------------------------------------------------- lessons
def stage_lessons(eng: Engine):
    jobs = []
    for file, course in load_courses().items():
        for loc, sn, _d, _i in iter_snippets(course, file):
            if sn.get("type") != "lesson":
                continue
            b, kind = board_from_fen(sn["fen"])
            if kind != "standard" or b.is_game_over():
                continue
            arrows = []
            for a, c in (sn.get("arrows") or {}).items():
                if c not in ("green", "g"):
                    continue
                m = parse_uci_lenient(b, a)
                if m is not None:
                    arrows.append(m.uci())
            jobs.append((loc, sn["fen"], arrows, sn.get("comment", "")))

    def run(job):
        loc, fen, arrows, comment = job
        res = eng.analyse(fen, time=LESSON_TIME)
        best = res[0] if res else None
        out = dict(loc=loc, fen=fen, comment=comment, eval=fmt_cp(best["cp"]) if best else None,
                   cp=best["cp"] if best else None, best=best["move"] if best else None)
        if arrows and best:
            sc = eval_moves(eng, fen, arrows, LESSON_TIME)
            out["arrows"] = {u: dict(eval=fmt_cp(s), cp=s, verdict=judge(best["cp"], s)) for u, s in sc.items()}
        return out

    return eng.map(run, jobs)


# ---------------------------------------------------------------- goals
def playout_goal(b: chess.Board) -> str:
    """Mirror of PlayoutGoal.forPosition (lesson_playout_logic.dart), including
    the engine-verified overrides (kVerifiedPlayoutGoals)."""
    me = b.turn
    opp_nonking = [p for sq, p in b.piece_map().items() if p.color != me and p.piece_type != chess.KING]
    opp_pieces = [p for p in opp_nonking if p.piece_type != chess.PAWN]
    my_pawns = [p for p in b.piece_map().values() if p.color == me and p.piece_type == chess.PAWN]
    lead = material_diff(b) * (1 if me else -1)

    def mating(color):
        own = [p.piece_type for p in b.piece_map().values() if p.color == color]
        if chess.QUEEN in own or chess.ROOK in own:
            return True
        bi, kn = own.count(chess.BISHOP), own.count(chess.KNIGHT)
        return bi >= 2 or (bi >= 1 and kn >= 1)

    from fixes_endgames import HOLD_KEYS, PROMOTE_KEYS
    key = f"{b.board_fen()} {'w' if me else 'b'}"
    if key in PROMOTE_KEYS:
        return "promote"
    if key in HOLD_KEYS:
        return "hold"
    if not opp_nonking and mating(me):
        return "mate"
    if not my_pawns and opp_nonking and not opp_pieces and not mating(me):
        return "hold"  # lone minor piece vs pawns: stop them, any draw counts
    if my_pawns and not opp_pieces and lead >= 1 and not mating(me):
        return "promote"
    if lead >= 2:
        return "advantage"
    return "hold"


def stage_goals(eng: Engine):
    jobs = []
    for file, course in load_courses().items():
        for loc, sn, _d, _i in iter_snippets(course, file):
            if sn.get("type") == "playable_exercise" and not sn.get("moves"):
                jobs.append((loc, sn["fen"], None, None))
    for file in ENDGAME_FILES:
        for it in load_asset(file)["items"]:
            jobs.append((f"{file}:{it['id']}", it["fen"], it.get("goal_kind"), it.get("target_outcome")))

    def run(job):
        loc, fen, goal_kind, target = job
        b = chess.Board(fen)
        derived = playout_goal(b)
        res = eng.analyse(fen, time=GOAL_TIME)
        best = res[0]
        cp = best["cp"]
        goal = goal_kind or derived
        problems = []
        if goal == "mate" and not (is_mate_win(cp) or cp >= 500):
            problems.append("mate goal but engine does not see a win")
        if goal == "promote" and cp < 200:
            problems.append("promote goal but engine does not see a win")
        if goal == "advantage" and cp < 150:
            problems.append("keep-advantage goal but engine sees no clear advantage")
        if goal == "hold" and cp <= -200:
            problems.append("hold goal but engine says the learner is losing")
        if target == "win" and cp < 200:
            problems.append("target_outcome=win but engine does not see a win")
        if target == "draw" and cp <= -200:
            problems.append("target_outcome=draw but engine says the side is lost")
        if target == "draw" and cp >= 300:
            problems.append("target_outcome=draw but engine says the side wins")
        return dict(loc=loc, fen=fen, goal=goal, derived_goal=derived, goal_kind=goal_kind, target=target,
                    eval=fmt_cp(cp), cp=cp, best=best["move"], pv=best["pv"][:10], problems=problems)

    return eng.map(run, jobs)


STAGES = dict(answers=stage_answers, puzzles=stage_puzzles, lessons=stage_lessons, goals=stage_goals)


def main(argv):
    stages = argv or list(STAGES)
    eng = Engine(workers=4)
    try:
        for st in stages:
            t0 = _time.time()
            res = STAGES[st](eng)
            p = write_json(f"engine_{st}.json", res)
            eng.save()
            print(f"{st}: {len(res)} items in {_time.time() - t0:.0f}s -> {p}", flush=True)
    finally:
        eng.close()


if __name__ == "__main__":
    main(sys.argv[1:])
