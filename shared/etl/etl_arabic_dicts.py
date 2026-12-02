"""Extract Arabic UI, opening-name, and course/endgame translation bundles from Lotus APK."""

from __future__ import annotations

import argparse
from collections import Counter
import gzip
import json
from pathlib import Path
import re
import zipfile


PLACEHOLDER_RE = re.compile(r"\{([A-Za-z0-9_]+)\}")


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


def write_deterministic_gz(path: Path, data: object) -> tuple[int, int]:
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode("utf-8")
    compressed = gzip.compress(payload, compresslevel=9, mtime=0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(compressed)
    return len(payload), len(compressed)


def run_etl(apk_path: Path, out_dir: Path) -> dict[str, object]:
    if not apk_path.is_file():
        raise FileNotFoundError(f"APK not found: {apk_path}")

    with zipfile.ZipFile(apk_path, "r") as zf:
        loc_en: dict[str, str] = read_apk_json(zf, "assets/flutter_assets/assets/localizations/en.json")
        loc_ar: dict[str, str] = read_apk_json(zf, "assets/flutter_assets/assets/localizations/ar.json")
        openings_ar_raw: dict[str, str] = read_apk_json(
            zf, "assets/flutter_assets/assets/databases/opening_name_translations/ar.json"
        )
        course_ar_raw: dict[str, str] = read_apk_json(
            zf, "assets/flutter_assets/assets/endgames/translations/ar.json"
        )
        course_index = read_apk_json(zf, "assets/flutter_assets/assets/course/index.json")

    # 1. arabic_ui.json.gz
    en_keys = set(loc_en.keys())
    ar_keys = set(loc_ar.keys())
    assert en_keys == ar_keys, f"Key mismatch: en_only={en_keys - ar_keys}, ar_only={ar_keys - en_keys}"
    assert len(loc_en) == 1365, f"Expected 1365 localization keys, got {len(loc_en)}"

    ui_strings: dict[str, dict[str, str]] = {}
    placeholder_mismatches: list[str] = []
    for k in sorted(en_keys):
        en_val = loc_en[k]
        ar_val = loc_ar[k]
        if Counter(PLACEHOLDER_RE.findall(en_val)) != Counter(PLACEHOLDER_RE.findall(ar_val)):
            placeholder_mismatches.append(k)
        ui_strings[k] = {"en": en_val, "ar": ar_val}

    assert not placeholder_mismatches, f"Placeholder mismatches in keys: {placeholder_mismatches}"

    ui_bundle = {
        "schema_version": 1,
        "source": "lotus_chess_4.0.6",
        "count": len(ui_strings),
        "placeholders_verified": True,
        "strings": ui_strings,
    }
    ui_json_b, ui_gz_b = write_deterministic_gz(out_dir / "arabic_ui.json.gz", ui_bundle)

    # 2. arabic_openings.json.gz
    openings_translations: dict[str, str] = {}
    for k, v in openings_ar_raw.items():
        tk = k.strip()
        tv = v.strip()
        if not tk or not tv:
            raise AssertionError(f"Empty opening translation entry: {k!r} -> {v!r}")
        if tk in openings_translations and openings_translations[tk] != tv:
            raise AssertionError(f"Conflicting trimmed opening key {tk!r}")
        openings_translations[tk] = tv

    assert len(openings_translations) >= 1767, (
        f"Expected >= 1767 opening translations, got {len(openings_translations)}"
    )

    openings_bundle = {
        "schema_version": 1,
        "source": "lotus_chess_4.0.6",
        "count": len(openings_translations),
        "translations": openings_translations,
    }
    op_json_b, op_gz_b = write_deterministic_gz(out_dir / "arabic_openings.json.gz", openings_bundle)

    # 3. arabic_course_translations.json.gz
    course_translations: dict[str, str] = {}
    for k, v in course_ar_raw.items():
        tk = k.strip()
        tv = v.strip()
        if not tk or not tv:
            raise AssertionError(f"Empty course translation entry: {k!r} -> {v!r}")
        if tk in course_translations and course_translations[tk] != tv:
            raise AssertionError(f"Conflicting trimmed course key {tk!r}")
        course_translations[tk] = tv

    assert len(course_translations) >= 3005, (
        f"Expected >= 3005 course translations, got {len(course_translations)}"
    )

    checkpoints_out: dict[str, dict[str, object]] = {}
    for ck, idx in course_index["foundations"]["checkpoints"].items():
        title_key = f"checkpoint_{ck}"
        plan_key = f"foundations_plan_{ck}"
        if title_key not in loc_en or title_key not in loc_ar:
            raise KeyError(f"Missing localization key {title_key!r}")
        if plan_key not in loc_en or plan_key not in loc_ar:
            raise KeyError(f"Missing localization key {plan_key!r}")
        checkpoints_out[ck] = {
            "index": idx,
            "en": loc_en[title_key].strip(),
            "ar": loc_ar[title_key].strip(),
            "plan_en": loc_en[plan_key].strip(),
            "plan_ar": loc_ar[plan_key].strip(),
        }

    course_bundle = {
        "schema_version": 1,
        "source": "lotus_chess_4.0.6",
        "count": len(course_translations),
        "trimmed_keys": True,
        "translations": course_translations,
        "checkpoints": checkpoints_out,
    }
    ct_json_b, ct_gz_b = write_deterministic_gz(
        out_dir / "arabic_course_translations.json.gz", course_bundle
    )

    return {
        "arabic_ui.json.gz": {"count": len(ui_strings), "json_bytes": ui_json_b, "gz_bytes": ui_gz_b},
        "arabic_openings.json.gz": {
            "count": len(openings_translations),
            "json_bytes": op_json_b,
            "gz_bytes": op_gz_b,
        },
        "arabic_course_translations.json.gz": {
            "count": len(course_translations),
            "checkpoints": len(checkpoints_out),
            "json_bytes": ct_json_b,
            "gz_bytes": ct_gz_b,
        },
    }


def main() -> None:
    repo_root = default_repo_root()
    parser = argparse.ArgumentParser(description="ETL for Lotus 4.0.6 Arabic dictionaries.")
    parser.add_argument("--apk", type=Path, default=default_apk_path(repo_root), help="Path to com.lotuschess.app.apk")
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=repo_root / "shared" / "content",
        help="Output directory for arabic_*.json.gz",
    )
    args = parser.parse_args()
    summary = run_etl(args.apk, args.out_dir)
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
