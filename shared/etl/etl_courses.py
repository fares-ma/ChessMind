"""Extract the 14-chapter Lotus Chess 4.0.6 curriculum with full Arabic translations."""

from __future__ import annotations

import argparse
from collections import Counter
import gzip
import json
from pathlib import Path
import re
import sys
import zipfile

# Ensure sibling import works regardless of working directory
sys.path.insert(0, str(Path(__file__).resolve().parent))

from chess_validator import Position, validate_uci_sequence  # noqa: E402


EXPECTED_CHAPTERS = [
    "beginner_1",
    "beginner_2",
    "beginner_4",
    "beginner_5",
    "beginner_6",
    "beginner_7",
    "beginner_8",
    "endgame_1",
    "endgame_2",
    "endgame_3",
    "endgame_4",
    "endgame_5",
    "endgame_6",
    "endgame_7",
]

EXPECTED_SNIPPET_TYPES = {
    "lesson": 4435,
    "key_position": 381,
    "playable_exercise": 206,
    "puzzle": 188,
    "move_to_play": 60,
    "move_to_square": 22,
    "move_four_times": 5,
}


def default_repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def default_apk_path(repo_root: Path) -> Path:
    return (
        repo_root
        / "reference"
        / "Lotus+Chess+–+Trainer_4.0.6_APKPure"
        / "com.lotuschess.app.apk"
    )


def read_apk_json(zf: zipfile.ZipFile, entry_path: str) -> object:
    raw = zf.read(entry_path)
    if len(raw) >= 2 and raw[0] == 0x1F and raw[1] == 0x8B:
        raw = gzip.decompress(raw)
    return json.loads(raw.decode("utf-8"))


PROMO_EQ_RE = re.compile(r"^([a-h][1-8][a-h][1-8])=([qrbnQRBN])$")

KING_TO_ROOK_CASTLING = {
    ("w", "e1h1", "K", "R", 4, 7): "e1g1",
    ("w", "e1a1", "K", "R", 4, 0): "e1c1",
    ("b", "e8h8", "k", "r", 60, 63): "e8g8",
    ("b", "e8a8", "k", "r", 60, 56): "e8c8",
}


def normalize_and_validate_moves(
    fen: str,
    raw_moves: list[str],
    context: str,
    norm_stats: dict[str, int],
) -> list[str]:
    pos = Position.from_fen(fen, require_fullmove_ge_1=False)
    normalized: list[str] = []
    for raw_move in raw_moves:
        uci = str(raw_move).strip()
        promo_m = PROMO_EQ_RE.match(uci)
        if promo_m:
            uci = promo_m.group(1).lower() + promo_m.group(2).lower()
            norm_stats["promotion_normalized"] += 1
        else:
            uci = uci.lower()

        legal = {mv.uci: mv for mv in pos.legal_moves()}
        if uci not in legal:
            for (turn, kr_uci, k_piece, r_piece, k_sq, r_sq), std_uci in KING_TO_ROOK_CASTLING.items():
                if (
                    pos.turn == turn
                    and uci == kr_uci
                    and pos.board[k_sq] == k_piece
                    and pos.board[r_sq] == r_piece
                    and std_uci in legal
                ):
                    uci = std_uci
                    norm_stats["castling_normalized"] += 1
                    break

        if uci not in legal:
            raise AssertionError(
                f"Illegal UCI move {raw_move!r} (normalized={uci!r}) at {context}, FEN={fen!r}"
            )
        normalized.append(uci)
        pos = pos.apply_move(legal[uci])

    if not validate_uci_sequence(fen, normalized, require_fullmove_ge_1=False):
        raise AssertionError(f"validate_uci_sequence failed at {context}, FEN={fen!r}, moves={normalized}")
    norm_stats["sequences_validated"] += 1
    return normalized


def build_trimmed_translation_map(raw_map: dict[str, str]) -> dict[str, str]:
    trimmed: dict[str, str] = {}
    for k, v in raw_map.items():
        tk = k.strip()
        tv = v.strip()
        if not tk or not tv:
            raise ValueError(f"Empty key or translation in endgames/translations/ar.json: {k!r}")
        if tk in trimmed and trimmed[tk] != tv:
            raise ValueError(f"Conflicting trimmed translation for key {tk!r}")
        trimmed[tk] = tv
    return trimmed


def translate_course_string(
    text: str,
    course_ar: dict[str, str],
    ui_ar: dict[str, str],
    stats: dict[str, object],
) -> str:
    norm = text.strip()
    stats["occurrences"] += 1
    stats["unique"].add(norm)
    if norm in course_ar:
        ar = course_ar[norm]
    elif norm in ui_ar:
        ar = ui_ar[norm].strip()
    else:
        stats["missing"].add(norm)
        raise KeyError(f"Missing Arabic translation for course string: {norm!r}")
    if not ar:
        raise ValueError(f"Empty Arabic translation for course string: {norm!r}")
    return ar


def run_etl(apk_path: Path, out_path: Path) -> dict[str, object]:
    if not apk_path.is_file():
        raise FileNotFoundError(f"APK not found: {apk_path}")

    with zipfile.ZipFile(apk_path, "r") as zf:
        index_data = read_apk_json(zf, "assets/flutter_assets/assets/course/index.json")
        endgame_ar_raw = read_apk_json(zf, "assets/flutter_assets/assets/endgames/translations/ar.json")
        loc_en = read_apk_json(zf, "assets/flutter_assets/assets/localizations/en.json")
        loc_ar = read_apk_json(zf, "assets/flutter_assets/assets/localizations/ar.json")

        course_ar = build_trimmed_translation_map(endgame_ar_raw)

        # Verify index chapter ordering matches expected 14 chapters (excludes course_debug/*)
        index_chapters = [c["chapter"] for c in index_data["chapters"]]
        if index_chapters != EXPECTED_CHAPTERS:
            raise AssertionError(f"Unexpected chapters in course/index.json: {index_chapters}")

        foundations = dict(index_data["foundations"])
        checkpoints_localized: dict[str, dict[str, object]] = {}
        for ck, idx in foundations["checkpoints"].items():
            title_key = f"checkpoint_{ck}"
            plan_key = f"foundations_plan_{ck}"
            if title_key not in loc_en or title_key not in loc_ar:
                raise KeyError(f"Missing localization key {title_key!r}")
            if plan_key not in loc_en or plan_key not in loc_ar:
                raise KeyError(f"Missing localization key {plan_key!r}")
            checkpoints_localized[ck] = {
                "index": idx,
                "title_en": loc_en[title_key].strip(),
                "title_ar": loc_ar[title_key].strip(),
                "plan_en": loc_en[plan_key].strip(),
                "plan_ar": loc_ar[plan_key].strip(),
            }
        foundations["checkpoints_localized"] = checkpoints_localized

        tr_stats: dict[str, object] = {
            "occurrences": 0,
            "unique": set(),
            "missing": set(),
        }
        move_norm_stats: dict[str, int] = {
            "sequences_validated": 0,
            "castling_normalized": 0,
            "promotion_normalized": 0,
        }

        snippet_type_counts: Counter[str] = Counter()
        section_count = 0
        element_count = 0
        snippet_count = 0
        quiz_count = 0
        arrow_map_count = 0
        circle_map_count = 0

        chapters_out: list[dict[str, object]] = []

        for idx_chap in index_data["chapters"]:
            chap_id = idx_chap["chapter"]
            chap_entry = f"assets/flutter_assets/assets/course/chapters/{chap_id}.json"
            chap_raw = read_apk_json(zf, chap_entry)

            if chap_raw.get("chapter") != chap_id:
                raise AssertionError(f"Chapter mismatch in {chap_entry}: {chap_raw.get('chapter')}")

            idx_sections = idx_chap["sections"]
            raw_sections = chap_raw["sections"]
            if len(idx_sections) != len(raw_sections):
                raise AssertionError(f"Section count mismatch in {chap_id}")

            sections_out: list[dict[str, object]] = []
            for idx_sec, sec in zip(idx_sections, raw_sections):
                if idx_sec["section_title"] != sec["section_title"]:
                    raise AssertionError(
                        f"Section title mismatch in {chap_id}: "
                        f"{idx_sec['section_title']} vs {sec['section_title']}"
                    )
                section_count += 1

                display_title = sec["display_title"].strip()
                display_title_ar = translate_course_string(display_title, course_ar, loc_ar, tr_stats)

                intro_norm: list[str] = []
                intro_ar: list[str] = []
                for line in sec.get("introduction", []):
                    norm_line = line.strip()
                    intro_norm.append(norm_line)
                    intro_ar.append(translate_course_string(norm_line, course_ar, loc_ar, tr_stats))

                elements_out: list[dict[str, object]] = []
                for elem in sec["elements"]:
                    element_count += 1
                    elem_data = elem["data"]
                    display_name = elem_data["display_name"].strip()
                    display_name_ar = translate_course_string(display_name, course_ar, loc_ar, tr_stats)

                    snippets_out: list[dict[str, object]] = []
                    for snip_idx, snip in enumerate(elem_data["snippets"]):
                        snippet_count += 1
                        stype = snip["type"]
                        snippet_type_counts[stype] += 1

                        if not isinstance(snip.get("fen"), str) or not snip["fen"].strip():
                            raise AssertionError(f"Missing FEN in {chap_id}/{elem_data['name']}")

                        snip_out = dict(snip)
                        if "moves" in snip and snip["moves"] is not None:
                            snip_out["moves"] = normalize_and_validate_moves(
                                snip["fen"],
                                snip["moves"],
                                f"{chap_id}/{elem_data['name']}#{snip_idx}",
                                move_norm_stats,
                            )
                        if "comment" in snip:
                            comment_norm = snip["comment"].strip()
                            snip_out["comment"] = comment_norm
                            snip_out["comment_ar"] = translate_course_string(
                                comment_norm, course_ar, loc_ar, tr_stats
                            )

                        if "quiz" in snip:
                            quiz_count += 1
                            quiz = dict(snip["quiz"])
                            opts_norm: list[str] = []
                            opts_ar: list[str] = []
                            for opt in quiz["options"]:
                                opt_norm = opt.strip()
                                opts_norm.append(opt_norm)
                                opts_ar.append(
                                    translate_course_string(opt_norm, course_ar, loc_ar, tr_stats)
                                )
                            quiz["options"] = opts_norm
                            quiz["options_ar"] = opts_ar
                            snip_out["quiz"] = quiz

                        if "arrows" in snip:
                            arrow_map_count += 1
                        if "circles" in snip:
                            circle_map_count += 1

                        snippets_out.append(snip_out)

                    elements_out.append(
                        {
                            "type": elem["type"],
                            "data": {
                                "name": elem_data["name"],
                                "display_name": display_name,
                                "display_name_ar": display_name_ar,
                                "snippets": snippets_out,
                            },
                        }
                    )

                sections_out.append(
                    {
                        "section_title": sec["section_title"],
                        "display_title": display_title,
                        "display_title_ar": display_title_ar,
                        "introduction": intro_norm,
                        "introduction_ar": intro_ar,
                        "elements": elements_out,
                    }
                )

            chapters_out.append(
                {
                    "chapter": chap_id,
                    "sections": sections_out,
                }
            )

    # Strict runtime assertions
    assert len(chapters_out) == 14, f"Expected 14 chapters, got {len(chapters_out)}"
    assert section_count == 42, f"Expected 42 sections, got {section_count}"
    assert element_count == 162, f"Expected 162 elements, got {element_count}"
    assert snippet_count == 5297, f"Expected 5297 snippets, got {snippet_count}"
    assert dict(snippet_type_counts) == EXPECTED_SNIPPET_TYPES, (
        f"Snippet types mismatch: {dict(snippet_type_counts)} != {EXPECTED_SNIPPET_TYPES}"
    )
    assert quiz_count == 148, f"Expected 148 quizzes, got {quiz_count}"
    assert arrow_map_count == 3889, f"Expected 3889 arrow maps, got {arrow_map_count}"
    assert circle_map_count == 325, f"Expected 325 circle maps, got {circle_map_count}"
    assert tr_stats["occurrences"] == 3463, f"Expected 3463 occurrences, got {tr_stats['occurrences']}"
    assert len(tr_stats["unique"]) == 2963, f"Expected 2963 unique strings, got {len(tr_stats['unique'])}"
    assert len(tr_stats["missing"]) == 0, f"Missing Arabic translations: {tr_stats['missing']}"
    assert move_norm_stats["sequences_validated"] == 188, (
        f"Expected 188 validated move sequences, got {move_norm_stats['sequences_validated']}"
    )

    bundle = {
        "schema_version": 1,
        "source": "lotus_chess_4.0.6",
        "stats": {
            "chapters": len(chapters_out),
            "sections": section_count,
            "elements": element_count,
            "snippets": snippet_count,
            "snippet_types": dict(sorted(snippet_type_counts.items())),
            "quizzes": quiz_count,
            "arrows": arrow_map_count,
            "circles": circle_map_count,
            "arabic_occurrences_matched": tr_stats["occurrences"],
            "arabic_unique_matched": len(tr_stats["unique"]),
            "validated_move_sequences": move_norm_stats["sequences_validated"],
            "normalized_castling_moves": move_norm_stats["castling_normalized"],
            "normalized_promotion_moves": move_norm_stats["promotion_normalized"],
        },
        "foundations": foundations,
        "chapters": chapters_out,
    }

    payload = json.dumps(bundle, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode("utf-8")
    compressed = gzip.compress(payload, compresslevel=9, mtime=0)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(compressed)

    return {
        "out_path": str(out_path),
        "json_bytes": len(payload),
        "gz_bytes": len(compressed),
        "stats": bundle["stats"],
    }


def main() -> None:
    repo_root = default_repo_root()
    parser = argparse.ArgumentParser(description="ETL for Lotus 4.0.6 14-chapter curriculum + Arabic.")
    parser.add_argument("--apk", type=Path, default=default_apk_path(repo_root), help="Path to com.lotuschess.app.apk")
    parser.add_argument(
        "--out",
        type=Path,
        default=repo_root / "shared" / "content" / "courses_14ch.json.gz",
        help="Output .json.gz path",
    )
    args = parser.parse_args()
    summary = run_etl(args.apk, args.out)
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
