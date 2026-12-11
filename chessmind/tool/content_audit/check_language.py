"""Check 6 (language): every Arabic slot is translated, has no stray
English, uses the house piece names, and pins chess notation runs with LRM
(U+200E) so RTL layout cannot flip "Qh5+" into "+Qh5"; English slots carry
no Arabic.

Run:  venv/python tool/content_audit/check_language.py
Writes OUT/language_findings.json; exit code 1 when anything is found.
The same rules are mirrored by test/qa_i_content_audit_test.dart.
"""
from __future__ import annotations

import re
import sys
from collections import Counter

from common import ARABIC_RE, COURSE_FILES, ENDGAME_FILES, TRANSLATIONS, load_asset, write_json
from texts import all_pairs

LRM = "‎"

# Chess notation tokens allowed inside Arabic text.
SAN = r"(?:O-O-O|O-O|[KQRBNP]?[a-h]?[1-8]?x?[a-h][1-8](?:=[QRBN])?|[a-h]x?[a-h]?[1-8]?)[+#]?"
NOTATION_TOKEN = re.compile(
    rf"^(?:{SAN}|[a-h][1-8](?:-[a-h][1-8])+|[a-h][1-8][a-h][1-8][qrbn]?|[KQRBNP]|x|[a-h]|"
    r"[KQRBN][a-h1-8]{0,2}[+#]?|I{1,3}|IV|W|L|O|[+\-±]?\d+(?:\.\d+)?|#-?\d+|=[QRBN])$"
)
# English words that may stay in a specific place (explanatory glosses).
ALLOWED_WORDS = {
    # chess_notation lesson explains where the letters come from: K (King) ...
    "King", "Queen", "Rook", "Bishop", "Knight", "Pawn",
}

# Piece / term vocabulary: forbidden variant -> house term.
FORBIDDEN_TERMS = [
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ك|ب|و|ف|ل)?(?:طور|طابية|قلعة|قلاع)(?:ين|ان|ك|ه|ها|ي|كم)?(?![؀-ۿ])"), "رخ"),
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:فارس|فرسان)(?:ين|ان|ك|ه|ها|ي|كم)?(?![؀-ۿ])"), "حصان"),
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:ملكة|ملكات|ملكت(?:ك|ه|ها|كم|نا))(?:ك|ه|ها|ي)?(?![؀-ۿ])"), "وزير"),
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:جندي|جنديا|جنديًا|جنديين|جنديان|جنود)(?:ك|ه|ها|ي|كم)?(?![؀-ۿ])"), "بيدق"),
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:شاه|شاهًا|شاها)(?![؀-ۿ])"), "كش"),
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:عسكري)(?![؀-ۿ])"), "بيدق"),
    # "ترويج" means marketing; promotion is ترقية.
    (re.compile(r"(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:ترويج)(?:ه|ها|ك)?(?![؀-ۿ])"), "ترقية"),
]

# A run of notation inside Arabic (same shape as isolateChessNotation in
# lib/features/train/placement_and_roadmap.dart).
NOTATION_RUN = re.compile(
    r"[A-Za-z0-9+#=!?.\-/±]*\d[A-Za-z0-9+#=!?.\-/±]*(?:\s+[A-Za-z0-9+#=!?.\-/±]*\d[A-Za-z0-9+#=!?.\-/±]*)*"
)
NEUTRAL_EDGE = set("+#=!?-±")


def notation_runs_needing_lrm(text: str):
    """Runs that the bidi algorithm can reorder inside RTL text: a leading /
    trailing neutral (+ # = ! ? -), a move number ("1.e4"), or several
    space-separated tokens. Sentence-final '.' is not part of the run."""
    out = []
    for m in NOTATION_RUN.finditer(text):
        run = m.group(0)
        s, e = m.start(), m.end()
        # strip sentence punctuation that belongs to the Arabic sentence
        while run.endswith(".") and not re.search(r"\d\.\d+$", run):
            run = run[:-1]
            e -= 1
        if not run:
            continue
        has_letter = re.search(r"[A-Za-z]", run) is not None
        needs = (run[0] in NEUTRAL_EDGE or run[-1] in NEUTRAL_EDGE or
                 (" " in run and has_letter) or re.match(r"^\d+\.+[A-Za-z]", run) is not None)
        if not needs:
            continue
        isolated = s > 0 and text[s - 1] == LRM and e < len(text) and text[e] == LRM
        if not isolated:
            out.append((s, e, run))
    return out


def isolate_notation(text: str) -> str:
    """Wraps every run reported by notation_runs_needing_lrm in LRM marks."""
    for s, e, run in reversed(notation_runs_needing_lrm(text)):
        text = text[:s] + LRM + run + LRM + text[e:]
    return text


def stray_english(ar: str):
    words = []
    for tok in re.findall(r"[A-Za-z][A-Za-z0-9'\-+#=]*", ar):
        t = tok.rstrip(".")
        if NOTATION_TOKEN.match(t) or t in ALLOWED_WORDS:
            continue
        words.append(t)
    return words


def has_english_words(en: str) -> bool:
    toks = (t.rstrip(".") for t in re.findall(r"[A-Za-z][A-Za-z0-9'\-+#=]*", en))
    return any(not NOTATION_TOKEN.match(t) and len(re.sub(r"[^A-Za-z]", "", t)) >= 3 for t in toks)


def check(assets) -> list[dict]:
    findings = []
    for p in all_pairs(assets):
        en, ar = p.en or "", p.ar
        base = dict(file=p.file, loc=p.loc, field=p.field, en=en[:160])
        if ARABIC_RE.search(en):
            findings.append(dict(base, kind="arabic_in_english", text=en))
        if ar is None:
            if p.file != TRANSLATIONS and has_english_words(en):
                findings.append(dict(base, kind="missing_arabic"))
            continue
        if not ar.strip():
            if en.strip():
                findings.append(dict(base, kind="empty_arabic"))
            continue
        if not ARABIC_RE.search(ar) and has_english_words(en):
            findings.append(dict(base, kind="untranslated", ar=ar))
            continue
        sw = stray_english(ar)
        if sw:
            findings.append(dict(base, kind="stray_english", ar=ar, words=sw))
        for rx, good in FORBIDDEN_TERMS:
            for m in rx.finditer(ar):
                findings.append(dict(base, kind="term", ar=ar, word=m.group(0), expected=good))
        for _s, _e, run in notation_runs_needing_lrm(ar):
            findings.append(dict(base, kind="lrm", ar=ar, run=run))
    return findings


def main():
    assets = {f: load_asset(f) for f in COURSE_FILES + [TRANSLATIONS] + ENDGAME_FILES}
    findings = check(assets)
    write_json("language_findings.json", findings)
    c = Counter(f["kind"] for f in findings)
    print("language findings:", dict(c))
    live = [f for f in findings if f["file"] != TRANSLATIONS]
    print("  (excluding the legacy dictionary):", dict(Counter(f["kind"] for f in live)))
    for f in findings[:60]:
        print(" ", f["kind"], f["loc"][:80], "|", f.get("word") or f.get("words") or f.get("run") or "", "|",
              (f.get("ar") or f.get("en"))[:110])
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
