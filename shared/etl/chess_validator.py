"""Pure Python 3 stdlib chess rules engine, FEN validator, and PGN/SAN/UCI processor."""

from __future__ import annotations

from dataclasses import dataclass
import re
from typing import Iterable


PIECE_CHARS = frozenset("PNBRQKpnbrqk")
PIECE_VALUES = {"P": 1, "N": 3, "B": 3, "R": 5, "Q": 9, "K": 0}
CASTLING_ORDER = "KQkq"

KNIGHT_DELTAS = ((-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1))
BISHOP_DIRS = ((-1, -1), (-1, 1), (1, -1), (1, 1))
ROOK_DIRS = ((-1, 0), (1, 0), (0, -1), (0, 1))
KING_DELTAS = (
    (-1, -1), (-1, 0), (-1, 1),
    (0, -1),           (0, 1),
    (1, -1),  (1, 0),  (1, 1),
)

SAN_RE = re.compile(r"^([NBRQK])?([a-h])?([1-8])?(x)?([a-h][1-8])(=([NBRQ]))?$")
PGN_TAG_RE = re.compile(r'^\s*\[([A-Za-z0-9_]+)\s+"((?:\\.|[^"\\])*)"\]\s*$')


def sq_index(name: str) -> int:
    if len(name) != 2 or name[0] not in "abcdefgh" or name[1] not in "12345678":
        raise ValueError(f"Invalid square name: {name!r}")
    return (ord(name[1]) - ord("1")) * 8 + (ord(name[0]) - ord("a"))


def sq_name(sq: int) -> str:
    return chr(ord("a") + (sq % 8)) + chr(ord("1") + (sq // 8))


def piece_color(piece: str) -> str:
    return "w" if piece.isupper() else "b"


@dataclass(frozen=True)
class Move:
    from_sq: int
    to_sq: int
    promo: str | None = None

    @property
    def uci(self) -> str:
        return sq_name(self.from_sq) + sq_name(self.to_sq) + (self.promo.lower() if self.promo else "")


class Position:
    __slots__ = ("board", "turn", "castling", "ep_sq", "halfmove", "fullmove")

    def __init__(
        self,
        board: list[str | None],
        turn: str,
        castling: str,
        ep_sq: int | None,
        halfmove: int,
        fullmove: int,
    ) -> None:
        self.board = board
        self.turn = turn
        self.castling = castling
        self.ep_sq = ep_sq
        self.halfmove = halfmove
        self.fullmove = fullmove

    @classmethod
    def starting(cls) -> Position:
        return cls.from_fen("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")

    @classmethod
    def from_fen(cls, fen: str, *, require_fullmove_ge_1: bool = True) -> Position:
        parts = fen.strip().split()
        if len(parts) != 6:
            raise ValueError(f"FEN must have 6 fields, got {len(parts)}: {fen!r}")

        board_str, turn, castling, ep_str, hm_str, fm_str = parts
        ranks = board_str.split("/")
        if len(ranks) != 8:
            raise ValueError(f"FEN board must have 8 ranks: {fen!r}")

        board: list[str | None] = [None] * 64
        wk_count = 0
        bk_count = 0
        for fen_rank_idx, rank_str in enumerate(ranks):
            rank = 7 - fen_rank_idx
            file = 0
            for ch in rank_str:
                if ch in "12345678":
                    file += int(ch)
                elif ch in PIECE_CHARS:
                    if file >= 8:
                        raise ValueError(f"Rank overflow in FEN: {fen!r}")
                    if ch in ("P", "p") and rank in (0, 7):
                        raise ValueError(f"Pawn on rank 1 or 8 in FEN: {fen!r}")
                    if ch == "K":
                        wk_count += 1
                    elif ch == "k":
                        bk_count += 1
                    board[rank * 8 + file] = ch
                    file += 1
                else:
                    raise ValueError(f"Invalid FEN piece char {ch!r}: {fen!r}")
            if file != 8:
                raise ValueError(f"Rank width != 8 in FEN: {fen!r}")

        if wk_count != 1 or bk_count != 1:
            raise ValueError(f"Invalid king count (W={wk_count}, B={bk_count}) in FEN: {fen!r}")

        if turn not in ("w", "b"):
            raise ValueError(f"Invalid side to move {turn!r}: {fen!r}")

        if castling != "-":
            if not castling or any(c not in CASTLING_ORDER for c in castling):
                raise ValueError(f"Invalid castling rights {castling!r}: {fen!r}")
            if len(set(castling)) != len(castling):
                raise ValueError(f"Duplicate castling char in {castling!r}: {fen!r}")
            if "".join(c for c in CASTLING_ORDER if c in castling) != castling:
                raise ValueError(f"Non-canonical castling order {castling!r}: {fen!r}")
            if "K" in castling and (board[4] != "K" or board[7] != "R"):
                raise ValueError(f"Inconsistent K castling right in FEN: {fen!r}")
            if "Q" in castling and (board[4] != "K" or board[0] != "R"):
                raise ValueError(f"Inconsistent Q castling right in FEN: {fen!r}")
            if "k" in castling and (board[60] != "k" or board[63] != "r"):
                raise ValueError(f"Inconsistent k castling right in FEN: {fen!r}")
            if "q" in castling and (board[60] != "k" or board[56] != "r"):
                raise ValueError(f"Inconsistent q castling right in FEN: {fen!r}")

        ep_sq: int | None = None
        if ep_str != "-":
            ep_sq = sq_index(ep_str)
            ep_rank = ep_sq // 8
            if (turn == "w" and ep_rank != 5) or (turn == "b" and ep_rank != 2):
                raise ValueError(f"Invalid en-passant rank for turn {turn}: {fen!r}")
            if board[ep_sq] is not None:
                raise ValueError(f"En-passant target square not empty: {fen!r}")
            if turn == "w":
                pawn_sq = ep_sq - 8
                origin_sq = ep_sq + 8
                expected_pawn = "p"
            else:
                pawn_sq = ep_sq + 8
                origin_sq = ep_sq - 8
                expected_pawn = "P"
            if board[pawn_sq] != expected_pawn:
                raise ValueError(
                    f"Phantom en-passant square (missing pawn at {sq_name(pawn_sq)}): {fen!r}"
                )
            if board[origin_sq] is not None:
                raise ValueError(
                    f"Phantom en-passant square (origin {sq_name(origin_sq)} not empty): {fen!r}"
                )

        try:
            halfmove = int(hm_str)
            fullmove = int(fm_str)
        except ValueError as exc:
            raise ValueError(f"Non-integer halfmove/fullmove in FEN: {fen!r}") from exc

        if halfmove < 0 or (require_fullmove_ge_1 and fullmove < 1) or fullmove < 0:
            raise ValueError(f"Invalid move counters ({halfmove}, {fullmove}) in FEN: {fen!r}")

        pos = cls(board, turn, castling, ep_sq, halfmove, fullmove)
        opp = "b" if turn == "w" else "w"
        if pos.is_in_check(opp):
            raise ValueError(f"Opponent king is already in check in FEN: {fen!r}")
        return pos

    def piece_count(self) -> int:
        return sum(1 for p in self.board if p is not None)

    def king_square(self, color: str) -> int:
        target = "K" if color == "w" else "k"
        for sq, p in enumerate(self.board):
            if p == target:
                return sq
        raise RuntimeError(f"King missing for {color}")

    def is_square_attacked(self, sq: int, by_color: str) -> bool:
        r = sq // 8
        f = sq % 8
        board = self.board

        # Pawn attacks
        pawn = "P" if by_color == "w" else "p"
        pawn_r = r - 1 if by_color == "w" else r + 1
        if 0 <= pawn_r < 8:
            for df in (-1, 1):
                pf = f + df
                if 0 <= pf < 8 and board[pawn_r * 8 + pf] == pawn:
                    return True

        # Knight attacks
        knight = "N" if by_color == "w" else "n"
        for dr, df in KNIGHT_DELTAS:
            nr, nf = r + dr, f + df
            if 0 <= nr < 8 and 0 <= nf < 8 and board[nr * 8 + nf] == knight:
                return True

        # Diagonal rays (bishop / queen)
        bishop = "B" if by_color == "w" else "b"
        queen = "Q" if by_color == "w" else "q"
        for dr, df in BISHOP_DIRS:
            nr, nf = r + dr, f + df
            while 0 <= nr < 8 and 0 <= nf < 8:
                p = board[nr * 8 + nf]
                if p is not None:
                    if p == bishop or p == queen:
                        return True
                    break
                nr += dr
                nf += df

        # Orthogonal rays (rook / queen)
        rook = "R" if by_color == "w" else "r"
        for dr, df in ROOK_DIRS:
            nr, nf = r + dr, f + df
            while 0 <= nr < 8 and 0 <= nf < 8:
                p = board[nr * 8 + nf]
                if p is not None:
                    if p == rook or p == queen:
                        return True
                    break
                nr += dr
                nf += df

        # King adjacency
        king = "K" if by_color == "w" else "k"
        for dr, df in KING_DELTAS:
            nr, nf = r + dr, f + df
            if 0 <= nr < 8 and 0 <= nf < 8 and board[nr * 8 + nf] == king:
                return True

        return False

    def is_in_check(self, color: str | None = None) -> bool:
        c = color or self.turn
        opp = "b" if c == "w" else "w"
        return self.is_square_attacked(self.king_square(c), opp)

    def _pseudo_moves(self) -> list[Move]:
        moves: list[Move] = []
        turn = self.turn
        opp = "b" if turn == "w" else "w"
        board = self.board

        for sq, piece in enumerate(board):
            if piece is None or piece_color(piece) != turn:
                continue
            r = sq // 8
            f = sq % 8
            ptype = piece.upper()

            if ptype == "P":
                step = 1 if turn == "w" else -1
                start_rank = 1 if turn == "w" else 6
                promo_rank = 7 if turn == "w" else 0
                nr = r + step
                if 0 <= nr < 8:
                    fwd = nr * 8 + f
                    if board[fwd] is None:
                        if nr == promo_rank:
                            for pr in ("Q", "R", "B", "N"):
                                moves.append(Move(sq, fwd, pr))
                        else:
                            moves.append(Move(sq, fwd))
                            if r == start_rank:
                                fwd2 = (r + 2 * step) * 8 + f
                                if board[fwd2] is None:
                                    moves.append(Move(sq, fwd2))
                    for df in (-1, 1):
                        nf = f + df
                        if 0 <= nf < 8:
                            cap_sq = nr * 8 + nf
                            target = board[cap_sq]
                            if target is not None and piece_color(target) == opp:
                                if nr == promo_rank:
                                    for pr in ("Q", "R", "B", "N"):
                                        moves.append(Move(sq, cap_sq, pr))
                                else:
                                    moves.append(Move(sq, cap_sq))
                            elif self.ep_sq is not None and cap_sq == self.ep_sq:
                                moves.append(Move(sq, cap_sq))

            elif ptype == "N":
                for dr, df in KNIGHT_DELTAS:
                    nr, nf = r + dr, f + df
                    if 0 <= nr < 8 and 0 <= nf < 8:
                        nsq = nr * 8 + nf
                        target = board[nsq]
                        if target is None or piece_color(target) == opp:
                            moves.append(Move(sq, nsq))

            elif ptype in ("B", "R", "Q"):
                dirs = BISHOP_DIRS if ptype == "B" else (ROOK_DIRS if ptype == "R" else BISHOP_DIRS + ROOK_DIRS)
                for dr, df in dirs:
                    nr, nf = r + dr, f + df
                    while 0 <= nr < 8 and 0 <= nf < 8:
                        nsq = nr * 8 + nf
                        target = board[nsq]
                        if target is None:
                            moves.append(Move(sq, nsq))
                        else:
                            if piece_color(target) == opp:
                                moves.append(Move(sq, nsq))
                            break
                        nr += dr
                        nf += df

            elif ptype == "K":
                for dr, df in KING_DELTAS:
                    nr, nf = r + dr, f + df
                    if 0 <= nr < 8 and 0 <= nf < 8:
                        nsq = nr * 8 + nf
                        target = board[nsq]
                        if target is None or piece_color(target) == opp:
                            moves.append(Move(sq, nsq))

                # Castling
                if turn == "w" and sq == 4 and not self.is_square_attacked(4, "b"):
                    if (
                        "K" in self.castling
                        and board[5] is None
                        and board[6] is None
                        and board[7] == "R"
                        and not self.is_square_attacked(5, "b")
                        and not self.is_square_attacked(6, "b")
                    ):
                        moves.append(Move(4, 6))
                    if (
                        "Q" in self.castling
                        and board[3] is None
                        and board[2] is None
                        and board[1] is None
                        and board[0] == "R"
                        and not self.is_square_attacked(3, "b")
                        and not self.is_square_attacked(2, "b")
                    ):
                        moves.append(Move(4, 2))
                elif turn == "b" and sq == 60 and not self.is_square_attacked(60, "w"):
                    if (
                        "k" in self.castling
                        and board[61] is None
                        and board[62] is None
                        and board[63] == "r"
                        and not self.is_square_attacked(61, "w")
                        and not self.is_square_attacked(62, "w")
                    ):
                        moves.append(Move(60, 62))
                    if (
                        "q" in self.castling
                        and board[59] is None
                        and board[58] is None
                        and board[57] is None
                        and board[56] == "r"
                        and not self.is_square_attacked(59, "w")
                        and not self.is_square_attacked(58, "w")
                    ):
                        moves.append(Move(60, 58))

        return moves

    def apply_move(self, move: Move) -> Position:
        board = self.board.copy()
        piece = board[move.from_sq]
        if piece is None:
            raise ValueError(f"No piece at {sq_name(move.from_sq)}")
        ptype = piece.upper()
        turn = self.turn
        opp = "b" if turn == "w" else "w"
        captured = board[move.to_sq]
        is_ep = ptype == "P" and move.to_sq == self.ep_sq and captured is None

        board[move.from_sq] = None
        if is_ep:
            ep_cap_sq = (move.from_sq // 8) * 8 + (move.to_sq % 8)
            captured = board[ep_cap_sq]
            board[ep_cap_sq] = None

        if move.promo:
            board[move.to_sq] = move.promo.upper() if turn == "w" else move.promo.lower()
        else:
            board[move.to_sq] = piece

        # Castling rook shift
        if ptype == "K" and abs((move.to_sq % 8) - (move.from_sq % 8)) == 2:
            if move.to_sq == 6:
                board[5] = board[7]
                board[7] = None
            elif move.to_sq == 2:
                board[3] = board[0]
                board[0] = None
            elif move.to_sq == 62:
                board[61] = board[63]
                board[63] = None
            elif move.to_sq == 58:
                board[59] = board[56]
                board[56] = None

        # Update castling rights
        rights = set(self.castling) if self.castling != "-" else set()
        if piece == "K":
            rights.discard("K")
            rights.discard("Q")
        elif piece == "k":
            rights.discard("k")
            rights.discard("q")
        for sq in (move.from_sq, move.to_sq):
            if sq == 7:
                rights.discard("K")
            elif sq == 0:
                rights.discard("Q")
            elif sq == 63:
                rights.discard("k")
            elif sq == 56:
                rights.discard("q")
        new_castling = "".join(c for c in CASTLING_ORDER if c in rights) or "-"

        # En passant square
        new_ep: int | None = None
        if ptype == "P" and abs((move.to_sq // 8) - (move.from_sq // 8)) == 2:
            new_ep = (move.from_sq + move.to_sq) // 2

        new_halfmove = 0 if (ptype == "P" or captured is not None) else self.halfmove + 1
        new_fullmove = self.fullmove + (1 if turn == "b" else 0)

        return Position(board, opp, new_castling, new_ep, new_halfmove, new_fullmove)

    def legal_moves(self) -> list[Move]:
        legal: list[Move] = []
        for mv in self._pseudo_moves():
            nxt = self.apply_move(mv)
            if not nxt.is_in_check(self.turn):
                legal.append(mv)
        return legal

    def is_capture(self, move: Move) -> bool:
        if self.board[move.to_sq] is not None:
            return True
        piece = self.board[move.from_sq]
        return piece is not None and piece.upper() == "P" and move.to_sq == self.ep_sq

    def _verify_san_check_suffix(self, san_token: str, check_suffix: str, nxt: Position) -> None:
        if check_suffix == "#":
            if not (nxt.is_in_check(nxt.turn) and len(nxt.legal_moves()) == 0):
                raise ValueError(f"SAN claims checkmate {san_token!r} but position is not checkmate")
        elif check_suffix == "+":
            if not nxt.is_in_check(nxt.turn):
                raise ValueError(f"SAN claims check {san_token!r} but opponent is not in check")

    def resolve_san(self, san_token: str) -> tuple[Move, Position]:
        core = san_token.strip().rstrip("!?")
        check_suffix = ""
        if core.endswith("#"):
            check_suffix = "#"
            cleaned = core[:-1]
        elif core.endswith("+"):
            check_suffix = "+"
            cleaned = core[:-1]
        else:
            cleaned = core
        if not cleaned:
            raise ValueError(f"Empty SAN token: {san_token!r}")

        legal = self.legal_moves()

        if cleaned in ("O-O", "0-0"):
            from_sq = 4 if self.turn == "w" else 60
            to_sq = 6 if self.turn == "w" else 62
            matches = [m for m in legal if m.from_sq == from_sq and m.to_sq == to_sq and self.board[from_sq] in ("K", "k")]
            if len(matches) != 1:
                raise ValueError(f"Illegal kingside castling {san_token!r}")
            mv = matches[0]
            nxt = self.apply_move(mv)
            self._verify_san_check_suffix(san_token, check_suffix, nxt)
            return mv, nxt

        if cleaned in ("O-O-O", "0-0-0"):
            from_sq = 4 if self.turn == "w" else 60
            to_sq = 2 if self.turn == "w" else 58
            matches = [m for m in legal if m.from_sq == from_sq and m.to_sq == to_sq and self.board[from_sq] in ("K", "k")]
            if len(matches) != 1:
                raise ValueError(f"Illegal queenside castling {san_token!r}")
            mv = matches[0]
            nxt = self.apply_move(mv)
            self._verify_san_check_suffix(san_token, check_suffix, nxt)
            return mv, nxt

        m = SAN_RE.match(cleaned)
        if not m:
            raise ValueError(f"Malformed SAN move: {san_token!r}")

        piece_letter, disamb_file, disamb_rank, is_cap_flag, dest_str, _, promo = m.groups()
        wanted_ptype = piece_letter or "P"
        dest_sq = sq_index(dest_str)
        wanted_capture = is_cap_flag is not None

        candidates: list[Move] = []
        for mv in legal:
            p = self.board[mv.from_sq]
            if p is None or p.upper() != wanted_ptype:
                continue
            if mv.to_sq != dest_sq:
                continue
            if mv.promo != promo:
                continue
            if disamb_file is not None and chr(ord("a") + (mv.from_sq % 8)) != disamb_file:
                continue
            if disamb_rank is not None and chr(ord("1") + (mv.from_sq // 8)) != disamb_rank:
                continue
            if self.is_capture(mv) != wanted_capture:
                continue
            candidates.append(mv)

        if len(candidates) != 1:
            raise ValueError(
                f"Ambiguous or illegal SAN move {san_token!r} "
                f"(candidates={[c.uci for c in candidates]})"
            )

        mv = candidates[0]
        nxt = self.apply_move(mv)
        self._verify_san_check_suffix(san_token, check_suffix, nxt)
        return mv, nxt


def parse_pgn(pgn_text: str) -> tuple[dict[str, str], list[str], str | None]:
    headers: dict[str, str] = {}
    body_lines: list[str] = []
    in_body = False
    for line in pgn_text.splitlines():
        if not in_body:
            if not line.strip():
                continue
            m = PGN_TAG_RE.match(line)
            if m:
                headers[m.group(1)] = m.group(2).replace('\\"', '"').replace("\\\\", "\\")
                continue
            in_body = True
        body_lines.append(line)

    body = "\n".join(body_lines)
    # Strip {comments}, ;line comments, and nested (variations)
    out: list[str] = []
    i = 0
    n = len(body)
    paren_depth = 0
    while i < n:
        ch = body[i]
        if ch == "{":
            end = body.find("}", i + 1)
            i = n if end == -1 else end + 1
            out.append(" ")
        elif ch == ";":
            end = body.find("\n", i + 1)
            i = n if end == -1 else end + 1
            out.append(" ")
        elif ch == "(":
            paren_depth += 1
            i += 1
        elif ch == ")":
            paren_depth = max(0, paren_depth - 1)
            i += 1
        elif paren_depth > 0:
            i += 1
        else:
            out.append(ch)
            i += 1

    movetext = "".join(out)
    tokens: list[str] = []
    termination: str | None = None
    for raw in movetext.split():
        tok = raw.strip()
        if not tok:
            continue
        if tok in ("1-0", "0-1", "1/2-1/2", "*"):
            termination = tok
            continue
        if tok.startswith("$") and tok[1:].isdigit():
            continue
        # Strip leading move numbers like "1.", "12...", or "1.e4"
        tok = re.sub(r"^\d+\.+", "", tok)
        if not tok:
            continue
        if tok in ("1-0", "0-1", "1/2-1/2", "*"):
            termination = tok
            continue
        tokens.append(tok)

    return headers, tokens, termination


def replay_pgn(pgn_text: str) -> dict:
    headers, san_tokens, termination = parse_pgn(pgn_text)
    pos = Position.from_fen(headers["FEN"]) if "FEN" in headers else Position.starting()
    initial_fen = headers.get("FEN", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")

    moves_san: list[str] = []
    moves_uci: list[str] = []
    positions: list[Position] = [pos]

    for san in san_tokens:
        mv, nxt = pos.resolve_san(san)
        # Verify check/checkmate suffixes if present in SAN
        in_check = nxt.is_in_check(nxt.turn)
        nxt_legal = nxt.legal_moves()
        is_mate = in_check and len(nxt_legal) == 0
        if san.endswith("#") and not is_mate:
            raise ValueError(f"SAN claims checkmate {san!r} but position is not checkmate")
        if san.endswith("+") and not in_check:
            raise ValueError(f"SAN claims check {san!r} but opponent is not in check")
        moves_san.append(san)
        moves_uci.append(mv.uci)
        positions.append(nxt)
        pos = nxt

    return {
        "headers": headers,
        "initial_fen": initial_fen,
        "termination": termination,
        "moves_san": moves_san,
        "moves_uci": moves_uci,
        "positions": positions,
    }


def has_arabic_script(text: str) -> bool:
    return any("\u0600" <= ch <= "\u06FF" for ch in text)


def validate_uci_sequence(
    fen: str,
    uci_moves: Iterable[str],
    *,
    require_fullmove_ge_1: bool = True,
) -> bool:
    pos = Position.from_fen(fen, require_fullmove_ge_1=require_fullmove_ge_1)
    for uci in uci_moves:
        legal = {m.uci: m for m in pos.legal_moves()}
        if uci not in legal:
            return False
        pos = pos.apply_move(legal[uci])
    return True
