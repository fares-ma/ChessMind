#!/usr/bin/env python3
"""Generate the expanded 60-clip (120 MP3) offline bilingual voice pack for ChessMind.

- Arabic: Studio Modern Standard Arabic with full Tashkeel (`ar-SA-HamedNeural`)
- English: Natural US English (`en-US-AndrewMultilingualNeural`, fallback `en-US-GuyNeural`)

Writes synchronized outputs to both:
- `chessmind/assets/audio/voice/{ar,en}/<key>.mp3`
- `shared/audio/voice/{ar,en}/<key>.mp3`
"""

from __future__ import annotations

import argparse
import asyncio
import json
from pathlib import Path
import sys

import edge_tts

AR_VOICE = "ar-SA-HamedNeural"
AR_FALLBACK_VOICES = ["ar-AE-HamdanNeural", "ar-QA-MoazNeural"]
EN_VOICE = "en-US-AndrewMultilingualNeural"
EN_FALLBACK_VOICE = "en-US-GuyNeural"

# 60 keys: 24 core + 36 expanded (120 MP3 files total)
CLIPS: dict[str, tuple[str, str]] = {
    # --- Core 24 ---
    "brilliant": (
        "أَحْسَنْتَ يَا بَطَلُ! نَقْلَةٌ عَبْقَرِيَّةٌ تُغَيِّرُ مَسَارَ الْمُبَارَاةِ.",
        "Brilliant move! What a find!",
    ),
    "great": (
        "نَقْلَةٌ مُمْتَازَةٌ، وَاصِلْ بِهَذَا الْمُسْتَوَى الرَّائِعِ.",
        "Great move! Keep it up.",
    ),
    "best": (
        "هَذِهِ هِيَ أَفْضَلُ نَقْلَةٍ فِي هَذَا الْمَوْقِفِ.",
        "That is the best move in the position.",
    ),
    "book": (
        "نَقْلَةٌ نَظَرِيَّةٌ دَقِيقَةٌ مِنْ كِتَابِ الِافْتِتَاحِيَّاتِ.",
        "Solid book theory.",
    ),
    "good": (
        "نَقْلَةٌ جَيِّدَةٌ وَمَتِينَةٌ تُحَافِظُ عَلَى تَمَاسُكِ الرُّقْعَةِ.",
        "Good, solid move.",
    ),
    "inaccuracy": (
        "انْتَبِهْ قَلِيلًا، هَذِهِ النَّقْلَةُ لَيْسَتْ دَقِيقَةً بِالشَّكْلِ الْكَافِي.",
        "Careful, that is a slight inaccuracy.",
    ),
    "mistake": (
        "خَطَأٌ وَاضِحٌ، كَانَتْ فِي الْمَوْقِفِ نَقْلَةٌ أَقْوَى بِكَثِيرٍ.",
        "That is a mistake. There was a stronger continuation.",
    ),
    "blunder": (
        "احْذَرْ! هَذِهِ هَفْوَةٌ كَبِيرَةٌ قَدْ تُكَلِّفُكَ أَفْضَلِيَّةَ الْمُبَارَاةِ.",
        "Watch out, that blunder gives away a major advantage!",
    ),
    "fork": (
        "رَائِعٌ! شَوْكَةٌ تَكْتِيكِيَّةٌ قَوِيَّةٌ تُهَدِّدُ قِطْعَتَيْنِ فِي آنٍ وَاحِدٍ.",
        "Nice fork! Attacking two targets at once.",
    ),
    "pin": (
        "تَثْبِيتٌ ذَكِيٌّ لِلْقِطْعَةِ، لَقَدْ شَلَلْتَ حَرَكَتَهَا تَمَامًا.",
        "Smart pin! That piece is frozen.",
    ),
    "skewer": (
        "هَجْمَةٌ مُخْتَرِقَةٌ حَاسِمَةٌ تُجْبِرُ الْقِطْعَةَ الْكُبْرَى عَلَى التَّرَاجُعِ.",
        "Sharp skewer! Forcing the valuable piece out of the way.",
    ),
    "discovered_attack": (
        "هُجُومٌ مُفَاجِئٌ بِالْكَشْفِ، رُؤْيَةٌ تَكْتِيكِيَّةٌ بَارِعَةٌ.",
        "Sneaky discovered attack! Great vision.",
    ),
    "back_rank": (
        "تَهْدِيدٌ خَطِيرٌ عَلَى الصَّفِّ الْأَخِيرِ، رَاقِبْ حِمَايَةَ الْمَلِكِ.",
        "Back-rank danger! Keep an eye on the back rank.",
    ),
    "sacrifice": (
        "تَضْحِيَةٌ جَرِيئَةٌ، لِنَرَ كَيْفَ سَتُتَابِعُ هَذَا الْهُجُومَ.",
        "Bold sacrifice! Let us see the follow-up.",
    ),
    "hanging_piece": (
        "انْتَبِهْ! تَرَكْتَ قِطْعَةً مُعَلَّقَةً بِلَا حِمَايَةٍ.",
        "Careful! That leaves a piece hanging undefended.",
    ),
    "promotion": (
        "مُبَارَكٌ! لَقَدْ تَرَقَّى الْبَيْدَقُ وَأَصْبَحَ قُوَّةً ضَارِبَةً فِي الرُّقْعَةِ.",
        "Promotion! Your pawn becomes a powerhouse.",
    ),
    "checkmate": (
        "كِشٌّ مَاتٌ حَاسِمٌ! نِهَايَةٌ رَائِعَةٌ يَا بَطَلُ.",
        "Checkmate! What a finish!",
    ),
    "welcome_coach": (
        "أَهْلًا بِكَ فِي تِشِيس مَاينْد، لِنَرْتَقِ بِمُسْتَوَاكَ مَعًا خُطْوَةً بِخُطْوَةٍ.",
        "Welcome to ChessMind! Let us level up your chess together.",
    ),
    "puzzle_correct": (
        "أَحْسَنْتَ! لَقَدْ حَلَلْتَ اللُّغْزَ بِدِقَّةٍ تَامَّةٍ.",
        "Nice! You solved the puzzle cleanly.",
    ),
    "puzzle_retry": (
        "لَيْسَتْ هَذِهِ النَّقْلَةَ الْمَطْلُوبَةَ، تَأَمَّلْ جَيِّدًا وَجَرِّبْ فِكْرَةً أَقْوَى.",
        "Not quite. Take another look and find a stronger move.",
    ),
    "streak_up": (
        "سِلْسِلَةُ انْتِصَارَاتٍ مُمَيَّزَةٌ، اسْتَمِرَّ فِي هَذَا التَّقَدُّمِ.",
        "Awesome streak! Keep the momentum going.",
    ),
    "rank_up": (
        "تَهَانِينَا! لَقَدْ تَرَقَّيْتَ إِلَى رُتْبَةٍ جَدِيدَةٍ بِجَدَارَةٍ.",
        "Congratulations! You climbed to a new rank.",
    ),
    "lesson_complete": (
        "عَمَلٌ مُمْتَازٌ! لَقَدْ أَتْمَمْتَ هَذَا الدَّرْسَ بِنَجَاحٍ تَامٍّ.",
        "Well done! Lesson complete.",
    ),
    "flash_go": (
        "هَلْ أَنْتَ مُسْتَعِدٌّ؟ أَمَامَكَ ثَوَانٍ مَعْدُودَةٌ لِإِيجَادِ أَقْوَى نَقْلَةٍ.",
        "Ready? Seconds on the clock — find the sharpest move!",
    ),
    # --- Expanded 36 ---
    "missed_win": (
        "أَضَعْتَ فُرْصَةَ فَوْزٍ مُحَقَّقٍ، حَافِظْ عَلَى تَرْكِيزِكَ لِلنَّقْلَةِ الْقَادِمَةِ.",
        "You missed a winning chance, stay sharp for the next one.",
    ),
    "only_move": (
        "إِيجَادٌ بَارِعٌ! كَانَتْ هَذِهِ هِيَ النَّقْلَةَ الْوَحِيدَةَ الصَّحِيحَةَ فِي الْمَوْقِفِ.",
        "Clutch find! That was the only move to hold the position.",
    ),
    "double_check": (
        "كِشٌّ مُزْدَوَجٌ! لَا خِيَارَ أَمَامَ الْمَلِكِ سِوَى التَّحَرُّكِ فَوْرًا.",
        "Double check! The king has no choice but to move.",
    ),
    "smothered_mate": (
        "كِشٌّ مَاتٌ خَانِقٌ بِالْحِصَانِ! لَوْحَةٌ فَنِّيَّةٌ مُذْهِلَةٌ.",
        "Smothered mate with the knight! Pure poetry.",
    ),
    "deflection": (
        "تَشْتِيتٌ ذَكِيٌّ لِلْمُدَافِعِ عَنِ النُّقْطَةِ الْحَسَّاسَةِ فِي الدِّفَاعِ.",
        "Clean deflection! Pulling the defender away from its duty.",
    ),
    "trapped_piece": (
        "هَذِهِ الْقِطْعَةُ مُحَاصَرَةٌ تَمَامًا وَلَا مَخْرَجَ لَهَا لِلْهَرَبِ.",
        "That piece is completely trapped with nowhere to run.",
    ),
    "clearance": (
        "إِخْلَاءُ مُرَبَّعٍ مُمْتَازٌ لِفَتْحِ الطَّرِيقِ أَمَامَ هُجُومِكَ.",
        "Smart clearance! Opening the path for your attack.",
    ),
    "zugzwang": (
        "وَضْعُ الْإِجْبَارِ! أَيُّ نَقْلَةٍ سَيَلْعَبُهَا خَصْمُكَ الْآنَ سَتَضُرُّ بِمَوْقِفِهِ.",
        "Zugzwang! Any move your opponent makes hurts their position.",
    ),
    "x_ray": (
        "ضَغْطٌ بِالْأَشِعَّةِ النَّافِذَةِ عَبْرَ الْقِطَعِ، رُؤْيَةٌ ثَاقِبَةٌ.",
        "Great X-ray vision through the pieces!",
    ),
    "passed_pawn": (
        "بَيْدَقٌ سَالِكٌ خَطِيرٌ، ادْفَعْهُ لِلْأَمَامِ لِصِنَاعَةِ ضَغْطٍ حَاسِمٍ.",
        "Dangerous passed pawn! Push it forward and create pressure.",
    ),
    "game_start": (
        "بَدَأَتِ الْمُبَارَاةُ! انْشُرْ قِطَعَكَ مُبَكِّرًا وَسَيْطِرْ عَلَى الْوَسَطِ.",
        "Game on! Stay focused and develop smoothly.",
    ),
    "check": (
        "كِشٌّ لِلْمَلِكِ!",
        "Check!",
    ),
    "castle": (
        "تَبْيِيتٌ آمِنٌ لِحِمَايَةِ الْمَلِكِ وَتَنْشِيطِ الرُّخِّ.",
        "Safe castling! King tucked away.",
    ),
    "capture_big": (
        "تَفَوُّقٌ مَادِّيٌّ مُهِمٌّ! لَقَدْ كَسِبْتَ قِطْعَةً ثَمِينَةً.",
        "Big capture! Material advantage gained.",
    ),
    "stalemate": (
        "تَعَادُلٌ بِالْخَنْقِ! الْمَلِكُ لَا يَمْلِكُ أَيَّ نَقْلَةٍ قَانُونِيَّةٍ.",
        "Stalemate! It ends in a draw.",
    ),
    "draw": (
        "انْتَهَتِ الْمُبَارَاةُ بِالتَّعَادُلِ الْعَادِلِ بَيْنَ الطَّرَفَيْنِ.",
        "The game ends in a draw.",
    ),
    "win": (
        "مُبَارَكٌ الْفَوْزُ يَا بَطَلُ! أَدَاءٌ رَائِعٌ مِنَ الْبِدَايَةِ حَتَّى النِّهَايَةِ.",
        "Victory! Well played from start to finish.",
    ),
    "loss": (
        "لَا بَأْسَ، لِنُرَاجِعْ أَخْطَاءَ الْمُبَارَاةِ وَلْنَعُدْ أَقْوَى فِي الْجَوْلَةِ الْقَادِمَةِ.",
        "Tough loss. Let us review the game and bounce back stronger.",
    ),
    "low_time": (
        "انْتَبِهْ، الْوَقْتُ يَنْفَدُ سَرِيعًا! ثِقْ بِحَدْسِكَ وَالْعَبْ بِسُرْعَةٍ.",
        "Low on time! Trust your instincts and play fast.",
    ),
    "rematch": (
        "قُبِلَ التَّحَدِّي! هَلْ أَنْتَ جَاهِزٌ لِجَوْلَةٍ ثَانِيَةٍ؟",
        "Rematch accepted! Ready for round two?",
    ),
    "chess960_start": (
        "شَطْرَنْجُ فِيشَرَ الْعَشْوَائِيُّ! فَكِّرْ بِحُرِّيَّةٍ وَأَطْلِقْ إِبْدَاعَكَ عَلَى الرُّقْعَةِ.",
        "Chess960! Fresh starting setup, rely on pure chess sense.",
    ),
    "puzzle_hint": (
        "تَلْمِيحٌ سَرِيعٌ: رَاقِبْ نَقَلَاتِ الْكِشِّ وَالْأَسْرِ وَالتَّهْدِيدِ الْمُبَاشِرِ.",
        "Quick hint: look closely at checks, captures, and threats.",
    ),
    "streak_5": (
        "خَمْسَةُ أَلْغَازٍ صَحِيحَةٍ عَلَى التَّوَالِي! أَدَاءٌ مُتَوَهِّجٌ.",
        "Five in a row! You are heating up!",
    ),
    "streak_10": (
        "عَشَرَةٌ عَلَى عَشَرَةٍ! حِسَابَاتُكَ الدَّقِيقَةُ لَا تُقْهَرُ.",
        "Ten in a row! Unstoppable calculation!",
    ),
    "lesson_start": (
        "لِنَبْدَأْ هَذَا الدَّرْسَ، وَرَكِّزْ مَعِي عَلَى الْفِكْرَةِ الْأَسَاسِيَّةِ.",
        "Let us dive into this lesson and master the core idea.",
    ),
    "daily_complete": (
        "أَحْسَنْتَ! أَتْمَمْتَ لُغْزَ الْيَوْمِ بِنَجَاحٍ، نَلْتَقِي غَدًا.",
        "Daily puzzle solved! See you tomorrow to keep your streak alive.",
    ),
    "placement_done": (
        "تَمَّ تَحْدِيدُ مُسْتَوَاكَ الْحَقِيقِيِّ، وَخُطَّةُ تَدْرِيبِكَ الْخَاصَّةُ جَاهِزَةٌ الْآنَ.",
        "Calibration complete! Your personalized training path is ready.",
    ),
    "review_great": (
        "مُرَاجَعَةٌ رَائِعَةٌ! نِسْبَةُ دِقَّتِكَ كَانَتْ عَالِيَةً جِدًّا فِي هَذِهِ الْمُبَارَاةِ.",
        "Strong review! Your accuracy was impressive in this game.",
    ),
    "review_improve": (
        "مُرَاجَعَةٌ مُفِيدَةٌ! أَعْدَدْنَا لَكَ بِطَاقَاتِ تَدْرِيبٍ عَلَى أَهَمِّ الْأَخْطَاءِ.",
        "Good review! Practice the key mistakes to sharpen your play.",
    ),
    "endgame_win": (
        "تَقْنِيَةُ نِهَايَاتٍ نَمُوذَجِيَّةٌ! أَنْهَيْتَ الدَّوْرَ بِاحْتِرَافِيَّةِ الْأَسَاتِذَةِ.",
        "Textbook endgame technique! Clean conversion.",
    ),
    "opening_mastered": (
        "تَهَانِينَا! لَقَدْ أَتْقَنْتَ هَذِهِ الِافْتِتَاحِيَّةَ عَنْ ظَهْرِ قَلْبٍ.",
        "Opening mastered! You know these lines cold.",
    ),
    "friend_challenge": (
        "لَدَيْكَ تَحَدٍّ مُبَاشِرٌ جَدِيدٌ يَنْتَظِرُكَ فِي الصَّالَةِ.",
        "Incoming direct challenge! Ready to accept?",
    ),
    "bot_intro": (
        "خَصْمُكَ جَاهِزٌ عَلَى الرُّقْعَةِ، رَكِّزْ وَابْحَثْ عَنْ نِقَاطِ ضَعْفِهِ.",
        "Your opponent is ready. Play solid and spot their tactics.",
    ),
    "good_defense": (
        "دِفَاعٌ صَلْبٌ وَذَكِيٌّ! صَدَدْتَ الْهُجُومَ بِبَرَاعَةٍ تَامَّةٍ.",
        "Great defensive resource! You held the position together.",
    ),
    "center_control": (
        "سَيْطَرَةٌ مُمْتَازَةٌ عَلَى مَرْكَزِ الرُّقْعَةِ تُعْطِيكَ حُرِّيَّةَ الْحَرَكَةِ.",
        "Strong control of the center squares!",
    ),
    "king_safety": (
        "تَأَكَّدْ مِنْ أَمَانِ مَلِكِكَ قَبْلَ أَنْ تَبْدَأَ الْهُجُومَ.",
        "Keep an eye on king safety before launching an attack.",
    ),
}


async def synth_one(text: str, voices: list[str], out_paths: list[Path], rate: str) -> None:
    last_err: Exception | None = None
    for voice in voices:
        for attempt in range(3):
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
                await asyncio.sleep(1.0 * (attempt + 1))
    raise RuntimeError(f"Failed all voices {voices}: {last_err}")


def write_manifests(dirs: list[Path]) -> None:
    payload = {
        "clips": [
            {
                "key": key,
                "ar_text": ar_text,
                "en_text": en_text,
                "ar_asset": f"voice/ar/{key}.mp3",
                "en_asset": f"voice/en/{key}.mp3",
            }
            for key, (ar_text, en_text) in CLIPS.items()
        ]
    }
    encoded = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    for d in dirs:
        d.mkdir(parents=True, exist_ok=True)
        (d / "manifest.json").write_text(encoded, encoding="utf-8")


async def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ar-only", action="store_true", help="Regenerate only Arabic clips")
    parser.add_argument("--keys", default="", help="Comma-separated subset of clip keys to regenerate")
    parser.add_argument("--manifest-only", action="store_true", help="Sync manifest.json files without synthesizing audio")
    args = parser.parse_args()

    root = Path(__file__).resolve().parents[2]
    dirs = [
        root / "chessmind" / "assets" / "audio" / "voice",
        root / "shared" / "audio" / "voice",
    ]
    write_manifests(dirs)
    if args.manifest_only:
        print(f"Synced manifest.json ({len(CLIPS)} clips) cleanly.")
        return 0

    selected = {k.strip() for k in args.keys.split(",") if k.strip()}
    items = [
        (k, ar, en)
        for k, (ar, en) in CLIPS.items()
        if not selected or k in selected
    ]
    if not items:
        raise ValueError(f"No matching keys in --keys={args.keys!r}")

    sem = asyncio.Semaphore(4)

    async def worker(key: str, ar_text: str, en_text: str) -> None:
        async with sem:
            await synth_one(
                ar_text,
                [AR_VOICE, *AR_FALLBACK_VOICES],
                [d / "ar" / f"{key}.mp3" for d in dirs],
                rate="-4%",
            )
            if not args.ar_only:
                await synth_one(
                    en_text,
                    [EN_VOICE, EN_FALLBACK_VOICE],
                    [d / "en" / f"{key}.mp3" for d in dirs],
                    rate="+0%",
                )

    tasks = [worker(k, ar, en) for k, ar, en in items]
    await asyncio.gather(*tasks)
    print(
        f"Generated {len(items)} AR clips"
        + ("" if args.ar_only else f" + {len(items)} EN clips")
        + " cleanly."
    )
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
