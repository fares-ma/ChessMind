"""Shared helpers for the content audit (QA-I).

Loads the course / endgame assets exactly as the app does, walks every
snippet with a stable location id, and wraps Stockfish with an on-disk cache
so the (slow) engine checks are reproducible and resumable.

Usage from the other scripts:  from common import *
Environment:
  CONTENT_AUDIT_ENGINE  path to a UCI engine (optional; falls back to stockfish on PATH)
  CONTENT_AUDIT_OUT     directory for big outputs / engine cache
"""
from __future__ import annotations

import gzip
import json
import os
import re
import shutil
import tempfile
import threading
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import chess
import chess.engine

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "assets" / "data"
_DEFAULT_TMP = Path(tempfile.gettempdir()) / "chessmind_content_audit"
OUT = Path(os.environ.get("CONTENT_AUDIT_OUT", str(_DEFAULT_TMP)))
OUT.mkdir(parents=True, exist_ok=True)
ENGINE_PATH = os.environ.get("CONTENT_AUDIT_ENGINE") or (
    shutil.which("stockfish") or str(REPO.parent / "server" / "data" / "stockfish" / "stockfish.exe")
)

COURSE_FILES = ["courses_14ch", "courses_extra_lotus"]
TRANSLATIONS = "arabic_course_translations"
ENDGAME_FILES = ["endgames_60", "endgames_lotus"]


# --------------------------------------------------------------------------
# asset IO (byte-exact round trip: compact separators, UTF-8, key order kept)
# --------------------------------------------------------------------------
def load_asset(name: str):
    with gzip.open(DATA / f"{name}.json.gz", "rb") as fh:
        return json.loads(fh.read().decode("utf-8"))


def dump_bytes(obj) -> bytes:
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def save_asset(name: str, obj) -> None:
    raw = dump_bytes(obj)
    # mtime=0 -> deterministic gzip bytes for identical content.
    with open(DATA / f"{name}.json.gz", "wb") as fh:
        with gzip.GzipFile(fileobj=fh, mode="wb", mtime=0, filename="") as gz:
            gz.write(raw)


# --------------------------------------------------------------------------
# walking the course
# --------------------------------------------------------------------------
def iter_lessons(course: dict, file: str):
    for ch in course["chapters"]:
        for sec in ch["sections"]:
            for el in sec["elements"]:
                data = el["data"]
                yield ch, sec, data, f"{file}:{ch['chapter']}/{sec['section_title']}/{data['name']}"


def iter_snippets(course: dict, file: str):
    """Yields (loc, snippet, lesson_data, index)."""
    for _ch, _sec, data, lid in iter_lessons(course, file):
        for i, sn in enumerate(data["snippets"]):
            yield f"{lid}#{i}", sn, data, i


def load_courses():
    return {f: load_asset(f) for f in COURSE_FILES}


# --------------------------------------------------------------------------
# chess helpers
# --------------------------------------------------------------------------
def board_from_fen(fen: str):
    """Returns (board, kind) where kind is 'standard' (legal game position),
    'tutorial' (parses but not a legal game position: kingless drills etc.)
    or 'invalid' (does not parse). The board is None when invalid."""
    try:
        b = chess.Board(fen)
    except ValueError:
        # Lotus tutorial FENs use fullmove 0, which python-chess accepts; any
        # other parse failure is a real error.
        return None, "invalid"
    return b, ("standard" if b.is_valid() else "tutorial")


def pseudo_moves(board: chess.Board):
    """Moves on a tutorial board under the lesson player's rules: plain
    piece movement; a single king may not stay/step into check."""
    out = []
    for m in board.generate_pseudo_legal_moves():
        out.append(m)
    kings = board.pieces(chess.KING, board.turn)
    if len(kings) != 1:
        return out
    safe = []
    for m in out:
        b2 = board.copy(stack=False)
        b2.push(m)
        ksq = next(iter(b2.pieces(chess.KING, not b2.turn)))
        if not b2.is_attacked_by(b2.turn, ksq):
            safe.append(m)
    return safe


def tutorial_move_ok(board: chess.Board, uci: str) -> bool:
    try:
        m = chess.Move.from_uci(uci)
    except ValueError:
        return False
    for pm in pseudo_moves(board):
        if pm.from_square == m.from_square and pm.to_square == m.to_square:
            return True
    return False


def parse_uci_lenient(board: chess.Board, uci: str):
    """UCI move legal in [board], auto-queening a bare pawn push to the last
    rank (the course data sometimes omits the promotion letter)."""
    try:
        m = chess.Move.from_uci(uci)
    except ValueError:
        return None
    if m in board.legal_moves:
        return m
    if m.promotion is None:
        q = chess.Move(m.from_square, m.to_square, promotion=chess.QUEEN)
        if q in board.legal_moves:
            return q
    return None


PIECE_VALUE = {chess.PAWN: 1, chess.KNIGHT: 3, chess.BISHOP: 3, chess.ROOK: 5, chess.QUEEN: 9, chess.KING: 0}


def material(board: chess.Board, color: bool) -> int:
    return sum(PIECE_VALUE[p.piece_type] for p in board.piece_map().values() if p.color == color)


def material_diff(board: chess.Board) -> int:
    """White minus Black in pawn units."""
    return material(board, chess.WHITE) - material(board, chess.BLACK)


# --------------------------------------------------------------------------
# engine with cache
# --------------------------------------------------------------------------
MATE_CP = 100000


def score_cp(score: chess.engine.PovScore, pov: bool) -> int:
    """Centipawns from [pov]'s view; mates map to +-(MATE_CP - plies)."""
    s = score.pov(pov)
    if s.is_mate():
        m = s.mate()
        return MATE_CP - abs(m) if m > 0 else -(MATE_CP - abs(m))
    return s.score()


def fmt_cp(cp: int) -> str:
    if cp >= MATE_CP - 1000:
        return f"#{MATE_CP - cp}"
    if cp <= -(MATE_CP - 1000):
        return f"#-{MATE_CP + cp}"
    return f"{cp / 100:+.2f}"


class Engine:
    """Pool of single-threaded Stockfish processes (<= 4 threads total)."""

    def __init__(self, workers: int = 4, hash_mb: int = 64, cache_name: str = "engine_cache.json"):
        self.workers = workers
        self.cache_path = OUT / cache_name
        self.cache = {}
        if self.cache_path.exists():
            self.cache = json.loads(self.cache_path.read_text(encoding="utf-8"))
        self._lock = threading.Lock()
        self._local = threading.local()
        self._engines = []
        self._hash = hash_mb

    def _engine(self):
        eng = getattr(self._local, "eng", None)
        if eng is None:
            eng = chess.engine.SimpleEngine.popen_uci(ENGINE_PATH)
            eng.configure({"Threads": 1, "Hash": self._hash})
            self._local.eng = eng
            with self._lock:
                self._engines.append(eng)
        return eng

    def analyse(self, fen: str, *, time: float = 1.0, depth: int | None = None, multipv: int = 1,
                moves: list[str] | None = None):
        """Returns list of {'move','cp','pv'} (cp from side-to-move view),
        best first. Cached by (fen, limits, root moves)."""
        key = json.dumps([fen, time, depth, multipv, moves or []])
        with self._lock:
            if key in self.cache:
                return self.cache[key]
        board = chess.Board(fen)
        limit = chess.engine.Limit(time=time, depth=depth) if depth else chess.engine.Limit(time=time)
        root = [chess.Move.from_uci(u) for u in moves] if moves else None
        if not board.is_valid():
            raise ValueError(f"refusing to analyse an illegal position: {fen}")
        try:
            infos = self._engine().analyse(board, limit, multipv=multipv, root_moves=root, game=object())
        except chess.engine.EngineTerminatedError:
            self._local.eng = None  # restart a crashed engine once
            infos = self._engine().analyse(board, limit, multipv=multipv, root_moves=root, game=object())
        if isinstance(infos, dict):
            infos = [infos]
        res = []
        for inf in infos:
            pv = inf.get("pv") or []
            if not pv:
                continue
            res.append({
                "move": pv[0].uci(),
                "cp": score_cp(inf["score"], board.turn),
                "pv": [m.uci() for m in pv[:12]],
                "depth": inf.get("depth"),
            })
        with self._lock:
            self.cache[key] = res
        return res

    def map(self, fn, items):
        with ThreadPoolExecutor(max_workers=self.workers) as ex:
            return list(ex.map(fn, items))

    def save(self):
        with self._lock:
            tmp = self.cache_path.with_suffix(".tmp")
            tmp.write_text(json.dumps(self.cache), encoding="utf-8")
            tmp.replace(self.cache_path)

    def close(self):
        self.save()
        for e in self._engines:
            try:
                e.quit()
            except Exception:
                pass


def write_json(name: str, obj):
    p = OUT / name
    p.write_text(json.dumps(obj, ensure_ascii=False, indent=1), encoding="utf-8")
    return p


ARABIC_RE = re.compile(r"[\u0600-\u06FF]")
