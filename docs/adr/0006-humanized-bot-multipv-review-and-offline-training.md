---
status: accepted
---

# Humanized Stockfish MultiPV Bot, MultiPV 2 Game Review, and Offline Deep Training

Package inspection of Lotus Chess 4.0.6 (`com.lotuschess.app.apk` + `config.arm64_v8a.apk`) verified that Lotus uses Stockfish + NNUE (`libmako_sf.so`) and compact native heuristics (`liblotus_ffi.so`) rather than Maia-2 or ONNX Runtime. ChessMind adopts an equivalent 0 MB-overhead architecture instead of bundling heavy ONNX runtimes:

- **Human-Like Bot**: Powered by Stockfish MultiPV (`Full` with Big NNUE, `Lite` with Light NNUE) combined with ChessMind's bundled 983,404-position Elo-banded `BinaryOpeningBook` (`U14`, `Mid`, `Hi`, `All`) and rating-scaled human move selection & time-pressure heuristics.
- **MultiPV 2 Game Review**: Upgrades `GameReviewService` to evaluate top-2 candidate lines (`Only Move` `!` detected via real centipawn gap over second-best move), ties `Your Theory` (`book`) to the user's actual repertoire with first-deviation detection, extracts `Game Highlights`, awards post-game badges (`Giant Slayer`, `Sprinter`, `Marathon`), and generalizes strongest/weakest opening win rates across local + analyzed games.
- **Live Play Clocks & Controls**: Adds real countdown clocks, quick time-control presets (`Bullet`, `Blitz`, `Rapid`, `Unlimited`), and Draw/Rematch actions in `Play`.
- **Offline Dynamic Opening Courses, Playout & Forgiving Streaks**: Synthesizes Top 30–100 practical training positions per line from `BinaryOpeningBook`, tracks 4-state move confidence (`New`, `Unsure`, `Mistake`, `Mastered`) synced with `Mistake Bucket` flashcards, integrates `Playout` steps inside `Foundations` and `Endgames` paths, exposes forgiving `Streak Score` (`+1 / -1` with yesterday recovery), and enables native PNG sharing + lightweight `CustomPainter` `Starburst` celebrations.

## Consequences

- Zero extra ML runtime binaries (`~35–40 MB` saved, preserving 16KB packaging simplicity and fast startup).
- Both `Full Edition` and `Lite Edition` receive full offline training, MultiPV review, and humanized bot capabilities.
