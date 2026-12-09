#!/usr/bin/env python3
"""Generate the expanded 60-clip (120 MP3) offline bilingual voice pack for ChessMind.

- Arabic: Friendly Egyptian Arabic (`ar-EG-ShakirNeural`)
- English: Natural US English (`en-US-AndrewMultilingualNeural`, fallback `en-US-GuyNeural`)

Writes synchronized outputs to both:
- `chessmind/assets/audio/voice/{ar,en}/<key>.mp3`
- `shared/audio/voice/{ar,en}/<key>.mp3`
"""

from __future__ import annotations

import asyncio
from pathlib import Path
import sys

import edge_tts

AR_VOICE = "ar-EG-ShakirNeural"
AR_FALLBACK_VOICE = "ar-EG-SalmaNeural"
EN_VOICE = "en-US-AndrewMultilingualNeural"
EN_FALLBACK_VOICE = "en-US-GuyNeural"

# 60 keys: 24 core + 36 expanded (120 MP3 files total)
CLIPS: dict[str, tuple[str, str]] = {
    # --- Core 24 ---
    "brilliant": (
        "عاش يا بطل! نقلة عبقرية بجد!",
        "Brilliant move! What a find!",
    ),
    "great": (
        "نقلة ممتازة، كمل كده!",
        "Great move! Keep it up.",
    ),
    "best": (
        "أحسن نقلة في الموقف!",
        "That is the best move in the position.",
    ),
    "book": (
        "نقلة كتاب مضبوطة تمام.",
        "Solid book theory.",
    ),
    "good": (
        "نقلة كويسة ومظبوطة.",
        "Good, solid move.",
    ),
    "inaccuracy": (
        "خلي بالك، دي نقلة مش دقيقة أوي.",
        "Careful, that is a slight inaccuracy.",
    ),
    "mistake": (
        "غلطة هنا، كان في أحسن بكتير.",
        "That is a mistake. There was a stronger continuation.",
    ),
    "blunder": (
        "لا خلي بالك، دي غلطة كبيرة بتخسر كتير!",
        "Watch out, that blunder gives away a major advantage!",
    ),
    "fork": (
        "يا سلام! شوكة عالمية على قطعتين!",
        "Nice fork! Attacking two targets at once.",
    ),
    "pin": (
        "ربط ذكي جداً، منعته يتحرك!",
        "Smart pin! That piece is frozen.",
    ),
    "skewer": (
        "سيخ جامد! خليت القطعة الكبيرة تتحرك!",
        "Sharp skewer! Forcing the valuable piece out of the way.",
    ),
    "discovered_attack": (
        "هجوم مكشوف مفاجئ، برافو عليك!",
        "Sneaky discovered attack! Great vision.",
    ),
    "back_rank": (
        "تهديد على الصف الأخير، ركز كويس!",
        "Back-rank danger! Keep an eye on the first rank.",
    ),
    "sacrifice": (
        "تضحية جريئة! هجومك شكله خطير.",
        "Bold sacrifice! Let us see the follow-up.",
    ),
    "hanging_piece": (
        "في قطعة مكشوفة ومن غير حماية!",
        "There is a hanging piece waiting to be captured.",
    ),
    "promotion": (
        "مبروك! البيدق اترقّى وبقى قوة ضاربة!",
        "Promotion! Your pawn becomes a powerhouse.",
    ),
    "checkmate": (
        "كش ملك! دور عالمي يا بطل!",
        "Checkmate! What a finish!",
    ),
    "welcome_coach": (
        "أهلاً بيك في تشيس مايند! يلا نطور مستواك مع بعض.",
        "Welcome to ChessMind! Let us level up your chess together.",
    ),
    "puzzle_correct": (
        "برافو! حليت اللغز صح مية في المية.",
        "Nice! You solved the puzzle cleanly.",
    ),
    "puzzle_retry": (
        "مش دي، فكر تاني وجرب نقلة أقوى.",
        "Not quite. Take another look and find a stronger move.",
    ),
    "streak_up": (
        "سلسلة انتصارات جامدة، ما توقفش!",
        "Awesome streak! Keep the momentum going.",
    ),
    "rank_up": (
        "ألف مبروك! مستواك اترقّى لرتبة جديدة!",
        "Congratulations! You climbed to a new rank.",
    ),
    "lesson_complete": (
        "عاش يا بطل! خلّصت الدرس بنجاح.",
        "Well done! Lesson complete.",
    ),
    "flash_go": (
        "جاهز؟ عندك ثواني معدودة، طلع أحسن نقلة!",
        "Ready? Spots on the clock, find the sharpest move!",
    ),
    # --- Expanded 36 ---
    "missed_win": (
        "فرصة مكسب راحت، بس لسه تقدر تعوّض.",
        "You missed a winning chance, stay sharp for the next one.",
    ),
    "only_move": (
        "عاش! دي كانت النقلة الوحيدة الصح في الدور.",
        "Clutch find! That was the only move to hold the position.",
    ),
    "double_check": (
        "كش مزدوج! الملك ملوش حل غير إنه يتحرك.",
        "Double check! The king has no choice but to move.",
    ),
    "smothered_mate": (
        "كش ملك خانق بالحصان! تحفة فنية!",
        "Smothered mate with the knight! Pure poetry.",
    ),
    "deflection": (
        "تشتيت ذكي للمدافع عن النقطة الحساسة!",
        "Clean deflection! Pulling the defender away from its duty.",
    ),
    "trapped_piece": (
        "القطعة دي اتحبست ومش لاقية مكان تهرب فيه!",
        "That piece is completely trapped with nowhere to run.",
    ),
    "clearance": (
        "تفريغ مربع ممتاز لفتح الطريق للهجوم!",
        "Smart clearance! Opening the path for your attack.",
    ),
    "zugzwang": (
        "زوغزوانج! أي نقلة هيلعبها خصمك هتخسّره.",
        "Zugzwang! Any move your opponent makes hurts their position.",
    ),
    "x_ray": (
        "ضغط بأشعة إكس من ورا القطع، نظرة ثاقبة!",
        "Great X-ray vision through the pieces!",
    ),
    "passed_pawn": (
        "بيدق سالك خطير، زقه لقدام واضغط!",
        "Dangerous passed pawn! Push it forward and create pressure.",
    ),
    "game_start": (
        "الدور بدأ! ركز واطلع بالقطع بتاعتك بدري.",
        "Game on! Stay focused and develop smoothly.",
    ),
    "check": (
        "كش للملك!",
        "Check!",
    ),
    "castle": (
        "تبييت أمان للملك، خطوة صح.",
        "Safe castling! King tucked away.",
    ),
    "capture_big": (
        "أكلة تقيلة ومكسب مهم في القطع!",
        "Big capture! Material advantage gained.",
    ),
    "stalemate": (
        "تعادل بستيلميت! الملك مش لاقي أي نقلة.",
        "Stalemate! It ends in a draw.",
    ),
    "draw": (
        "الدور انتهى بالتعادل العادل.",
        "The game ends in a draw.",
    ),
    "win": (
        "مبروك الفوز يا بطل! لعبت دور ممتاز.",
        "Victory! Well played from start to finish.",
    ),
    "loss": (
        "خسارة بسيطة، يلا نراجع الدور ونتعلم من غلطاتنا.",
        "Tough loss. Let us review the game and bounce back stronger.",
    ),
    "low_time": (
        "الوقت بيخلص! ركز والعب أسرع.",
        "Low on time! Trust your instincts and play fast.",
    ),
    "rematch": (
        "يلا دور كمان! جاهز للانتقام؟",
        "Rematch accepted! Ready for round two?",
    ),
    "chess960_start": (
        "شطرنج فيشر تسعمية وستين! فكر من الصفر وورّينا إبداعك.",
        "Chess960! Fresh starting setup, rely on pure chess sense.",
    ),
    "puzzle_hint": (
        "تلميح سريع: بص على النقلات اللي بتهدد الملك أو تكسب قطعة.",
        "Quick hint: look closely at checks, captures, and threats.",
    ),
    "streak_5": (
        "خمس ألغاز صح ورا بعض! إنت مولّع الدنيا!",
        "Five in a row! You are heating up!",
    ),
    "streak_10": (
        "عشرة على عشرة! مستوى أستاذ حقيقي!",
        "Ten in a row! Unstoppable calculation!",
    ),
    "lesson_start": (
        "يلا نبدأ الدرس ده، ركز معايا في الفكرة الأساسية.",
        "Let us dive into this lesson and master the core idea.",
    ),
    "daily_complete": (
        "عاش! خلّصت لغز النهاردة، مستنيك بكرة!",
        "Daily puzzle solved! See you tomorrow to keep your streak alive.",
    ),
    "placement_done": (
        "تمام! حددنا مستواك الحقيقي وخطة التدريب جاهزة ليك.",
        "Calibration complete! Your personalized training path is ready.",
    ),
    "review_great": (
        "مراجعة هايلة! دقتك عالية جداً في الدور ده.",
        "Strong review! Your accuracy was impressive in this game.",
    ),
    "review_improve": (
        "مراجعة مفيدة! عملتلك بطاقات تدريب على أهم الغلطات.",
        "Good review! Practice the key mistakes to sharpen your play.",
    ),
    "endgame_win": (
        "نهاية دور نموذجية! قفّلتها زي الأساتذة.",
        "Textbook endgame technique! Clean conversion.",
    ),
    "opening_mastered": (
        "مبروك! بقيت حافظ الافتتاحية دي عن ظهر قلب.",
        "Opening mastered! You know these lines cold.",
    ),
    "friend_challenge": (
        "عندك تحدي مباشر جديد مستنيك في اللوبي!",
        "Incoming direct challenge! Ready to accept?",
    ),
    "bot_intro": (
        "خصمك جاهز على الرقعة، ركز والعب على نقط ضعفه.",
        "Your opponent is ready. Play solid and spot their tactics.",
    ),
    "good_defense": (
        "دفاع جامد جداً، صدّيت الهجوم باحتراف!",
        "Great defensive resource! You held the position together.",
    ),
    "center_control": (
        "سيطرة ممتازة على وسط الرقعة!",
        "Strong control of the center squares!",
    ),
    "king_safety": (
        "خلي بالك من أمان ملكك قبل ما تهجم.",
        "Keep an eye on king safety before launching an attack.",
    ),
}


async def synth_one(text: str, voices: list[str], out_paths: list[Path], rate: str) -> None:
    last_err: Exception | None = None
    for voice in voices:
        try:
            comm = edge_tts.Communicate(text, voice=voice, rate=rate)
            tmp = out_paths[0].with_suffix(".mp3.tmp")
            await comm.save(str(tmp))
            data = tmp.read_bytes()
            tmp.unlink(missing_ok=True)
            if len(data) < 512:
                raise RuntimeError(f"Generated file too small ({len(data)} bytes) for {voice}")
            for p in out_paths:
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(data)
            return
        except Exception as exc:  # noqa: BLE001
            last_err = exc
    raise RuntimeError(f"Failed all voices {voices}: {last_err}")


async def main() -> int:
    root = Path(__file__).resolve().parents[2]
    dirs = [
        root / "chessmind" / "assets" / "audio" / "voice",
        root / "shared" / "audio" / "voice",
    ]
    sem = asyncio.Semaphore(5)

    async def worker(key: str, ar_text: str, en_text: str) -> None:
        async with sem:
            await synth_one(
                ar_text,
                [AR_VOICE, AR_FALLBACK_VOICE],
                [d / "ar" / f"{key}.mp3" for d in dirs],
                rate="+4%",
            )
            await synth_one(
                en_text,
                [EN_VOICE, EN_FALLBACK_VOICE],
                [d / "en" / f"{key}.mp3" for d in dirs],
                rate="+3%",
            )

    tasks = [worker(k, ar, en) for k, (ar, en) in CLIPS.items()]
    await asyncio.gather(*tasks)
    print(f"Generated {len(CLIPS)} AR + {len(CLIPS)} EN voice clips ({len(CLIPS) * 2} files per dir).")
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
