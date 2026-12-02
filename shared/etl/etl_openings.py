"""Pure Python 3 stdlib ETL for ChessMind Elo-banded openings (>=250,000 rows).

Combines:
1. eco_openings.tsv.gz (3,865 ECO lines)
2. Lotus 4.0.6 APK opening_names.txt (2,982 FEN4 names) & opening_moves.txt (87 lines)
3. shared/content/arabic_openings.json.gz (1,767 Arabic fragments) + rich bilingual translator
4. Flutter 16-col opening_stats_cc0.tsv.gz & opening_shards/s_00..63.tsv.gz + MAUI 7-col stats
5. Lichess Standard Rated PGN stream (curl | zstd -dc) across 3 concrete Elo bands
   (under1400, 1400_1900, 1900_plus) and derived 'all' band.

Zero third-party pip dependencies: uses a self-contained fast SAN/UCI stepper
with a bounded (fen4, san) transition cache cross-verified against chess_validator.py.
"""

from __future__ import annotations

import argparse
from collections import Counter
import gzip
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from chess_validator import Position, has_arabic_script  # noqa: E402


DEFAULT_LICHESS_PGN_URL = "https://database.lichess.org/standard/lichess_db_standard_rated_2015-01.pgn.zst"
STARTPOS_FEN6 = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
STARTPOS_FEN4 = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -"

BANDS = ("under1400", "1400_1900", "1900_plus")
BAND_TO_IDX = {"under1400": 0, "1400_1900": 1, "1900_plus": 2}
CASTLING_ORDER = "KQkq"

KNIGHT_DELTAS = ((-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1))
BISHOP_DIRS = ((-1, -1), (-1, 1), (1, -1), (1, 1))
ROOK_DIRS = ((-1, 0), (1, 0), (0, -1), (0, 1))
KING_DELTAS = ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1))

SAN_RE = re.compile(r"^([NBRQK])?([a-h])?([1-8])?(x)?([a-h][1-8])(=([NBRQ]))?$")
HEADER_RE = re.compile(r'^\[([A-Za-z0-9_]+)\s+"([^"]*)"\]$')
BRACES_RE = re.compile(r"\{[^}]*\}")
PARENS_RE = re.compile(r"\([^)]*\)")
NAG_RE = re.compile(r"\$\d+")
MOVENUM_RE = re.compile(r"\d+\.+")

KING_TO_ROOK_CASTLING = {
    ("w", "e1h1", "K", "R", 4, 7): "e1g1",
    ("w", "e1a1", "K", "R", 4, 0): "e1c1",
    ("b", "e8h8", "k", "r", 60, 63): "e8g8",
    ("b", "e8a8", "k", "r", 60, 56): "e8c8",
}

ARABIC_TERM_MAP: dict[str, str] = {
    "starting position": "الوضعية الابتدائية",
    "chess opening": "افتتاحية شطرنج",
    "defense": "دفاع",
    "defence": "دفاع",
    "attack": "هجوم",
    "gambit": "غامبت",
    "countergambit": "غامبت مضاد",
    "counter-gambit": "غامبت مضاد",
    "variation": "تفريع",
    "system": "نظام",
    "opening": "افتتاحية",
    "game": "افتتاح",
    "line": "خط",
    "formation": "تشكيلة",
    "accepted": "مقبول",
    "declined": "مرفوض",
    "classical": "كلاسيكي",
    "modern": "حديث",
    "exchange": "تكسير",
    "advance": "التقدم",
    "main line": "الخط الرئيسي",
    "deferred": "مؤجل",
    "reversed": "معكوس",
    "symmetrical": "متماثل",
    "closed": "مغلق",
    "open": "مفتوح",
    "delayed": "متأخر",
    "accelerated": "متسارع",
    "normal": "عادي",
    "standard": "قياسي",
    "fianchetto": "فيانكيتو",
    "wing": "الجناح",
    "center": "المركز",
    "centre": "المركز",
    "indian": "هندي",
    "king's": "الملك",
    "queen's": "الوزير",
    "kings": "الملك",
    "queens": "الوزير",
    "knight": "حصان",
    "bishop": "فيل",
    "pawn": "بيدق",
    "rook": "رخ",
    "check": "كش",
    "sicilian": "صقلي",
    "french": "فرنسي",
    "italian": "إيطالي",
    "spanish": "إسباني",
    "english": "إنجليزي",
    "dutch": "هولندي",
    "polish": "بولندي",
    "scottish": "اسكتلندي",
    "scotch": "اسكتلندي",
    "scandinavian": "اسكندنافي",
    "slav": "سلافي",
    "semi-slav": "شبه سلافي",
    "catalan": "كتالوني",
    "vienna": "فيينا",
    "london": "لندن",
    "berlin": "برلين",
    "dragon": "التنين",
    "najdorf": "نايدورف",
    "scheveningen": "شيفينينغن",
    "kalashnikov": "كلاشينكوف",
    "sveshnikov": "سفيشنيكوف",
    "kan": "كان",
    "taimanov": "تايمانوف",
    "alapin": "ألابين",
    "rossolimo": "روسوليمو",
    "alekhine": "ألخين",
    "pirc": "بيرك",
    "caro-kann": "كارو-كان",
    "petrov": "بتروف",
    "philidor": "فيليدور",
    "benoni": "بينوني",
    "benko": "بينكو",
    "nimzo-indian": "نيمزو-هندي",
    "grünfeld": "غرونفيلد",
    "grunfeld": "غرونفيلد",
    "ruy lopez": "روي لوبيز",
    "bird": "بيرد",
    "reti": "ريتي",
    "réti": "ريتي",
    "trompowsky": "ترومبوفسكي",
    "torre": "توري",
    "colle": "كول",
    "evans": "إيفانز",
    "marshalls": "مارشال",
    "marshall": "مارشال",
    "winawer": "فيناوير",
    "tarrasch": "تاراش",
    "rubinstein": "روبنشتاين",
    "steinitz": "شتاينيتز",
    "karpov": "كاربوف",
    "kasparov": "كاسباروف",
    "botvinnik": "بوتفنيك",
    "tal": "تال",
    "fischer": "فيشر",
    "morphy": "مورفي",
    "anderssen": "أندرسن",
    "blackmar-diemer": "بلاكمار-ديمر",
    "budapest": "بودابست",
    "bogo-indian": "بوغو-هندي",
    "nimzowitsch": "نيمزوفيتش",
    "owen": "أوين",
    "larsen": "لارسن",
    "sokolsky": "سوكولسكي",
    "grob": "غروب",
    "bishops": "الفيل",
    "four knights": "الأحصنة الأربعة",
    "three knights": "الأحصنة الثلاثة",
    "two knights": "الحصانين",
}

ARABIC_SEARCH_ALIASES: tuple[tuple[str, str], ...] = (
    ("sicilian", "الدفاع الصقلي صقلي صقلية"),
    ("french", "الدفاع الفرنسي فرنسي فرنسية"),
    ("italian", "الافتتاح الإيطالي ايطالي ايطالية إيطالية"),
    ("ruy lopez", "روي لوبيز الإسباني اسباني إسبانية اسبانية"),
    ("spanish", "الإسباني اسباني اسبانية إسبانية"),
    ("caro-kann", "كارو كان كاروكان"),
    ("scandinavian", "الدفاع الاسكندنافي اسكندنافي اسكندنافية"),
    ("pirc", "دفاع بيرك"),
    ("alekhine", "دفاع ألخين اليخين أليخين"),
    ("queen's gambit", "غامبت الوزير جامبيت الوزير"),
    ("king's gambit", "غامبت الملك جامبيت الملك"),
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
    ("evans", "غامبت إيفانز إيفانز"),
)


def default_repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def _sq_name(sq: int) -> str:
    return chr(ord("a") + (sq % 8)) + chr(ord("1") + (sq // 8))


def _sq_idx(name: str) -> int:
    return (ord(name[1]) - ord("1")) * 8 + (ord(name[0]) - ord("a"))


class FastBoard:
    """Fast pure-Python chess board for SAN & UCI replay."""

    __slots__ = ("board", "turn", "castling", "ep_sq", "wk_sq", "bk_sq", "halfmove", "fullmove")

    def __init__(
        self,
        board: list[str | None] | None = None,
        turn: str = "w",
        castling: str = "KQkq",
        ep_sq: int | None = None,
        wk_sq: int = 4,
        bk_sq: int = 60,
        halfmove: int = 0,
        fullmove: int = 1,
    ) -> None:
        if board is None:
            self.board: list[str | None] = [
                "R", "N", "B", "Q", "K", "B", "N", "R",
                "P", "P", "P", "P", "P", "P", "P", "P",
                None, None, None, None, None, None, None, None,
                None, None, None, None, None, None, None, None,
                None, None, None, None, None, None, None, None,
                None, None, None, None, None, None, None, None,
                "p", "p", "p", "p", "p", "p", "p", "p",
                "r", "n", "b", "q", "k", "b", "n", "r",
            ]
        else:
            self.board = board
        self.turn = turn
        self.castling = castling
        self.ep_sq = ep_sq
        self.wk_sq = wk_sq
        self.bk_sq = bk_sq
        self.halfmove = halfmove
        self.fullmove = fullmove

    def reset(self) -> None:
        self.board = [
            "R", "N", "B", "Q", "K", "B", "N", "R",
            "P", "P", "P", "P", "P", "P", "P", "P",
            None, None, None, None, None, None, None, None,
            None, None, None, None, None, None, None, None,
            None, None, None, None, None, None, None, None,
            None, None, None, None, None, None, None, None,
            "p", "p", "p", "p", "p", "p", "p", "p",
            "r", "n", "b", "q", "k", "b", "n", "r",
        ]
        self.turn = "w"
        self.castling = "KQkq"
        self.ep_sq = None
        self.wk_sq = 4
        self.bk_sq = 60
        self.halfmove = 0
        self.fullmove = 1

    def fen4(self) -> str:
        b = self.board
        ranks: list[str] = []
        for r in range(7, -1, -1):
            base = r * 8
            empty = 0
            parts: list[str] = []
            for f in range(8):
                p = b[base + f]
                if p is None:
                    empty += 1
                else:
                    if empty:
                        parts.append(str(empty))
                        empty = 0
                    parts.append(p)
            if empty:
                parts.append(str(empty))
            ranks.append("".join(parts))
        ep = _sq_name(self.ep_sq) if self.ep_sq is not None else "-"
        return f"{'/'.join(ranks)} {self.turn} {self.castling} {ep}"

    def fen6(self) -> str:
        return f"{self.fen4()} {self.halfmove} {self.fullmove}"

    def is_attacked(self, sq: int, by_color: str, board: list[str | None] | None = None) -> bool:
        b = board if board is not None else self.board
        r = sq // 8
        f = sq % 8

        pawn = "P" if by_color == "w" else "p"
        pr = r - 1 if by_color == "w" else r + 1
        if 0 <= pr < 8:
            base = pr * 8
            if f > 0 and b[base + f - 1] == pawn:
                return True
            if f < 7 and b[base + f + 1] == pawn:
                return True

        knight = "N" if by_color == "w" else "n"
        for dr, df in KNIGHT_DELTAS:
            nr, nf = r + dr, f + df
            if 0 <= nr < 8 and 0 <= nf < 8 and b[nr * 8 + nf] == knight:
                return True

        bishop = "B" if by_color == "w" else "b"
        queen = "Q" if by_color == "w" else "q"
        for dr, df in BISHOP_DIRS:
            nr, nf = r + dr, f + df
            while 0 <= nr < 8 and 0 <= nf < 8:
                p = b[nr * 8 + nf]
                if p is not None:
                    if p == bishop or p == queen:
                        return True
                    break
                nr += dr
                nf += df

        rook = "R" if by_color == "w" else "r"
        for dr, df in ROOK_DIRS:
            nr, nf = r + dr, f + df
            while 0 <= nr < 8 and 0 <= nf < 8:
                p = b[nr * 8 + nf]
                if p is not None:
                    if p == rook or p == queen:
                        return True
                    break
                nr += dr
                nf += df

        king = "K" if by_color == "w" else "k"
        for dr, df in KING_DELTAS:
            nr, nf = r + dr, f + df
            if 0 <= nr < 8 and 0 <= nf < 8 and b[nr * 8 + nf] == king:
                return True
        return False

    def _apply_raw(self, from_sq: int, to_sq: int, promo: str | None) -> tuple[bool, int]:
        b = self.board
        piece = b[from_sq]
        assert piece is not None
        ptype = piece.upper()
        turn = self.turn
        captured = b[to_sq]
        is_ep = ptype == "P" and to_sq == self.ep_sq and captured is None

        b[from_sq] = None
        if is_ep:
            ep_cap_sq = (from_sq // 8) * 8 + (to_sq % 8)
            captured = b[ep_cap_sq]
            b[ep_cap_sq] = None

        if promo:
            b[to_sq] = promo.upper() if turn == "w" else promo.lower()
        else:
            b[to_sq] = piece

        if piece == "K":
            self.wk_sq = to_sq
            if abs((to_sq % 8) - (from_sq % 8)) == 2:
                if to_sq == 6:
                    b[5], b[7] = b[7], None
                elif to_sq == 2:
                    b[3], b[0] = b[0], None
        elif piece == "k":
            self.bk_sq = to_sq
            if abs((to_sq % 8) - (from_sq % 8)) == 2:
                if to_sq == 62:
                    b[61], b[63] = b[63], None
                elif to_sq == 58:
                    b[59], b[56] = b[56], None

        # Update castling rights
        if self.castling != "-":
            c = self.castling
            if piece == "K":
                c = c.replace("K", "").replace("Q", "")
            elif piece == "k":
                c = c.replace("k", "").replace("q", "")
            if from_sq == 7 or to_sq == 7:
                c = c.replace("K", "")
            if from_sq == 0 or to_sq == 0:
                c = c.replace("Q", "")
            if from_sq == 63 or to_sq == 63:
                c = c.replace("k", "")
            if from_sq == 56 or to_sq == 56:
                c = c.replace("q", "")
            self.castling = c or "-"

        if ptype == "P" and abs((to_sq // 8) - (from_sq // 8)) == 2:
            self.ep_sq = (from_sq + to_sq) // 2
        else:
            self.ep_sq = None

        self.halfmove = 0 if (ptype == "P" or captured is not None) else self.halfmove + 1
        if turn == "b":
            self.fullmove += 1
        self.turn = "b" if turn == "w" else "w"
        return True, 0

    def _is_move_legal_test(self, from_sq: int, to_sq: int, promo: str | None) -> bool:
        b = self.board.copy()
        piece = b[from_sq]
        if piece is None:
            return False
        ptype = piece.upper()
        turn = self.turn
        opp = "b" if turn == "w" else "w"
        is_ep = ptype == "P" and to_sq == self.ep_sq and b[to_sq] is None
        b[from_sq] = None
        if is_ep:
            b[(from_sq // 8) * 8 + (to_sq % 8)] = None
        b[to_sq] = (promo.upper() if turn == "w" else promo.lower()) if promo else piece
        king_sq = to_sq if ptype == "K" else (self.wk_sq if turn == "w" else self.bk_sq)
        return not self.is_attacked(king_sq, opp, b)

    def push_uci(self, uci: str) -> str:
        uci = uci.strip().lower()
        # Normalize king-to-rook castling (e1h1 -> e1g1 etc.)
        for (turn, kr_uci, k_piece, r_piece, k_sq, r_sq), std_uci in KING_TO_ROOK_CASTLING.items():
            if self.turn == turn and uci == kr_uci and self.board[k_sq] == k_piece and self.board[r_sq] == r_piece:
                uci = std_uci
                break
        if len(uci) not in (4, 5):
            raise ValueError(f"Invalid UCI move {uci!r}")
        from_sq = _sq_idx(uci[:2])
        to_sq = _sq_idx(uci[2:4])
        promo = uci[4].upper() if len(uci) == 5 else None
        piece = self.board[from_sq]
        if piece is None or (("w" if piece.isupper() else "b") != self.turn):
            raise ValueError(f"Invalid piece at {uci[:2]} for turn {self.turn}")
        self._apply_raw(from_sq, to_sq, promo)
        return uci

    def push_san(self, san: str) -> str:
        core = san.strip().rstrip("!?")
        if core.endswith("+") or core.endswith("#"):
            core = core[:-1]
        if not core:
            raise ValueError(f"Empty SAN {san!r}")

        turn = self.turn
        opp = "b" if turn == "w" else "w"
        b = self.board

        if core in ("O-O", "0-0"):
            if turn == "w":
                if (
                    "K" not in self.castling
                    or b[4] != "K"
                    or b[7] != "R"
                    or b[5] is not None
                    or b[6] is not None
                    or self.is_attacked(4, "b")
                    or self.is_attacked(5, "b")
                    or self.is_attacked(6, "b")
                ):
                    raise ValueError(f"Illegal white O-O: {san!r}")
                self._apply_raw(4, 6, None)
                return "e1g1"
            else:
                if (
                    "k" not in self.castling
                    or b[60] != "k"
                    or b[63] != "r"
                    or b[61] is not None
                    or b[62] is not None
                    or self.is_attacked(60, "w")
                    or self.is_attacked(61, "w")
                    or self.is_attacked(62, "w")
                ):
                    raise ValueError(f"Illegal black O-O: {san!r}")
                self._apply_raw(60, 62, None)
                return "e8g8"

        if core in ("O-O-O", "0-0-0"):
            if turn == "w":
                if (
                    "Q" not in self.castling
                    or b[4] != "K"
                    or b[0] != "R"
                    or b[3] is not None
                    or b[2] is not None
                    or b[1] is not None
                    or self.is_attacked(4, "b")
                    or self.is_attacked(3, "b")
                    or self.is_attacked(2, "b")
                ):
                    raise ValueError(f"Illegal white O-O-O: {san!r}")
                self._apply_raw(4, 2, None)
                return "e1c1"
            else:
                if (
                    "q" not in self.castling
                    or b[60] != "k"
                    or b[56] != "r"
                    or b[59] is not None
                    or b[58] is not None
                    or b[57] is not None
                    or self.is_attacked(60, "w")
                    or self.is_attacked(59, "w")
                    or self.is_attacked(58, "w")
                ):
                    raise ValueError(f"Illegal black O-O-O: {san!r}")
                self._apply_raw(60, 58, None)
                return "e8c8"

        m = SAN_RE.match(core)
        if not m:
            raise ValueError(f"Malformed SAN {san!r}")
        piece_letter, dis_f, dis_r, is_cap, dest_str, _, promo = m.groups()
        ptype = piece_letter or "P"
        dest_sq = _sq_idx(dest_str)
        dest_r = dest_sq // 8
        dest_f = dest_sq % 8
        want_cap = is_cap is not None
        target = b[dest_sq]

        # Target square validation
        if target is not None:
            t_color = "w" if target.isupper() else "b"
            if t_color == turn or not want_cap:
                raise ValueError(f"Invalid capture/target for {san!r}")
        elif want_cap and not (ptype == "P" and dest_sq == self.ep_sq):
            raise ValueError(f"Capture flag on empty square {san!r}")

        wanted_piece = ptype if turn == "w" else ptype.lower()
        candidates: list[int] = []

        if ptype == "P":
            promo_rank = 7 if turn == "w" else 0
            if (dest_r == promo_rank) != (promo is not None):
                raise ValueError(f"Promotion mismatch in {san!r}")
            step = 1 if turn == "w" else -1
            src_r = dest_r - step
            if 0 <= src_r < 8:
                if want_cap:
                    for df in (-1, 1):
                        sf = dest_f + df
                        if 0 <= sf < 8:
                            ssq = src_r * 8 + sf
                            if b[ssq] == wanted_piece:
                                candidates.append(ssq)
                else:
                    ssq = src_r * 8 + dest_f
                    if b[ssq] == wanted_piece:
                        candidates.append(ssq)
                    elif b[ssq] is None:
                        start_r = 1 if turn == "w" else 6
                        if src_r - step == start_r:
                            ssq2 = start_r * 8 + dest_f
                            if b[ssq2] == wanted_piece:
                                candidates.append(ssq2)
        elif ptype == "N":
            for dr, df in KNIGHT_DELTAS:
                sr, sf = dest_r + dr, dest_f + df
                if 0 <= sr < 8 and 0 <= sf < 8:
                    ssq = sr * 8 + sf
                    if b[ssq] == wanted_piece:
                        candidates.append(ssq)
        elif ptype == "K":
            for dr, df in KING_DELTAS:
                sr, sf = dest_r + dr, dest_f + df
                if 0 <= sr < 8 and 0 <= sf < 8:
                    ssq = sr * 8 + sf
                    if b[ssq] == wanted_piece:
                        candidates.append(ssq)
        else:
            dirs = BISHOP_DIRS if ptype == "B" else (ROOK_DIRS if ptype == "R" else BISHOP_DIRS + ROOK_DIRS)
            for dr, df in dirs:
                sr, sf = dest_r + dr, dest_f + df
                while 0 <= sr < 8 and 0 <= sf < 8:
                    ssq = sr * 8 + sf
                    p = b[ssq]
                    if p is not None:
                        if p == wanted_piece:
                            candidates.append(ssq)
                        break
                    sr += dr
                    sf += df

        if dis_f is not None:
            want_f = ord(dis_f) - ord("a")
            candidates = [s for s in candidates if (s % 8) == want_f]
        if dis_r is not None:
            want_r = ord(dis_r) - ord("1")
            candidates = [s for s in candidates if (s // 8) == want_r]

        legal_from = [s for s in candidates if self._is_move_legal_test(s, dest_sq, promo)]
        if len(legal_from) != 1:
            raise ValueError(f"Ambiguous/illegal SAN {san!r} -> {legal_from}")
        from_sq = legal_from[0]
        self._apply_raw(from_sq, dest_sq, promo)
        return _sq_name(from_sq) + dest_str + (promo.lower() if promo else "")


def self_test_fast_board() -> None:
    """Verify FastBoard matches chess_validator.Position across tricky opening/tactical lines."""
    samples = [
        ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Ba4", "Nf6", "O-O", "Be7", "Re1", "b5", "Bb3", "d6", "c3", "O-O"],
        ["e4", "c5", "Nf3", "d6", "d4", "cxd4", "Nxd4", "Nf6", "Nc3", "a6", "Bg5", "e6", "f4", "Qb6", "Qd2", "Qxb2"],
        ["d4", "d5", "c4", "e6", "Nc3", "Nf6", "cxd5", "exd5", "Bg5", "c6", "e3", "Bf5", "Qf3", "Bg6", "O-O-O"],
        ["e4", "e6", "d4", "d5", "e5", "c5", "c3", "Nc6", "Nf3", "Qb6", "a3", "c4", "Nbd2", "f6", "b4", "cxb3"],
    ]
    for line in samples:
        fb = FastBoard()
        pos = Position.starting()
        for san in line:
            mv_ref, pos = pos.resolve_san(san)
            uci_fast = fb.push_san(san)
            assert uci_fast == mv_ref.uci, f"UCI mismatch on {san}: {uci_fast} != {mv_ref.uci}"
            pos_chk = Position.from_fen(fb.fen6(), require_fullmove_ge_1=False)
            assert pos_chk.board == pos.board and pos_chk.turn == pos.turn and pos_chk.castling == pos.castling and pos_chk.ep_sq == pos.ep_sq


def _translate_segment_ar(seg: str, ar_map: dict[str, str], ar_map_ci: dict[str, str]) -> str | None:
    s = seg.strip()
    if not s:
        return None
    for candidate in (
        s,
        s.replace("'s", ""),
        re.sub(r"\bVariation\b", "", s, flags=re.IGNORECASE).strip(),
        re.sub(r"\bDefense\b", "", s, flags=re.IGNORECASE).strip(),
        re.sub(r"\bDefence\b", "", s, flags=re.IGNORECASE).strip(),
        re.sub(r"\bOpening\b", "", s, flags=re.IGNORECASE).strip(),
        re.sub(r"\bSystem\b", "", s, flags=re.IGNORECASE).strip(),
        re.sub(r"\bLine\b", "", s, flags=re.IGNORECASE).strip(),
    ):
        if not candidate:
            continue
        hit = ar_map.get(candidate) or ar_map_ci.get(candidate.lower())
        if hit and has_arabic_script(hit):
            # Re-attach structural word if we stripped Defense/Attack/Variation/System
            low_orig = s.lower()
            low_cand = candidate.lower()
            if low_orig != low_cand:
                if "variation" in low_orig and "تفريع" not in hit:
                    return f"تفريع {hit}"
                if ("defense" in low_orig or "defence" in low_orig) and "دفاع" not in hit:
                    return f"دفاع {hit}"
                if "system" in low_orig and "نظام" not in hit:
                    return f"نظام {hit}"
                if "line" in low_orig and "خط" not in hit:
                    return f"خط {hit}"
            return hit

    # Word/phrase-level Arabic glossary assembly
    words = re.findall(r"[A-Za-z'\-\u00C0-\u024F0-9]+", s)
    if not words:
        return None
    translated_parts: list[str] = []
    matched_any = False
    i = 0
    while i < len(words):
        matched_phrase = False
        for span in (3, 2):
            if i + span <= len(words):
                phrase = " ".join(words[i : i + span]).lower()
                if phrase in ar_map_ci:
                    translated_parts.append(ar_map_ci[phrase])
                    matched_any = True
                    matched_phrase = True
                    i += span
                    break
                if phrase in ARABIC_TERM_MAP:
                    translated_parts.append(ARABIC_TERM_MAP[phrase])
                    matched_any = True
                    matched_phrase = True
                    i += span
                    break
        if matched_phrase:
            continue
        w = words[i]
        wl = w.lower()
        wl_no_s = wl[:-2] if wl.endswith("'s") else wl
        if wl in ar_map_ci:
            translated_parts.append(ar_map_ci[wl])
            matched_any = True
        elif wl_no_s in ar_map_ci:
            translated_parts.append(ar_map_ci[wl_no_s])
            matched_any = True
        elif wl in ARABIC_TERM_MAP:
            translated_parts.append(ARABIC_TERM_MAP[wl])
            matched_any = True
        elif wl_no_s in ARABIC_TERM_MAP:
            translated_parts.append(ARABIC_TERM_MAP[wl_no_s])
            matched_any = True
        else:
            translated_parts.append(w)
        i += 1
    if matched_any:
        # Put structural nouns (دفاع / هجوم / غامبت / تفريع / نظام) first in Arabic order when suffix-positioned
        if len(translated_parts) >= 2 and translated_parts[-1] in ("دفاع", "هجوم", "غامبت", "تفريع", "نظام", "خط", "افتتاحية", "افتتاح"):
            reordered = [translated_parts[-1], *translated_parts[:-1]]
            return " ".join(reordered)
        return " ".join(translated_parts)
    return None


def translate_opening_ar(name_en: str, ar_map: dict[str, str], ar_map_ci: dict[str, str]) -> str:
    clean = name_en.strip()
    if not clean:
        return "افتتاحية شطرنج"
    if clean in ar_map and has_arabic_script(ar_map[clean]):
        return ar_map[clean]
    if clean.lower() in ar_map_ci and has_arabic_script(ar_map_ci[clean.lower()]):
        return ar_map_ci[clean.lower()]

    if ":" in clean:
        head, tail = clean.split(":", 1)
        head_ar = _translate_segment_ar(head, ar_map, ar_map_ci)
        sub_segs = [seg.strip() for seg in tail.split(",") if seg.strip()]
        tail_parts: list[str] = []
        for seg in sub_segs:
            seg_ar = _translate_segment_ar(seg, ar_map, ar_map_ci)
            tail_parts.append(seg_ar if seg_ar else seg)
        if head_ar:
            return f"{head_ar}: {'، '.join(tail_parts)}" if tail_parts else head_ar

    if "," in clean:
        segs = [seg.strip() for seg in clean.split(",") if seg.strip()]
        parts = [_translate_segment_ar(seg, ar_map, ar_map_ci) or seg for seg in segs]
        joined = "، ".join(parts)
        if has_arabic_script(joined):
            return joined

    direct_seg = _translate_segment_ar(clean, ar_map, ar_map_ci)
    if direct_seg and has_arabic_script(direct_seg):
        return direct_seg

    return f"افتتاحية {clean}"


def build_arabic_aliases(name_en: str, name_ar: str) -> str:
    tokens: list[str] = [name_ar]
    norm = (
        name_ar.replace("أ", "ا")
        .replace("إ", "ا")
        .replace("آ", "ا")
        .replace("ة", "ه")
        .replace("ى", "ي")
    )
    if norm != name_ar:
        tokens.append(norm)
    stripped_al = " ".join(w[2:] if w.startswith("ال") and len(w) > 3 else w for w in norm.split())
    if stripped_al and stripped_al != norm:
        tokens.append(stripped_al)
    low_en = name_en.lower()
    for needle, alias_str in ARABIC_SEARCH_ALIASES:
        if needle in low_en:
            tokens.append(alias_str)
    return " ".join(dict.fromkeys(t for t in tokens if t))


def _infer_eco_from_name(name_en: str) -> str:
    low = name_en.lower()
    if "sicilian" in low:
        return "B20"
    if "french" in low:
        return "C00"
    if "caro-kann" in low:
        return "B10"
    if "ruy lopez" in low or "spanish" in low:
        return "C60"
    if "italian" in low:
        return "C50"
    if "queen's gambit" in low:
        return "D06"
    if "king's indian" in low:
        return "E60"
    if "nimzo-indian" in low:
        return "E20"
    if "grünfeld" in low or "grunfeld" in low:
        return "D80"
    if "english" in low:
        return "A10"
    if "slav" in low:
        return "D10"
    if "dutch" in low:
        return "A80"
    if "scandinavian" in low:
        return "B01"
    if "alekhine" in low:
        return "B02"
    if "pirc" in low:
        return "B07"
    if "london" in low:
        return "D02"
    return "A00"


def load_opening_dictionaries(
    *,
    eco_gz: Path,
    lotus_apk: Path,
    arabic_openings_gz: Path,
) -> tuple[dict[str, tuple[str, str, str, str]], dict[str, str], dict[str, str]]:
    """Returns:
    - fen_to_meta: {fen4: (fen6, eco, name_en, canonical_moves_uci_str)}
    - ar_map: {en_key: ar_val}
    - ar_map_ci: {en_key.lower(): ar_val}
    """
    ar_map: dict[str, str] = {}
    if arabic_openings_gz.is_file():
        with gzip.open(arabic_openings_gz, "rt", encoding="utf-8") as fh:
            obj = json.load(fh)
            ar_map = {str(k).strip(): str(v).strip() for k, v in obj.get("translations", {}).items()}
    ar_map_ci = {k.lower(): v for k, v in ar_map.items()}

    fen_to_meta: dict[str, tuple[str, str, str, str]] = {
        STARTPOS_FEN4: (STARTPOS_FEN6, "A00", "Starting Position", "")
    }

    fb = FastBoard()

    # 1. ECO openings (3,865 lines)
    if eco_gz.is_file():
        with gzip.open(eco_gz, "rt", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                cols = line.rstrip("\r\n").split("\t")
                if len(cols) < 3:
                    continue
                eco, name_en, uci_seq = cols[0].strip(), cols[1].strip(), cols[2].strip()
                fb.reset()
                norm_uci: list[str] = []
                ok = True
                for raw_u in uci_seq.split():
                    try:
                        norm_uci.append(fb.push_uci(raw_u))
                    except Exception:
                        ok = False
                        break
                if ok:
                    fk = fb.fen4()
                    fen_to_meta[fk] = (fb.fen6(), eco, name_en, " ".join(norm_uci))

    # 2. Lotus opening_names.txt (2,982 FEN4 lines) & opening_moves.txt (87 lines)
    if lotus_apk.is_file():
        with zipfile.ZipFile(lotus_apk, "r") as zf:
            names_entry = "assets/flutter_assets/assets/databases/opening_names.txt"
            if names_entry in zf.namelist():
                txt = zf.read(names_entry).decode("utf-8", errors="replace")
                for line in txt.splitlines():
                    if ";" not in line:
                        continue
                    fk_raw, name_en = line.split(";", 1)
                    fk = " ".join(fk_raw.strip().split()[:4])
                    name_en = name_en.strip()
                    if not fk or not name_en:
                        continue
                    if fk not in fen_to_meta:
                        fen_to_meta[fk] = (f"{fk} 0 1", _infer_eco_from_name(name_en), name_en, "")
            moves_entry = "assets/flutter_assets/assets/databases/opening_moves.txt"
            if moves_entry in zf.namelist():
                txt = zf.read(moves_entry).decode("utf-8", errors="replace")
                for line in txt.splitlines():
                    if ";" not in line:
                        continue
                    name_en, uci_seq = line.split(";", 1)
                    name_en = name_en.strip()
                    fb.reset()
                    norm_uci = []
                    ok = True
                    for raw_u in uci_seq.strip().split():
                        try:
                            norm_uci.append(fb.push_uci(raw_u))
                        except Exception:
                            ok = False
                            break
                    if ok and name_en:
                        fk = fb.fen4()
                        if fk not in fen_to_meta:
                            fen_to_meta[fk] = (
                                fb.fen6(),
                                _infer_eco_from_name(name_en),
                                name_en,
                                " ".join(norm_uci),
                            )

    return fen_to_meta, ar_map, ar_map_ci


def run_openings_etl(
    *,
    eco_gz: Path,
    lotus_apk: Path,
    arabic_openings_gz: Path,
    flutter_cc0: Path,
    shards_dir: Path,
    maui_cc0: Path,
    out_path: Path,
    pgn_url: str = DEFAULT_LICHESS_PGN_URL,
    pgn_file: Path | None = None,
    max_games: int = 300_000,
    min_games: int = 240_000,
    target_rows: int = 340_000,
    max_plies: int = 13,
    offline_only: bool = False,
    summary_out: Path | None = None,
) -> dict[str, object]:
    t0 = time.monotonic()
    self_test_fast_board()

    fen_to_meta, ar_map, ar_map_ci = load_opening_dictionaries(
        eco_gz=eco_gz,
        lotus_apk=lotus_apk,
        arabic_openings_gz=arabic_openings_gz,
    )
    print(
        f"[openings-etl] Dictionaries loaded: named_fens={len(fen_to_meta)}, "
        f"ar_keys={len(ar_map)} elapsed={time.monotonic() - t0:.1f}s",
        flush=True,
    )

    # Compact per-fen4 storage:
    # pos_info[fen4] = [fen6, eco, name_en, canonical_moves_str]
    pos_info: dict[str, list[object]] = {}
    # band_slots[fen4] = [slot0_or_None, slot1_or_None, slot2_or_None]
    # slot = [w, d, b, elo_sum, cands_dict] where cands_dict[uci] = [san, w, d, b, elo_sum]
    band_slots: dict[str, list[list[object] | None]] = {}

    def ensure_pos(fk: str, fen6: str, eco: str, name_en: str, moves_str: str) -> list[object]:
        info = pos_info.get(fk)
        if info is None:
            if fk in fen_to_meta:
                m_fen6, m_eco, m_name, m_moves = fen_to_meta[fk]
                info = [m_fen6 if m_fen6 != f"{fk} 0 1" else fen6, m_eco, m_name, m_moves or moves_str]
            else:
                info = [fen6, eco, name_en, moves_str]
            pos_info[fk] = info
        else:
            if not info[3] and moves_str:
                info[3] = moves_str
            elif moves_str and info[3] and len(moves_str) < len(str(info[3])) and fk not in fen_to_meta:
                info[3] = moves_str
            if info[2] in ("Starting Position", "Chess Opening") and name_en not in ("Starting Position", "Chess Opening"):
                info[1] = eco
                info[2] = name_en
        return info

    def add_stat(fk: str, b_idx: int, uci: str, san: str, w: int, d: int, b: int, elo_sum: int) -> None:
        slots = band_slots.get(fk)
        if slots is None:
            slots = [None, None, None]
            band_slots[fk] = slots
        slot = slots[b_idx]
        if slot is None:
            slot = [0, 0, 0, 0, {}]
            slots[b_idx] = slot
        slot[0] += w  # type: ignore[operator]
        slot[1] += d  # type: ignore[operator]
        slot[2] += b  # type: ignore[operator]
        slot[3] += elo_sum  # type: ignore[operator]
        cands: dict[str, list[object]] = slot[4]  # type: ignore[assignment]
        c = cands.get(uci)
        if c is None:
            cands[uci] = [san, w, d, b, elo_sum]
        else:
            c[1] += w  # type: ignore[operator]
            c[2] += d  # type: ignore[operator]
            c[3] += b  # type: ignore[operator]
            c[4] += elo_sum  # type: ignore[operator]

    # 1. Load & deduplicate local 16-col & 7-col CC0/shards
    local_edges: dict[tuple[str, str], tuple[str, int, tuple[tuple[int, int, int, int], ...]]] = {}
    shard_files: list[Path] = []
    if flutter_cc0.is_file():
        shard_files.append(flutter_cc0)
    if shards_dir.is_dir():
        shard_files.extend(sorted(shards_dir.glob("*.tsv.gz")))
    if maui_cc0.is_file() and maui_cc0.resolve() != flutter_cc0.resolve():
        shard_files.append(maui_cc0)

    for gz_path in shard_files:
        with gzip.open(gz_path, "rt", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                cols = line.rstrip("\r\n").split("\t")
                if len(cols) < 7:
                    continue
                prefix_raw = " ".join(cols[0].strip().lower().split())
                uci_raw = cols[1].strip().lower()
                san = cols[2].strip()
                try:
                    w_all, d_all, b_all, avg_elo = int(cols[3]), int(cols[4]), int(cols[5]), int(cols[6])
                except ValueError:
                    continue
                tot_all = w_all + d_all + b_all
                if tot_all <= 0:
                    continue
                if len(cols) >= 16:
                    try:
                        u14 = (int(cols[7]), int(cols[8]), int(cols[9]))
                        mid = (int(cols[10]), int(cols[11]), int(cols[12]))
                        hi = (int(cols[13]), int(cols[14]), int(cols[15]))
                    except ValueError:
                        continue
                    elo_u14 = max(900, min(1380, avg_elo if avg_elo < 1400 else 1250))
                    elo_mid = max(1400, min(1900, avg_elo))
                    elo_hi = max(1950, min(2800, avg_elo if avg_elo > 1900 else 2050))
                    bands_tuple = (
                        (*u14, sum(u14) * elo_u14),
                        (*mid, sum(mid) * elo_mid),
                        (*hi, sum(hi) * elo_hi),
                    )
                else:
                    if avg_elo < 1400:
                        bands_tuple = ((w_all, d_all, b_all, tot_all * avg_elo), (0, 0, 0, 0), (0, 0, 0, 0))
                    elif avg_elo <= 1900:
                        bands_tuple = ((0, 0, 0, 0), (w_all, d_all, b_all, tot_all * avg_elo), (0, 0, 0, 0))
                    else:
                        bands_tuple = ((0, 0, 0, 0), (0, 0, 0, 0), (w_all, d_all, b_all, tot_all * avg_elo))

                ekey = (prefix_raw, uci_raw)
                prev = local_edges.get(ekey)
                if prev is None or tot_all > prev[1]:
                    local_edges[ekey] = (san, tot_all, bands_tuple)

    fb = FastBoard()
    local_positions_seeded = 0
    for (prefix_str, uci_raw), (san, _tot, bands_tuple) in local_edges.items():
        fb.reset()
        prefix_norm: list[str] = []
        ok = True
        if prefix_str:
            for m_u in prefix_str.split():
                try:
                    prefix_norm.append(fb.push_uci(m_u))
                except Exception:
                    ok = False
                    break
        if not ok:
            continue
        fk = fb.fen4()
        fen6 = fb.fen6()
        try:
            norm_move_uci = fb.push_uci(uci_raw)
        except Exception:
            continue
        ensure_pos(fk, fen6, "A00", "Chess Opening", " ".join(prefix_norm))
        for b_idx, (bw, bd, bb, belo) in enumerate(bands_tuple):
            if bw + bd + bb > 0:
                add_stat(fk, b_idx, norm_move_uci, san, bw, bd, bb, belo)
        local_positions_seeded += 1

    print(
        f"[openings-etl] Local shards/CC0 seeded: edges={local_positions_seeded} "
        f"unique_fens={len(band_slots)} elapsed={time.monotonic() - t0:.1f}s",
        flush=True,
    )

    # 2. Stream Lichess Standard Rated PGN
    games_processed = 0
    pgn_errors = 0
    # Transition cache: (fen4, san_clean) -> (uci, next_fen4, next_board_tuple, next_turn, next_castling, next_ep, next_wk, next_bk)
    tcache: dict[tuple[str, str], tuple[str, str, tuple[str | None, ...], str, str, int | None, int, int]] = {}
    tcache_limit = 60_000
    est_rows = 0

    if not offline_only and max_games > 0:
        proc: subprocess.Popen[str] | None = None
        fh_pgn = None
        try:
            if pgn_file is not None and pgn_file.is_file():
                if pgn_file.name.endswith(".zst"):
                    proc = subprocess.Popen(
                        ["zstd", "-dc", str(pgn_file)],
                        stdout=subprocess.PIPE,
                        text=True,
                        encoding="utf-8",
                        errors="replace",
                        bufsize=1024 * 64,
                    )
                    fh_pgn = proc.stdout
                else:
                    fh_pgn = pgn_file.open("rt", encoding="utf-8", errors="replace")
            elif pgn_url:
                cmd = f"curl -fsSL '{pgn_url}' | zstd -dc"
                proc = subprocess.Popen(
                    ["bash", "-c", cmd],
                    stdout=subprocess.PIPE,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    bufsize=1024 * 64,
                )
                fh_pgn = proc.stdout

            def process_game(h: dict[str, str], mtext: str) -> None:
                nonlocal games_processed, pgn_errors, est_rows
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
                    b_idx = 0
                elif avg_elo <= 1900:
                    b_idx = 1
                else:
                    b_idx = 2

                cleaned = BRACES_RE.sub("", mtext)
                if "(" in cleaned:
                    cleaned = PARENS_RE.sub("", cleaned)
                if "$" in cleaned:
                    cleaned = NAG_RE.sub("", cleaned)
                cleaned = MOVENUM_RE.sub(" ", cleaned)
                tokens = [
                    tok.rstrip("!?")
                    for tok in cleaned.split()
                    if tok and tok not in ("1-0", "0-1", "1/2-1/2", "*")
                ][:max_plies]
                if len(tokens) < 2:
                    return

                fb.reset()
                cur_fk = STARTPOS_FEN4
                cur_eco = h.get("ECO", "A00").strip() or "A00"
                cur_name = h.get("Opening", "").strip()
                active_eco = cur_eco
                active_name = cur_name or "Chess Opening"
                prefix_uci: list[str] = []

                for ply_idx, san in enumerate(tokens):
                    if ply_idx >= max_plies - 1:
                        break
                    tkey = (cur_fk, san)
                    cached = tcache.get(tkey)
                    if cached is None:
                        try:
                            uci = fb.push_san(san)
                        except Exception:
                            pgn_errors += 1
                            break
                        next_fk = fb.fen4()
                        if len(tcache) < tcache_limit:
                            tcache[tkey] = (
                                uci,
                                next_fk,
                                tuple(fb.board),
                                fb.turn,
                                fb.castling,
                                fb.ep_sq,
                                fb.wk_sq,
                                fb.bk_sq,
                            )
                    else:
                        uci, next_fk, nb, nturn, ncast, nep, nwk, nbk = cached
                        fb.board = list(nb)
                        fb.turn = nturn
                        fb.castling = ncast
                        fb.ep_sq = nep
                        fb.wk_sq = nwk
                        fb.bk_sq = nbk
                        if fb.turn == "w":
                            fb.fullmove += 1

                    # Ensure current position metadata & accumulate stats
                    if cur_fk not in pos_info:
                        fen6_approx = f"{cur_fk} 0 {(ply_idx // 2) + 1}"
                        c_eco, c_name = (
                            (fen_to_meta[cur_fk][1], fen_to_meta[cur_fk][2])
                            if cur_fk in fen_to_meta
                            else (active_eco, active_name)
                        )
                        ensure_pos(cur_fk, fen6_approx, c_eco, c_name, " ".join(prefix_uci))
                    else:
                        ensure_pos(cur_fk, "", active_eco, active_name, " ".join(prefix_uci))

                    prev_slots = band_slots.get(cur_fk)
                    was_new_slot = prev_slots is None or prev_slots[b_idx] is None
                    was_new_fk = prev_slots is None
                    add_stat(cur_fk, b_idx, uci, san, w_inc, d_inc, b_inc, avg_elo)
                    if was_new_fk:
                        est_rows += 2  # band + 'all'
                    elif was_new_slot:
                        est_rows += 1

                    if next_fk in fen_to_meta:
                        active_eco, active_name = fen_to_meta[next_fk][1], fen_to_meta[next_fk][2]

                    prefix_uci.append(uci)
                    cur_fk = next_fk

                games_processed += 1

            if fh_pgn is not None:
                headers: dict[str, str] = {}
                movetext_lines: list[str] = []
                for line in fh_pgn:
                    s = line.strip()
                    if s.startswith("["):
                        if movetext_lines and headers:
                            process_game(headers, " ".join(movetext_lines))
                            headers = {}
                            movetext_lines = []
                            if (games_processed >= min_games and est_rows >= int(target_rows * 1.35)) or games_processed >= max_games:
                                break
                            if games_processed % 50_000 == 0 and games_processed > 0:
                                print(
                                    f"[openings-etl] games={games_processed} fens={len(band_slots)} "
                                    f"est_rows={est_rows} tcache={len(tcache)} elapsed={time.monotonic() - t0:.1f}s",
                                    flush=True,
                                )
                        m = HEADER_RE.match(s)
                        if m:
                            headers[m.group(1)] = m.group(2)
                    elif s:
                        movetext_lines.append(s)
                if movetext_lines and headers and games_processed < max_games:
                    process_game(headers, " ".join(movetext_lines))
        finally:
            if proc is not None:
                try:
                    proc.terminate()
                    proc.wait(timeout=3)
                except Exception:
                    proc.kill()
            elif fh_pgn is not None:
                fh_pgn.close()

    print(
        f"[openings-etl] Stream done: games={games_processed} pgn_errors={pgn_errors} "
        f"unique_fens={len(band_slots)} elapsed={time.monotonic() - t0:.1f}s",
        flush=True,
    )

    # Free transition cache before materializing rows
    tcache.clear()

    # Materialize records across 3 concrete bands + derived 'all' band
    # Filter: total_games >= 2 OR (fen4 in fen_to_meta and total_games >= 1)
    ar_cache: dict[str, str] = {}
    alias_cache: dict[tuple[str, str], str] = {}
    records: list[dict[str, object]] = []
    band_counts: Counter[str] = Counter()

    def build_top_moves(cands: dict[str, list[object]]) -> list[dict[str, object]]:
        sorted_cands = sorted(
            cands.items(),
            key=lambda kv: (int(kv[1][1]) + int(kv[1][2]) + int(kv[1][3]), kv[0]),  # type: ignore[arg-type]
            reverse=True,
        )[:10]
        out: list[dict[str, object]] = []
        for uci, cv in sorted_cands:
            cw, cd, cb, celo = int(cv[1]), int(cv[2]), int(cv[3]), int(cv[4])  # type: ignore[arg-type]
            ctot = cw + cd + cb
            if ctot <= 0:
                continue
            out.append(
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
        return out

    for fk, slots in band_slots.items():
        info = pos_info[fk]
        fen6 = str(info[0])
        eco = str(info[1])
        name_en = str(info[2])
        moves_str = str(info[3])
        moves_list = moves_str.split() if moves_str else []
        is_named = fk in fen_to_meta

        name_ar = ar_cache.get(name_en)
        if name_ar is None:
            name_ar = translate_opening_ar(name_en, ar_map, ar_map_ci)
            ar_cache[name_en] = name_ar
        aliases = alias_cache.get((name_en, name_ar))
        if aliases is None:
            aliases = build_arabic_aliases(name_en, name_ar)
            alias_cache[(name_en, name_ar)] = aliases

        # Accumulate 'all' across the 3 concrete bands
        all_w = all_d = all_b = all_elo = 0
        all_cands: dict[str, list[object]] = {}

        for b_idx, band_name in enumerate(BANDS):
            slot = slots[b_idx]
            if slot is None:
                continue
            w, d, b, elo_sum, cands = int(slot[0]), int(slot[1]), int(slot[2]), int(slot[3]), slot[4]  # type: ignore[arg-type]
            tot = w + d + b
            if tot <= 0:
                continue
            all_w += w
            all_d += d
            all_b += b
            all_elo += elo_sum
            for uci, cv in cands.items():  # type: ignore[attr-defined]
                ac = all_cands.get(uci)
                if ac is None:
                    all_cands[uci] = [cv[0], int(cv[1]), int(cv[2]), int(cv[3]), int(cv[4])]
                else:
                    ac[1] += int(cv[1])  # type: ignore[operator]
                    ac[2] += int(cv[2])  # type: ignore[operator]
                    ac[3] += int(cv[3])  # type: ignore[operator]
                    ac[4] += int(cv[4])  # type: ignore[operator]

            if tot < 2 and not is_named:
                continue
            top_moves = build_top_moves(cands)  # type: ignore[arg-type]
            if not top_moves:
                continue
            avg_elo = max(400, min(3200, elo_sum // tot))
            band_counts[band_name] += 1
            records.append(
                {
                    "fen": fen6,
                    "fen_key": fk,
                    "eco": eco,
                    "name_en": name_en,
                    "name_ar": name_ar,
                    "elo_band": band_name,
                    "white_wins": w,
                    "draws": d,
                    "black_wins": b,
                    "total_games": tot,
                    "avg_elo": avg_elo,
                    "moves_uci": moves_list,
                    "top_moves": top_moves,
                    "search_aliases": aliases,
                }
            )

        all_tot = all_w + all_d + all_b
        if all_tot > 0 and (all_tot >= 2 or is_named):
            all_top = build_top_moves(all_cands)
            if all_top:
                band_counts["all"] += 1
                records.append(
                    {
                        "fen": fen6,
                        "fen_key": fk,
                        "eco": eco,
                        "name_en": name_en,
                        "name_ar": name_ar,
                        "elo_band": "all",
                        "white_wins": all_w,
                        "draws": all_d,
                        "black_wins": all_b,
                        "total_games": all_tot,
                        "avg_elo": max(400, min(3200, all_elo // all_tot)),
                        "moves_uci": moves_list,
                        "top_moves": all_top,
                        "search_aliases": aliases,
                    }
                )

    # Sort deterministically by (total_games DESC, fen_key ASC, elo_band ASC) for <5ms FTS5 queries
    records.sort(key=lambda r: (-int(r["total_games"]), str(r["fen_key"]), str(r["elo_band"])))  # type: ignore[arg-type]

    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = out_path.with_name(out_path.name + ".tmp")
    with gzip.GzipFile(filename=str(tmp_out), mode="wb", compresslevel=6, mtime=0) as gz:
        for rec in records:
            gz.write((json.dumps(rec, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8"))
    os.replace(tmp_out, out_path)

    summary = {
        "total_openings": len(records),
        "by_elo_band": dict(sorted(band_counts.items())),
        "unique_fen4": len(band_slots),
        "named_fens_loaded": len(fen_to_meta),
        "local_edges_seeded": local_positions_seeded,
        "pgn_games_processed": games_processed,
        "pgn_errors": pgn_errors,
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
    parser = argparse.ArgumentParser(description="ETL ChessMind Elo-banded openings into JSONL.GZ")
    parser.add_argument(
        "--eco-gz",
        type=Path,
        default=root / "chessmind" / "assets" / "data" / "eco_openings.tsv.gz",
    )
    parser.add_argument(
        "--lotus-apk",
        type=Path,
        default=root / "reference" / "Lotus+Chess+–+Trainer_4.0.6_APKPure" / "com.lotuschess.app.apk",
    )
    parser.add_argument(
        "--arabic-openings-gz",
        type=Path,
        default=root / "shared" / "content" / "arabic_openings.json.gz",
    )
    parser.add_argument(
        "--flutter-cc0",
        type=Path,
        default=root / "chessmind" / "assets" / "data" / "opening_stats_cc0.tsv.gz",
    )
    parser.add_argument(
        "--shards-dir",
        type=Path,
        default=root / "chessmind" / "assets" / "data" / "opening_shards",
    )
    parser.add_argument(
        "--maui-cc0",
        type=Path,
        default=root / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "opening_stats_cc0.tsv.gz",
    )
    parser.add_argument("--pgn-url", type=str, default=DEFAULT_LICHESS_PGN_URL)
    parser.add_argument("--pgn-file", type=Path, default=None)
    parser.add_argument("--max-games", type=int, default=300_000)
    parser.add_argument("--min-games", type=int, default=240_000)
    parser.add_argument("--target-rows", type=int, default=340_000)
    parser.add_argument("--max-plies", type=int, default=13)
    parser.add_argument("--offline-only", action="store_true")
    parser.add_argument("--out", type=Path, required=True, help="Output .jsonl.gz path")
    parser.add_argument("--summary-out", type=Path, default=None)
    args = parser.parse_args()

    summary = run_openings_etl(
        eco_gz=args.eco_gz,
        lotus_apk=args.lotus_apk,
        arabic_openings_gz=args.arabic_openings_gz,
        flutter_cc0=args.flutter_cc0,
        shards_dir=args.shards_dir,
        maui_cc0=args.maui_cc0,
        out_path=args.out,
        pgn_url=args.pgn_url,
        pgn_file=args.pgn_file,
        max_games=args.max_games,
        min_games=args.min_games,
        target_rows=args.target_rows,
        max_plies=args.max_plies,
        offline_only=args.offline_only,
        summary_out=args.summary_out,
    )
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    if not args.offline_only and int(summary["total_openings"]) < 250_000:
        raise RuntimeError(f"Expected >= 250,000 openings, got {summary['total_openings']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
