"""Applies every reviewed content fix and rewrites the gz assets.

Idempotent and reproducible: run it on the original assets or on already
fixed ones and you get the same bytes. Each patch asserts the value it
replaces, so a patch never lands on content it was not reviewed against.

Run:  venv/python tool/content_audit/apply_fixes.py [--dry-run]
Writes OUT/fix_log.json (what changed where).
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

from check_language import LRM, isolate_notation
import chess

from check_engine import playout_goal
from common import REPO, COURSE_FILES, ENDGAME_FILES, TRANSLATIONS, dump_bytes, iter_snippets, load_asset, save_asset, write_json
from fixes_data import COURSE_PATCHES, ENDGAME_PATCHES
from fixes_endgames import ENDGAME_REWRITES, HOLD_AR, HOLD_EN, HOLD_KEYS, PROMOTE_AR, PROMOTE_EN, PROMOTE_KEYS
from fixes_language import AR_REWRITES
from sync_fallback_drills import sync as sync_fallback
from texts import all_pairs

LOG: list[dict] = []


def log(kind, loc, before, after, why=""):
    LOG.append(dict(kind=kind, loc=loc, before=before, after=after, why=why))


# ------------------------------------------------------------ language
_LRM_DOT = re.compile(LRM + r"([^" + LRM + r"\s]+?)\." + LRM)


def fix_lrm(text: str) -> str:
    # "‎+0.20.‎" -> "‎+0.20‎." : the sentence period belongs to the Arabic
    # sentence, not to the left-to-right notation run.
    text = _LRM_DOT.sub(lambda m: LRM + m.group(1) + LRM + ".", text)
    # "#‎-1‎" -> "‎#-1‎" : a leading sign left outside the isolated run.
    text = _SIGN_OUTSIDE.sub(lambda m: LRM + m.group(1), text)
    return isolate_notation(text)


_SIGN_OUTSIDE = re.compile(r"(?<![A-Za-z0-9" + LRM + r"])([#+=\-]+)" + LRM + r"(?=[A-Za-z0-9+\-])")


def apply_language(assets):
    for p in all_pairs(assets):
        if p.ar is None or p.set_ar is None:
            continue
        new = AR_REWRITES.get(p.ar, p.ar)
        new = fix_lrm(new)
        if new != p.ar:
            p.set_ar(new)
            log("language", p.loc, p.ar, new, "term/stray-English rewrite" if p.ar in AR_REWRITES else "LRM isolation")


# ------------------------------------------------------------ data patches
def _snippet_index(assets):
    idx = {}
    for file in COURSE_FILES:
        for loc, sn, data, i in iter_snippets(assets[file], file):
            idx[loc] = sn
    return idx


ALTERNATIVES = Path(__file__).with_name("fixes_alternatives.json")


def alternative_patches():
    """Engine-equivalent key-position moves (find_alternatives.py) become
    extra accepted (green) answer arrows."""
    if not ALTERNATIVES.exists():
        return []
    out = []
    for r in json.loads(ALTERNATIVES.read_text(encoding="utf-8")):
        out.append(dict(loc=r["loc"], op="add_arrows", moves=[a["move"] for a in r["add"]], color="green",
                        why=f"equally good per Stockfish (answer {r['reference']}): "
                            + ", ".join(f"{a['san']} {a['eval']}" for a in r["add"])))
    return out


def apply_course_patches(assets):
    idx = _snippet_index(assets)
    for p in COURSE_PATCHES + alternative_patches():
        loc = p["loc"]
        sn = idx[loc]
        op = p["op"]
        if op == "rename_arrow":
            arrows = sn["arrows"]
            if p["new"] in arrows and p["old"] not in arrows:
                continue  # already applied
            assert p["old"] in arrows, (loc, p)
            # keep arrow order (rebuild dict)
            sn["arrows"] = {(p["new"] if k == p["old"] else k): v for k, v in arrows.items()}
            log("arrow", loc, p["old"], p["new"], p["why"])
        elif op == "remove_arrow":
            arrows = sn["arrows"]
            if p["move"] in arrows:
                assert arrows[p["move"]] == p["color"], (loc, p)
                del arrows[p["move"]]
                log("arrow", loc, p["move"], None, p["why"])
        elif op == "add_arrows":
            arrows = sn.setdefault("arrows", {})
            for mv in p["moves"]:
                color = p.get("color", "green")
                if arrows.get(mv) != color:
                    log("arrow", loc, arrows.get(mv), f"{mv}:{color}", p["why"])
                    arrows[mv] = color
        elif op == "set":
            cur = sn.get(p["key"])
            if cur == p["new"]:
                continue
            assert cur == p["old"], (loc, p["key"], cur)
            sn[p["key"]] = p["new"]
            log("field", f"{loc}.{p['key']}", p["old"], p["new"], p["why"])
        elif op == "quiz_index":
            q = sn["quiz"]
            if q["correct_option_index"] == p["new"]:
                continue
            assert q["correct_option_index"] == p["old"], (loc, q)
            q["correct_option_index"] = p["new"]
            log("quiz", loc, p["old"], p["new"], p["why"])
        elif op == "drop_key":
            if p["key"] in sn:
                assert sn[p["key"]] == p["old"], (loc, sn[p["key"]])
                del sn[p["key"]]
                log("field", f"{loc}.{p['key']}", p["old"], None, p["why"])
        else:
            raise ValueError(op)


def apply_endgame_patches(assets):
    for p in ENDGAME_PATCHES:
        items = {it["id"]: it for it in assets[p["file"]]["items"]}
        it = items[p["id"]]
        cur = it.get(p["key"])
        if cur == p["new"]:
            continue
        assert cur == p["old"], (p, cur)
        it[p["key"]] = p["new"]
        log("endgame", f"{p['file']}:{p['id']}.{p['key']}", p["old"], p["new"], p["why"])


GOALS_DART = REPO / "lib" / "features" / "courses" / "lesson_playout_goals.dart"


def goals_dart() -> str:
    lines = [
        "// GENERATED by tool/content_audit/apply_fixes.py from fixes_endgames.py — do not edit.",
        "import 'lesson_playout_logic.dart';",
        "",
        "/// Playout goals verified with Stockfish 19 for positions whose",
        "/// material-based goal is wrong (docs/CONTENT_AUDIT.md). Key:",
        "/// `playoutGoalKey` (board placement + side to move).",
        "const Map<String, PlayoutGoalKind> kVerifiedPlayoutGoals = {",
    ]
    lines += [f"  '{k}': PlayoutGoalKind.promote," for k in PROMOTE_KEYS]
    lines += [f"  '{k}': PlayoutGoalKind.hold," for k in HOLD_KEYS]
    lines += ["};", ""]
    return "\n".join(lines)


KIND_TEXT = {
    "mate": ("Deliver checkmate (within 50 moves) without allowing stalemate.",
             "نفّذ كش مات (خلال 50 نقلة) دون أن توقع الخصم في الجمود."),
    "promote": (PROMOTE_EN, PROMOTE_AR),
    "advantage": ("Keep your material advantage for 30 moves, or win outright.",
                  "حافظ على تفوقك المادي لمدة 30 نقلة، أو احسم الفوز مباشرة."),
    "hold": (HOLD_EN, HOLD_AR),
}


def apply_endgame_rewrites(assets):
    items = {it["id"]: it for it in assets["endgames_60"]["items"]}
    for did, ch in ENDGAME_REWRITES.items():
        it = items[did]
        for k, v in ch.items():
            if k.endswith("_ar"):
                v = fix_lrm(v)
            if k == "why" or it.get(k) == v:
                continue
            log("endgame", f"endgames_60:{did}.{k}", it.get(k), v, ch["why"])
            it[k] = v
        b = chess.Board(it["fen"])
        derived = dict(legal_moves_count=b.legal_moves.count(), piece_count=len(b.piece_map()),
                       syzygy_eligible=len(b.piece_map()) <= 7,
                       player_side="w" if b.turn else "b")
        themes = [t for t in it.get("themes", []) if t not in ("win", "draw")] + [it["target_outcome"]]
        derived["themes"] = themes
        for k, v in derived.items():
            if it.get(k) != v:
                log("endgame", f"endgames_60:{did}.{k}", it.get(k), v, "recomputed from the position")
                it[k] = v


def apply_playout_goals(assets):
    for it in assets["endgames_lotus"]["items"]:
        goal = playout_goal(chess.Board(it["fen"]))
        if goal == it["goal_kind"]:
            continue
        why = "engine-verified goal (kVerifiedPlayoutGoals)" if goal in ("promote", "hold") and " ".join(it["fen"].split()[:2]) in PROMOTE_KEYS + HOLD_KEYS else "lone minor piece vs pawns -> hold"
        new = dict(goal_kind=goal, target_outcome="draw" if goal == "hold" else "win",
                   description_en=KIND_TEXT[goal][0], description_ar=KIND_TEXT[goal][1])
        for k, v in new.items():
            log("endgame", f"endgames_lotus:{it['id']}.{k}", it.get(k), v, why)
            it[k] = v
    text = goals_dart()
    if not GOALS_DART.exists() or GOALS_DART.read_text(encoding="utf-8") != text:
        GOALS_DART.write_text(text, encoding="utf-8", newline="\n")
        log("dart", str(GOALS_DART.name), None, f"{len(PROMOTE_KEYS) + len(HOLD_KEYS)} goals", "generated")


def main(argv):
    names = COURSE_FILES + [TRANSLATIONS] + ENDGAME_FILES
    assets = {n: load_asset(n) for n in names}
    before = {n: dump_bytes(assets[n]) for n in names}
    apply_course_patches(assets)
    apply_endgame_patches(assets)
    apply_endgame_rewrites(assets)
    apply_playout_goals(assets)
    apply_language(assets)
    changed = [n for n in names if dump_bytes(assets[n]) != before[n]]
    if "--dry-run" not in argv:
        for n in changed:
            save_asset(n, assets[n])
        synced = sync_fallback(assets["endgames_60"]["items"])
        if synced:
            log("dart", "kEndgameDrills", None, synced, "fallback list aligned with endgames_60")
    write_json("fix_log.json", LOG)
    from collections import Counter
    print("changes:", dict(Counter(e["kind"] for e in LOG)), "files:", changed)


if __name__ == "__main__":
    main(sys.argv[1:])
