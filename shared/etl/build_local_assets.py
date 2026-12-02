"""Build shared/content/chessmind_local.db, studio wooden/training SFX (.wav), and bilingual neural voice clips (.mp3)."""

from __future__ import annotations

import asyncio
import gzip
import json
import math
import os
from pathlib import Path
import sqlite3
import struct
import urllib.request
import wave

ROOT = Path(r"c:\Users\Fares\Desktop\Chess")
SHARED = ROOT / "shared"
CONTENT_DIR = SHARED / "content"
ASSETS_DIR = SHARED / "assets"
SOUNDS_DIR = ASSETS_DIR / "sounds"
VOICE_AR_DIR = ASSETS_DIR / "voice" / "ar"
VOICE_EN_DIR = ASSETS_DIR / "voice" / "en"
LOCAL_DB_PATH = CONTENT_DIR / "chessmind_local.db"


def _write_wav(path: Path, samples: list[float], sample_rate: int = 22050) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.90 / peak if peak > 0.90 else 1.0
    pcm = bytearray(len(samples) * 2)
    for i, s in enumerate(samples):
        v = max(-32767, min(32767, int(round(s * scale * 32767.0))))
        struct.pack_into("<h", pcm, i * 2, v)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(bytes(pcm))


def _mix_into(buf: list[float], offset: int, part: list[float], gain: float = 1.0) -> None:
    need = offset + len(part)
    if need > len(buf):
        buf.extend([0.0] * (need - len(buf)))
    for i, s in enumerate(part):
        buf[offset + i] += s * gain


def _wood_thock(sr: int = 22050, base_hz: float = 185.0, bright: float = 1.0, dur_ms: int = 75) -> list[float]:
    """Physically-inspired damped wooden chess piece impact (resonant body + short click transient)."""
    n = int(sr * dur_ms / 1000)
    out = [0.0] * n
    seed = 2463534242
    lp1 = 0.0
    lp2 = 0.0
    for i in range(n):
        t = i / sr
        # Xorshift32 noise for crisp wooden surface impact transient
        seed ^= (seed << 13) & 0xFFFFFFFF
        seed ^= (seed >> 17) & 0xFFFFFFFF
        seed ^= (seed << 5) & 0xFFFFFFFF
        noise = ((seed / 0xFFFFFFFF) * 2.0 - 1.0)
        lp1 = 0.55 * lp1 + 0.45 * noise
        lp2 = 0.80 * lp2 + 0.20 * lp1
        click = (lp1 - lp2) * math.exp(-t * 210.0) * 0.95 * bright
        # Resonant hardwood body modes (fundamental + wood overtone + board cavity)
        f_sweep = base_hz * (1.0 + 0.35 * math.exp(-t * 140.0))
        body = (
            0.55 * math.sin(2.0 * math.pi * f_sweep * t) * math.exp(-t * 58.0)
            + 0.30 * math.sin(2.0 * math.pi * (base_hz * 2.38) * t) * math.exp(-t * 88.0)
            + 0.16 * math.sin(2.0 * math.pi * (base_hz * 4.12) * t) * math.exp(-t * 135.0) * bright
        )
        attack = min(1.0, i / 18.0)
        out[i] = attack * (click + body)
    return out


def _marimba_note(hz: float, dur_ms: int = 220, sr: int = 22050, gain: float = 0.7) -> list[float]:
    """Warm wooden marimba/kalimba harmonic chime (Lotus-style tactile feedback)."""
    n = int(sr * dur_ms / 1000)
    out = [0.0] * n
    for i in range(n):
        t = i / sr
        attack = min(1.0, i / 55.0)
        v = (
            0.72 * math.sin(2.0 * math.pi * hz * t) * math.exp(-t * 11.0)
            + 0.20 * math.sin(2.0 * math.pi * hz * 2.0 * t) * math.exp(-t * 22.0)
            + 0.08 * math.sin(2.0 * math.pi * hz * 4.0 * t) * math.exp(-t * 40.0)
        )
        out[i] = attack * v * gain
    return out


def _download_lichess_wav_or_synth() -> None:
    """Try fetching CC0/MIT Lichess standard sounds and decoding via PyAV; craft realistic acoustic wood/chime WAVs for all 17 Lotus events."""
    SOUNDS_DIR.mkdir(parents=True, exist_ok=True)
    sr = 22050

    # Try decoding Lichess CC0/MIT MP3s to crisp 22050Hz mono WAV via av if available
    lichess_urls = {
        "move": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Move.mp3",
        "capture": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Capture.mp3",
        "low_time": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/LowTime.mp3",
        "game_win": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Victory.mp3",
        "game_loss": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Defeat.mp3",
        "game_start": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/GenericNotify.mp3",
        "illegal": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Error.mp3",
        "hint": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Confirmation.mp3",
    }
    downloaded: set[str] = set()
    try:
        import av  # type: ignore

        for name, url in lichess_urls.items():
            try:
                tmp_mp3 = SOUNDS_DIR / f"_tmp_{name}.mp3"
                req = urllib.request.Request(url, headers={"User-Agent": "ChessMindAssetBuilder/1.0"})
                with urllib.request.urlopen(req, timeout=8) as resp:
                    tmp_mp3.write_bytes(resp.read())
                container = av.open(str(tmp_mp3))
                resampler = av.AudioResampler(format="s16", layout="mono", rate=sr)
                pcm_chunks = bytearray()
                for frame in container.decode(audio=0):
                    for rf in resampler.resample(frame):
                        pcm_chunks.extend(bytes(rf.planes[0]))
                container.close()
                tmp_mp3.unlink(missing_ok=True)
                if len(pcm_chunks) > 400:
                    wav_path = SOUNDS_DIR / f"{name}.wav"
                    with wave.open(str(wav_path), "wb") as wf:
                        wf.setnchannels(1)
                        wf.setsampwidth(2)
                        wf.setframerate(sr)
                        wf.writeframes(bytes(pcm_chunks))
                    downloaded.add(name)
            except Exception as exc:
                print(f"[sfx] fallback synth for {name}: {exc}")
    except ImportError:
        print("[sfx] PyAV unavailable, using physical acoustic synthesis")

    # Fill any remaining / Lotus-specific 17 tactile sounds with high-craft acoustic foley & marimba chimes
    if "move" not in downloaded:
        _write_wav(SOUNDS_DIR / "move.wav", _wood_thock(sr, 195.0, 0.9, 68), sr)
    if "capture" not in downloaded:
        buf: list[float] = []
        _mix_into(buf, 0, _wood_thock(sr, 155.0, 1.35, 85), 1.0)
        _mix_into(buf, int(sr * 0.018), _wood_thock(sr, 260.0, 1.15, 65), 0.72)
        _write_wav(SOUNDS_DIR / "capture.wav", buf, sr)

    # Castle: double crisp wooden placement
    castle: list[float] = []
    _mix_into(castle, 0, _wood_thock(sr, 185.0, 0.95, 70), 0.95)
    _mix_into(castle, int(sr * 0.085), _wood_thock(sr, 230.0, 1.05, 70), 0.90)
    _write_wav(SOUNDS_DIR / "castle.wav", castle, sr)

    # Check: crisp wood + tense metallic fifth ping
    check: list[float] = []
    _mix_into(check, 0, _wood_thock(sr, 170.0, 1.25, 75), 0.85)
    _mix_into(check, int(sr * 0.012), _marimba_note(659.25, 160, sr, 0.55), 0.9)
    _mix_into(check, int(sr * 0.065), _marimba_note(493.88, 170, sr, 0.45), 0.8)
    _write_wav(SOUNDS_DIR / "check.wav", check, sr)

    # Premove: soft muted wood tap
    _write_wav(SOUNDS_DIR / "premove.wav", _wood_thock(sr, 290.0, 0.65, 48), sr)

    # Correct: bright ascending major-third marimba double chime
    correct: list[float] = []
    _mix_into(correct, 0, _marimba_note(523.25, 170, sr, 0.75), 1.0)
    _mix_into(correct, int(sr * 0.085), _marimba_note(659.25, 240, sr, 0.85), 1.0)
    _write_wav(SOUNDS_DIR / "correct.wav", correct, sr)

    # Wrong: soft low wooden double thud
    wrong: list[float] = []
    _mix_into(wrong, 0, _marimba_note(220.0, 150, sr, 0.75), 1.0)
    _mix_into(wrong, int(sr * 0.095), _marimba_note(174.61, 210, sr, 0.70), 1.0)
    _write_wav(SOUNDS_DIR / "wrong.wav", wrong, sr)

    # Streak: warm 3-note uplifting arpeggio (C5-E5-G5)
    streak: list[float] = []
    for idx, hz in enumerate((523.25, 659.25, 783.99)):
        _mix_into(streak, int(sr * idx * 0.075), _marimba_note(hz, 230, sr, 0.75), 1.0)
    _write_wav(SOUNDS_DIR / "streak.wav", streak, sr)

    # Lesson done: joyful 4-note triad + octave resolve (C5-E5-G5-C6)
    lesson_done: list[float] = []
    for idx, hz in enumerate((523.25, 659.25, 783.99, 1046.50)):
        _mix_into(lesson_done, int(sr * idx * 0.085), _marimba_note(hz, 280, sr, 0.72), 1.0)
    _write_wav(SOUNDS_DIR / "lesson_done.wav", lesson_done, sr)

    # Rank up: triumphant harmonic fanfare
    rank_up: list[float] = []
    for idx, hz in enumerate((440.0, 554.37, 659.25, 880.0)):
        _mix_into(rank_up, int(sr * idx * 0.095), _marimba_note(hz, 360, sr, 0.75), 1.0)
    _mix_into(rank_up, int(sr * 0.285), _marimba_note(1108.73, 420, sr, 0.55), 1.0)
    _write_wav(SOUNDS_DIR / "rank_up.wav", rank_up, sr)

    if "hint" not in downloaded:
        hint: list[float] = []
        _mix_into(hint, 0, _marimba_note(587.33, 180, sr, 0.65), 1.0)
        _mix_into(hint, int(sr * 0.070), _marimba_note(880.0, 210, sr, 0.55), 1.0)
        _write_wav(SOUNDS_DIR / "hint.wav", hint, sr)
    if "illegal" not in downloaded:
        _write_wav(SOUNDS_DIR / "illegal.wav", _wood_thock(sr, 115.0, 0.5, 90), sr)
    if "low_time" not in downloaded:
        lt: list[float] = []
        _mix_into(lt, 0, _marimba_note(784.0, 90, sr, 0.65), 1.0)
        _mix_into(lt, int(sr * 0.11), _marimba_note(784.0, 90, sr, 0.65), 1.0)
        _write_wav(SOUNDS_DIR / "low_time.wav", lt, sr)
    if "game_start" not in downloaded:
        gs: list[float] = []
        _mix_into(gs, 0, _marimba_note(392.0, 180, sr, 0.65), 1.0)
        _mix_into(gs, int(sr * 0.09), _marimba_note(523.25, 240, sr, 0.75), 1.0)
        _write_wav(SOUNDS_DIR / "game_start.wav", gs, sr)
    if "game_win" not in downloaded:
        gw: list[float] = []
        for idx, hz in enumerate((523.25, 659.25, 783.99, 1046.50)):
            _mix_into(gw, int(sr * idx * 0.09), _marimba_note(hz, 300, sr, 0.75), 1.0)
        _write_wav(SOUNDS_DIR / "game_win.wav", gw, sr)
    if "game_loss" not in downloaded:
        gl: list[float] = []
        for idx, hz in enumerate((392.0, 349.23, 293.66)):
            _mix_into(gl, int(sr * idx * 0.12), _marimba_note(hz, 260, sr, 0.70), 1.0)
        _write_wav(SOUNDS_DIR / "game_loss.wav", gl, sr)

    # Game draw: calm neutral fifth chord
    gd: list[float] = []
    _mix_into(gd, 0, _marimba_note(440.0, 240, sr, 0.65), 1.0)
    _mix_into(gd, int(sr * 0.09), _marimba_note(440.0, 260, sr, 0.55), 1.0)
    _write_wav(SOUNDS_DIR / "game_draw.wav", gd, sr)

    print(f"[sfx] Built 17 WAV files in {SOUNDS_DIR} (Lichess studio decoded: {sorted(downloaded)})")


VOICE_LINES: list[tuple[str, str, str]] = [
    ("brilliant", "نقلة عبقرية! تضحية مذهلة.", "Brilliant move! What a stunning sacrifice."),
    ("great", "نقلة رائعة! وجدت الفكرة الحاسمة.", "Great move! You found the critical idea."),
    ("best", "أفضل نقلة في الموقف!", "Best move in the position!"),
    ("book", "نقلة نظرية ممتازة في الافتتاح.", "Solid opening theory move."),
    ("good", "نقلة جيدة ومتماسكة.", "Good, solid move."),
    ("inaccuracy", "عدم دقة بسيط، كان هناك خيار أقوى.", "Slight inaccuracy. There was a stronger choice."),
    ("mistake", "خطأ تكتيكي! انتبه لتهديد الخصم.", "Mistake! Watch out for your opponent's threat."),
    ("blunder", "خطأ فادح! راجع الموقف واضغط أرني لماذا.", "Blunder! Check the board and tap Show Why."),
    ("fork", "شوكة تكتيكية رائعة تهاجم هدفين معاً!", "Nice tactical fork attacking two targets at once!"),
    ("pin", "تثبيت قوي يشل حركة قطعة الخصم.", "Strong pin tying down the enemy piece."),
    ("skewer", "ضربة سيخ دقيقة تكسب مادة ثمينة.", "Sharp skewer winning valuable material."),
    ("discovered_attack", "هجوم مكشوف مفاجئ وحاسم!", "Dangerous discovered attack!"),
    ("hanging_piece", "انتبه، هناك قطعة غير محمية على الرقعة.", "Watch out, there is an undefended piece on the board."),
    ("back_rank", "تهديد مات الصف الخلفي! الملك محاصر.", "Back rank mate threat! The king is trapped."),
    ("checkmate", "كش مات! نهاية رائعة للدور.", "Checkmate! A clinical finish."),
    ("correct", "أحسنت! إجابة صحيحة تماماً.", "Well done! That is completely correct."),
    ("try_again", "حاول مرة أخرى، فكّر في التهديد الأقوى.", "Try again. Look for the strongest forcing move."),
    ("hint", "تلميح: ركّز على المربع المضيء بالسهم.", "Hint: focus on the highlighted square and arrow."),
    ("streak", "سلسلة رائعة! استمر بهذا التركيز.", "Awesome streak! Keep up that sharp focus."),
    ("lesson_complete", "ممتاز! أنهيت الدرس بنجاح.", "Excellent! You completed the lesson."),
    ("rank_up", "تهانينا! تمت ترقيتك إلى رتبة جديدة.", "Congratulations! You reached a new rank."),
    ("game_win", "انتصار مستحق! لعب رائع.", "Well-deserved victory! Great game."),
    ("game_loss", "مباراة قوية، لنراجع الأخطاء لنتطور أسرع.", "Tough game. Let's review the key moments together."),
    ("game_draw", "تعادل متوازن بعد صراع قوي.", "A balanced draw after a hard-fought game."),
]


async def _build_voice_pack() -> None:
    import edge_tts  # type: ignore

    VOICE_AR_DIR.mkdir(parents=True, exist_ok=True)
    VOICE_EN_DIR.mkdir(parents=True, exist_ok=True)

    sem = asyncio.Semaphore(4)

    async def gen_one(key: str, text: str, voice: str, out_path: Path) -> None:
        if out_path.exists() and out_path.stat().st_size > 1024:
            return
        async with sem:
            comm = edge_tts.Communicate(text=text, voice=voice, rate="+6%")
            await comm.save(str(out_path))

    tasks = []
    manifest = {}
    for key, ar_text, en_text in VOICE_LINES:
        ar_file = VOICE_AR_DIR / f"{key}.mp3"
        en_file = VOICE_EN_DIR / f"{key}.mp3"
        tasks.append(gen_one(key, ar_text, "ar-EG-ShakirNeural", ar_file))
        tasks.append(gen_one(key, en_text, "en-US-AndrewNeural", en_file))
        manifest[key] = {"ar": ar_text, "en": en_text, "ar_file": f"ar/{key}.mp3", "en_file": f"en/{key}.mp3"}

    await asyncio.gather(*tasks)
    (ASSETS_DIR / "voice" / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    total_kb = sum(p.stat().st_size for p in (ASSETS_DIR / "voice").rglob("*.mp3")) / 1024.0
    print(f"[voice] Built {len(VOICE_LINES) * 2} bilingual neural voice clips ({total_kb:.1f} KB total)")


def _build_local_sqlite() -> None:
    """Compile all compact offline gzip data packs into a single fast indexed read-only SQLite DB."""
    if LOCAL_DB_PATH.exists():
        LOCAL_DB_PATH.unlink()

    conn = sqlite3.connect(str(LOCAL_DB_PATH))
    conn.execute("PRAGMA page_size = 4096")
    conn.execute("PRAGMA journal_mode = OFF")
    conn.execute("PRAGMA synchronous = OFF")
    conn.executescript(
        """
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);

        CREATE TABLE puzzles (
            id TEXT PRIMARY KEY,
            fen TEXT NOT NULL,
            moves_uci TEXT NOT NULL,
            rating INTEGER NOT NULL,
            themes TEXT NOT NULL,
            primary_theme TEXT NOT NULL
        );

        CREATE TABLE openings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            eco TEXT NOT NULL,
            name_en TEXT NOT NULL,
            name_ar TEXT NOT NULL,
            fen TEXT NOT NULL,
            fen_key TEXT NOT NULL,
            moves_uci TEXT NOT NULL,
            pgn TEXT NOT NULL
        );

        CREATE TABLE opening_stats (
            fen_key TEXT PRIMARY KEY,
            total_games INTEGER NOT NULL,
            white_wins INTEGER NOT NULL,
            draws INTEGER NOT NULL,
            black_wins INTEGER NOT NULL,
            top_moves_json TEXT NOT NULL
        );

        CREATE TABLE chapters (
            id TEXT PRIMARY KEY,
            ord INTEGER NOT NULL,
            course_type TEXT NOT NULL,
            title_en TEXT NOT NULL,
            title_ar TEXT NOT NULL,
            icon TEXT NOT NULL,
            lesson_count INTEGER NOT NULL
        );

        CREATE TABLE lessons (
            id TEXT PRIMARY KEY,
            chapter_id TEXT NOT NULL,
            section_ord INTEGER NOT NULL,
            section_title_en TEXT NOT NULL,
            section_title_ar TEXT NOT NULL,
            lesson_ord INTEGER NOT NULL,
            title_en TEXT NOT NULL,
            title_ar TEXT NOT NULL,
            xp_reward INTEGER NOT NULL,
            snippets_json TEXT NOT NULL
        );

        CREATE TABLE endgames (
            id TEXT PRIMARY KEY,
            ord INTEGER NOT NULL,
            category TEXT NOT NULL,
            difficulty INTEGER NOT NULL,
            fen TEXT NOT NULL,
            title_en TEXT NOT NULL,
            title_ar TEXT NOT NULL,
            goal_en TEXT NOT NULL,
            goal_ar TEXT NOT NULL,
            payload_json TEXT NOT NULL
        );

        CREATE TABLE master_games (
            id TEXT PRIMARY KEY,
            ord INTEGER NOT NULL,
            white TEXT NOT NULL,
            black TEXT NOT NULL,
            result TEXT NOT NULL,
            title_en TEXT NOT NULL,
            title_ar TEXT NOT NULL,
            pgn TEXT NOT NULL,
            payload_json TEXT NOT NULL
        );
        """
    )

    # 1) Arabic opening names map
    ar_openings_map: dict[str, str] = {}
    ar_op_path = CONTENT_DIR / "arabic_openings.json.gz"
    if ar_op_path.exists():
        with gzip.open(ar_op_path, "rt", encoding="utf-8") as f:
            raw_ao = json.load(f)
            if isinstance(raw_ao, dict):
                ar_openings_map = {str(k).strip().lower(): str(v).strip() for k, v in raw_ao.items()}

    # 2) Puzzles from ChessMindMaui/src/ChessMind.Core/Resources/puzzles_cc0.tsv.gz
    puz_path = ROOT / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "puzzles_cc0.tsv.gz"
    puz_rows = []
    if puz_path.exists():
        with gzip.open(puz_path, "rt", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("PuzzleId") or line.startswith("#"):
                    continue
                parts = line.split("\t")
                if len(parts) < 5:
                    continue
                pid, fen, moves_uci, rating_s, themes = parts[0], parts[1], parts[2], parts[3], parts[4]
                try:
                    rating = int(rating_s)
                except ValueError:
                    rating = 1200
                t_list = [t for t in themes.replace(",", " ").split() if t]
                primary = t_list[0] if t_list else "tactics"
                puz_rows.append((pid, fen, moves_uci, rating, " ".join(t_list), primary))
    conn.executemany(
        "INSERT OR IGNORE INTO puzzles (id, fen, moves_uci, rating, themes, primary_theme) VALUES (?, ?, ?, ?, ?, ?)",
        puz_rows,
    )

    # 3) ECO Openings
    eco_path = ROOT / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "eco_openings.tsv.gz"
    op_rows = []
    if eco_path.exists():
        with gzip.open(eco_path, "rt", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("eco\t"):
                    continue
                parts = line.split("\t")
                if len(parts) < 4:
                    continue
                eco = parts[0]
                name_en = parts[1]
                pgn = parts[2]
                uci = parts[3]
                fen = parts[4] if len(parts) > 4 else ""
                fen_key = " ".join(fen.split()[:4]) if fen else ""
                name_ar = ar_openings_map.get(name_en.strip().lower(), name_en)
                op_rows.append((eco, name_en, name_ar, fen, fen_key, uci, pgn))
    conn.executemany(
        "INSERT INTO openings (eco, name_en, name_ar, fen, fen_key, moves_uci, pgn) VALUES (?, ?, ?, ?, ?, ?, ?)",
        op_rows,
    )

    # 4) Opening Stats
    os_path = ROOT / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "opening_stats_cc0.tsv.gz"
    os_rows = []
    if os_path.exists():
        with gzip.open(os_path, "rt", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("fen"):
                    continue
                parts = line.split("\t")
                if len(parts) >= 2:
                    fk = " ".join(parts[0].split()[:4])
                    os_rows.append((fk, 0, 0, 0, 0, parts[1]))
    conn.executemany(
        "INSERT OR IGNORE INTO opening_stats (fen_key, total_games, white_wins, draws, black_wins, top_moves_json) VALUES (?, ?, ?, ?, ?, ?)",
        os_rows,
    )

    # 5) Lotus 14-chapter Courses + Arabic translations
    courses_path = CONTENT_DIR / "courses_14ch.json.gz"
    ar_tr_path = CONTENT_DIR / "arabic_course_translations.json.gz"
    ar_tr: dict = {}
    if ar_tr_path.exists():
        with gzip.open(ar_tr_path, "rt", encoding="utf-8") as f:
            ar_tr = json.load(f)
    strings_ar: dict[str, str] = {}
    if isinstance(ar_tr, dict):
        if isinstance(ar_tr.get("translations"), dict):
            strings_ar = {str(k): str(v) for k, v in ar_tr["translations"].items()}
        elif isinstance(ar_tr.get("strings"), dict):
            strings_ar = {str(k): str(v) for k, v in ar_tr["strings"].items()}
        else:
            strings_ar = {str(k): str(v) for k, v in ar_tr.items() if isinstance(v, str)}

    ch_count = 0
    les_count = 0
    if courses_path.exists():
        with gzip.open(courses_path, "rt", encoding="utf-8") as f:
            cdata = json.load(f)
        chapters = cdata.get("chapters", []) if isinstance(cdata, dict) else cdata
        for ch_idx, ch in enumerate(chapters):
            ch_id = str(ch.get("id") or f"ch_{ch_idx}")
            ch_type = str(ch.get("course_type") or ch.get("type") or "beginner")
            ch_en = str(ch.get("title_en") or ch.get("title") or ch_id)
            ch_ar = str(ch.get("title_ar") or strings_ar.get(ch_en) or ch_en)
            icon = str(ch.get("icon") or "chess")
            sections = ch.get("sections") or []
            ch_lessons = 0
            for s_idx, sec in enumerate(sections):
                sec_en = str(sec.get("title_en") or sec.get("title") or f"Section {s_idx + 1}")
                sec_ar = str(sec.get("title_ar") or strings_ar.get(sec_en) or sec_en)
                for l_idx, les in enumerate(sec.get("lessons") or []):
                    lid = str(les.get("id") or f"{ch_id}_s{s_idx}_l{l_idx}")
                    len_t = str(les.get("title_en") or les.get("title") or les.get("name") or lid)
                    lar_t = str(les.get("title_ar") or strings_ar.get(len_t) or len_t)
                    xp = int(les.get("xp_reward") or 25)
                    snippets = les.get("snippets") or []
                    # Inject Arabic translations into each snippet so runtime lookup needs zero dictionary load!
                    enriched = []
                    for sn in snippets:
                        sn_copy = dict(sn)
                        c_en = str(sn_copy.get("comment_en") or sn_copy.get("comment") or "")
                        if not sn_copy.get("comment_ar") and c_en in strings_ar:
                            sn_copy["comment_ar"] = strings_ar[c_en]
                        enriched.append(sn_copy)
                    conn.execute(
                        """
                        INSERT OR REPLACE INTO lessons (
                            id, chapter_id, section_ord, section_title_en, section_title_ar,
                            lesson_ord, title_en, title_ar, xp_reward, snippets_json
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            lid,
                            ch_id,
                            s_idx,
                            sec_en,
                            sec_ar,
                            l_idx,
                            len_t,
                            lar_t,
                            xp,
                            json.dumps(enriched, ensure_ascii=False, separators=(",", ":")),
                        ),
                    )
                    ch_lessons += 1
                    les_count += 1
            conn.execute(
                "INSERT OR REPLACE INTO chapters (id, ord, course_type, title_en, title_ar, icon, lesson_count) VALUES (?, ?, ?, ?, ?, ?, ?)",
                (ch_id, ch_idx, ch_type, ch_en, ch_ar, icon, ch_lessons),
            )
            ch_count += 1

    # 6) Endgames
    eg_path = CONTENT_DIR / "endgames_60.json.gz"
    eg_count = 0
    if eg_path.exists():
        with gzip.open(eg_path, "rt", encoding="utf-8") as f:
            eg_data = json.load(f)
        items = eg_data.get("endgames", eg_data) if isinstance(eg_data, dict) else eg_data
        for idx, item in enumerate(items):
            eid = str(item.get("id") or f"eg_{idx}")
            conn.execute(
                """
                INSERT OR REPLACE INTO endgames (
                    id, ord, category, difficulty, fen, title_en, title_ar, goal_en, goal_ar, payload_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    eid,
                    idx,
                    str(item.get("category") or "endgame"),
                    int(item.get("difficulty") or item.get("elo") or 1200),
                    str(item.get("fen") or ""),
                    str(item.get("title_en") or item.get("title") or eid),
                    str(item.get("title_ar") or item.get("title_en") or eid),
                    str(item.get("goal_en") or item.get("goal") or ""),
                    str(item.get("goal_ar") or item.get("goal_en") or ""),
                    json.dumps(item, ensure_ascii=False, separators=(",", ":")),
                ),
            )
            eg_count += 1

    # 7) Master Games
    mg_path = CONTENT_DIR / "master_games_17.json.gz"
    mg_count = 0
    if mg_path.exists():
        with gzip.open(mg_path, "rt", encoding="utf-8") as f:
            mg_data = json.load(f)
        items = mg_data.get("games", mg_data) if isinstance(mg_data, dict) else mg_data
        for idx, item in enumerate(items):
            gid = str(item.get("id") or f"mg_{idx}")
            conn.execute(
                """
                INSERT OR REPLACE INTO master_games (
                    id, ord, white, black, result, title_en, title_ar, pgn, payload_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    gid,
                    idx,
                    str(item.get("white") or "White"),
                    str(item.get("black") or "Black"),
                    str(item.get("result") or "*"),
                    str(item.get("title_en") or item.get("title") or gid),
                    str(item.get("title_ar") or item.get("title_en") or gid),
                    str(item.get("pgn") or ""),
                    json.dumps(item, ensure_ascii=False, separators=(",", ":")),
                ),
            )
            mg_count += 1

    conn.executescript(
        """
        CREATE INDEX idx_puzzles_rating ON puzzles(rating);
        CREATE INDEX idx_puzzles_theme_rating ON puzzles(primary_theme, rating);
        CREATE INDEX idx_openings_fen_key ON openings(fen_key);
        CREATE INDEX idx_openings_eco ON openings(eco);
        CREATE INDEX idx_lessons_chapter ON lessons(chapter_id, section_ord, lesson_ord);
        """
    )
    conn.executemany(
        "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)",
        [
            ("schema_version", "1"),
            ("puzzles_count", str(len(puz_rows))),
            ("openings_count", str(len(op_rows))),
            ("chapters_count", str(ch_count)),
            ("lessons_count", str(les_count)),
            ("endgames_count", str(eg_count)),
            ("master_games_count", str(mg_count)),
        ],
    )
    conn.commit()
    conn.execute("VACUUM")
    conn.close()
    mb = LOCAL_DB_PATH.stat().st_size / (1024 * 1024)
    print(
        f"[sqlite] Built {LOCAL_DB_PATH} ({mb:.2f} MB): "
        f"puzzles={len(puz_rows)}, openings={len(op_rows)}, opening_stats={len(os_rows)}, "
        f"chapters={ch_count}, lessons={les_count}, endgames={eg_count}, master_games={mg_count}"
    )


if __name__ == "__main__":
    _download_lichess_wav_or_synth()
    asyncio.run(_build_voice_pack())
    _build_local_sqlite()
