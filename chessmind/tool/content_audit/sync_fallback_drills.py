"""Keeps the built-in fallback list `kEndgameDrills` (lib/data/endgames_data.dart,
used only when assets/data/endgames_60.json.gz cannot be loaded) identical
to the fixed asset: position, side, goal, titles, goal text and hint.

Called by apply_fixes.py; also runnable on its own.
"""
from __future__ import annotations

import re

from common import REPO, load_asset

DART = REPO / "lib" / "data" / "endgames_data.dart"
FIELDS = {
    "fen": "fen", "titleAr": "title_ar", "titleEn": "title_en", "goalAr": "description_ar",
    "goalEn": "description_en", "tipAr": "hint_ar", "tipEn": "hint_en",
}


def dart_str(v: str) -> str:
    v = v.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$").replace("\u200e", "\\u200E")
    return f"'{v}'"


def sync(items=None) -> list[str]:
    items = {it["id"]: it for it in (items or load_asset("endgames_60")["items"])}
    src = DART.read_text(encoding="utf-8")
    changed = []

    def fix_block(m):
        block = m.group(0)
        did = m.group(1)
        it = items.get(did)
        if it is None:
            return block
        want = {k: dart_str(it[v]) for k, v in FIELDS.items()}
        want["playerSide"] = "Side.white" if it["player_side"] == "w" else "Side.black"
        want["goal"] = "EndgameGoal.win" if it["target_outcome"] == "win" else "EndgameGoal.draw"
        new = block
        for k, v in want.items():
            new = re.sub(rf"(?m)^(    {k}: ).*,$", lambda mm: f"{mm.group(1)}{v},", new, count=1)
        if new != block:
            changed.append(did)
        return new

    out = re.sub(r"EndgameDrill\(\n    id: '([^']+)',.*?\n  \),", fix_block, src, flags=re.S)
    if out != src:
        DART.write_text(out, encoding="utf-8", newline="\n")
    return changed


if __name__ == "__main__":
    print("synced:", sync())
