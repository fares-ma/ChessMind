"""Build the ChessMind Mega SQLite/FTS5 database (puzzles >=150K, openings >=250K, Syzygy cache, sync state)."""

from __future__ import annotations

import argparse
from collections import defaultdict
import gzip
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import zipfile

try:
    import chess  # type: ignore
except ImportError:
    chess = None

sys.path.insert(0, str(Path(__file__).resolve().parent))
from chess_validator import Position, has_arabic_script  # noqa: E402


DEFAULT_LICHESS_PGN_URL = "https://database.lichess.org/standard/lichess_db_standard_rated_2014-01.pgn.zst"

MOVE_NUM_RE = re.compile(r"\d+\.+")
COMMENT_RE = re.compile(r"\{[^}]*\}|\([^)]*\)|\$[0-9]+|[!?]+")

THEME_ALIASES: dict[str, list[str]] = {
    "advancedPawn": ["advanced_pawn", "advancedPawn"],
    "attraction": ["attraction"],
    "backRankMate": ["back_rank", "backRankMate"],
    "bishopEndgame": ["bishop_endgame", "bishopEndgame"],
    "capturingDefender": ["capturing_defender", "capturingDefender"],
    "clearance": ["clearance"],
    "deflection": ["deflection"],
    "discoveredAttack": ["discovered_attack", "discoveredAttack"],
    "doubleCheck": ["double_check", "doubleCheck"],
    "endgame": ["endgame"],
    "exposedKing": ["exposed_king", "exposedKing"],
    "fork": ["fork"],
    "hangingPiece": ["hanging_piece", "hangingPiece"],
    "interference": ["interference", "intermezzo"],
    "intermezzo": ["intermezzo"],
    "kingsideAttack": ["kingside_attack", "kingsideAttack"],
    "knightEndgame": ["knight_endgame", "knightEndgame"],
    "mate": ["mate", "mateIn1", "mateIn2", "mateIn3"],
    "mateIn1": ["mate_in_1", "mate", "mateIn1"],
    "mateIn2": ["mate_in_2", "mate", "mateIn2"],
    "mateIn3": ["mate_in_3", "mate", "mateIn3"],
    "mateIn4": ["mate_in_4", "mate", "mateIn4"],
    "opening": ["opening"],
    "pawnEndgame": ["pawn_endgame", "pawnEndgame"],
    "pin": ["pin"],
    "promotion": ["promotion"],
    "queenEndgame": ["queen_endgame", "queenEndgame"],
    "queenRookEndgame": ["queen_rook_endgame", "queenRookEndgame"],
    "quietMove": ["quiet_move", "quietMove"],
    "rookEndgame": ["rook_endgame", "rookEndgame"],
    "sacrifice": ["sacrifice"],
    "skewer": ["skewer"],
    "smotheredMate": ["smothered_mate", "smotheredMate"],
    "trappedPiece": ["trapped_piece", "trappedPiece"],
    "xRayAttack": ["x_ray_attack", "xRayAttack"],
    "zugzwang": ["zugzwang"],
}

ARABIC_SEARCH_ALIASES: list[tuple[str, str]] = [
    ("sicilian", "الدفاع الصقلي صقلي صقلية"),
    ("french", "الدفاع الفرنسي فرنسي فرنسية"),
    ("italian", "الافتتاح الإيطالي ايطالي ايطالية إيطالية"),
    ("ruy lopez", "روي لوبيز الإسباني اسباني إسبانية اسبانية"),
    ("spanish", "الإسباني اسباني اسبانية إسبانية"),
    ("caro-kann", "كارو كان كاروكان"),
    ("scandinavian", "الدفاع الاسكندنافي اسكندنافي اسكندنافية"),
    ("pirc", "دفاع بيرك بيرتس"),
    ("alekhine", "دفاع أليخين اليخين"),
    ("queen's gambit", "غامبيت الوزير جامبيت الوزير"),
    ("king's gambit", "غامبيت الملك جامبيت الملك"),
    ("king's indian", "الهندي الملكي"),
    ("nimzo-indian", "نيمزو هندي"),
    ("grünfeld", "دفاع غرونفيلد غرونفيلد"),
    ("grunfeld", "دفاع غرونفيلد غرونفيلد"),
    ("london", "نظام لندن"),
    ("slav", "الدفاع السلافي سلافي سلافية"),
    ("dutch", "الدفاع الهولندي هولندي هولندية"),
    ("scotch", "الافتتاح الاسكتلندي اسكتلندي اسكتلندية"),
    ("vienna", "افتتاح فيينا فيينا"),
    ("petrov", "دفاع بتروف بتروف"),
    ("philidor", "دفاع فيليدور فيليدور"),
    ("english", "الافتتاح الإنجليزي انجليزي إنجليزية انجليزية"),
    ("catalan", "الافتتاح الكتالوني كتالوني كتالونية"),
    ("benoni", "دفاع بينوني بينوني"),
    ("evans gambit", "غامبيت إيفانز إيفانز"),
]


def default_repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def to_snake(name: str) -> str:
    s1 = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name.strip())
    return s1.replace("-", "_").lower()


def to_camel(snake: str) -> str:
    parts = [p for p in snake.split("_") if p]
    if not parts:
        return snake
    return parts[0] + "".join(p.capitalize() for p in parts[1:])


def expand_themes(raw_themes: list[str]) -> list[str]:
    out: list[str] = []
    seen: set[str] = set()
    for t in raw_themes:
        t = t.strip()
        if not t:
            continue
        sn = to_snake(t)
        cm = to_camel(sn)
        candidates = [t, sn, cm]
        if cm in THEME_ALIASES:
            candidates.extend(THEME_ALIASES[cm])
        if sn in THEME_ALIASES:
            candidates.extend(THEME_ALIASES[sn])
        for c in candidates:
            if c and c not in seen:
                seen.add(c)
                out.append(c)
    return out


def normalize_fen_6(fen: str) -> str:
    parts = fen.strip().split()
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
    return " ".join(parts[:6])


def fen_4_key(fen: str) -> str:
    parts = fen.strip().split()
    if len(parts) >= 4:
        return " ".join(parts[:4])
    return " ".join(normalize_fen_6(fen).split()[:4])


def build_arabic_aliases(name_en: str, name_ar: str) -> str:
    tokens = [name_ar]
    cleaned = name_ar.replace("ال", "").replace("ة", "ه").replace("ى", "ي")
    if cleaned != name_ar:
        tokens.append(cleaned)
    low_en = name_en.lower()
    for needle, alias_str in ARABIC_SEARCH_ALIASES:
        if needle in low_en:
            tokens.append(alias_str)
    return " ".join(dict.fromkeys(tokens))


def translate_opening_ar(name_en: str, ar_map: dict[str, str]) -> str:
    if name_en in ar_map and has_arabic_script(ar_map[name_en]):
        return ar_map[name_en]
    # Try progressive prefix split on ':' or ','
    for sep in (":", ","):
        if sep in name_en:
            prefix = name_en.split(sep, 1)[0].strip()
            suffix = name_en.split(sep, 1)[1].strip()
            if prefix in ar_map and has_arabic_script(ar_map[prefix]):
                return f"{ar_map[prefix]}: {suffix}"
    low = name_en.lower()
    for needle, _ in ARABIC_SEARCH_ALIASES:
        if needle in low:
            if needle == "sicilian":
                first_ar = "الدفاع الصقلي"
            elif needle == "french":
                first_ar = "الدفاع الفرنسي"
            elif needle == "italian":
                first_ar = "الافتتاح الإيطالي"
            elif needle == "ruy lopez":
                first_ar = "روي لوبيز"
            elif needle == "spanish":
                first_ar = "الافتتاح الإسباني"
            elif needle == "caro-kann":
                first_ar = "دفاع كارو-كان"
            elif needle == "queen's gambit":
                first_ar = "غامبيت الوزير"
            elif needle == "king's gambit":
                first_ar = "غامبيت الملك"
            elif needle == "english":
                first_ar = "الافتتاح الإنجليزي"
            elif needle == "london":
                first_ar = "نظام لندن"
            else:
                first_ar = "افتتاحية"
            return f"{first_ar} — {name_en}"
    return f"افتتاحية {name_en}"


def validate_puzzle_fast(fen: str, moves: list[str]) -> bool:
    if len(moves) < 2:
        return False
    if chess is not None:
        try:
            board = chess.Board(fen)
            for uci in moves:
                mv = chess.Move.from_uci(uci)
                if mv not in board.legal_moves:
                    return False
                board.push(mv)
            return True
        except Exception:
            return False
    try:
        pos = Position.from_fen(fen, require_fullmove_ge_1=False)
        for uci in moves:
            pos = pos.play_uci(uci)
        return True
    except Exception:
        return False


def ingest_puzzles(
    lotus_apk: Path,
    flutter_puzzles_dir: Path,
    flutter_cc0_path: Path,
) -> list[tuple[str, str, int, str, str, str]]:
    """Return deduplicated list of (id, fen, rating, moves_uci_space, themes_space, source)."""
    dedup: dict[tuple[str, str], dict[str, object]] = {}

    if lotus_apk.is_file():
        with zipfile.ZipFile(lotus_apk, "r") as zf:
            csv_names = sorted(
                n for n in zf.namelist()
                if n.startswith("assets/flutter_assets/assets/puzzles/") and n.endswith(".csv")
            )
            for idx_file, entry_name in enumerate(csv_names):
                stem = Path(entry_name).stem  # e.g. advanced_pawn_1000_1200
                m = re.match(r"^([a-z0-9_]+)_(\d+)_(\d+)$", stem)
                file_theme = m.group(1) if m else stem
                raw = zf.read(entry_name)
                if len(raw) >= 2 and raw[0] == 0x1F and raw[1] == 0x8B:
                    text = gzip.decompress(raw).decode("utf-8", errors="replace")
                else:
                    text = raw.decode("utf-8", errors="replace")
                for row_idx, line in enumerate(text.splitlines()):
                    line = line.strip()
                    if not line:
                        continue
                    cols = line.split(",")
                    if len(cols) < 3:
                        continue
                    fen = normalize_fen_6(cols[0])
                    try:
                        rating = int(cols[1].strip())
                    except ValueError:
                        continue
                    rating = max(200, min(3200, rating))
                    moves = [mv.strip().lower() for mv in cols[2].strip().split() if mv.strip()]
                    if len(moves) < 2:
                        continue
                    key = (fen, " ".join(moves))
                    themes = expand_themes([file_theme])
                    if key in dedup:
                        existing_themes: set[str] = dedup[key]["themes"]  # type: ignore[assignment]
                        existing_themes.update(themes)
                    else:
                        if not validate_puzzle_fast(fen, moves):
                            continue
                        pid = f"lotus_{file_theme}_{idx_file:03d}_{row_idx:04d}"
                        dedup[key] = {
                            "id": pid,
                            "fen": fen,
                            "rating": rating,
                            "moves": " ".join(moves),
                            "themes": set(themes),
                            "source": "lotus",
                        }

    tsv_files: list[Path] = []
    if flutter_puzzles_dir.is_dir():
        tsv_files.extend(sorted(flutter_puzzles_dir.glob("*.tsv.gz")))
    if flutter_cc0_path.is_file():
        tsv_files.append(flutter_cc0_path)

    for tsv_path in tsv_files:
        with gzip.open(tsv_path, "rt", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                cols = line.rstrip("\r\n").split("\t")
                if len(cols) < 5:
                    continue
                pid, raw_fen, raw_moves, raw_rating, raw_themes_str = cols[:5]
                fen = normalize_fen_6(raw_fen)
                try:
                    rating = max(200, min(3200, int(raw_rating.strip())))
                except ValueError:
                    continue
                moves = [mv.strip().lower() for mv in raw_moves.strip().split() if mv.strip()]
                if len(moves) < 2:
                    continue
                key = (fen, " ".join(moves))
                themes = expand_themes(raw_themes_str.split())
                if key in dedup:
                    existing_themes = dedup[key]["themes"]  # type: ignore[assignment]
                    existing_themes.update(themes)
                else:
                    if not validate_puzzle_fast(fen, moves):
                        continue
                    clean_id = pid.strip() or f"lichess_{len(dedup)}"
                    dedup[key] = {
                        "id": f"lichess_{clean_id}" if not clean_id.startswith("lichess_") else clean_id,
                        "fen": fen,
                        "rating": rating,
                        "moves": " ".join(moves),
                        "themes": set(themes or ["tactic"]),
                        "source": "lichess",
                    }

    rows: list[tuple[str, str, int, str, str, str]] = []
    seen_ids: set[str] = set()
    for item in dedup.values():
        pid = str(item["id"])
        if pid in seen_ids:
            pid = f"{pid}_{len(seen_ids)}"
        seen_ids.add(pid)
        themes_sorted = " ".join(sorted(item["themes"]))  # type: ignore[arg-type]
        rows.append((
            pid,
            str(item["fen"]),
            int(item["rating"]),  # type: ignore[arg-type]
            str(item["moves"]),
            themes_sorted,
            str(item["source"]),
        ))
    return rows


def load_opening_dictionaries(
    eco_gz: Path,
    lotus_apk: Path,
    arabic_openings_gz: Path,
) -> tuple[dict[str, tuple[str, str]], dict[str, str]]:
    """Returns ({fen_key: (eco, name_en)}, {name_en: name_ar})."""
    ar_map: dict[str, str] = {}
    if arabic_openings_gz.is_file():
        with gzip.open(arabic_openings_gz, "rt", encoding="utf-8") as fh:
            obj = json.load(fh)
            ar_map = dict(obj.get("translations", {}))

    fen_to_eco: dict[str, tuple[str, str]] = {}

    # 1. Load ECO openings (UCI lines from startpos)
    if eco_gz.is_file() and chess is not None:
        with gzip.open(eco_gz, "rt", encoding="utf-8") as fh:
            for line in fh:
                cols = line.rstrip("\r\n").split("\t")
                if len(cols) < 3:
                    continue
                eco, name_en, uci_seq = cols[0].strip(), cols[1].strip(), cols[2].strip()
                board = chess.Board()
                ok = True
                for uci in uci_seq.split():
                    try:
                        mv = chess.Move.from_uci(uci)
                        if mv not in board.legal_moves:
                            ok = False
                            break
                        board.push(mv)
                    except Exception:
                        ok = False
                        break
                if ok:
                    fk = fen_4_key(board.fen())
                    fen_to_eco[fk] = (eco, name_en)

    # 2. Load Lotus opening_names.txt (fen_4;name_en)
    if lotus_apk.is_file():
        with zipfile.ZipFile(lotus_apk, "r") as zf:
            if "assets/flutter_assets/assets/databases/opening_names.txt" in zf.namelist():
                txt = zf.read("assets/flutter_assets/assets/databases/opening_names.txt").decode("utf-8", errors="replace")
                for line in txt.splitlines():
                    if ";" not in line:
                        continue
                    fk_raw, name_en = line.split(";", 1)
                    fk = " ".join(fk_raw.strip().split()[:4])
                    name_en = name_en.strip()
                    if fk and name_en and fk not in fen_to_eco:
                        eco = "A00"
                        low = name_en.lower()
                        if "sicilian" in low:
                            eco = "B20"
                        elif "french" in low:
                            eco = "C00"
                        elif "caro-kann" in low:
                            eco = "B10"
                        elif "ruy lopez" in low or "spanish" in low:
                            eco = "C60"
                        elif "italian" in low:
                            eco = "C50"
                        elif "queen's gambit" in low:
                            eco = "D06"
                        elif "king's indian" in low:
                            eco = "E60"
                        elif "english" in low:
                            eco = "A10"
                        fen_to_eco[fk] = (eco, name_en)

    # Startpos seed
    start_fk = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -"
    fen_to_eco.setdefault(start_fk, ("A00", "Starting Position"))
    return fen_to_eco, ar_map


def stream_pgn_openings(
    pgn_source: str,
    fen_to_eco: dict[str, tuple[str, str]],
    target_rows: int = 265_000,
    min_games: int = 120_000,
    max_games: int = 450_000,
    max_plies: int = 18,
) -> dict[tuple[str, str], list[object]]:
    """Stream Lichess PGN (.pgn.zst URL or local file) and aggregate Elo-banded openings."""
    if chess is None:
        raise RuntimeError("python-chess is required for fast PGN opening replay")

    # Key: (fen_key, elo_band) -> [fen_full, eco, name_en, w, d, b, elo_sum, moves_list, cand_dict]
    # cand_dict: {uci: [san, w, d, b, elo_sum]}
    agg: dict[tuple[str, str], list[object]] = {}
    transition_cache: dict[tuple[str, str], tuple[str, str, str]] = {}
    legal_san_cache_limit = 200_000

    if pgn_source.startswith("http://") or pgn_source.startswith("https://"):
        cmd = f"curl -fsSL '{pgn_source}' | zstdcat"
        proc = subprocess.Popen(["bash", "-c", cmd], stdout=subprocess.PIPE, text=True, encoding="utf-8", errors="replace", bufsize=1024 * 64)
    elif pgn_source.endswith(".zst"):
        proc = subprocess.Popen(["zstdcat", pgn_source], stdout=subprocess.PIPE, text=True, encoding="utf-8", errors="replace", bufsize=1024 * 64)
    else:
        proc = subprocess.Popen(["cat", pgn_source], stdout=subprocess.PIPE, text=True, encoding="utf-8", errors="replace", bufsize=1024 * 64)

    assert proc.stdout is not None
    headers: dict[str, str] = {}
    movetext_lines: list[str] = []
    games_processed = 0

    def process_game(h: dict[str, str], mtext: str) -> None:
        nonlocal games_processed
        res = h.get("Result", "*")
        if res == "1-0":
            w_inc, d_inc, b_inc = 1, 0, 0
        elif res == "0-1":
            w_inc, d_inc, b_inc = 0, 0, 1
        elif res == "1/2-1/2":
            w_inc, d_inc, b_inc = 0, 1, 0
        else:
            return

        try:
            w_elo = int(h.get("WhiteElo", "1500"))
            b_elo = int(h.get("BlackElo", "1500"))
        except ValueError:
            return
        avg_elo = (w_elo + b_elo) // 2
        if avg_elo < 1400:
            band = "under1400"
        elif avg_elo <= 1900:
            band = "1400_1900"
        else:
            band = "1900_plus"

        cleaned = COMMENT_RE.sub("", mtext)
        cleaned = MOVE_NUM_RE.sub(" ", cleaned)
        tokens = [
            tok for tok in cleaned.split()
            if tok and tok not in ("1-0", "0-1", "1/2-1/2", "*")
        ][:max_plies]
        if len(tokens) < 2:
            return

        board = chess.Board()
        cur_fk = fen_4_key(board.fen())
        cur_fen_full = board.fen()
        cur_eco = h.get("ECO", "A00").strip() or "A00"
        cur_name = h.get("Opening", "").strip()
        prefix_uci: list[str] = []

        # Track seen eco name along line
        active_eco, active_name = fen_to_eco.get(cur_fk, (cur_eco, cur_name or "Chess Opening"))

        for san in tokens:
            tkey = (cur_fen_full, san)
            cached = transition_cache.get(tkey)
            if cached is None:
                try:
                    mv = board.parse_san(san)
                except Exception:
                    break
                uci = mv.uci()
                board.push(mv)
                next_fen_full = board.fen()
                next_fk = fen_4_key(next_fen_full)
                if len(transition_cache) < legal_san_cache_limit:
                    transition_cache[tkey] = (uci, next_fen_full, next_fk)
            else:
                uci, next_fen_full, next_fk = cached
                board.set_fen(next_fen_full)

            if next_fk in fen_to_eco:
                active_eco, active_name = fen_to_eco[next_fk]
            elif not cur_name:
                pass
            elif len(prefix_uci) >= 2 and active_name == "Starting Position":
                active_eco, active_name = cur_eco, cur_name

            # Record transition cur_fk -> uci for both bracket and 'all'
            for eb in (band, "all"):
                akey = (cur_fk, eb)
                entry = agg.get(akey)
                if entry is None:
                    c_eco, c_name = fen_to_eco.get(cur_fk, (active_eco, active_name if active_name != "Starting Position" else (cur_name or "Chess Opening")))
                    entry = [cur_fen_full, c_eco, c_name, 0, 0, 0, 0, list(prefix_uci), {}]
                    agg[akey] = entry
                elif entry[2] in ("Starting Position", "Chess Opening") and cur_name:
                    entry[1] = cur_eco
                    entry[2] = cur_name
                entry[3] += w_inc  # type: ignore[operator]
                entry[4] += d_inc  # type: ignore[operator]
                entry[5] += b_inc  # type: ignore[operator]
                entry[6] += avg_elo  # type: ignore[operator]
                cands: dict[str, list[object]] = entry[8]  # type: ignore[assignment]
                cand = cands.get(uci)
                if cand is None:
                    cands[uci] = [san, w_inc, d_inc, b_inc, avg_elo]
                else:
                    cand[1] += w_inc  # type: ignore[operator]
                    cand[2] += d_inc  # type: ignore[operator]
                    cand[3] += b_inc  # type: ignore[operator]
                    cand[4] += avg_elo  # type: ignore[operator]

            prefix_uci.append(uci)
            cur_fk = next_fk
            cur_fen_full = next_fen_full

        games_processed += 1

    try:
        for line in proc.stdout:
            s = line.strip()
            if s.startswith("["):
                if movetext_lines and headers:
                    process_game(headers, " ".join(movetext_lines))
                    headers = {}
                    movetext_lines = []
                    if (games_processed >= min_games and len(agg) >= target_rows) or games_processed >= max_games:
                        break
                    if games_processed % 25000 == 0:
                        print(f"[openings-etl] games={games_processed}, unique_rows={len(agg)}", flush=True)
                m = re.match(r'^\[([A-Za-z0-9_]+)\s+"([^"]*)"\]$', s)
                if m:
                    headers[m.group(1)] = m.group(2)
            elif s:
                movetext_lines.append(s)
        if movetext_lines and headers and not ((games_processed >= min_games and len(agg) >= target_rows) or games_processed >= max_games):
            process_game(headers, " ".join(movetext_lines))
    finally:
        try:
            proc.terminate()
            proc.wait(timeout=3)
        except Exception:
            proc.kill()

    print(f"[openings-etl] finished streaming: games={games_processed}, rows={len(agg)}", flush=True)
    return agg


def seed_opening_shards(
    shards_dir: Path,
    fen_to_eco: dict[str, tuple[str, str]],
    agg: dict[tuple[str, str], list[object]],
) -> None:
    """Also fold Flutter's 64 opening_shards into `all` and `1400_1900` so exact shard stats exist."""
    if not shards_dir.is_dir() or chess is None:
        return
    for gz_path in sorted(shards_dir.glob("*.tsv.gz")):
        with gzip.open(gz_path, "rt", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                cols = line.rstrip("\r\n").split("\t")
                if len(cols) < 8:
                    continue
                prefix_raw, uci, san = cols[0].strip(), cols[1].strip(), cols[2].strip()
                try:
                    w, d, b, avg_elo = int(cols[3]), int(cols[4]), int(cols[5]), int(cols[6])
                except ValueError:
                    continue
                board = chess.Board()
                prefix_list = [m for m in prefix_raw.split() if m]
                ok = True
                for mv_uci in prefix_list:
                    try:
                        board.push(chess.Move.from_uci(mv_uci))
                    except Exception:
                        ok = False
                        break
                if not ok:
                    continue
                fen_full = board.fen()
                fk = fen_4_key(fen_full)
                eco, name_en = fen_to_eco.get(fk, ("A00", "Chess Opening"))
                band = "under1400" if avg_elo < 1400 else ("1400_1900" if avg_elo <= 1900 else "1900_plus")
                tot = w + d + b
                for eb in (band, "all"):
                    akey = (fk, eb)
                    entry = agg.get(akey)
                    if entry is None:
                        entry = [fen_full, eco, name_en, w, d, b, avg_elo * tot, prefix_list, {uci: [san, w, d, b, avg_elo * tot]}]
                        agg[akey] = entry


def write_sqlite_db(
    out_db: Path,
    puzzle_rows: list[tuple[str, str, int, str, str, str]],
    opening_agg: dict[tuple[str, str], list[object]],
    ar_map: dict[str, str],
) -> tuple[int, int]:
    out_db.parent.mkdir(parents=True, exist_ok=True)
    tmp_db = out_db.with_suffix(".db.tmp")
    if tmp_db.exists():
        tmp_db.unlink()

    conn = sqlite3.connect(str(tmp_db))
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA synchronous=NORMAL")
    conn.execute("PRAGMA temp_store=MEMORY")
    conn.execute("PRAGMA cache_size=-65536")

    conn.executescript(
        """
        CREATE TABLE puzzles (
            id TEXT PRIMARY KEY,
            fen TEXT NOT NULL,
            rating INTEGER NOT NULL,
            moves_uci TEXT NOT NULL,
            themes TEXT NOT NULL,
            source TEXT NOT NULL
        );
        CREATE INDEX idx_puzzles_rating ON puzzles(rating);
        CREATE INDEX idx_puzzles_source ON puzzles(source);

        CREATE VIRTUAL TABLE puzzles_fts USING fts5(
            id,
            themes,
            source,
            content='puzzles',
            content_rowid='rowid'
        );

        CREATE TABLE openings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            fen TEXT NOT NULL,
            fen_key TEXT NOT NULL,
            eco TEXT NOT NULL,
            name_en TEXT NOT NULL,
            name_ar TEXT NOT NULL,
            elo_band TEXT NOT NULL,
            white_wins INTEGER NOT NULL,
            draws INTEGER NOT NULL,
            black_wins INTEGER NOT NULL,
            total_games INTEGER NOT NULL,
            avg_elo INTEGER NOT NULL,
            moves_uci TEXT NOT NULL,
            top_moves_json TEXT NOT NULL,
            search_aliases TEXT NOT NULL
        );
        CREATE INDEX idx_openings_fen_band ON openings(fen_key, elo_band);
        CREATE INDEX idx_openings_band_games ON openings(elo_band, total_games DESC);
        CREATE INDEX idx_openings_moves_band ON openings(moves_uci, elo_band);

        CREATE VIRTUAL TABLE openings_fts USING fts5(
            eco,
            name_en,
            name_ar,
            search_aliases,
            content='openings',
            content_rowid='id'
        );

        CREATE TABLE syzygy_cache (
            fen_key TEXT PRIMARY KEY,
            response_json TEXT NOT NULL,
            cached_at TEXT NOT NULL
        );

        CREATE TABLE daily_puzzles (
            date_utc TEXT PRIMARY KEY,
            puzzle_json TEXT NOT NULL,
            source TEXT NOT NULL,
            fetched_at TEXT NOT NULL
        );

        CREATE TABLE sync_states (
            user_id TEXT PRIMARY KEY,
            schema_version INTEGER NOT NULL,
            server_updated_at TEXT NOT NULL,
            state_json TEXT NOT NULL
        );
        """
    )

    conn.executemany(
        "INSERT INTO puzzles (id, fen, rating, moves_uci, themes, source) VALUES (?, ?, ?, ?, ?, ?)",
        puzzle_rows,
    )
    conn.execute("INSERT INTO puzzles_fts(puzzles_fts) VALUES ('rebuild')")

    opening_rows: list[tuple[object, ...]] = []
    for (fk, band), entry in opening_agg.items():
        fen_full, eco, name_en, w, d, b, elo_sum, prefix_list, cands = entry  # type: ignore[misc]
        tot = int(w) + int(d) + int(b)  # type: ignore[arg-type]
        if tot <= 0 or not cands:
            continue
        avg_elo = max(400, min(3200, int(elo_sum) // tot))  # type: ignore[arg-type]
        sorted_cands = sorted(
            cands.items(),  # type: ignore[attr-defined]
            key=lambda kv: int(kv[1][1]) + int(kv[1][2]) + int(kv[1][3]),
            reverse=True,
        )[:10]
        top_moves = []
        for uci, cv in sorted_cands:
            cw, cd, cb, celo = int(cv[1]), int(cv[2]), int(cv[3]), int(cv[4])
            ctot = cw + cd + cb
            if ctot <= 0:
                continue
            top_moves.append(
                {
                    "uci": uci,
                    "san": str(cv[0]),
                    "white_wins": cw,
                    "draws": cd,
                    "black_wins": cb,
                    "total_games": ctot,
                    "avg_elo": max(400, min(3200, celo // ctot)),
                }
            )
        if not top_moves:
            continue
        name_ar = translate_opening_ar(str(name_en), ar_map)
        aliases = build_arabic_aliases(str(name_en), name_ar)
        opening_rows.append(
            (
                str(fen_full),
                fk,
                str(eco),
                str(name_en),
                name_ar,
                band,
                int(w),  # type: ignore[arg-type]
                int(d),  # type: ignore[arg-type]
                int(b),  # type: ignore[arg-type]
                tot,
                avg_elo,
                " ".join(prefix_list),  # type: ignore[arg-type]
                json.dumps(top_moves, ensure_ascii=False, separators=(",", ":")),
                aliases,
            )
        )

    conn.executemany(
        """
        INSERT INTO openings (
            fen, fen_key, eco, name_en, name_ar, elo_band,
            white_wins, draws, black_wins, total_games, avg_elo,
            moves_uci, top_moves_json, search_aliases
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        opening_rows,
    )
    conn.execute("INSERT INTO openings_fts(openings_fts) VALUES ('rebuild')")
    conn.executescript(
        """
        CREATE TABLE openings_popular (
            id INTEGER PRIMARY KEY,
            fen TEXT NOT NULL,
            fen_key TEXT NOT NULL,
            eco TEXT NOT NULL,
            name_en TEXT NOT NULL,
            name_ar TEXT NOT NULL,
            elo_band TEXT NOT NULL,
            white_wins INTEGER NOT NULL,
            draws INTEGER NOT NULL,
            black_wins INTEGER NOT NULL,
            total_games INTEGER NOT NULL,
            avg_elo INTEGER NOT NULL,
            moves_uci TEXT NOT NULL,
            top_moves_json TEXT NOT NULL,
            search_aliases TEXT NOT NULL
        );
        INSERT INTO openings_popular
        SELECT id, fen, fen_key, eco, name_en, name_ar, elo_band,
               white_wins, draws, black_wins, total_games, avg_elo,
               moves_uci, top_moves_json, search_aliases
        FROM openings
        WHERE total_games >= 5;
        CREATE INDEX idx_openings_pop_band_games ON openings_popular(elo_band, total_games DESC, id ASC);
        CREATE VIRTUAL TABLE openings_popular_fts USING fts5(
            eco, name_en, name_ar, search_aliases,
            content='openings_popular', content_rowid='id'
        );
        INSERT INTO openings_popular_fts(openings_popular_fts) VALUES ('rebuild');
        """
    )
    conn.commit()
    conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
    puz_count = conn.execute("SELECT COUNT(*) FROM puzzles").fetchone()[0]
    op_count = conn.execute("SELECT COUNT(*) FROM openings").fetchone()[0]
    conn.close()

    # Remove WAL/SHM before atomic swap
    for suffix in ("-wal", "-shm"):
        p = Path(str(tmp_db) + suffix)
        if p.exists():
            p.unlink()
    os.replace(tmp_db, out_db)
    return int(puz_count), int(op_count)


def main() -> int:
    parser = argparse.ArgumentParser(description="Build ChessMind Mega SQLite/FTS5 DB")
    parser.add_argument("--out", type=Path, required=True, help="Output SQLite DB path")
    parser.add_argument("--lotus-apk", type=Path, default=None)
    parser.add_argument("--flutter-puzzles-dir", type=Path, default=None)
    parser.add_argument("--flutter-cc0", type=Path, default=None)
    parser.add_argument("--eco-gz", type=Path, default=None)
    parser.add_argument("--arabic-openings-gz", type=Path, default=None)
    parser.add_argument("--opening-shards-dir", type=Path, default=None)
    parser.add_argument("--pgn-source", type=str, default=DEFAULT_LICHESS_PGN_URL)
    parser.add_argument("--target-openings", type=int, default=265000)
    parser.add_argument("--min-games", type=int, default=120000)
    parser.add_argument("--max-games", type=int, default=450000)
    args = parser.parse_args()

    root = default_repo_root()
    lotus_apk = args.lotus_apk or (root / "reference" / "Lotus+Chess+–+Trainer_4.0.6_APKPure" / "com.lotuschess.app.apk")
    flutter_puzzles_dir = args.flutter_puzzles_dir or (root / "chessmind" / "assets" / "data" / "puzzles")
    flutter_cc0 = args.flutter_cc0 or (root / "chessmind" / "assets" / "data" / "puzzles_cc0.tsv.gz")
    eco_gz = args.eco_gz or (root / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "eco_openings.tsv.gz")
    ar_openings_gz = args.arabic_openings_gz or (root / "shared" / "content" / "arabic_openings.json.gz")
    shards_dir = args.opening_shards_dir or (root / "chessmind" / "assets" / "data" / "opening_shards")

    print("[etl] ingesting puzzles...", flush=True)
    puzzles = ingest_puzzles(lotus_apk, flutter_puzzles_dir, flutter_cc0)
    print(f"[etl] puzzles ingested: {len(puzzles)}", flush=True)

    print("[etl] loading opening dictionaries...", flush=True)
    fen_to_eco, ar_map = load_opening_dictionaries(eco_gz, lotus_apk, ar_openings_gz)
    print(f"[etl] opening dictionaries loaded: {len(fen_to_eco)} fens, {len(ar_map)} Arabic translations", flush=True)

    opening_agg: dict[tuple[str, str], list[object]] = {}
    if args.pgn_source and args.pgn_source != "none":
        opening_agg = stream_pgn_openings(
            args.pgn_source,
            fen_to_eco,
            target_rows=args.target_openings,
            min_games=args.min_games,
            max_games=args.max_games,
        )
    seed_opening_shards(shards_dir, fen_to_eco, opening_agg)

    print(f"[etl] writing SQLite DB to {args.out}...", flush=True)
    puz_cnt, op_cnt = write_sqlite_db(args.out, puzzles, opening_agg, ar_map)
    print(json.dumps({"db_path": str(args.out), "puzzles_count": puz_cnt, "openings_count": op_cnt}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
