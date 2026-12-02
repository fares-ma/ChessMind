"""Build shared studio audio SFX (.wav), bilingual neural voice coach pack (.mp3), and pre-indexed offline SQLite database."""

from __future__ import annotations

import asyncio
import gzip
import json
import math
from pathlib import Path
import random
import sqlite3
import struct
import urllib.request
import wave

import edge_tts

ROOT = Path(r"c:\Users\Fares\Desktop\Chess")
SHARED = ROOT / "shared"
SFX_DIR = SHARED / "audio" / "sfx"
VOICE_AR_DIR = SHARED / "audio" / "voice" / "ar"
VOICE_EN_DIR = SHARED / "audio" / "voice" / "en"
LOCAL_DB_PATH = SHARED / "content" / "chessmind_local.db"


# 1. Open-source MIT/CC0 Lichess standard wooden chess sounds (lichess-org/lila)
LICHESS_SOUNDS = {
    "move": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Move.mp3",
    "capture": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Capture.mp3",
    "check": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Check.mp3",
    "low_time": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/LowTime.mp3",
    "game_win": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Victory.mp3",
    "game_loss": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Defeat.mp3",
    "game_draw": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Draw.mp3",
    "illegal": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/Error.mp3",
    "game_start": "https://raw.githubusercontent.com/lichess-org/lila/master/public/sound/standard/GenericNotify.mp3",
}


def write_wav_22k(path: Path, samples: list[int]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    clamped = [max(-32767, min(32767, int(s))) for s in samples]
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(22050)
        wf.writeframes(struct.pack(f"<{len(clamped)}h", *clamped))


def synth_acoustic_marimba_chord(
    notes: list[tuple[float, float, float, float]],
    *,
    rate: int = 22050,
    wood_click: float = 0.18,
) -> list[int]:
    """Physical-modeled warm wooden marimba/bell notes: (start_sec, dur_sec, freq_hz, gain)."""
    end_sec = max(st + dur for st, dur, _, _ in notes) + 0.05
    total = int(end_sec * rate)
    buf = [0.0] * total
    rng = random.Random(42)
    for st, dur, freq, gain in notes:
        i0 = int(st * rate)
        n = int(dur * rate)
        for i in range(n):
            if i0 + i >= total:
                break
            t = i / rate
            attack = min(1.0, i / max(1.0, rate * 0.004))
            fundamental = math.sin(2.0 * math.pi * freq * t) * math.exp(-7.5 * t)
            overtone_4 = 0.28 * math.sin(2.0 * math.pi * (freq * 3.98) * t) * math.exp(-26.0 * t)
            overtone_9 = 0.09 * math.sin(2.0 * math.pi * (freq * 9.15) * t) * math.exp(-55.0 * t)
            mallet = wood_click * (rng.uniform(-1.0, 1.0)) * math.exp(-180.0 * t)
            buf[i0 + i] += attack * gain * (fundamental + overtone_4 + overtone_9 + mallet)
    peak = max((abs(x) for x in buf), default=1.0)
    scale = 26000.0 / max(1.0, peak) if peak > 0.85 else 28000.0
    return [int(x * scale) for x in buf]


def synth_wood_tap(
    *,
    rate: int = 22050,
    dur_sec: float = 0.085,
    base_freq: float = 185.0,
    body_freq: float = 420.0,
    gain: float = 0.85,
    seed: int = 7,
) -> list[int]:
    """Crisp resonant hardwood chess-piece placement foley (zero sine-beep sound)."""
    n = int(dur_sec * rate)
    rng = random.Random(seed)
    prev = 0.0
    out: list[int] = []
    for i in range(n):
        t = i / rate
        noise = rng.uniform(-1.0, 1.0)
        # 1-pole lowpass wood transient impact (first 6ms)
        prev = 0.62 * prev + 0.38 * noise
        click = prev * math.exp(-320.0 * t) * 1.4
        # Hollow walnut board resonance (two damped wood modes)
        body1 = math.sin(2.0 * math.pi * base_freq * t) * math.exp(-75.0 * t) * 0.65
        body2 = math.sin(2.0 * math.pi * body_freq * t) * math.exp(-125.0 * t) * 0.35
        env = min(1.0, i / 18.0)
        sample = env * gain * (click + body1 + body2)
        out.append(max(-32767, min(32767, int(sample * 24000))))
    return out


def build_sfx_pack() -> None:
    print("Building 17 studio chess & training audio files (Lichess CC0/MIT .mp3 + acoustic .wav)...")
    SFX_DIR.mkdir(parents=True, exist_ok=True)
    # Download real recorded Lichess MIT/CC0 standard wood & game SFX directly as .mp3
    # (flutter_soloud decodes both .mp3 and .wav into native C++ RAM buffers at <1ms!)
    for name, url in LICHESS_SOUNDS.items():
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "ChessMindBuilder/2.0"})
            with urllib.request.urlopen(req, timeout=15) as resp:
                (SFX_DIR / f"{name}.mp3").write_bytes(resp.read())
        except Exception as exc:
            print(f"Warning: fallback synth for {name}: {exc}")
            write_wav_22k(SFX_DIR / f"{name}.wav", synth_wood_tap())

    # Castle: double walnut wood tap (.wav)
    tap1 = synth_wood_tap(base_freq=180.0, body_freq=410.0, gain=0.88, seed=11)
    tap2 = synth_wood_tap(base_freq=205.0, body_freq=465.0, gain=0.78, seed=19)
    gap = int(0.088 * 22050)
    castle = [0] * (gap + len(tap2))
    for i, v in enumerate(tap1):
        castle[i] += v
    for i, v in enumerate(tap2):
        castle[i + gap] += v
    write_wav_22k(SFX_DIR / "castle.wav", castle)

    # Premove: soft muted wood tap (.wav)
    write_wav_22k(
        SFX_DIR / "premove.wav",
        synth_wood_tap(dur_sec=0.055, base_freq=220.0, body_freq=520.0, gain=0.48, seed=23),
    )

    # Training & coaching chimes (warm wooden marimba / bell physical model)
    write_wav_22k(
        SFX_DIR / "correct.wav",
        synth_acoustic_marimba_chord(
            [(0.0, 0.16, 523.25, 0.55), (0.075, 0.28, 659.25, 0.65), (0.145, 0.34, 783.99, 0.50)]
        ),
    )
    write_wav_22k(
        SFX_DIR / "wrong.wav",
        synth_acoustic_marimba_chord(
            [(0.0, 0.18, 311.13, 0.55), (0.09, 0.28, 261.63, 0.60)],
            wood_click=0.25,
        ),
    )
    write_wav_22k(
        SFX_DIR / "hint.wav",
        synth_acoustic_marimba_chord(
            [(0.0, 0.22, 587.33, 0.45), (0.06, 0.30, 880.0, 0.52)],
            wood_click=0.06,
        ),
    )
    write_wav_22k(
        SFX_DIR / "streak.wav",
        synth_acoustic_marimba_chord(
            [
                (0.0, 0.14, 523.25, 0.50),
                (0.06, 0.16, 659.25, 0.55),
                (0.12, 0.18, 783.99, 0.60),
                (0.18, 0.38, 1046.50, 0.70),
            ],
            wood_click=0.10,
        ),
    )
    write_wav_22k(
        SFX_DIR / "lesson_done.wav",
        synth_acoustic_marimba_chord(
            [
                (0.0, 0.18, 440.0, 0.50),
                (0.08, 0.18, 554.37, 0.52),
                (0.16, 0.22, 659.25, 0.58),
                (0.25, 0.48, 880.0, 0.72),
            ],
            wood_click=0.10,
        ),
    )
    write_wav_22k(
        SFX_DIR / "rank_up.wav",
        synth_acoustic_marimba_chord(
            [
                (0.0, 0.16, 392.00, 0.52),
                (0.08, 0.16, 523.25, 0.56),
                (0.16, 0.18, 659.25, 0.60),
                (0.24, 0.22, 783.99, 0.65),
                (0.34, 0.55, 1046.50, 0.78),
            ],
            wood_click=0.12,
        ),
    )


VOICE_CLIPS: list[tuple[str, str, str]] = [
    ("brilliant", "نقلة عبقرية! تضحية تكتيكية مذهلة.", "Brilliant move! Stunning tactical sacrifice."),
    ("great", "نقلة رائعة! وجدت الفكرة الوحيدة القوية.", "Great move! You found the critical idea."),
    ("best", "أفضل نقلة في هذا الموقف.", "Best move in the position."),
    ("book", "نقلة نظرية معروفة في الافتتاح.", "Standard opening book move."),
    ("good", "نقلة جيدة ومتماسكة.", "Solid, good move."),
    ("inaccuracy", "عدم دقة بسيط، كان هناك خيار أنشط.", "Slight inaccuracy; a more active continuation existed."),
    ("mistake", "خطأ تكتيكي يمنح الخصم أفضلية واضحة.", "Tactical mistake handing over a clear advantage."),
    ("blunder", "خطأ فادح! انتبه للقطع غير المحمية.", "Blunder! Watch out for undefended pieces."),
    ("fork", "شوكة تكتيكية تهاجم هدفين في آن واحد!", "Tactical fork attacking two targets at once!"),
    ("pin", "تثبيت قوي يشل حركة القطعة المدافعة!", "Powerful pin immobilizing the defender!"),
    ("skewer", "تكتيك السيخ يكسب القطعة الخلفية!", "Skewer winning the piece behind!"),
    ("discovered_attack", "هجوم مكشوف خطير بكسب تمبو!", "Dangerous discovered attack with tempo!"),
    ("hanging_piece", "انتبه، تركت قطعة معلقة بلا حماية!", "Careful, that leaves a piece hanging!"),
    ("back_rank", "تهديد قاتل على الصف الخلفي!", "Deadly threat on the back rank!"),
    ("sacrifice", "تضحية حاسمة تفتح خطوط الهجوم!", "Decisive sacrifice breaking open the attack!"),
    ("promotion", "بيدق سالك ينطلق نحو الترقية!", "Passed pawn marching straight to promotion!"),
    ("checkmate", "كش مات! حسمت المباراة ببراعة.", "Checkmate! Beautifully finished."),
    ("puzzle_correct", "أحسنت! حل تكتيكي دقيق.", "Well spotted! Exact tactical solution."),
    ("puzzle_retry", "فكّر مجدداً وابحث عن التهديد الإجباري.", "Look again and find the forcing threat."),
    ("streak_up", "سلسلة رائعة! استمر بهذا التركيز.", "Awesome streak! Keep that focus going."),
    ("lesson_complete", "أحسنت! أتممت الدرس بنجاح.", "Great job! Lesson completed."),
    ("rank_up", "تهانينا! تمت ترقيتك إلى رتبة أعلى!", "Congratulations! You achieved a new rank!"),
    ("welcome_coach", "أهلاً بك، أنا مدربك الذكي للشطرنج.", "Welcome! I am your personal chess coach."),
    ("flash_go", "ركّز جيداً والتقط الفكرة فوراً!", "Stay sharp and spot the idea fast!"),
]


async def build_voice_pack() -> None:
    print("Generating 48 bilingual Voice Coach clips (AR + EN)...")
    VOICE_AR_DIR.mkdir(parents=True, exist_ok=True)
    VOICE_EN_DIR.mkdir(parents=True, exist_ok=True)
    from gtts import gTTS

    edge_ok = True

    async def _gen_one(lang: str, edge_voice: str, text: str, out_path: Path) -> None:
        nonlocal edge_ok
        if out_path.exists() and out_path.stat().st_size > 1000:
            return
        if edge_ok:
            try:
                comm = edge_tts.Communicate(text=text, voice=edge_voice)
                await comm.save(str(out_path))
                if out_path.exists() and out_path.stat().st_size > 1000:
                    return
            except Exception as exc:
                print(f"edge-tts unavailable ({type(exc).__name__}), switching to crisp gTTS neural fallback...")
                edge_ok = False
        tts = gTTS(text=text, lang=lang, slow=False)
        tts.save(str(out_path))

    manifest_entries = []
    for key, text_ar, text_en in VOICE_CLIPS:
        ar_file = VOICE_AR_DIR / f"{key}.mp3"
        en_file = VOICE_EN_DIR / f"{key}.mp3"
        await _gen_one("ar", "ar-SA-HamedNeural", text_ar, ar_file)
        await _gen_one("en", "en-US-GuyNeural", text_en, en_file)
        manifest_entries.append(
            {
                "key": key,
                "ar_text": text_ar,
                "en_text": text_en,
                "ar_asset": f"voice/ar/{key}.mp3",
                "en_asset": f"voice/en/{key}.mp3",
            }
        )

    (SHARED / "audio" / "voice" / "manifest.json").write_text(
        json.dumps({"clips": manifest_entries}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def build_local_sqlite_db() -> None:
    print("Building pre-indexed shared/content/chessmind_local.db...")
    if LOCAL_DB_PATH.exists():
        LOCAL_DB_PATH.unlink()

    conn = sqlite3.connect(str(LOCAL_DB_PATH))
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

    # 1) Load puzzles from ChessMindMaui/src/ChessMind.Core/Resources/puzzles_cc0.tsv.gz
    puz_gz = ROOT / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "puzzles_cc0.tsv.gz"
    seen_puz: set[str] = set()
    puz_rows = []
    theme_rows = []
    with gzip.open(puz_gz, "rt", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#") or line.lower().startswith("puzzleid\t"):
                continue
            parts = line.split("\t")
            if len(parts) < 4:
                continue
            pid = parts[0].strip()
            if not pid or pid in seen_puz:
                continue
            fen = parts[1].strip()
            moves = parts[2].strip()
            try:
                rating = int(parts[3].strip())
            except ValueError:
                rating = 1200
            themes = parts[4].strip() if len(parts) > 4 else "tactics"
            seen_puz.add(pid)
            puz_rows.append((pid, fen, rating, moves, themes))
            for th in {t.strip() for t in themes.replace(",", " ").split() if t.strip()}:
                theme_rows.append((th, rating, pid))

    conn.executemany("INSERT INTO puzzles VALUES (?, ?, ?, ?, ?)", puz_rows)
    conn.executemany("INSERT OR IGNORE INTO puzzle_themes VALUES (?, ?, ?)", theme_rows)

    # 2) Load Arabic opening names + ECO openings + opening stats
    ar_openings_gz = SHARED / "content" / "arabic_openings.json.gz"
    ar_map: dict[str, str] = {}
    if ar_openings_gz.exists():
        raw_ar = json.loads(gzip.open(ar_openings_gz, "rt", encoding="utf-8").read())
        if isinstance(raw_ar, dict):
            raw_entries = raw_ar.get("translations") or raw_ar.get("openings") or raw_ar
            if isinstance(raw_entries, dict):
                for k, v in raw_entries.items():
                    if isinstance(v, str):
                        ar_map[k.strip().lower()] = v.strip()

    stats_gz = ROOT / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "opening_stats_cc0.tsv.gz"
    stats_by_fen4: dict[str, tuple[int, int, int, int, str]] = {}
    if stats_gz.exists():
        with gzip.open(stats_gz, "rt", encoding="utf-8") as f:
            for line in f:
                parts = line.rstrip("\r\n").split("\t")
                if len(parts) >= 5 and not parts[0].startswith("#") and parts[0] != "fen_key":
                    fk = " ".join(parts[0].strip().split()[:4])
                    try:
                        ww, dr, bw = int(parts[1]), int(parts[2]), int(parts[3])
                        top_raw = parts[4].strip()
                        stats_by_fen4[fk] = (ww, dr, bw, ww + dr + bw, top_raw)
                    except ValueError:
                        pass

    eco_gz = ROOT / "ChessMindMaui" / "src" / "ChessMind.Core" / "Resources" / "eco_openings.tsv.gz"
    eco_rows = []
    if eco_gz.exists():
        import chess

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
                fen_str = parts[3].strip() if len(parts) > 3 else ""
                if not fen_str and moves_str:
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
                    if ok:
                        fen_str = b.fen()
                        moves_str = " ".join(m.uci() for m in b.move_stack)
                fen4 = " ".join(fen_str.split()[:4]) if fen_str else ""
                name_ar = ar_map.get(name_en.lower(), name_en)
                st = stats_by_fen4.get(fen4, (0, 0, 0, 0, "[]"))
                eco_rows.append(
                    (eco_code, name_en, name_ar, fen4, moves_str, st[0], st[1], st[2], st[3], st[4])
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

    # 3) Load 14-chapter courses + Arabic translations into indexed chapters + individual lessons
    courses_raw = json.loads(
        gzip.open(SHARED / "content" / "courses_14ch.json.gz", "rt", encoding="utf-8").read()
    )
    ar_courses_raw = json.loads(
        gzip.open(SHARED / "content" / "arabic_course_translations.json.gz", "rt", encoding="utf-8").read()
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
                el.get("data") for el in (sec.get("elements") or []) if isinstance(el, dict) and isinstance(el.get("data"), dict)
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

    # 4) Endgames & Master Games
    eg_raw = json.loads(gzip.open(SHARED / "content" / "endgames_60.json.gz", "rt", encoding="utf-8").read())
    eg_list = eg_raw.get("items") or eg_raw.get("endgames") if isinstance(eg_raw, dict) else eg_raw
    conn.executemany(
        "INSERT INTO endgames VALUES (?, ?, ?)",
        [
            (str(it.get("id") or f"eg_{i}"), i, json.dumps(it, ensure_ascii=False, separators=(",", ":")))
            for i, it in enumerate(eg_list)
        ],
    )

    mg_raw = json.loads(gzip.open(SHARED / "content" / "master_games_17.json.gz", "rt", encoding="utf-8").read())
    mg_list = mg_raw.get("items") or mg_raw.get("games") if isinstance(mg_raw, dict) else mg_raw
    conn.executemany(
        "INSERT INTO master_games VALUES (?, ?, ?)",
        [
            (str(it.get("id") or f"mg_{i}"), i, json.dumps(it, ensure_ascii=False, separators=(",", ":")))
            for i, it in enumerate(mg_list)
        ],
    )

    conn.commit()
    conn.execute("VACUUM")
    conn.close()
    print(
        f"DB ready: {LOCAL_DB_PATH.stat().st_size / (1024*1024):.2f} MB | "
        f"puzzles={len(puz_rows)} eco={len(eco_rows)} chapters={len(chapter_rows)} lessons={len(lesson_rows)}"
    )


def main() -> None:
    build_sfx_pack()
    asyncio.run(build_voice_pack())
    build_local_sqlite_db()


if __name__ == "__main__":
    main()
