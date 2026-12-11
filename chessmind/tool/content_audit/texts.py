"""Enumerates every user-visible (English, Arabic) text pair of the course
and endgame assets with a stable location and a setter, so the language
check and the fixer share one definition of "every text"."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

from common import COURSE_FILES, ENDGAME_FILES, TRANSLATIONS, iter_lessons


@dataclass
class TextPair:
    file: str
    loc: str
    field: str
    en: str
    ar: str | None          # None = no Arabic slot (falls back to dictionary / English)
    set_ar: Callable[[str], None] | None
    set_en: Callable[[str], None] | None


def _setter(obj: Any, key: Any):
    def f(v):
        obj[key] = v
    return f


def _pairs_list(file, loc, field, holder, en_key, ar_key, out):
    en = holder.get(en_key)
    ar = holder.get(ar_key)
    if isinstance(en, list):
        ar = ar if isinstance(ar, list) else []
        for k, e in enumerate(en):
            a = ar[k] if k < len(ar) else None
            out.append(TextPair(file, f"{loc}[{k}]", field, e, a,
                                _setter(ar, k) if k < len(ar) else None, _setter(en, k)))
    elif isinstance(en, str):
        out.append(TextPair(file, loc, field, en, ar if isinstance(ar, str) else None,
                            _setter(holder, ar_key), _setter(holder, en_key)))


def course_pairs(assets: dict) -> list[TextPair]:
    out: list[TextPair] = []
    for file in COURSE_FILES:
        course = assets[file]
        for ch in course["chapters"]:
            if "title_en" in ch:
                _pairs_list(file, f"{file}:{ch['chapter']}", "chapter_title", ch, "title_en", "title_ar", out)
        seen_sec = set()
        for ch, sec, data, lid in iter_lessons(course, file):
            sloc = f"{file}:{ch['chapter']}/{sec['section_title']}"
            if sloc not in seen_sec:
                seen_sec.add(sloc)
                _pairs_list(file, sloc, "section_title", sec, "display_title", "display_title_ar", out)
                _pairs_list(file, sloc, "section_intro", sec, "introduction", "introduction_ar", out)
            _pairs_list(file, lid, "lesson_title", data, "display_name", "display_name_ar", out)
            for i, sn in enumerate(data["snippets"]):
                loc = f"{lid}#{i}"
                if "comment" in sn:
                    _pairs_list(file, loc, "comment", sn, "comment", "comment_ar", out)
                q = sn.get("quiz")
                if q:
                    _pairs_list(file, loc, "quiz_option", q, "options", "options_ar", out)
                if "reasons" in sn:
                    _pairs_list(file, loc, "reason", sn, "reasons", "reasons_ar", out)
        f = course.get("foundations", {}).get("checkpoints_localized", {})
        for k, v in f.items():
            _pairs_list(file, f"{file}:foundations/{k}", "checkpoint_title", v, "title_en", "title_ar", out)
            _pairs_list(file, f"{file}:foundations/{k}", "checkpoint_plan", v, "plan_en", "plan_ar", out)
    tr = assets[TRANSLATIONS]
    for k, v in tr.get("checkpoints", {}).items():
        _pairs_list(TRANSLATIONS, f"{TRANSLATIONS}:checkpoints/{k}", "checkpoint_title", v, "en", "ar", out)
        _pairs_list(TRANSLATIONS, f"{TRANSLATIONS}:checkpoints/{k}", "checkpoint_plan", v, "plan_en", "plan_ar", out)
    for en, ar in tr["translations"].items():
        out.append(TextPair(TRANSLATIONS, f"{TRANSLATIONS}:translations[{en[:40]!r}]", "dictionary", en, ar,
                            _setter(tr["translations"], en), None))
    return out


ENDGAME_TEXT_KEYS = ["title", "description", "hint", "group", "chapter", "section"]


def endgame_pairs(assets: dict) -> list[TextPair]:
    out: list[TextPair] = []
    for file in ENDGAME_FILES:
        for it in assets[file]["items"]:
            for k in ENDGAME_TEXT_KEYS:
                if f"{k}_en" in it:
                    _pairs_list(file, f"{file}:{it['id']}", k, it, f"{k}_en", f"{k}_ar", out)
    return out


def all_pairs(assets: dict) -> list[TextPair]:
    return course_pairs(assets) + endgame_pairs(assets)
