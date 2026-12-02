"""Pure Python 3 stdlib ETL for ChessMind canonical puzzles (>=150,000 deduplicated).

Combines and deduplicates puzzles from:
1. Lotus Chess 4.0.6 APK (assets/flutter_assets/assets/puzzles/*.csv, 312 gzipped CSVs)
2. Flutter & MAUI CC0 puzzle TSVs (chessmind/assets/data/puzzles/*.tsv.gz + puzzles_cc0.tsv.gz)
3. Lichess CC0 live stream (https://database.lichess.org/lichess_db_puzzle.csv.zst via curl | zstd -dc)

Contract compliance (shared/contracts/BACKEND_API_CONTRACT.md & openapi.json):
- fen is always 6-field FEN BEFORE moves_uci[0] (opponent setup move).
- moves_uci has len >= 2, validated for legality via sibling chess_validator.py.
- rating is integer clamped/validated in [200, 3200].
- themes contains ONLY canonical lowercase snake_case slugs from the 36-theme taxonomy.
- source is strictly one of {"lotus", "lichess", "curated"} ("lotus" prioritized on collision).
"""

from __future__ import annotations

import argparse
from collections import Counter
import csv
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from chess_validator import Position  # noqa: E402


DEFAULT_LICHESS_PUZZLE_URL = "https://database.lichess.org/lichess_db_puzzle.csv.zst"

CANONICAL_THEMES_36: frozenset[str] = frozenset(
    {
        "advanced_pawn",
        "attraction",
        "back_rank",
        "back_rank_mate",
        "bishop_endgame",
        "capturing_defender",
        "clearance",
        "deflection",
        "discovered_attack",
        "double_check",
        "endgame",
        "exposed_king",
        "fork",
        "hanging_piece",
        "interference",
        "intermezzo",
        "kingside_attack",
        "knight_endgame",
        "mate",
        "mate_in1",
        "mate_in2",
        "mate_in3",
        "opening",
        "pawn_endgame",
        "pin",
        "promotion",
        "queen_endgame",
        "queen_rook_endgame",
        "quiet_move",
        "rook_endgame",
        "sacrifice",
        "skewer",
        "smothered_mate",
        "trapped_piece",
        "x_ray_attack",
        "zugzwang",
    }
)

EXACT_TAG_MAP: dict[str, str] = {
    "advanced_pawn": "advanced_pawn",
    "advancedpawn": "advanced_pawn",
    "attraction": "attraction",
    "back_rank": "back_rank",
    "backrank": "back_rank",
    "back_rank_mate": "back_rank_mate",
    "backrankmate": "back_rank_mate",
    "bishop_endgame": "bishop_endgame",
    "bishopendgame": "bishop_endgame",
    "capturing_defender": "capturing_defender",
    "capturingdefender": "capturing_defender",
    "clearance": "clearance",
    "deflection": "deflection",
    "discovered_attack": "discovered_attack",
    "discoveredattack": "discovered_attack",
    "discovered_check": "discovered_attack",
    "discoveredcheck": "discovered_attack",
    "double_check": "double_check",
    "doublecheck": "double_check",
    "endgame": "endgame",
    "exposed_king": "exposed_king",
    "exposedking": "exposed_king",
    "fork": "fork",
    "hanging_piece": "hanging_piece",
    "hangingpiece": "hanging_piece",
    "interference": "interference",
    "intermezzo": "intermezzo",
    "kingside_attack": "kingside_attack",
    "kingsideattack": "kingside_attack",
    "knight_endgame": "knight_endgame",
    "knightendgame": "knight_endgame",
    "mate": "mate",
    "mate_in_1": "mate_in1",
    "mate_in1": "mate_in1",
    "matein1": "mate_in1",
    "mate_in_2": "mate_in2",
    "mate_in2": "mate_in2",
    "matein2": "mate_in2",
    "mate_in_3": "mate_in3",
    "mate_in3": "mate_in3",
    "matein3": "mate_in3",
    "mate_in_4": "mate",
    "mate_in4": "mate",
    "matein4": "mate",
    "mate_in_5": "mate",
    "mate_in5": "mate",
    "matein5": "mate",
    "opening": "opening",
    "pawn_endgame": "pawn_endgame",
    "pawnendgame": "pawn_endgame",
    "pin": "pin",
    "promotion": "promotion",
    "under_promotion": "promotion",
    "underpromotion": "promotion",
    "queen_endgame": "queen_endgame",
    "queenendgame": "queen_endgame",
    "queen_rook_endgame": "queen_rook_endgame",
    "queenrookendgame": "queen_rook_endgame",
    "quiet_move": "quiet_move",
    "quietmove": "quiet_move",
    "rook_endgame": "rook_endgame",
    "rookendgame": "rook_endgame",
    "sacrifice": "sacrifice",
    "skewer": "skewer",
    "smothered_mate": "smothered_mate",
    "smotheredmate": "smothered_mate",
    "trapped_piece": "trapped_piece",
    "trappedpiece": "trapped_piece",
    "x_ray_attack": "x_ray_attack",
    "xrayattack": "x_ray_attack",
    "zugzwang": "zugzwang",
}

PROMO_EQ_RE = re.compile(r"^([a-h][1-8][a-h][1-8])=([qrbnQRBN])$")
UCI_BASIC_RE = re.compile(r"^[a-h][1-8][a-h][1-8][qrbn]?$")
CAMEL_SPLIT_RE = re.compile(r"([a-z0-9])([A-Z])")
LOTUS_STEM_RE = re.compile(r"^([a-z0-9_]+)_(\d+)_(\d+)$")

KING_TO_ROOK_CASTLING = {
    ("w", "e1h1", "K", "R", 4, 7): "e1g1",
    ("w", "e1a1", "K", "R", 4, 0): "e1c1",
    ("b", "e8h8", "k", "r", 60, 63): "e8g8",
    ("b", "e8a8", "k", "r", 60, 56): "e8c8",
}


def default_repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def to_snake(raw: str) -> str:
    return CAMEL_SPLIT_RE.sub(r"\1_\2", raw.strip()).replace("-", "_").lower()


def normalize_canonical_themes(raw_tokens: list[str]) -> list[str]:
    """Map raw theme tokens strictly to canonical 36-theme snake_case slugs."""
    out: set[str] = set()
    for raw in raw_tokens:
        tok = raw.strip()
        if not tok:
            continue
        sn = to_snake(tok)
        compact = sn.replace("_", "")
        mapped = EXACT_TAG_MAP.get(sn) or EXACT_TAG_MAP.get(compact)
        if mapped is not None:
            out.add(mapped)
        elif sn in CANONICAL_THEMES_36:
            out.add(sn)
        elif sn.endswith("_mate") or compact.endswith("mate"):
            # Named mate patterns (e.g. arabianMate, operaMate, hookMate) -> canonical 'mate'
            out.add("mate")
    return sorted(out)


def normalize_fen_6(raw_fen: str) -> str:
    parts = raw_fen.strip().split()
    if len(parts) == 1:
        parts.extend(["w", "-", "-", "0", "1"])
    elif len(parts) == 2:
        parts.extend(["-", "-", "0", "1"])
    elif len(parts) == 3:
        parts.extend(["-", "0", "1"])
    elif len(parts) == 4:
        parts.extend(["0", "1"])
    elif len(parts) == 5:
        parts.append("1")
    elif len(parts) > 6:
        parts = parts[:6]
    return " ".join(parts)


def fen_4_key(fen_6: str) -> str:
    parts = fen_6.split()
    return " ".join(parts[:4])


def validate_and_normalize_moves(fen: str, raw_moves: list[str]) -> list[str] | None:
    """Validate move legality with chess_validator.Position (never play_uci) and normalize UCI."""
    if len(raw_moves) < 2:
        return None
    try:
        pos = Position.from_fen(fen, require_fullmove_ge_1=False)
    except Exception:
        return None

    normalized: list[str] = []
    for raw_mv in raw_moves:
        uci = raw_mv.strip()
        m_eq = PROMO_EQ_RE.match(uci)
        if m_eq:
            uci = m_eq.group(1).lower() + m_eq.group(2).lower()
        else:
            uci = uci.lower()
        if not UCI_BASIC_RE.match(uci):
            return None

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
                    break
        if uci not in legal:
            return None
        normalized.append(uci)
        pos = pos.apply_move(legal[uci])
    return normalized


def deterministic_lotus_id(fen4: str, moves_str: str) -> str:
    digest = hashlib.sha1(f"{fen4}|{moves_str}".encode("utf-8")).hexdigest()[:12]
    return f"lotus_{digest}"


def run_puzzles_etl(
    *,
    lotus_apk: Path,
    flutter_puzzles_dir: Path,
    flutter_cc0: Path,
    maui_cc0: Path,
    out_path: Path,
    lichess_url: str = DEFAULT_LICHESS_PUZZLE_URL,
    lichess_file: Path | None = None,
    lichess_limit: int = 35_000,
    offline_only: bool = False,
    summary_out: Path | None = None,
) -> dict[str, object]:
    t0 = time.monotonic()
    # Key: (fen4, " ".join(moves_uci))
    dedup: dict[tuple[str, str], dict[str, object]] = {}
    stats: Counter[str] = Counter()

    def register_puzzle(
        *,
        pid: str,
        fen6: str,
        fen4: str,
        rating: int,
        moves: list[str],
        themes: list[str],
        source: str,
    ) -> bool:
        moves_str = " ".join(moves)
        key = (fen4, moves_str)
        existing = dedup.get(key)
        if existing is not None:
            existing_themes: set[str] = existing["themes"]  # type: ignore[assignment]
            existing_themes.update(themes)
            stats[f"dedup_collisions_{source}"] += 1
            return False
        dedup[key] = {
            "id": pid,
            "fen": fen6,
            "rating": rating,
            "moves_uci": moves,
            "themes": set(themes),
            "source": source,
        }
        stats[f"added_{source}"] += 1
        return True

    # 1. Lotus 4.0.6 APK puzzles (312 gzipped CSVs)
    if lotus_apk.is_file():
        with zipfile.ZipFile(lotus_apk, "r") as zf:
            csv_names = sorted(
                n
                for n in zf.namelist()
                if n.startswith("assets/flutter_assets/assets/puzzles/") and n.endswith(".csv")
            )
            stats["lotus_csv_files"] = len(csv_names)
            for entry_name in csv_names:
                stem = Path(entry_name).stem
                m = LOTUS_STEM_RE.match(stem)
                raw_theme = m.group(1) if m else stem
                themes = normalize_canonical_themes([raw_theme])
                if not themes:
                    stats["lotus_dropped_no_theme"] += 1
                    continue

                raw_bytes = zf.read(entry_name)
                if len(raw_bytes) >= 2 and raw_bytes[0] == 0x1F and raw_bytes[1] == 0x8B:
                    text = gzip.decompress(raw_bytes).decode("utf-8", errors="replace")
                else:
                    text = raw_bytes.decode("utf-8", errors="replace")

                for line in text.splitlines():
                    s = line.strip()
                    if not s:
                        continue
                    stats["lotus_raw_rows"] += 1
                    cols = s.split(",")
                    if len(cols) < 3:
                        stats["lotus_invalid_row"] += 1
                        continue
                    fen6 = normalize_fen_6(cols[0])
                    fen4 = fen_4_key(fen6)
                    try:
                        rating = max(200, min(3200, int(cols[1].strip())))
                    except ValueError:
                        stats["lotus_invalid_rating"] += 1
                        continue
                    raw_moves = [mv for mv in cols[2].strip().split() if mv]
                    if len(raw_moves) < 2:
                        stats["lotus_short_moves"] += 1
                        continue
                    # Fast collision check before full chess validation when identical (fen4, raw_moves)
                    fast_key = (fen4, " ".join(m.lower() for m in raw_moves))
                    if fast_key in dedup:
                        existing_themes = dedup[fast_key]["themes"]  # type: ignore[assignment]
                        existing_themes.update(themes)
                        stats["dedup_collisions_lotus"] += 1
                        continue

                    moves = validate_and_normalize_moves(fen6, raw_moves)
                    if moves is None:
                        stats["lotus_illegal_moves"] += 1
                        continue
                    pid = deterministic_lotus_id(fen4, " ".join(moves))
                    register_puzzle(
                        pid=pid,
                        fen6=fen6,
                        fen4=fen4,
                        rating=rating,
                        moves=moves,
                        themes=themes,
                        source="lotus",
                    )
        print(
            f"[puzzles-etl] Lotus done: raw={stats['lotus_raw_rows']} unique={stats['added_lotus']} "
            f"illegal={stats['lotus_illegal_moves']} elapsed={time.monotonic() - t0:.1f}s",
            flush=True,
        )

    # 2. Flutter & MAUI CC0 TSVs
    tsv_sources: list[Path] = []
    if flutter_puzzles_dir.is_dir():
        tsv_sources.extend(sorted(flutter_puzzles_dir.glob("*.tsv.gz")))
    if flutter_cc0.is_file():
        tsv_sources.append(flutter_cc0)
    if maui_cc0.is_file() and maui_cc0.resolve() != flutter_cc0.resolve():
        tsv_sources.append(maui_cc0)

    stats["local_tsv_files"] = len(tsv_sources)
    for tsv_path in tsv_sources:
        with gzip.open(tsv_path, "rt", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                cols = line.rstrip("\r\n").split("\t")
                if len(cols) < 5:
                    continue
                stats["local_tsv_raw_rows"] += 1
                raw_pid, raw_fen, raw_moves_str, raw_rating, raw_themes_str = cols[:5]
                themes = normalize_canonical_themes(raw_themes_str.split())
                if not themes:
                    stats["local_tsv_dropped_no_theme"] += 1
                    continue
                fen6 = normalize_fen_6(raw_fen)
                fen4 = fen_4_key(fen6)
                try:
                    rating = max(200, min(3200, int(raw_rating.strip())))
                except ValueError:
                    stats["local_tsv_invalid_rating"] += 1
                    continue
                raw_moves = [mv for mv in raw_moves_str.strip().split() if mv]
                if len(raw_moves) < 2:
                    continue
                fast_key = (fen4, " ".join(m.lower() for m in raw_moves))
                if fast_key in dedup:
                    existing_themes = dedup[fast_key]["themes"]  # type: ignore[assignment]
                    existing_themes.update(themes)
                    stats["dedup_collisions_local_tsv"] += 1
                    continue
                moves = validate_and_normalize_moves(fen6, raw_moves)
                if moves is None:
                    stats["local_tsv_illegal_moves"] += 1
                    continue
                clean_pid = raw_pid.strip()
                pid = clean_pid if clean_pid.startswith("lichess_") else f"lichess_{clean_pid}"
                register_puzzle(
                    pid=pid,
                    fen6=fen6,
                    fen4=fen4,
                    rating=rating,
                    moves=moves,
                    themes=themes,
                    source="lichess",
                )

    print(
        f"[puzzles-etl] Local TSVs done: raw={stats['local_tsv_raw_rows']} "
        f"new_lichess={stats['added_lichess']} total_unique={len(dedup)} "
        f"elapsed={time.monotonic() - t0:.1f}s",
        flush=True,
    )

    # 3. Lichess CC0 Live Stream (or local .csv / .csv.zst)
    stream_added = 0
    if not offline_only and lichess_limit > 0:
        proc: subprocess.Popen[str] | None = None
        fh_stream = None
        try:
            if lichess_file is not None and lichess_file.is_file():
                if lichess_file.name.endswith(".zst"):
                    proc = subprocess.Popen(
                        ["zstd", "-dc", str(lichess_file)],
                        stdout=subprocess.PIPE,
                        text=True,
                        encoding="utf-8",
                        errors="replace",
                        bufsize=1024 * 64,
                    )
                    fh_stream = proc.stdout
                elif lichess_file.name.endswith(".gz"):
                    fh_stream = gzip.open(lichess_file, "rt", encoding="utf-8", errors="replace")
                else:
                    fh_stream = lichess_file.open("rt", encoding="utf-8", errors="replace")
            elif lichess_url:
                cmd = f"curl -fsSL '{lichess_url}' | zstd -dc"
                proc = subprocess.Popen(
                    ["bash", "-c", cmd],
                    stdout=subprocess.PIPE,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    bufsize=1024 * 64,
                )
                fh_stream = proc.stdout

            if fh_stream is not None:
                reader = csv.reader(fh_stream)
                for row in reader:
                    if not row or row[0] == "PuzzleId":
                        continue
                    if len(row) < 8:
                        continue
                    stats["lichess_stream_scanned"] += 1
                    raw_pid = row[0].strip()
                    raw_fen = row[1].strip()
                    raw_moves_str = row[2].strip()
                    raw_rating = row[3].strip()
                    raw_themes_str = row[7].strip()

                    themes = normalize_canonical_themes(raw_themes_str.split())
                    if not themes:
                        stats["lichess_stream_dropped_no_theme"] += 1
                        continue
                    try:
                        rating = int(raw_rating)
                    except ValueError:
                        continue
                    if rating < 200 or rating > 3200:
                        rating = max(200, min(3200, rating))

                    fen6 = normalize_fen_6(raw_fen)
                    fen4 = fen_4_key(fen6)
                    raw_moves = [mv for mv in raw_moves_str.split() if mv]
                    if len(raw_moves) < 2:
                        continue
                    fast_key = (fen4, " ".join(m.lower() for m in raw_moves))
                    if fast_key in dedup:
                        existing_themes = dedup[fast_key]["themes"]  # type: ignore[assignment]
                        existing_themes.update(themes)
                        stats["dedup_collisions_stream"] += 1
                        continue
                    moves = validate_and_normalize_moves(fen6, raw_moves)
                    if moves is None:
                        stats["lichess_stream_illegal_moves"] += 1
                        continue
                    pid = f"lichess_{raw_pid}"
                    if register_puzzle(
                        pid=pid,
                        fen6=fen6,
                        fen4=fen4,
                        rating=rating,
                        moves=moves,
                        themes=themes,
                        source="lichess",
                    ):
                        stream_added += 1
                        if stream_added >= lichess_limit:
                            break
        finally:
            if proc is not None:
                try:
                    proc.terminate()
                    proc.wait(timeout=3)
                except Exception:
                    proc.kill()
            elif fh_stream is not None:
                fh_stream.close()

        print(
            f"[puzzles-etl] Lichess stream done: scanned={stats['lichess_stream_scanned']} "
            f"added={stream_added} total_unique={len(dedup)} elapsed={time.monotonic() - t0:.1f}s",
            flush=True,
        )

    # Ensure globally unique IDs and deterministic ordering
    seen_ids: set[str] = set()
    theme_counts: Counter[str] = Counter()
    source_counts: Counter[str] = Counter()
    records: list[dict[str, object]] = []

    for item in sorted(dedup.values(), key=lambda x: (str(x["id"]), str(x["fen"]))):
        pid = str(item["id"])
        if pid in seen_ids:
            suffix = hashlib.sha1(f"{item['fen']}|{' '.join(item['moves_uci'])}".encode("utf-8")).hexdigest()[:6]  # type: ignore[arg-type]
            pid = f"{pid}_{suffix}"
        seen_ids.add(pid)
        themes_sorted = sorted(item["themes"])  # type: ignore[arg-type]
        assert themes_sorted, f"Puzzle {pid} has empty themes"
        assert set(themes_sorted).issubset(CANONICAL_THEMES_36), f"Non-canonical theme in {pid}: {themes_sorted}"
        src = str(item["source"])
        assert src in ("lotus", "lichess", "curated"), f"Invalid source {src}"
        for th in themes_sorted:
            theme_counts[th] += 1
        source_counts[src] += 1
        records.append(
            {
                "id": pid,
                "fen": str(item["fen"]),
                "rating": int(item["rating"]),  # type: ignore[arg-type]
                "moves_uci": list(item["moves_uci"]),  # type: ignore[arg-type]
                "themes": themes_sorted,
                "source": src,
            }
        )

    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = out_path.with_name(out_path.name + ".tmp")
    with gzip.GzipFile(filename=str(tmp_out), mode="wb", compresslevel=6, mtime=0) as gz:
        for rec in records:
            line_bytes = (json.dumps(rec, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
            gz.write(line_bytes)
    os.replace(tmp_out, out_path)

    summary = {
        "total_puzzles": len(records),
        "by_source": dict(sorted(source_counts.items())),
        "theme_taxonomy_count": len(theme_counts),
        "themes_distribution": dict(sorted(theme_counts.items())),
        "stats": dict(sorted(stats.items())),
        "stream_added": stream_added,
        "elapsed_seconds": round(time.monotonic() - t0, 2),
        "output_path": str(out_path),
        "output_bytes": out_path.stat().st_size,
    }
    if summary_out is not None:
        summary_out.parent.mkdir(parents=True, exist_ok=True)
        summary_out.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    return summary


def main() -> int:
    root = default_repo_root()
    parser = argparse.ArgumentParser(description="ETL ChessMind puzzles into canonical JSONL.GZ")
    parser.add_argument(
        "--lotus-apk",
        type=Path,
        default=root / "reference" / "Lotus+Chess+–+Trainer_4.0.6_APKPure" / "com.lotuschess.app.apk",
    )
    parser.add_argument("--flutter-puzzles-dir", type=Path, default=root / "chessmind" / "assets" / "data" / "puzzles")
    parser.add_argument("--flutter-cc0", type=Path, default=root / "chessmind" / "assets" / "data" / "puzzles_cc0.tsv.gz")
    parser.add_argument(
        "--maui-cc0",
        type=Path,
        default=root / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "puzzles_cc0.tsv.gz",
    )
    parser.add_argument("--lichess-url", type=str, default=DEFAULT_LICHESS_PUZZLE_URL)
    parser.add_argument("--lichess-file", type=Path, default=None)
    parser.add_argument("--lichess-limit", type=int, default=35_000)
    parser.add_argument("--offline-only", action="store_true")
    parser.add_argument("--out", type=Path, required=True, help="Output .jsonl.gz path")
    parser.add_argument("--summary-out", type=Path, default=None)
    args = parser.parse_args()

    summary = run_puzzles_etl(
        lotus_apk=args.lotus_apk,
        flutter_puzzles_dir=args.flutter_puzzles_dir,
        flutter_cc0=args.flutter_cc0,
        maui_cc0=args.maui_cc0,
        out_path=args.out,
        lichess_url=args.lichess_url,
        lichess_file=args.lichess_file,
        lichess_limit=args.lichess_limit,
        offline_only=args.offline_only,
        summary_out=args.summary_out,
    )
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    if int(summary["total_puzzles"]) < 150_000:
        raise RuntimeError(f"Expected >= 150,000 puzzles, got {summary['total_puzzles']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
