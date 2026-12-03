"""Builds the complete 100% Offline Autonomous SQLite database (`chessmind_local.db.gz`) for Flutter.

Packs:
1. All deduplicated validated puzzles across `puzzles_cc0.tsv.gz` + all 24 `assets/data/puzzles/*.tsv.gz`
   shards + Lotus 4.0.6 curated brackets (normalized to valid 6-field FEN + camelCase themes).
2. All 3,865 ECO openings (`eco_openings.tsv.gz`) + Lotus 2,982 `opening_names.txt` positions,
   with full Arabic opening name translation (`arabic_openings.json.gz` + terminology rules)
   and real aggregated Win/Draw/Loss + Elo-band candidate moves from all 64 `opening_shards`.
3. Dedicated `opening_book` table for instant <1ms offline Opening Explorer queries at any FEN4.
4. All 14 chapters / 162 interactive lessons (`courses_14ch.json.gz` + Arabic translations),
   64 canonical endgames, and 17 annotated master games.
"""

from __future__ import annotations

from collections import defaultdict
import gzip
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import zipfile

import chess

ROOT = Path(__file__).resolve().parents[2]
SHARED_CONTENT = ROOT / "shared" / "content"
FLUTTER_DATA = ROOT / "chessmind" / "assets" / "data"
LOTUS_APK = ROOT / "reference" / "Lotus+Chess+–+Trainer_4.0.6_APKPure" / "com.lotuschess.app.apk"
OUT_DB_RAW = SHARED_CONTENT / "chessmind_local.db"
OUT_DB_GZ = FLUTTER_DATA / "chessmind_local.db.gz"

SNAKE_TO_CAMEL_THEME = {
    "advanced_pawn": "advancedPawn",
    "attraction": "attraction",
    "back_rank": "backRankMate",
    "back_rank_mate": "backRankMate",
    "bishop_endgame": "endgame",
    "capturing_defender": "deflection",
    "clearance": "clearance",
    "deflection": "deflection",
    "discovered_attack": "discoveredAttack",
    "double_check": "doubleCheck",
    "endgame": "endgame",
    "exposed_king": "kingsideAttack",
    "fork": "fork",
    "hanging_piece": "hangingPiece",
    "interference": "interference",
    "intermezzo": "interference",
    "kingside_attack": "kingsideAttack",
    "knight_endgame": "endgame",
    "mate": "mateIn2",
    "mate_in_1": "mateIn1",
    "mate_in1": "mateIn1",
    "mate_in_2": "mateIn2",
    "mate_in2": "mateIn2",
    "mate_in_3": "mateIn3",
    "mate_in3": "mateIn3",
    "opening": "opening",
    "pawn_endgame": "endgame",
    "pin": "pin",
    "promotion": "promotion",
    "queen_endgame": "endgame",
    "queen_rook_endgame": "endgame",
    "quiet_move": "quietMove",
    "rook_endgame": "endgame",
    "sacrifice": "sacrifice",
    "skewer": "skewer",
    "smothered_mate": "smotheredMate",
    "trapped_piece": "trappedPiece",
    "x_ray_attack": "xRayAttack",
    "zugzwang": "zugzwang",
}

AR_TERM_REPLACEMENTS = [
    ("Sicilian Defense", "الدفاع الصقلي"),
    ("French Defense", "الدفاع الفرنسي"),
    ("Caro-Kann Defense", "دفاع كارو-كان"),
    ("Italian Game", "الافتتاح الإيطالي"),
    ("Ruy Lopez", "روي لوبيز (الإسباني)"),
    ("Spanish Game", "الافتتاح الإسباني"),
    ("Queen's Gambit Declined", "غامبيت الوزير المرفوض"),
    ("Queen's Gambit Accepted", "غامبيت الوزير المقبول"),
    ("Queen's Gambit", "غامبيت الوزير"),
    ("King's Gambit", "غامبيت الملك"),
    ("King's Indian Defense", "الدفاع الهندي الملكي"),
    ("Nimzo-Indian Defense", "دفاع نيمزو-هندي"),
    ("Queen's Indian Defense", "الدفاع الهندي للوزير"),
    ("Bogo-Indian Defense", "دفاع بوغو-هندي"),
    ("Grünfeld Defense", "دفاع غرونفيلد"),
    ("Grunfeld Defense", "دفاع غرونفيلد"),
    ("Slav Defense", "الدفاع السلافي"),
    ("Semi-Slav Defense", "الدفاع شبه السلافي"),
    ("Scandinavian Defense", "الدفاع الاسكندنافي"),
    ("Alekhine Defense", "دفاع أليخين"),
    ("Pirc Defense", "دفاع بيرك"),
    ("Modern Defense", "الدفاع الحديث"),
    ("Philidor Defense", "دفاع فيليدور"),
    ("Petrov's Defense", "دفاع بتروف (الروسي)"),
    ("Russian Game", "الدفاع الروسي"),
    ("Scotch Game", "الافتتاح الاسكتلندي"),
    ("Vienna Game", "افتتاح فيينا"),
    ("Four Knights Game", "افتتاح الأحصنة الأربعة"),
    ("Three Knights Opening", "افتتاح الأحصنة الثلاثة"),
    ("Two Knights Defense", "دفاع الحصانين"),
    ("English Opening", "الافتتاح الإنجليزي"),
    ("Dutch Defense", "الدفاع الهولندي"),
    ("Catalan Opening", "الافتتاح الكتالوني"),
    ("London System", "نظام لندن"),
    ("Benoni Defense", "دفاع بينوني"),
    ("Benko Gambit", "غامبيت بنكو"),
    ("Budapest Defense", "دفاع بودابست"),
    ("Bird Opening", "افتتاح بيرد"),
    ("Nimzowitsch-Larsen Attack", "هجوم لارسن"),
    ("Reti Opening", "افتتاح ريتي"),
    ("Réti Opening", "افتتاح ريتي"),
    ("King's Indian Attack", "الهجوم الهندي الملكي"),
    ("Trompowsky Attack", "هجوم ترومبوفسكي"),
    ("Torre Attack", "هجوم توري"),
    ("Colle System", "نظام كولي"),
    ("Evans Gambit", "غامبيت إيفانز"),
    ("Smith-Morra Gambit", "غامبيت سميث-مورا"),
    ("Stafford Gambit", "غامبيت ستافورد"),
    ("Englund Gambit", "غامبيت إنجلوند"),
    ("Giuoco Piano", "جيوكو بيانو (الإيطالي الهادئ)"),
    ("Defense", "دفاع"),
    ("Defence", "دفاع"),
    ("Opening", "افتتاح"),
    ("Game", "افتتاح"),
    ("Attack", "هجوم"),
    ("Gambit", "غامبيت"),
    ("Countergambit", "غامبيت مضاد"),
    ("Variation", "تفريع"),
    ("System", "نظام"),
    ("Classical", "الكلاسيكي"),
    ("Modern", "الحديث"),
    ("Main Line", "الخط الرئيسي"),
    ("Exchange", "التكسير"),
    ("Advance", "التقدم"),
    ("Accepted", "المقبول"),
    ("Declined", "المرفوض"),
    ("Closed", "المغلق"),
    ("Open", "المفتوح"),
    ("Accelerated", "المتسارع"),
    ("Symmetrical", "المتماثل"),
]


def translate_opening_ar(name_en: str, ar_map: dict[str, str]) -> str:
    low = name_en.strip().lower()
    if low in ar_map:
        return ar_map[low]
    # Split "Main Opening: Subvariation"
    if ":" in name_en:
        head, tail = [x.strip() for x in name_en.split(":", 1)]
        head_ar = ar_map.get(head.lower())
        tail_ar = ar_map.get(tail.lower())
        if head_ar and tail_ar:
            return f"{head_ar}: {tail_ar}"
        if head_ar:
            t_trans = tail
            for en_k, ar_v in AR_TERM_REPLACEMENTS:
                t_trans = re.sub(rf"\b{re.escape(en_k)}\b", ar_v, t_trans, flags=re.IGNORECASE)
            return f"{head_ar}: {t_trans}"
    out = name_en
    for en_k, ar_v in AR_TERM_REPLACEMENTS:
        out = re.sub(rf"\b{re.escape(en_k)}\b", ar_v, out, flags=re.IGNORECASE)
    return out


def normalize_lotus_fen(raw_fen: str, first_uci: str) -> str | None:
    parts = raw_fen.strip().split()
    if not parts:
        return None
    board_part = parts[0]
    if len(parts) >= 2 and parts[1] in ("w", "b"):
        turn = parts[1]
    else:
        # Infer side to move from piece color on first_uci source square
        if len(first_uci) < 4:
            return None
        b_tmp = chess.Board()
        b_tmp.set_board_fen(board_part)
        sq = chess.parse_square(first_uci[:2])
        p = b_tmp.piece_at(sq)
        if p is None:
            return None
        turn = "w" if p.color == chess.WHITE else "b"
    castling = parts[2] if len(parts) >= 3 else "-"
    ep = parts[3] if len(parts) >= 4 else "-"
    half = parts[4] if len(parts) >= 5 else "0"
    full = parts[5] if len(parts) >= 6 else "1"
    fen6 = f"{board_part} {turn} {castling} {ep} {half} {full}"
    try:
        board = chess.Board(fen6)
        m = chess.Move.from_uci(first_uci)
        if m not in board.legal_moves:
            # Try reconstructing castling rights if castling move
            rights = ""
            if board.piece_at(chess.E1) == chess.Piece(chess.KING, chess.WHITE):
                if board.piece_at(chess.H1) == chess.Piece(chess.ROOK, chess.WHITE):
                    rights += "K"
                if board.piece_at(chess.A1) == chess.Piece(chess.ROOK, chess.WHITE):
                    rights += "Q"
            if board.piece_at(chess.E8) == chess.Piece(chess.KING, chess.BLACK):
                if board.piece_at(chess.H8) == chess.Piece(chess.ROOK, chess.BLACK):
                    rights += "k"
                if board.piece_at(chess.A8) == chess.Piece(chess.ROOK, chess.BLACK):
                    rights += "q"
            fen6 = f"{board_part} {turn} {rights or '-'} {ep} {half} {full}"
            board = chess.Board(fen6)
            if m not in board.legal_moves:
                return None
        return fen6
    except Exception:
        return None


def main() -> None:
    if OUT_DB_RAW.exists():
        OUT_DB_RAW.unlink()

    conn = sqlite3.connect(str(OUT_DB_RAW))
    conn.executescript(
        """
        PRAGMA journal_mode = DELETE;
        PRAGMA synchronous = OFF;
        PRAGMA page_size = 4096;

        CREATE TABLE puzzles (
            id TEXT PRIMARY KEY,
            fen TEXT NOT NULL,
            rating INTEGER NOT NULL,
            moves_uci TEXT NOT NULL,
            themes TEXT NOT NULL
        );
        CREATE INDEX idx_puzzles_rating ON puzzles(rating);

        CREATE TABLE puzzle_themes (
            theme TEXT NOT NULL,
            rating INTEGER NOT NULL,
            puzzle_id TEXT NOT NULL,
            PRIMARY KEY (theme, rating, puzzle_id)
        ) WITHOUT ROWID;

        CREATE TABLE eco_openings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            eco TEXT NOT NULL,
            name_en TEXT NOT NULL,
            name_ar TEXT NOT NULL,
            fen_key TEXT NOT NULL,
            moves_uci TEXT NOT NULL,
            white_wins INTEGER NOT NULL DEFAULT 0,
            draws INTEGER NOT NULL DEFAULT 0,
            black_wins INTEGER NOT NULL DEFAULT 0,
            total_games INTEGER NOT NULL DEFAULT 0,
            top_moves_json TEXT NOT NULL DEFAULT '[]'
        );
        CREATE INDEX idx_eco_fen_key ON eco_openings(fen_key);
        CREATE INDEX idx_eco_code ON eco_openings(eco);
        CREATE INDEX idx_eco_total_games ON eco_openings(total_games DESC);

        CREATE TABLE opening_book (
            fen_key TEXT PRIMARY KEY,
            prefix_uci TEXT NOT NULL,
            white_wins INTEGER NOT NULL,
            draws INTEGER NOT NULL,
            black_wins INTEGER NOT NULL,
            total_games INTEGER NOT NULL,
            top_moves_json TEXT NOT NULL
        );

        CREATE TABLE course_chapters (
            chapter_id TEXT PRIMARY KEY,
            ord INTEGER NOT NULL,
            title_en TEXT NOT NULL,
            title_ar TEXT NOT NULL,
            category TEXT NOT NULL,
            sections_json TEXT NOT NULL
        );

        CREATE TABLE course_lessons (
            lesson_id TEXT PRIMARY KEY,
            chapter_id TEXT NOT NULL,
            section_idx INTEGER NOT NULL,
            lesson_idx INTEGER NOT NULL,
            section_title_en TEXT NOT NULL,
            section_title_ar TEXT NOT NULL,
            title_en TEXT NOT NULL,
            title_ar TEXT NOT NULL,
            xp_reward INTEGER NOT NULL,
            snippets_json TEXT NOT NULL
        );
        CREATE INDEX idx_lessons_chapter ON course_lessons(chapter_id, section_idx, lesson_idx);

        CREATE TABLE endgames (
            id TEXT PRIMARY KEY,
            ord INTEGER NOT NULL,
            data_json TEXT NOT NULL
        );

        CREATE TABLE master_games (
            id TEXT PRIMARY KEY,
            ord INTEGER NOT NULL,
            data_json TEXT NOT NULL
        );

        CREATE TABLE position_eval_cache (
            fen_key TEXT PRIMARY KEY,
            eval_cp INTEGER,
            mate_in INTEGER,
            best_move_uci TEXT,
            pv_uci TEXT,
            depth INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        );
        """
    )

    # 1. Ingest all puzzles (puzzles_cc0 + 24 Flutter TSV.GZ shards + Lotus CSV shards)
    puzzles_by_id: dict[str, tuple[str, int, str, set[str]]] = {}
    seen_pos_key: dict[str, str] = {}

    def add_puzzle(pid: str, fen: str, rating: int, moves_str: str, themes: set[str]) -> None:
        moves = [m for m in moves_str.strip().split() if m]
        if len(moves) < 2:
            return
        fen4 = " ".join(fen.split()[:4])
        dedup_k = f"{fen4}|{moves[0]}|{moves[1]}"
        existing_id = seen_pos_key.get(dedup_k)
        if existing_id is not None:
            puzzles_by_id[existing_id][3].update(themes)
            return
        if pid in puzzles_by_id:
            puzzles_by_id[pid][3].update(themes)
            return
        seen_pos_key[dedup_k] = pid
        puzzles_by_id[pid] = (fen, max(300, min(3200, rating)), " ".join(moves), set(themes))

    tsv_sources = [SHARED_CONTENT / "puzzles_cc0.tsv.gz"]
    tsv_sources.extend(sorted((FLUTTER_DATA / "puzzles").glob("*.tsv.gz")))
    for src in tsv_sources:
        if not src.exists():
            continue
        with gzip.open(src, "rt", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or line.lower().startswith("puzzleid\t"):
                    continue
                parts = line.split("\t")
                if len(parts) < 4:
                    continue
                pid = parts[0].strip()
                fen = parts[1].strip()
                moves = parts[2].strip()
                try:
                    rating = int(parts[3].strip())
                except ValueError:
                    rating = 1200
                raw_themes = parts[4].strip() if len(parts) > 4 else src.stem.replace(".tsv", "")
                tset = {
                    SNAKE_TO_CAMEL_THEME.get(t.strip(), t.strip())
                    for t in raw_themes.replace(",", " ").split()
                    if t.strip()
                }
                if not tset:
                    tset = {"tactics"}
                add_puzzle(pid, fen, rating, moves, tset)

    # Also add all curated Lotus puzzles for complete offline coverage across all 24 themes & 13 Elo brackets
    if LOTUS_APK.exists():
        with zipfile.ZipFile(LOTUS_APK, "r") as zf:
            csv_entries = sorted(
                n for n in zf.namelist()
                if n.startswith("assets/flutter_assets/assets/puzzles/") and n.endswith(".csv")
            )
            for entry in csv_entries:
                stem = Path(entry).stem  # e.g. fork_1200_1400
                m_br = re.match(r"^(.+)_(\d+)_(\d+)$", stem)
                raw_theme = m_br.group(1) if m_br else stem
                camel_theme = SNAKE_TO_CAMEL_THEME.get(raw_theme, raw_theme)
                raw_bytes = zf.read(entry)
                if raw_bytes[:2] == b"\x1f\x8b":
                    raw_bytes = gzip.decompress(raw_bytes)
                for line in raw_bytes.decode("utf-8", errors="replace").splitlines():
                    cols = line.strip().split(",")
                    if len(cols) < 3:
                        continue
                    moves_str = cols[2].strip()
                    moves_list = moves_str.split()
                    if len(moves_list) < 2:
                        continue
                    try:
                        rating = int(cols[1].strip())
                    except ValueError:
                        continue
                    fen6 = normalize_lotus_fen(cols[0], moves_list[0])
                    if not fen6:
                        continue
                    pid = "lt_" + hashlib.sha1(f"{fen6}|{moves_str}".encode("utf-8")).hexdigest()[:10]
                    add_puzzle(pid, fen6, rating, moves_str, {camel_theme})

    puz_rows = []
    theme_rows = []
    for pid, (fen, rating, moves, tset) in puzzles_by_id.items():
        themes_joined = " ".join(sorted(tset))
        puz_rows.append((pid, fen, rating, moves, themes_joined))
        for th in tset:
            theme_rows.append((th, rating, pid))

    conn.executemany("INSERT INTO puzzles VALUES (?, ?, ?, ?, ?)", puz_rows)
    conn.executemany("INSERT OR IGNORE INTO puzzle_themes VALUES (?, ?, ?)", theme_rows)
    print(f"[db] Inserted {len(puz_rows):,} puzzles and {len(theme_rows):,} theme index rows.")

    # 2. Aggregate Opening Explorer moves from opening_stats_cc0 + all 64 opening_shards
    prefix_to_fen4: dict[str, str] = {"": "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -"}

    def get_fen4_for_prefix(prefix_uci: str) -> str | None:
        p = " ".join(prefix_uci.strip().split())
        if p in prefix_to_fen4:
            return prefix_to_fen4[p]
        b = chess.Board()
        for tok in p.split():
            try:
                b.push_uci(tok)
            except ValueError:
                prefix_to_fen4[p] = ""
                return None
        f4 = " ".join(b.fen().split()[:4])
        prefix_to_fen4[p] = f4
        return f4

    # fen4 -> (prefix_uci, dict[move_uci -> move_dict])
    book_by_fen4: dict[str, tuple[str, dict[str, dict[str, object]]]] = {}

    def ingest_opening_tsv(path: Path) -> None:
        if not path.exists():
            return
        with gzip.open(path, "rt", encoding="utf-8") as f:
            for raw_line in f:
                line = raw_line.rstrip("\r\n")
                if not line or line.startswith("#"):
                    continue
                cols = line.split("\t")
                if len(cols) < 7:
                    continue
                prefix = cols[0].strip()
                uci = cols[1].strip()
                san = cols[2].strip()
                if not uci or not san:
                    continue
                try:
                    w = int(cols[3])
                    d = int(cols[4])
                    b_wins = int(cols[5])
                    avg_elo = int(cols[6])
                except ValueError:
                    continue
                u14 = (int(cols[7]), int(cols[8]), int(cols[9])) if len(cols) >= 16 else (0, 0, 0)
                mid = (int(cols[10]), int(cols[11]), int(cols[12])) if len(cols) >= 16 else (0, 0, 0)
                hi = (int(cols[13]), int(cols[14]), int(cols[15])) if len(cols) >= 16 else (0, 0, 0)

                fen4 = get_fen4_for_prefix(prefix)
                if not fen4:
                    continue
                entry = book_by_fen4.get(fen4)
                if entry is None:
                    moves_map: dict[str, dict[str, object]] = {}
                    book_by_fen4[fen4] = (prefix, moves_map)
                else:
                    moves_map = entry[1]
                prev = moves_map.get(uci)
                if prev is None or (w + d + b_wins) > int(prev["w"]) + int(prev["d"]) + int(prev["b"]):
                    moves_map[uci] = {
                        "uci": uci,
                        "san": san,
                        "w": w,
                        "d": d,
                        "b": b_wins,
                        "elo": avg_elo,
                        "u14": list(u14),
                        "mid": list(mid),
                        "hi": list(hi),
                    }

    ingest_opening_tsv(SHARED_CONTENT / "opening_stats_cc0.tsv.gz")
    for shard in sorted((FLUTTER_DATA / "opening_shards").glob("*.tsv.gz")):
        ingest_opening_tsv(shard)

    book_rows = []
    stats_lookup: dict[str, tuple[int, int, int, int, str]] = {}
    for fen4, (prefix, moves_map) in book_by_fen4.items():
        sorted_moves = sorted(
            moves_map.values(),
            key=lambda m: int(m["w"]) + int(m["d"]) + int(m["b"]),
            reverse=True,
        )[:12]
        tw = sum(int(m["w"]) for m in sorted_moves)
        td = sum(int(m["d"]) for m in sorted_moves)
        tb = sum(int(m["b"]) for m in sorted_moves)
        tot = tw + td + tb
        top_json = json.dumps(sorted_moves, ensure_ascii=False, separators=(",", ":"))
        book_rows.append((fen4, prefix, tw, td, tb, tot, top_json))
        stats_lookup[fen4] = (tw, td, tb, tot, top_json)

    conn.executemany("INSERT INTO opening_book VALUES (?, ?, ?, ?, ?, ?, ?)", book_rows)
    print(f"[db] Inserted {len(book_rows):,} positions into opening_book.")

    # 3. ECO Openings + Lotus opening_names.txt + Arabic translations
    ar_openings_gz = SHARED_CONTENT / "arabic_openings.json.gz"
    ar_map: dict[str, str] = {}
    if ar_openings_gz.exists():
        raw_ar = json.loads(gzip.open(ar_openings_gz, "rt", encoding="utf-8").read())
        if isinstance(raw_ar, dict):
            raw_entries = raw_ar.get("translations") or raw_ar.get("openings") or raw_ar
            if isinstance(raw_entries, dict):
                for k, v in raw_entries.items():
                    if isinstance(v, str):
                        ar_map[k.strip().lower()] = v.strip()

    eco_rows = []
    seen_eco_fen4: set[str] = set()
    eco_gz = SHARED_CONTENT / "eco_openings.tsv.gz"
    if eco_gz.exists():
        with gzip.open(eco_gz, "rt", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or line.lower().startswith("eco\t"):
                    continue
                parts = line.split("\t")
                if len(parts) < 3:
                    continue
                eco_code = parts[0].strip()
                name_en = parts[1].strip()
                moves_str = parts[2].strip()
                b = chess.Board()
                ok = True
                for tok in moves_str.split():
                    try:
                        b.push_uci(tok)
                    except ValueError:
                        try:
                            b.push_san(tok)
                        except ValueError:
                            ok = False
                            break
                if not ok:
                    continue
                fen4 = " ".join(b.fen().split()[:4])
                uci_norm = " ".join(m.uci() for m in b.move_stack)
                name_ar = translate_opening_ar(name_en, ar_map)
                st = stats_lookup.get(fen4, (0, 0, 0, 0, "[]"))
                seen_eco_fen4.add(fen4)
                eco_rows.append(
                    (eco_code, name_en, name_ar, fen4, uci_norm, st[0], st[1], st[2], st[3], st[4])
                )

    if LOTUS_APK.exists():
        with zipfile.ZipFile(LOTUS_APK, "r") as zf:
            if "assets/flutter_assets/assets/databases/opening_names.txt" in zf.namelist():
                raw_on = zf.read("assets/flutter_assets/assets/databases/opening_names.txt")
                if raw_on[:2] == b"\x1f\x8b":
                    raw_on = gzip.decompress(raw_on)
                for line in raw_on.decode("utf-8", errors="replace").splitlines():
                    if ";" not in line:
                        continue
                    fen_part, name_en = line.split(";", 1)
                    fen4 = " ".join(fen_part.strip().split()[:4])
                    name_en = name_en.strip()
                    if not fen4 or not name_en or fen4 in seen_eco_fen4:
                        continue
                    seen_eco_fen4.add(fen4)
                    name_ar = translate_opening_ar(name_en, ar_map)
                    st = stats_lookup.get(fen4, (0, 0, 0, 0, "[]"))
                    prefix_uci = book_by_fen4.get(fen4, ("", {}))[0]
                    eco_rows.append(
                        ("A00", name_en, name_ar, fen4, prefix_uci, st[0], st[1], st[2], st[3], st[4])
                    )

    conn.executemany(
        """
        INSERT INTO eco_openings (
            eco, name_en, name_ar, fen_key, moves_uci,
            white_wins, draws, black_wins, total_games, top_moves_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        eco_rows,
    )
    print(f"[db] Inserted {len(eco_rows):,} rows into eco_openings.")

    # 4. Courses (14 chapters, 162 lessons, bilingual snippets)
    courses_raw = json.loads(
        gzip.open(SHARED_CONTENT / "courses_14ch.json.gz", "rt", encoding="utf-8").read()
    )
    ar_courses_raw = json.loads(
        gzip.open(SHARED_CONTENT / "arabic_course_translations.json.gz", "rt", encoding="utf-8").read()
    )
    tr_map: dict[str, str] = {}
    if isinstance(ar_courses_raw, dict):
        for sub in ("strings", "translations", "comments", "titles"):
            if isinstance(ar_courses_raw.get(sub), dict):
                for k, v in ar_courses_raw[sub].items():
                    if isinstance(v, str):
                        tr_map[k] = v
        for k, v in ar_courses_raw.items():
            if isinstance(v, str):
                tr_map[k] = v

    chapters_list = courses_raw.get("chapters", courses_raw) if isinstance(courses_raw, dict) else courses_raw
    chapter_rows = []
    lesson_rows = []
    for c_idx, ch in enumerate(chapters_list):
        cid = str(ch.get("chapter") or ch.get("id") or ch.get("chapter_id") or f"ch_{c_idx + 1}")
        c_title_en = str(ch.get("title_en") or ch.get("title") or cid.replace("_", " ").title())
        c_title_ar = str(ch.get("title_ar") or tr_map.get(c_title_en) or tr_map.get(cid) or c_title_en)
        cat = str(ch.get("category") or ("endgame" if "endgame" in cid else "beginner"))
        sec_summaries = []
        for s_idx, sec in enumerate(ch.get("sections") or []):
            s_title_en = str(
                sec.get("display_title")
                or sec.get("title_en")
                or sec.get("section_title")
                or f"Section {s_idx + 1}"
            )
            s_title_ar = str(
                sec.get("display_title_ar")
                or sec.get("title_ar")
                or tr_map.get(s_title_en)
                or s_title_en
            )
            les_summaries = []
            raw_lessons = sec.get("lessons") or [
                el.get("data")
                for el in (sec.get("elements") or [])
                if isinstance(el, dict) and isinstance(el.get("data"), dict)
            ]
            for l_idx, les in enumerate(raw_lessons):
                lname = str(les.get("name") or f"l{l_idx + 1}")
                lid = str(les.get("id") or f"{cid}_s{s_idx}_{lname}")
                l_title_en = str(les.get("display_name") or les.get("title_en") or les.get("title") or lname)
                l_title_ar = str(les.get("display_name_ar") or les.get("title_ar") or tr_map.get(l_title_en) or l_title_en)
                xp = int(les.get("xp_reward") or 25)
                snippets = les.get("snippets") or []
                for sn in snippets:
                    if isinstance(sn, dict) and not sn.get("comment_ar"):
                        c_en = str(sn.get("comment_en") or sn.get("comment") or "")
                        if c_en and c_en in tr_map:
                            sn["comment_ar"] = tr_map[c_en]
                les_summaries.append(
                    {
                        "id": lid,
                        "name": lname,
                        "title_en": l_title_en,
                        "title_ar": l_title_ar,
                        "xp_reward": xp,
                        "snippet_count": len(snippets),
                    }
                )
                lesson_rows.append(
                    (
                        lid,
                        cid,
                        s_idx,
                        l_idx,
                        s_title_en,
                        s_title_ar,
                        l_title_en,
                        l_title_ar,
                        xp,
                        json.dumps(snippets, ensure_ascii=False, separators=(",", ":")),
                    )
                )
            sec_summaries.append(
                {
                    "section_idx": s_idx,
                    "title_en": s_title_en,
                    "title_ar": s_title_ar,
                    "lessons": les_summaries,
                }
            )
        chapter_rows.append(
            (
                cid,
                c_idx,
                c_title_en,
                c_title_ar,
                cat,
                json.dumps(sec_summaries, ensure_ascii=False, separators=(",", ":")),
            )
        )

    conn.executemany("INSERT INTO course_chapters VALUES (?, ?, ?, ?, ?, ?)", chapter_rows)
    conn.executemany("INSERT INTO course_lessons VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", lesson_rows)

    # 5. Endgames & Master Games
    eg_raw = json.loads(gzip.open(SHARED_CONTENT / "endgames_60.json.gz", "rt", encoding="utf-8").read())
    eg_list = eg_raw.get("items") or eg_raw.get("endgames") if isinstance(eg_raw, dict) else eg_raw
    conn.executemany(
        "INSERT INTO endgames VALUES (?, ?, ?)",
        [
            (str(it.get("id") or f"eg_{i}"), i, json.dumps(it, ensure_ascii=False, separators=(",", ":")))
            for i, it in enumerate(eg_list)
        ],
    )

    mg_raw = json.loads(gzip.open(SHARED_CONTENT / "master_games_17.json.gz", "rt", encoding="utf-8").read())
    mg_list = mg_raw.get("items") or mg_raw.get("games") if isinstance(mg_raw, dict) else mg_raw
    conn.executemany(
        "INSERT INTO master_games VALUES (?, ?, ?)",
        [
            (str(it.get("id") or f"mg_{i}"), i, json.dumps(it, ensure_ascii=False, separators=(",", ":")))
            for i, it in enumerate(mg_list)
        ],
    )

    conn.commit()
    conn.execute("ANALYZE")
    conn.execute("VACUUM")
    conn.close()

    raw_bytes = OUT_DB_RAW.read_bytes()
    gz_bytes = gzip.compress(raw_bytes, compresslevel=9, mtime=0)
    OUT_DB_GZ.write_bytes(gz_bytes)
    print(
        f"[db] DONE! Raw SQLite: {len(raw_bytes)/1024/1024:.2f} MiB -> "
        f"Gzipped asset ({OUT_DB_GZ.name}): {len(gz_bytes)/1024/1024:.2f} MiB"
    )


if __name__ == "__main__":
    main()
