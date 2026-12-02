"""ETL for canonical Endgames (64 drills >= 60) and Master Games (17 games) packs."""

from __future__ import annotations

import argparse
import gzip
import json
from pathlib import Path
import re
import sys

# Ensure sibling import works regardless of working directory
sys.path.insert(0, str(Path(__file__).resolve().parent))

from chess_validator import (  # noqa: E402
    PIECE_VALUES,
    Position,
    has_arabic_script,
    piece_color,
    replay_pgn,
    sq_index,
)


CATEGORIES = [
    "basicMates",
    "pawnEndgames",
    "rookEndgames",
    "minorPieces",
    "queenEndgames",
]


def default_repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


# ---------------------------------------------------------------------------
# Generic lexer for Dart & C# data files (no hardcoded datasets)
# ---------------------------------------------------------------------------

def _unindent_csharp_raw_string(raw: str) -> str:
    # C# 11 raw string literals strip leading/trailing newline and closing-quote indentation
    lines = raw.splitlines()
    if lines and lines[0].strip() == "":
        lines = lines[1:]
    if not lines:
        return ""
    last = lines[-1]
    if last.strip() == "":
        indent = len(last)
        lines = lines[:-1]
    else:
        indent = 0
    trimmed: list[str] = []
    for line in lines:
        if len(line) >= indent and line[:indent].strip() == "":
            trimmed.append(line[indent:])
        else:
            trimmed.append(line.lstrip())
    return "\n".join(trimmed).strip()


def tokenize_source(src: str, *, language: str) -> list[tuple[str, object]]:
    """Tokenize Dart or C# source into (kind, value) tokens."""
    tokens: list[tuple[str, object]] = []
    i = 0
    n = len(src)

    while i < n:
        ch = src[i]

        # Whitespace
        if ch.isspace():
            i += 1
            continue

        # Line comment
        if src.startswith("//", i):
            nl = src.find("\n", i + 2)
            i = n if nl == -1 else nl + 1
            continue

        # Block comment
        if src.startswith("/*", i):
            end = src.find("*/", i + 2)
            if end == -1:
                raise ValueError("Unterminated block comment")
            i = end + 2
            continue

        # Dart triple-single-quoted string '''...'''
        if language == "dart" and src.startswith("'''", i):
            end = src.find("'''", i + 3)
            if end == -1:
                raise ValueError("Unterminated Dart triple-quoted string")
            tokens.append(("STR", src[i + 3 : end]))
            i = end + 3
            continue

        # C# raw string literal """..."""
        if language == "csharp" and src.startswith('"""', i):
            # Find closing """ (must be at least 3 quotes)
            q_start = i
            while i < n and src[i] == '"':
                i += 1
            q_len = i - q_start
            delim = '"' * q_len
            end = src.find(delim, i)
            if end == -1:
                raise ValueError("Unterminated C# raw string literal")
            raw_content = src[i:end]
            # Extract indent from the line containing closing quotes if needed
            line_start = src.rfind("\n", 0, end)
            indent_prefix = src[line_start + 1 : end] if line_start != -1 else ""
            if indent_prefix.strip() == "":
                raw_content = raw_content[: len(raw_content) - len(indent_prefix)] + indent_prefix
                # Append a dummy line with exact indent so _unindent_csharp_raw_string uses it
                body_lines = src[i:end].splitlines()
                if body_lines and body_lines[0].strip() == "":
                    body_lines = body_lines[1:]
                if body_lines and body_lines[-1].strip() == "":
                    body_lines = body_lines[:-1]
                ind = len(indent_prefix)
                cleaned = [
                    ln[ind:] if len(ln) >= ind and ln[:ind].strip() == "" else ln.lstrip()
                    for ln in body_lines
                ]
                tokens.append(("STR", "\n".join(cleaned).strip()))
            else:
                tokens.append(("STR", _unindent_csharp_raw_string(raw_content)))
            i = end + q_len
            continue

        # Single-quoted string (Dart) or double-quoted string (Dart/C#)
        if ch in ("'", '"'):
            quote = ch
            i += 1
            chars: list[str] = []
            while i < n:
                c = src[i]
                if c == "\\":
                    i += 1
                    if i >= n:
                        raise ValueError("Unterminated escape in string")
                    esc = src[i]
                    if esc == "n":
                        chars.append("\n")
                    elif esc == "r":
                        chars.append("\r")
                    elif esc == "t":
                        chars.append("\t")
                    else:
                        chars.append(esc)
                    i += 1
                elif c == quote:
                    i += 1
                    break
                else:
                    chars.append(c)
                    i += 1
            tokens.append(("STR", "".join(chars)))
            continue

        # Integer
        if ch.isdigit():
            j = i
            while j < n and src[j].isdigit():
                j += 1
            tokens.append(("INT", int(src[i:j])))
            i = j
            continue

        # Identifier (including dotted enum values like Side.white)
        if ch.isalpha() or ch == "_":
            j = i
            while j < n and (src[j].isalnum() or src[j] in "._"):
                j += 1
            tokens.append(("ID", src[i:j]))
            i = j
            continue

        # Punctuation
        if ch in "()[],:;=":
            tokens.append(("PUNCT", ch))
            i += 1
            continue

        # Skip other symbols like < >
        i += 1

    return tokens


def parse_dart_constructor_calls(src: str, class_name: str) -> list[dict[str, object]]:
    tokens = tokenize_source(src, language="dart")
    items: list[dict[str, object]] = []
    i = 0
    n = len(tokens)
    while i + 1 < n:
        if tokens[i] == ("ID", class_name) and tokens[i + 1] == ("PUNCT", "("):
            i += 2
            record: dict[str, object] = {}
            while i < n and tokens[i] != ("PUNCT", ")"):
                if (
                    i + 2 < n
                    and tokens[i][0] == "ID"
                    and tokens[i + 1] == ("PUNCT", ":")
                ):
                    key = str(tokens[i][1])
                    val = tokens[i + 2][1]
                    record[key] = val
                    i += 3
                    if i < n and tokens[i] == ("PUNCT", ","):
                        i += 1
                else:
                    i += 1
            if record:
                items.append(record)
        i += 1
    return items


def parse_csharp_new_calls(src: str, expected_arity: int) -> list[list[object]]:
    tokens = tokenize_source(src, language="csharp")
    items: list[list[object]] = []
    i = 0
    n = len(tokens)
    while i + 1 < n:
        if tokens[i] == ("ID", "new") and tokens[i + 1] == ("PUNCT", "("):
            i += 2
            args: list[object] = []
            while i < n and tokens[i] != ("PUNCT", ")"):
                tok = tokens[i]
                if tok[0] in ("STR", "INT", "ID"):
                    args.append(tok[1])
                i += 1
            if len(args) == expected_arity:
                items.append(args)
        i += 1
    return items


# ---------------------------------------------------------------------------
# Endgame loading, merging, theme extraction & validation
# ---------------------------------------------------------------------------

def _normalize_side(val: object) -> str:
    s = str(val).lower()
    if s.endswith("white") or s == "w":
        return "w"
    if s.endswith("black") or s == "b":
        return "b"
    raise ValueError(f"Unknown side value: {val!r}")


def _normalize_goal(val: object) -> str:
    s = str(val).lower()
    if s.endswith("win"):
        return "win"
    if s.endswith("draw"):
        return "draw"
    raise ValueError(f"Unknown goal value: {val!r}")


def derive_endgame_themes(drill: dict[str, object], pos: Position) -> list[str]:
    themes: list[str] = []
    cat = str(drill["category"])
    cat_theme = {
        "basicMates": "basicMate",
        "pawnEndgames": "pawnEndgame",
        "rookEndgames": "rookEndgame",
        "minorPieces": "minorPieceEndgame",
        "queenEndgames": "queenEndgame",
    }.get(cat, cat)
    themes.append(cat_theme)

    text_blob = f"{drill['id']} {drill['title_en']} {drill['description_en']} {drill['hint_en']}".lower()
    keyword_map = [
        ("lucena", "lucena"),
        ("bridge", "bridge"),
        ("philidor", "philidor"),
        ("vancura", "vancura"),
        ("opposition", "opposition"),
        ("distant opposition", "distantOpposition"),
        ("triangulation", "triangulation"),
        ("zugzwang", "zugzwang"),
        ("stalemate", "stalemate"),
        ("breakthrough", "breakthrough"),
        ("rule of the square", "ruleOfSquare"),
        ("square rule", "ruleOfSquare"),
        ("rule of square", "ruleOfSquare"),
        ("passed pawn", "passedPawn"),
        ("cut off", "kingCutoff"),
        ("cutoff", "kingCutoff"),
        ("cut-off", "kingCutoff"),
        ("deflection", "deflection"),
        ("decoy", "decoy"),
        ("fortress", "fortress"),
        ("wrong-color", "wrongBishop"),
        ("opposite-colored", "oppositeBishops"),
        ("opposite bishops", "oppositeBishops"),
        ("shouldering", "shouldering"),
        ("perpetual", "perpetualCheck"),
        ("7th rank", "seventhRank"),
        ("ladder", "ladderMate"),
        ("checkmate", "checkmate"),
        ("mate", "checkmate"),
    ]
    for needle, tag in keyword_map:
        if needle in text_blob and tag not in themes:
            themes.append(tag)

    if pos.piece_count() <= 7 and "syzygy7" not in themes:
        themes.append("syzygy7")
    themes.append(str(drill["target_outcome"]))
    return themes


def load_endgames(flutter_path: Path, maui_path: Path) -> list[dict[str, object]]:
    flutter_raw = parse_dart_constructor_calls(flutter_path.read_text(encoding="utf-8"), "EndgameDrill")
    maui_raw = parse_csharp_new_calls(maui_path.read_text(encoding="utf-8"), 12)

    assert len(flutter_raw) == 60, f"Expected 60 Flutter drills, got {len(flutter_raw)}"
    assert len(maui_raw) == 28, f"Expected 28 MAUI drills, got {len(maui_raw)}"

    maui_by_id: dict[str, dict[str, object]] = {}
    for row in maui_raw:
        did = str(row[0]).strip()
        maui_by_id[did] = {
            "id": did,
            "category": str(row[1]).strip(),
            "fen": str(row[2]).strip(),
            "player_side": _normalize_side(row[3]),
            "target_outcome": _normalize_goal(row[4]),
            "difficulty": int(row[5]),
            "title_ar": str(row[6]).strip(),
            "title_en": str(row[7]).strip(),
            "description_ar": str(row[8]).strip(),
            "description_en": str(row[9]).strip(),
            "hint_ar": str(row[10]).strip(),
            "hint_en": str(row[11]).strip(),
        }

    flutter_by_id: dict[str, dict[str, object]] = {}
    ordered_ids: list[str] = []
    for rec in flutter_raw:
        did = str(rec["id"]).strip()
        ordered_ids.append(did)
        flutter_by_id[did] = {
            "id": did,
            "category": str(rec["category"]).strip(),
            "fen": str(rec["fen"]).strip(),
            "player_side": _normalize_side(rec["playerSide"]),
            "target_outcome": _normalize_goal(rec["goal"]),
            "difficulty": int(rec["difficulty"]),
            "title_ar": str(rec["titleAr"]).strip(),
            "title_en": str(rec["titleEn"]).strip(),
            "description_ar": str(rec["goalAr"]).strip(),
            "description_en": str(rec["goalEn"]).strip(),
            "hint_ar": str(rec["tipAr"]).strip(),
            "hint_en": str(rec["tipEn"]).strip(),
        }

    # Verify overlap: 24 shared + 4 MAUI-unique = 64 canonical drills
    shared_ids = set(flutter_by_id) & set(maui_by_id)
    maui_only_ids = [did for did in maui_by_id if did not in flutter_by_id]
    assert len(shared_ids) == 24, f"Expected 24 shared drills, got {len(shared_ids)}"
    assert len(maui_only_ids) == 4, f"Expected 4 MAUI-unique drills, got {len(maui_only_ids)}"

    for sid in shared_ids:
        assert flutter_by_id[sid]["fen"] == maui_by_id[sid]["fen"], (
            f"FEN mismatch on shared drill {sid}"
        )

    merged: list[dict[str, object]] = []
    seen_fens: set[str] = set()

    for did in ordered_ids + maui_only_ids:
        is_core = did in flutter_by_id
        if did in shared_ids:
            source = "flutter+maui"
            item = dict(flutter_by_id[did])
        elif is_core:
            source = "flutter"
            item = dict(flutter_by_id[did])
        else:
            source = "maui"
            item = dict(maui_by_id[did])

        # Verified fix from Explorer 2
        if did == "minor_wrong_rook_pawn_draw":
            item["title_ar"] = "فيل الزاوية الصحيحة! (h8 مربع داكن)"

        # Validate FEN & rules with pure-Python chess engine
        pos = Position.from_fen(str(item["fen"]), require_fullmove_ge_1=True)
        if pos.turn != item["player_side"]:
            raise AssertionError(
                f"Drill {did}: player_side={item['player_side']} != FEN turn={pos.turn}"
            )
        legal = pos.legal_moves()
        if len(legal) < 1:
            raise AssertionError(f"Drill {did} is terminal (0 legal moves)")

        fen_key = f"{item['fen']}|{item['player_side']}"
        if fen_key in seen_fens:
            raise AssertionError(f"Duplicate FEN in merged endgames: {fen_key}")
        seen_fens.add(fen_key)

        if item["category"] not in CATEGORIES:
            raise AssertionError(f"Unexpected endgame category {item['category']!r} in {did}")

        for text_key in ("title_en", "title_ar", "description_en", "description_ar", "hint_en", "hint_ar"):
            val = str(item[text_key])
            if not val:
                raise AssertionError(f"Empty {text_key} in drill {did}")
            if text_key.endswith("_ar") and not has_arabic_script(val):
                raise AssertionError(f"Missing Arabic script in {text_key} for drill {did}")

        piece_count = pos.piece_count()
        item["piece_count"] = piece_count
        item["syzygy_eligible"] = piece_count <= 7
        item["legal_moves_count"] = len(legal)
        item["is_core_60"] = is_core
        item["source"] = source
        item["themes"] = derive_endgame_themes(item, pos)
        merged.append(item)

    assert len(merged) == 64, f"Expected 64 canonical drills, got {len(merged)}"
    return merged


# ---------------------------------------------------------------------------
# ECO lookup, Master Games parsing, annotation generation & validation
# ---------------------------------------------------------------------------

def load_eco_trie(eco_gz_path: Path) -> dict[tuple[str, ...], tuple[str, str]]:
    """Load eco_openings.tsv.gz into a UCI-prefix -> (eco, name) dictionary."""
    raw = gzip.decompress(eco_gz_path.read_bytes()).decode("utf-8")
    eco_map: dict[tuple[str, ...], tuple[str, str]] = {}
    for line in raw.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) < 3:
            continue
        eco_code = parts[0].strip()
        name = parts[1].strip()
        uci_seq = tuple(parts[2].strip().split())
        if uci_seq and uci_seq not in eco_map:
            eco_map[uci_seq] = (eco_code, name)
    return eco_map


def longest_eco_match(
    moves_uci: list[str], eco_map: dict[tuple[str, ...], tuple[str, str]]
) -> tuple[str, str, int]:
    best_eco = "A00"
    best_name = "Unclassified Opening"
    best_ply = 0
    for k in range(len(moves_uci), 0, -1):
        prefix = tuple(moves_uci[:k])
        if prefix in eco_map:
            best_eco, best_name = eco_map[prefix]
            best_ply = k
            break
    return best_eco, best_name, best_ply


def _material_balance(pos: Position) -> int:
    """White minus Black material value in pawn units."""
    score = 0
    for p in pos.board:
        if p is not None:
            val = PIECE_VALUES[p.upper()]
            score += val if p.isupper() else -val
    return score


def _piece_name_en(pt: str) -> str:
    return {
        "P": "pawn",
        "N": "knight",
        "B": "bishop",
        "R": "rook",
        "Q": "queen",
        "K": "king",
    }[pt]


def _piece_name_ar(pt: str) -> str:
    return {
        "P": "بيدق",
        "N": "حصان",
        "B": "فيل",
        "R": "رخ",
        "Q": "وزير",
        "K": "ملك",
    }[pt]


def _piece_name_ar_def(pt: str) -> str:
    return {
        "P": "البيدق",
        "N": "الحصان",
        "B": "الفيل",
        "R": "الرخ",
        "Q": "الوزير",
        "K": "الملك",
    }[pt]


def generate_annotations(
    *,
    moves_san: list[str],
    moves_uci: list[str],
    positions: list[Position],
    eco: str,
    opening_name: str,
    eco_ply: int,
    result: str,
    white: str,
    black: str,
) -> list[dict[str, object]]:
    """Derive genuine turning-point annotations strictly from verified move replay."""
    annotations: list[dict[str, object]] = []
    used_plies: set[int] = set()

    def move_label(ply_1: int, san: str) -> str:
        move_no = (ply_1 + 1) // 2
        sep = "." if (ply_1 % 2 == 1) else "..."
        return f"{move_no}{sep} {san}"

    # 1. Opening classification anchor at longest ECO match ply
    if eco_ply >= 1:
        san = moves_san[eco_ply - 1]
        uci = moves_uci[eco_ply - 1]
        lbl = move_label(eco_ply, san)
        annotations.append(
            {
                "ply": eco_ply,
                "move_san": san,
                "move_uci": uci,
                "tag": "opening",
                "comment_en": f"{lbl} establishes {eco}: {opening_name}.",
                "comment_ar": f"النقلة {lbl} تُرسّخ افتتاح {eco}: {opening_name}.",
            }
        )
        used_plies.add(eco_ply)

    # 2. Score genuine tactical events (sacrifices, heavy captures, checks leading to material gain)
    candidates: list[tuple[int, int, str, str, str]] = []
    total_plies = len(moves_san)
    balances = [_material_balance(p) for p in positions]

    for idx in range(total_plies):
        ply_1 = idx + 1
        if ply_1 in used_plies or ply_1 == total_plies:
            continue

        prev_pos = positions[idx]
        cur_pos = positions[idx + 1]
        san = moves_san[idx]
        uci = moves_uci[idx]
        from_sq = sq_index(uci[:2])
        to_sq = sq_index(uci[2:4])
        moved_piece = prev_pos.board[from_sq]
        assert moved_piece is not None
        moved_type = moved_piece.upper()
        moved_val = PIECE_VALUES[moved_type]
        mover_color = piece_color(moved_piece)
        opp_color = "b" if mover_color == "w" else "w"

        # Detect captured piece on this ply
        cap_piece = prev_pos.board[to_sq]
        if cap_piece is None and moved_type == "P" and to_sq == prev_pos.ep_sq:
            cap_piece = "p" if mover_color == "w" else "P"
        cap_val = PIECE_VALUES[cap_piece.upper()] if cap_piece is not None else 0

        # Check if moved piece is captured immediately on the next ply (or sacrificed)
        next_uci = moves_uci[idx + 1] if idx + 1 < total_plies else ""
        recaptured_next = len(next_uci) >= 4 and sq_index(next_uci[2:4]) == to_sq
        is_check = cur_pos.is_in_check(opp_color)
        promo = uci[4].upper() if len(uci) == 5 else None

        # Compute 3-ply material delta from mover's perspective (after opponent reply and mover's recapture)
        sign = 1 if mover_color == "w" else -1
        bal_before = balances[idx] * sign
        bal_after_2 = balances[min(idx + 2, total_plies)] * sign
        bal_after_3 = balances[min(idx + 3, total_plies)] * sign
        net_after_exchange = bal_after_3 - bal_before
        winner_side = "w" if result == "1-0" else ("b" if result == "0-1" else None)

        lbl = move_label(ply_1, san)
        # True sacrifice detection: captured on destination square and mover remains down material after recapture
        if moved_val >= 3 and recaptured_next and net_after_exchange <= -2 and ply_1 > eco_ply:
            score = moved_val * 10 + (5 if is_check else 0)
            p_en = _piece_name_en(moved_type)
            p_ar = _piece_name_ar_def(moved_type)
            c_en = f"{lbl} sacrifices the {p_en}{' with check' if is_check else ''} to seize the initiative."
            c_ar = f"النقلة {lbl} تضحّي ب{p_ar}{' مع كش' if is_check else ''} لانتزاع المبادرة."
            candidates.append((score, ply_1, "sacrifice", c_en, c_ar))
            continue

        # Left a queen/rook en prise by the non-losing side with genuine 3-ply net material sacrifice
        if (
            moved_val >= 5
            and cur_pos.is_square_attacked(to_sq, opp_color)
            and moved_val > cap_val + 1
            and net_after_exchange <= -2
            and winner_side in (mover_color, None)
            and ply_1 > eco_ply
        ):
            score = moved_val * 8 + (4 if is_check else 0)
            p_en = _piece_name_en(moved_type)
            p_ar = _piece_name_ar_def(moved_type)
            c_en = f"{lbl} places the {p_en} en prise on {uci[2:4]}, sparking sharp tactical complications."
            c_ar = f"النقلة {lbl} تضع {p_ar} في مرمى الخطر في {uci[2:4]} لتفجير التعقيدات التكتيكية."
            candidates.append((score, ply_1, "sacrifice", c_en, c_ar))
            continue

        # Heavy piece capture or promotion
        if promo is not None:
            c_en = f"{lbl} promotes a pawn to a {_piece_name_en(promo)}."
            c_ar = f"النقلة {lbl} تُرقّي البيدق إلى {_piece_name_ar(promo)}."
            candidates.append((70, ply_1, "tactic", c_en, c_ar))
        elif cap_val >= 5 and ply_1 > eco_ply:
            c_en = f"{lbl} captures the {_piece_name_en(cap_piece.upper())} on {uci[2:4]}{' with check' if is_check else ''}."
            c_ar = f"النقلة {lbl} تأسر {_piece_name_ar_def(cap_piece.upper())} في {uci[2:4]}{' مع كش' if is_check else ''}."
            candidates.append((cap_val * 6 + (5 if is_check else 0), ply_1, "tactic", c_en, c_ar))
        elif is_check and ply_1 > eco_ply and abs(bal_after_2 - bal_before) >= 3:
            c_en = f"{lbl} delivers a forcing check that swings the tactical balance."
            c_ar = f"النقلة {lbl} توجّه كشاً إجبارياً يقلب الميزان التكتيكي."
            candidates.append((25, ply_1, "tactic", c_en, c_ar))

    # Select up to 3 well-spaced tactical turning points
    candidates.sort(key=lambda item: (-item[0], item[1]))
    chosen_tactics: list[tuple[int, str, str, str]] = []
    for _, ply_1, tag, c_en, c_ar in candidates:
        if any(abs(ply_1 - existing) < 4 for existing, _, _, _ in chosen_tactics):
            continue
        chosen_tactics.append((ply_1, tag, c_en, c_ar))
        used_plies.add(ply_1)
        if len(chosen_tactics) >= 3:
            break

    for ply_1, tag, c_en, c_ar in sorted(chosen_tactics, key=lambda x: x[0]):
        annotations.append(
            {
                "ply": ply_1,
                "move_san": moves_san[ply_1 - 1],
                "move_uci": moves_uci[ply_1 - 1],
                "tag": tag,
                "comment_en": c_en,
                "comment_ar": c_ar,
            }
        )

    # 3. Decisive final move
    final_ply = total_plies
    final_san = moves_san[-1]
    final_uci = moves_uci[-1]
    final_pos = positions[-1]
    final_lbl = move_label(final_ply, final_san)
    is_mate = final_pos.is_in_check(final_pos.turn) and len(final_pos.legal_moves()) == 0
    final_mover = "w" if (final_ply % 2 == 1) else "b"
    winner_side = "w" if result == "1-0" else ("b" if result == "0-1" else None)
    winner_en = white if result == "1-0" else (black if result == "0-1" else "Both sides")
    winner_ar = "الأبيض" if result == "1-0" else ("الأسود" if result == "0-1" else "الطرفان")
    loser_en = black if result == "1-0" else (white if result == "0-1" else "")
    loser_ar = "الأسود" if result == "1-0" else ("الأبيض" if result == "0-1" else "")

    if is_mate:
        fin_en = f"{final_lbl} delivers checkmate ({result}); {winner_en} wins."
        fin_ar = f"النقلة {final_lbl} تنفّذ كش مات حاسماً ({result}) لصالح {winner_ar}."
    elif winner_side is None:
        fin_en = f"{final_lbl} concludes the draw ({result})."
        fin_ar = f"النقلة {final_lbl} تختتم اللقاء بالتعادل ({result})."
    elif final_mover == winner_side:
        fin_en = f"{final_lbl} seals the victory ({result}) for {winner_en}."
        fin_ar = f"النقلة {final_lbl} تحسم اللقاء ({result}) لصالح {winner_ar}."
    else:
        fin_en = f"After {final_lbl}, {loser_en} resigns; {winner_en} wins ({result})."
        fin_ar = f"بعد النقلة {final_lbl} يعلن {loser_ar} الاستسلام، ويفوز {winner_ar} ({result})."

    if final_ply in used_plies:
        annotations = [a for a in annotations if a["ply"] != final_ply]
    annotations.append(
        {
            "ply": final_ply,
            "move_san": final_san,
            "move_uci": final_uci,
            "tag": "decisive",
            "comment_en": fin_en,
            "comment_ar": fin_ar,
        }
    )

    annotations.sort(key=lambda a: int(a["ply"]))
    return annotations


def load_master_games(
    flutter_path: Path, maui_path: Path, eco_gz_path: Path
) -> list[dict[str, object]]:
    flutter_raw = parse_dart_constructor_calls(flutter_path.read_text(encoding="utf-8"), "SampleMasterGame")
    maui_raw = parse_csharp_new_calls(maui_path.read_text(encoding="utf-8"), 6)
    eco_map = load_eco_trie(eco_gz_path)

    assert len(flutter_raw) == 17, f"Expected 17 Flutter master games, got {len(flutter_raw)}"
    assert len(maui_raw) == 3, f"Expected 3 MAUI master games, got {len(maui_raw)}"

    maui_ids = {str(r[0]).strip(): str(r[5]).strip() for r in maui_raw}
    flutter_ids = {str(r["id"]).strip() for r in flutter_raw}
    assert set(maui_ids).issubset(flutter_ids), (
        f"MAUI games missing from Flutter 17: {set(maui_ids) - flutter_ids}"
    )

    games_out: list[dict[str, object]] = []
    seen_ids: set[str] = set()

    for rec in flutter_raw:
        gid = str(rec["id"]).strip()
        assert gid not in seen_ids, f"Duplicate master game id: {gid}"
        seen_ids.add(gid)

        title_ar = str(rec["titleAr"]).strip()
        title_en = str(rec["titleEn"]).strip()
        subtitle_ar = str(rec["subtitleAr"]).strip()
        subtitle_en = str(rec["subtitleEn"]).strip()
        pgn = str(rec["pgn"]).strip()

        # Verified metadata fixes from Explorer 2
        extra: dict[str, object] = {}
        if gid == "byrne_spassky_botvinnik_1955":
            title_en = "Geller vs Smyslov — Candidates Match (1965)"
            title_ar = "معركة الأضلاع والتفوق الموضعي — جيلر ضد سميسلوف 1965"
            extra["legacy_id"] = "byrne_spassky_botvinnik_1955"

        if gid == "karpov_kasparov_1985_g16":
            pgn = pgn.replace('[Event "World Championship 32th"]', '[Event "World Championship 32nd"]')

        replayed = replay_pgn(pgn)
        headers = replayed["headers"]
        moves_san: list[str] = replayed["moves_san"]
        moves_uci: list[str] = replayed["moves_uci"]
        positions: list[Position] = replayed["positions"]

        assert len(moves_uci) >= 6, f"Master game {gid} too short: {len(moves_uci)} plies"

        white = headers["White"]
        black = headers["Black"]
        event = headers["Event"].replace("32th", "32nd")
        site = headers["Site"]
        date = headers["Date"]
        year_match = re.match(r"^(\d{4})", date)
        if not year_match:
            raise ValueError(f"Cannot extract year from date {date!r} in {gid}")
        year = int(year_match.group(1))
        result = headers["Result"]
        if replayed["termination"] and replayed["termination"] != result:
            raise AssertionError(
                f"PGN result mismatch in {gid}: header={result} vs termination={replayed['termination']}"
            )

        eco, opening_name_en, eco_ply = longest_eco_match(moves_uci, eco_map)
        full_moves = (len(moves_uci) + 1) // 2

        summary_en = (
            f"{white} vs {black} ({event}, {year}) — {eco} {opening_name_en}: "
            f"{subtitle_en}. Concluded in {full_moves} moves ({result})."
        )
        summary_ar = (
            f"{white} ضد {black} ({event}، {year}) — {eco} ({opening_name_en}): "
            f"{subtitle_ar}. حُسمت في {full_moves} نقلة ({result})."
        )

        annotations = generate_annotations(
            moves_san=moves_san,
            moves_uci=moves_uci,
            positions=positions,
            eco=eco,
            opening_name=opening_name_en,
            eco_ply=eco_ply,
            result=result,
            white=white,
            black=black,
        )

        # Verify bilingual completeness and annotation bounds
        for text_val in (title_ar, subtitle_ar, summary_ar):
            if not text_val or not has_arabic_script(text_val):
                raise AssertionError(f"Invalid Arabic field in game {gid}: {text_val!r}")
        for text_val in (title_en, subtitle_en, summary_en):
            if not text_val:
                raise AssertionError(f"Empty English field in game {gid}")
        for ann in annotations:
            p = int(ann["ply"])
            assert 1 <= p <= len(moves_uci), f"Annotation ply out of range in {gid}: {p}"
            assert ann["move_san"] == moves_san[p - 1]
            assert ann["move_uci"] == moves_uci[p - 1]
            assert has_arabic_script(str(ann["comment_ar"]))

        item: dict[str, object] = {
            "id": gid,
            **extra,
            "source": "flutter+maui" if gid in maui_ids else "flutter",
            "title_en": title_en,
            "title_ar": title_ar,
            "subtitle_en": subtitle_en,
            "subtitle_ar": subtitle_ar,
            "summary_en": summary_en,
            "summary_ar": summary_ar,
            "white": white,
            "black": black,
            "event": event,
            "site": site,
            "date": date,
            "year": year,
            "eco": eco,
            "opening_name_en": opening_name_en,
            "result": result,
            "initial_fen": replayed["initial_fen"],
            "ply_count": len(moves_uci),
            "pgn": pgn,
            "moves_san": moves_san,
            "moves_uci": moves_uci,
            "annotations": annotations,
        }
        games_out.append(item)

    assert len(games_out) == 17, f"Expected 17 master games, got {len(games_out)}"
    return games_out


def write_deterministic_gz(path: Path, data: object) -> tuple[int, int]:
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode("utf-8")
    compressed = gzip.compress(payload, compresslevel=9, mtime=0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(compressed)
    return len(payload), len(compressed)


def run_etl(
    *,
    flutter_endgames: Path,
    maui_endgames: Path,
    flutter_games: Path,
    maui_games: Path,
    eco_path: Path,
    out_dir: Path,
) -> dict[str, object]:
    endgames = load_endgames(flutter_endgames, maui_endgames)
    master_games = load_master_games(flutter_games, maui_games, eco_path)

    endgames_bundle = {
        "schema_version": 1,
        "pack": "endgames_60",
        "count": len(endgames),
        "core_count": sum(1 for d in endgames if d["is_core_60"]),
        "categories": CATEGORIES,
        "items": endgames,
    }
    eg_json_b, eg_gz_b = write_deterministic_gz(out_dir / "endgames_60.json.gz", endgames_bundle)

    games_bundle = {
        "schema_version": 1,
        "pack": "master_games_17",
        "count": len(master_games),
        "items": master_games,
    }
    mg_json_b, mg_gz_b = write_deterministic_gz(out_dir / "master_games_17.json.gz", games_bundle)

    return {
        "endgames_60.json.gz": {
            "count": len(endgames),
            "core_count": endgames_bundle["core_count"],
            "syzygy_eligible": sum(1 for d in endgames if d["syzygy_eligible"]),
            "json_bytes": eg_json_b,
            "gz_bytes": eg_gz_b,
        },
        "master_games_17.json.gz": {
            "count": len(master_games),
            "total_plies": sum(int(g["ply_count"]) for g in master_games),
            "total_annotations": sum(len(g["annotations"]) for g in master_games),
            "json_bytes": mg_json_b,
            "gz_bytes": mg_gz_b,
        },
    }


def main() -> None:
    repo_root = default_repo_root()
    parser = argparse.ArgumentParser(description="ETL for Endgames (64) and Master Games (17).")
    parser.add_argument("--repo-root", type=Path, default=repo_root)
    parser.add_argument("--flutter-endgames", type=Path, default=None)
    parser.add_argument("--maui-endgames", type=Path, default=None)
    parser.add_argument("--flutter-games", type=Path, default=None)
    parser.add_argument("--maui-games", type=Path, default=None)
    parser.add_argument("--eco", type=Path, default=None)
    parser.add_argument("--out-dir", type=Path, default=None)
    args = parser.parse_args()

    rr = args.repo_root
    summary = run_etl(
        flutter_endgames=args.flutter_endgames or (rr / "chessmind" / "lib" / "data" / "endgames_data.dart"),
        maui_endgames=args.maui_endgames or (rr / "ChessMindMaui" / "src" / "ChessMind.Core" / "Data" / "EndgamesData.cs"),
        flutter_games=args.flutter_games or (rr / "chessmind" / "lib" / "data" / "sample_games_data.dart"),
        maui_games=args.maui_games or (rr / "ChessMindMaui" / "src" / "ChessMind.Core" / "Data" / "SampleGamesData.cs"),
        eco_path=args.eco or (rr / "chessmind" / "assets" / "data" / "eco_openings.tsv.gz"),
        out_dir=args.out_dir or (rr / "shared" / "content"),
    )
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
