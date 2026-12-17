# ChessMind Audio Assets

Audio packs bundled under `chessmind/assets/audio/`:

- `sfx/`: 17 core board/learning 16-bit PCM WAV cues (`move`, `capture`, `castle`, `check`, `illegal`, `premove`, `low_time`, `game_start`, `game_win`, `game_loss`, `game_draw`, `correct`, `wrong`, `hint`, `lesson_done`, `rank_up`, `streak`) plus 10 synthesized Boss Battles cues (`boss_*.wav`).
- `voice/{ar,en}/` + `voice/manifest.json`: 60 bilingual coach voice cue clips per language (`ar-SA-HamedNeural` and `en-US-AndrewMultilingualNeural`).
- `review_voice/ar/` & `review_voice/ar_eg/`: 129 offline-rendered Arabic Fusha (`ar-SA-HamedNeural`) and Egyptian Arabic (`ar-EG-ShakirNeural`) voiced game review phrase clips played gaplessly via `ReviewVoicePlayer`. English review narration uses native Device/Web TTS.
