# ChessMind vs Lotus Chess 4.0.6: Openings and Puzzles Teardown

Date: 2026-12-10. Scope: (A) Openings training stack and (B) Puzzles. The repo was only read, never changed.
Evidence legend: **[V]** = checked in code or data. **[I]** = inferred from Lotus string tables or identifiers (we have no Lotus source code, so these describe likely behaviour, not proven logic).

Sources used:
- Lotus `lotus_en_flat.json` (UI strings)
- `lotus_libapp_strings.txt`, which holds the `package:chess_learning/...` file map and class/field identifiers
- `lotus_readable/databases/*`
- `re/base/assets/flutter_assets/assets/puzzles/*` (312 CSVs)
- ChessMind `lib/**`, `assets/data/**`, and `docs/QA_AUDIT_2026-12-10.md`

---

## 0. Executive summary

| Area | Lotus 4.0.6 | ChessMind today | Parity |
|---|---|---|---|
| Systems built from the user's games | Full pipeline: `logic/system/*` (SystemNode tree, weight propagation, line expansion, variations, resetting) plus an "overall analysis" funnel with strongest/weakest system and expected Elo gain | `buildFromUserGames`: clusters the first 6 plies, shows at most 4 lines, view only, never added to the repertoire | 25% |
| Crushing lines | A real content type: trap lines that win in 15 moves or fewer, with their own intro | The "Crushing" chip matches **every** line (fake filter) | 0% |
| Line learning (learn, then flash, then replay) | `learning/lines/*`, guided arrow, then unguided, then review difficult moves, then replay full line | No learn phase. The first contact with a new line is already a test | 10% |
| Flash deck / confidence / mastery | Per-**position** confidence. Time ladder 5m/30m/2h/8h/24h/3d/7d/1mo. 0–10 points per line. Mistake/Unsure/Done piles | Per-**line** SM-2 (whole line = 1 card). Plus a second, untimed 0–10 point system for mistake cards | 35% |
| Opening ranks / rank test / progression | Ranks earned per opening by learning the Top-N positions. Overall rank rises when 1 White + 2 Black openings reach it. Rank test reviews up to 50 positions | Rank = `min(linesWhite≥60%, linesBlack/2)`, reachable after one review per line. Rank test = the same 10 hard-coded positions, repeatable for +60 XP each time | 20% |
| Line book / explanations / feedback | `LineBook*` (arrows, circles, eval, "the plan", voiced, both-ways), plus good/bad explanation feedback | Template "idea/trap" text for about 3,000 ECO lines. `line_notes` are stored and synced, but **no UI** writes them | 10% |
| Move feedback (book/saved/recommended/engine) | 10 messages (online vs training, good/ok/bad, recommend vs saved), plus "switch line" (`ChangeMoveCourse`) | Binary right/wrong. Every wrong move is logged as a mistake with a fixed 150 cp loss | 10% |
| Deviations | "You deviated from what you learned" in game review, feeding back into training | First repertoire deviation is detected in review, but the lookup is not side-aware (it can flag the user against their *opponent's* book moves) | 40% |
| Session selection / summary | NEW vs TRAINED counts, rehearse vs discover choice, mastery delta summary | Queue = all due lines, no cap on new lines, no summary | 15% |
| Opening DB / names / translations | 49 MB positions DB, about 2,981 FEN→name entries, 16 translation files, name normalisation | 983k-position book, CC0 ECO TSV, Arabic names **copied verbatim from Lotus** | 70% (but IP-tainted) |
| Win rate per system | Per `{opening} as {side}`, best/worst, "last N" | Keyed by the PGN `[Opening]` header only, side-agnostic; local/AI games are skipped | 30% |
| Puzzles: 24 types × 13 bands | 24 motif-specific types, about 58 puzzles per type×band (18k local, "100k+" advertised) | 181,309 CC0 puzzles, 24 chips but a different taxonomy (missing intermezzo, capturingDefender, 6 endgame subtypes, exposedKing, advancedPawn) | 70% |
| Puzzle rating / level search | `PuzzleLevelSearch`, `EloBucket`, `puzzleEloThreshold`, sync base | Fixed-K Elo (K=28), ±300 window, no provisional phase, several exploits | 45% |
| Retry setting / show solution | Yes / yes | Yes / yes (rating counted once per session) | 85% |
| Snippets (motif teaching cards) | `PuzzleSnippetBoard`, `SnippetContent` | Hint text only. The motif title is shown *before* solving (spoiler) | 20% |
| Daily puzzles | Daily set, with group perk "2x more free daily puzzles" | 1/day (server → Lichess → offline deterministic). Completion not saved locally | 50% |
| Sharing | Puzzle/game/link share, deep link toasts | **None** (no `share_plus`, no `/puzzle/:id` route) | 0% |

**Headline risks:**
1. `assets/data/arabic_openings.json.gz` carries `"source":"lotus_chess_4.0.6"` and **1767/1767 entries are identical to Lotus `ar.json`** [V]. This violates the "never copy" rule.
2. Every opening progression metric (rank, mastery, rarity, "crushing") can be gamed or is fake [V]. That destroys credibility for a "Pro" product.

---

## 1. IP and provenance blockers (do first)

| # | Finding | Evidence | Severity |
|---|---|---|---|
| IP-1 | Arabic opening-name dictionary copied from Lotus | `zcat assets/data/arabic_openings.json.gz` gives `{"count":1767,"source":"lotus_chess_4.0.6",...}`. A key/value diff against `lotus_readable/databases/opening_name_translations/ar.json` gives **1767 identical of 1767**. Loaded at `lib/data/eco_database_loader.dart:13,529-534` | **Critical** |
| IP-2 | Rarity tier names mirror Lotus ("Blooming", "Prismatic" vs "Blooming Lotus", "Prismatic Lotus") | `lib/features/profile/player_rarity.dart:~120-135` | Low (branding) |
| IP-3 | Comments and labels saying "official Lotus", `LotusElevatedCard`, `LotusSection` | `openings_screen.dart:957,1065`; widget names across the app | Low (internal, but leaks into code reviews and store reviewers) |

Fallback path that already exists: `translateOpeningNameToArabic()` plus `_kFamilyTranslations` and a keyword map (`eco_database_loader.dart:15-290`) is ChessMind's own work. It can regenerate all 1,767 names, and a human Arabic chess editor can review the output. Not copied: puzzles (Lichess CC0 dump format with ids like `00008`) [V], and the ECO TSV (lichess `chess-openings`, CC0) [V].

---

## A. OPENINGS

### A1. "Systems" built from the user's own games (`system_line_generator`, `system_variations`, `positions`)

**(1) How Lotus does it**
- Files [V]: `logic/system/system.dart`, `system_line_generator.dart`, `system_variations.dart`, `positions.dart`, `position_events.dart`, `system_initialization/system_initilization.dart`, `views/system_selection.dart`, `system_course*.dart`, `widgets/system_card*.dart`, `played_openings.dart`.
- Identifiers [V] and what they suggest [I]:
  - `SystemNode`, `SystemNodeChild`: a move tree per system.
  - `SystemNodeWieghtPropagation|propagateWeight`: probability mass flows down the tree.
  - `SystemNodeExpansion|expandOnce/movesToExpand/userMoveToExpand`.
  - `SystemExpansion|extractLines/generateNewLine/lineSteps/nextLineMove/sortedUserNodes/replaceByPotentialPermuation`: transposition and move-order handling.
  - `SystemResetting|resetCourse/resetCurrentTree/sharedPositions`: positions shared between systems survive a reset.
  - `SystemHash`, `SystemType`, `SystemWinRateLine`, `SystemStatisticForOverallAnalysis`, `systemsWithStats`.
  - `Maia*` (`maia_1_1900`, `maia_3_600`, `goodMaiaMoves`, `randomMaiaMove`): human-likelihood move models choose which opponent replies to prepare for and which "human-friendly" moves to recommend.
  - `stockfishLines`, `engineMove`: soundness check.
- Strings [V]:
  - "Lotus analyzes your games, finds weaknesses and builds an opening course just for you."
  - "Engine theory is built for perfect play… Lotus chose the lines that win against real opponents."
  - `overall_analysis_*`: number of games per opening, then win rates, then strongest and weakest system, then a recommended focus, then "Expected Elo Gain in the next 90 days".
  - `system_opening_with_side` = "{opening} as {side}".
  - `system_course_reset_confirmation`, `opening_no_course_yet`.
- Inferred flow [I]:
  1. Import the account's games.
  2. Group them by (opening family, side).
  3. Build a weighted tree from the user's games plus the DB.
  4. Where the user plays, keep the user's move unless it is a mistake. If it is a mistake, recommend a fix (see move feedback, A7).
  5. Where the opponent plays, branch by human probability (Maia/DB) and drop branches below a threshold.
  6. Extract lines ordered by probability ("Top N positions").
  7. Variations are swappable.

**(2) ChessMind now [V]**
- `lib/features/openings/dynamic_opening_course_service.dart:354-560` `buildFromUserGames`:
  - takes the latest 40 games and clusters them on the **exact first 6 plies** (`:427`);
  - extends to 10 plies with the most popular book move (`:494`);
  - returns at most 12 lines.
- `train_home_screen.dart:1146-1178,1358`: the lines are not persisted, only **4 are shown**, and tapping one only opens the explorer. They never enter the repertoire or the flash deck.
- `DynamicOpeningCourseGenerator.generate` (`:56-275`): a weight-first frontier over the opening book.
  - The player's move is chosen by `popularity*0.72 + winRate*0.28` (`:277-300`). There is no engine check.
  - The opponent branches on the top 3–4 replies.
  - It is seeded from the explorer position, **not** from the user's games (`openings_screen.dart:2147`).

**(3) Gaps / defects**
- **High**: the personal lines copy the user's own moves including their mistakes. No eval check, no "recommended fix".
- **High**: side detection assumes White for AI/local games when no handle matches (`:397`). A user who played Black against the AI gets their Black games filed as White systems.
- **Med**: clustering on exact move order. Transpositions (1.d4 Nf6 2.c4 e6 vs 1.c4 e6 2.d4 Nf6) split into separate systems. There is no FEN-keyed tree.
- **Med**: personal lines are ephemeral (recomputed per widget state) and capped at 4 shown. No "system" entity, no reset, no variations UI.
- **Med**: the generator can recommend popular-but-unsound moves, because it does not use `position_eval_cache` or the engine.
- **Low**: no "overall analysis" funnel (strongest/weakest system, focus recommendation).

**(4) Pro improvements beyond Lotus**
- **Repertoire graph keyed by `fen4`**, not by move strings. Transpositions merge automatically, and a single position card serves many lines.
- **Error-corrected user systems**: keep the user's move if its engine eval loss is under 40 cp. Otherwise propose the best *human-practical* alternative, chosen from the book move with the best expected score in the user's rating band among moves within 30 cp of best. Show both, with "why" text.
- **Coverage meter**: "this system covers 83% of what 1400–1600 opponents play against you by move 10". Computed from band probabilities.
- **Honest expected-gain estimate**: Elo delta ≈ Σ(systems) frequency × (target score − current score) × 400 / ln10-style conversion. Show a confidence band; never a single fake number.
- Offline-first: the whole pipeline runs on-device from the existing book (`BinaryOpeningBook`, 983k positions) plus the local engine.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A1-a | New `lib/features/openings/systems/system_tree.dart`: `SystemNode{fen4, sideToMove, moves{uci→child, weight, userCount, bookCount, evalCp}}`, built from `SavedGame` plus the book; weight propagation; transposition merge | new file + `dynamic_opening_course_service.dart` | L | P1 | Unit test: the two transposed QGD move orders produce 1 node; weights at each depth sum to ≈1 |
| A1-b | `SystemLineExtractor`: Top-N lines by cumulative probability, with `minProb` cutoff (default 3%) and max depth 16 plies | new | M | P1 | Deterministic output for a fixed game set; no duplicate lines; every line ends on the user's move |
| A1-c | Engine/eval guard on user moves (local engine depth 14 or cached eval), with an alternative suggestion | `core/engine`, `position_eval_cache` | M | P1 | A user move losing over 80 cp is never kept silently; it is flagged with recommended and played moves |
| A1-d | Persist `OpeningSystem{id=hash(side,rootFen4), name, side, lines, stats}` in storage and sync; "Reset system" keeps shared positions | `app_storage*.dart`, `server/app/sync_merge.py` | M | P1 | Survives restart and sync; a reset of system X keeps the progress of positions also in system Y |
| A1-e | Fix side detection: use the `SavedGame` player colour (add the field if missing) and never default to White | `app_storage_models.dart:17-26`, `dynamic_opening_course_service.dart:388-400` | S | P0 | A Black game against the AI is classified as Black |
| A1-f | "Overall analysis" onboarding screen: games per system, win rate, best/worst, focus, expected gain with confidence band | new `features/openings/overall_analysis_screen.dart` | M | P2 | Renders with 0, 1 and 50+ games; RTL screenshot test |

---

### A2. Crushing lines

**(1) Lotus.**
- Strings [V]: "Lotus teaches you to exploit common traps and win games in under 15 moves", "{count} crushing lines" on the system card, "Play it right, and you'll end up with a completely winning position… making your opponent resign after just a few moves", and the paywall line "Crush your opponents in the first 15 moves."
- Identifiers [V]: `crushingItems`, `crushingContent`, `isInCrushing`, `forCrushing`, `markCrushingIntroSeen`, `assets/icons/intro_card_crushing_line.svg`.
- [I]: crushing lines are a separate item kind (`CourseItemKind`) attached to a system. Each is a line where a common (high-probability) opponent reply is a blunder and the user's continuation reaches a winning eval (likely ≥ +3) by move 15.

**(2) ChessMind [V].** `openings_screen.dart:1094-1106` adds a "Crushing" chip. The filter at `:1171-1176` is `keyTrap(isAr).trim().isNotEmpty || movesUci.length <= 10`. `keyTrap` is a non-empty template for **every** ECO, custom and dynamic line (`eco_database_loader.dart:612-613`, `openings_controller.dart:636`, `dynamic_opening_course_service.dart:~259`), so the filter returns all lines.

**(3) Gaps.** **High**: fake feature (the UI promises traps it does not have). No trap data and no trap detector.

**(4) Pro.**
- A **trap miner** over the existing book and local engine. For each position in a user system where the opponent is to move, take replies with play-share ≥ 8% in the user's band and eval swing ≥ 200 cp in the user's favour. Then search the user's best continuation to depth 16, confirming ≥ +300 cp or mate within move 15.
- Label each trap with **how often it actually happens**, for example "Black falls for this in 11% of 1200–1600 games". Lotus does not show this.
- Bilingual auto-explanation from motif detection (fork/pin/discovered attack), reusing the puzzle theme copy.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A2-a | Remove the fake filter now (hide the chip until A2-b ships) | `openings_screen.dart:1094-1106,1171-1177` | S | P0 | Chip gone or shows only real crushing items |
| A2-b | `crushing_line_miner.dart` (offline, isolate) plus an `isCrushing`, `trapFrequency` and `evalAfter` field on lines | new `features/openings/crushing_line_miner.dart`, `openings_data.dart` model | L | P1 | On a 50-system fixture, every mined line has a ≥200 cp opponent error and ≥ +300 cp at its end, verified by engine; nothing past ply 30 |
| A2-c | Crushing intro card plus a "{n} crushing lines" badge on system cards, written in original copy | `openings_screen_widgets.dart` | S | P2 | AR/EN strings authored in-house; shown once (seen flag) |

---

### A3. Line learning flow and learned lines (`learning/lines/*`, `openings_flow.dart`, `step_scheduler.dart`)

**(1) Lotus.**
- Strings [V]:
  - `learning_feedback_play_indicated_move` ("Play the move indicated by the green arrow")
  - `learning_feedback_play_without_guidance`
  - `learning_feedback_review_difficult_moves`
  - `learning_feedback_replay_full_line` ("Repetition is key!")
  - "A last time!"
  - `learning_feedback_flashcard_mode_intro` ("After each new line, you'll enter flashcard mode")
  - `learning_feedback_move_not_in_database`
  - `learning_feedback_changed_line_structure`
- Identifiers [V]: `LearnedLines`, `hasLearnedLine`, `learnedPositions`, `doneCorrectingMoves`, `StepScheduler`, `RepetitionStep`, `RepetitionChoiceStep`.
- Inferred state machine [I]:
  1. DEMO: the arrow shows each move, the user plays it.
  2. RECALL: no arrow. Errors are recorded.
  3. CORRECT: re-drill only the missed positions.
  4. REPLAY: the full line once more ("A last time!").
  5. The line is marked learned. Its positions enter the flash deck at confidence level 1.

**(2) ChessMind [V].** None of this exists. `openings_controller.dart:763-788` `startFlashSession` drops every repertoire line, including never-seen ones, straight into recall. The only support is the hint button (circle, then arrow; `:827-841`). The flash prompt says "Play the move you learned" (`openings_screen.dart:1540-1543`) even for lines the user never learned.

**(3) Gaps.** **High** (pedagogy): testing before teaching. A new user who generates 30 lines gets 30 "due" cards (`OpeningsState.allDueCards`, `:241-247`, treats `card == null` as due) and fails most of them, which also seeds dozens of fake "mistake cards" (`:905-930`).

**(4) Pro.**
- Learn flow with **chunking**: teach 3–4 plies, recall, extend. This follows established spaced/chunked learning research.
- Voice narration of the plan in Fusha Arabic, reusing the existing voice-pack infrastructure.
- An "Explain this move" tap on each step (see A6).
- Adaptive skip: if the user already knows the positions from another line (shared `fen4`), skip the DEMO step.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A3-a | `LineLearningController` state machine DEMO→RECALL→CORRECT→REPLAY→LEARNED with per-step feedback copy (original AR/EN) | new `features/openings/learning/line_learning_controller.dart` + screen | L | P1 | Widget test drives a 10-ply line through all phases; a never-learned line never appears in flash |
| A3-b | Flash eligibility = learned positions only; new lines go to a "Discover" queue | `openings_controller.dart:241-247,763-788` | S | P1 | `dueCount` excludes unlearned lines |
| A3-c | Stop creating mistake cards from flash recall failures on unlearned lines, and use the real eval loss instead of the fixed `centipawnLoss: 150` | `openings_controller.dart:905-930` | S | P1 | A card's `centipawnLoss` comes from eval or is 0 for "different but fine" moves |

---

### A4. Flash deck, flash screen, confidence, mastery points, mastery explanation

**(1) Lotus.**
- Files [V]: `learning/flash_deck.dart`, `learning/flash/{flash_controller,flash_screen,flash_board_page,flash_sources,flash_voice_cue,learning_flash_positions}.dart`, `logic/exercise/confidence.dart`, `session_item_selection.dart`, `course_items.dart`.
- Identifiers [V]: `FlashDeck`, `FlashDeckRules`, `FlashPile`, `FlashVerdict`, `FlashJudgement`, `FlashOutcome`, `FlashBookMove`, `FlashLineBook`, `FlashSource`, `PositionConfidence|computeConfidence/canIncreaseConfidence/isCorrectEvent/mistakeScore`, `RepetitionConfidenceLevel`, `fiveMinutesConfidence`, `oneMonthConfidence`, `PositionEvent.now`, `linesWithIncreasableConfidence`, `ConfidenceRing`, `MasteryInfo`, `MasteryTaskCard`, `get_n_mastery_points`.
- Rules from strings [V]:
  - Spaced repetition "focus[es] on the positions you struggle with most".
  - Piles Mistake → Unsure → Done ("Get it right next time, and it'll move to Done").
  - Mastery is "how confident you are in a given line… max 10 points".
  - "recall correctly after 5 minutes → {points}; after 30 minutes → 4 points; then 2h, 8h, 24h, 3d, 7d; after 1 month… full 10 points".
  - The red/orange part of the bar shows lines whose mastery can still increase.
- [I]: confidence is computed **from a timestamped event log per position** (`PositionEvents`). A correct answer raises confidence only if enough time has passed since the last correct event (`canIncreaseConfidence`). Line mastery is derived from its positions' confidence (probably the minimum or a weighted mean).

**(2) ChessMind [V]**
- Openings: `FlashCardProgress` per **line** with SM-2 (`openings_controller.dart:23-145`).
  - `masteryPct = accuracy*0.65 + min(reps,5)/5*0.35` (`:42-47`). One clean review gives 72%.
  - 4-state classifier `classifyOpeningConfidence` (`dynamic_opening_course_service.dart:13-46`).
  - Per-session grade-once guard (`:754-761,1033-1039`); the H11 fix is present.
- Mistake cards: a separate 0–10 point system with **no time gating**. 2→4→5→6 points ("mastered") in four answers within a minute (`mistake_flashcards_service.dart:81-133`). Audit M13 is still open.
- `flash_positions_screen.dart`: an unrelated 8-card tactical blitz.

**(3) Gaps**
- **High**: the line is the atomic unit. A 12-ply line with one hard move is graded as a whole. The user re-plays 5 known moves to drill 1 unknown move, and shared positions across lines get double-scheduled.
- **High**: mastery is not time-based, so "mastery" can be farmed in a single sitting (also feeds ranks and rarity, A5).
- **Med**: three independent SRS models (SM-2 lines, mistake points, flash blitz) give inconsistent numbers on Profile vs Openings vs Train.
- **Med**: SM-2's first interval is 1 day. There are no intra-day learning steps, which Lotus has (5m/30m/2h/8h).
- **Low**: `isDue` uses exact timestamps rather than the start of the local day (audit Low), so a card can become due mid-session.
- **Low**: `_sm2ReviewedThisSession` lives on the Notifier. A provider rebuild clears it.

**(4) Pro.**
- **One unified `PositionCard` SRS**, keyed by `(fen4, side, expectedMove)`, used by openings, game mistakes and puzzle fails.
- Scheduler: **FSRS** (open-source algorithm) with learning steps of 5m, 30m, 2h, 8h. Show a "memory strength" ring per position and per line (minimum over positions).
- **Mastery points 0–10 per line from retrievability/stability**. Define our own mapping, for example points = 10 × clamp(log(stability_days+1)/log(31)). The explanation card should say "we wait until you remember it a month later". Same concept as Lotus, but an original formula and wording.
- A "**leech**" detector: after 4 or more lapses, auto-open the line book explanation and offer to switch to an easier move (A7).
- Offline, deterministic, with event-log sync (append-only `PositionEvent`s merge cleanly on the server; `sync_merge.py` already merges lists).

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A4-a | `lib/core/srs/position_card.dart` + `fsrs_scheduler.dart` (append-only events, learning steps, due computed at local day boundaries for ≥1d intervals) | new | L | P0 | Property tests: no stability increase if a correct recall comes before the due time; 4 correct answers within 1 minute give mastery ≤ 2/10 |
| A4-b | Migrate SM-2 line cards and mistake cards into position cards (one-time, idempotent; keep old keys read-only for one release) | `openings_controller.dart:407-420`, `mistake_flashcards_service.dart`, `app_storage.dart:879,1604-1642` | M | P0 | Migration test from a fixture `prefs` JSON; no lost reviews; sync round-trip passes |
| A4-c | Flash screen v2: drill only due positions (start the line at the earliest due position; auto-play the line moves before it); Mistake/Unsure/Done piles derived from FSRS state | `openings_screen.dart:1410-1760`, controller | M | P1 | A line with 1 due position of 6 starts at that position |
| A4-d | Mastery explanation sheet plus line mastery bar (min over positions), with original copy | `openings_screen_widgets.dart` | S | P1 | Values match the scheduler; RTL screenshot |

---

### A5. Opening ranks (Novice→Legend), rank tests, rank progression, rarity

**(1) Lotus.**
- Ranks [V]: `achievement_{beginner,novice,apprentice,adept,graduate,expert,master,grandmaster,legend}`, so 9 ranks.
- Strings [V]:
  - "Learn the top {count} positions" and "You learned the Top {count} positions of the {opening}!"
  - "By learning the Top {count} positions you earned the rank of {achievement}"
  - `rank_progression_info`: "Your openings rank goes up once one White and two Black openings reach the next rank."
  - `learning_feedback_rank_test_intro`: "the rank test: a focused review of up to 50 positions".
- Identifiers [V]: `AchievementTask(Type)`, `AchievementTransition`, `rankFor`, `rankFloor`, `positionsForSide`, `systemsOfAchievement`, `nextAchievement`, plus icons `assets/icons/achievements/{rank}_{active|inactive}[_in_course].svg`.
- Rarity [V]: Base → Bronze → Silver → Gold → Blooming → Prismatic → Rainbow, with goals "Play {count} games", "Get {count} streak days", "Improve by {count} Elo since joining".
- [I]: each system has a rank equal to the highest tier whose Top-N position count is learned. Positions are probably weighted by probability. The rank test is a gate: to claim rank k, pass a review of up to 50 positions from that tier.

**(2) ChessMind [V]**
- **Two conflicting rank ladders.**
  - `profile/ranks_and_badges.dart:28-118`: XP-based, 10 ranks, order "…Apprentice, **Graduate**(900), **Adept**(1400)…".
  - `openings_screen.dart:976-999`: a hard-coded copy with "…Apprentice, **Adept**, **Graduate**…" and different Arabic labels.
- Opening rank = `min(masteredWhiteLines, masteredBlackLines ~/ 2)` where "mastered" = `masteryPct ≥ 60` (`openings_screen.dart:958-975`). One clean review of 9 White and 18 Black lines gives **Legend** in an hour.
- Rank test: `board_vision_and_rank_screen.dart:341-372` uses the **first 10 lines of `kOpeningLines`** (static, not the user's repertoire) and the last user move of each. Passing at 70% calls `recordRankTestPassed()` for **+60 XP each time, unlimited** (`app_storage.dart:566-581`). That is an XP farm feeding the XP rank and leaderboards.
- Rarity: `player_rarity.dart` has 6 tiers (no Rainbow). The mastery input is `masteryPointsTotal = repertoireLinesCount*2 + ...` (`app_storage_models.dart:450-455`), so **generating 100 dynamic lines = +200 mastery**. Lotus uses Elo improvement since joining instead.

**(3) Gaps.**
- **High**: progression integrity (farming plus fake mastery).
- **Med**: inconsistent ladders and Arabic labels.
- **Med**: the rank test is not personalised and has no gate semantics.
- **Low**: no per-system rank badges, no rank-up interstitial.

**(4) Pro.**
- Ranks per **system**, from mastery of Top-N positions weighted by encounter probability. "Top 10/20/40/70/100/150/200/300/400" are example thresholds to tune.
- Overall opening rank rule (same as Lotus, a reasonable product rule): min over your best White system and the 2nd-best Black system. Show *exactly* which positions block the next rank ("12 positions to Expert").
- Rank test = 30–50 positions sampled from the target tier, weighted to weak positions. Pass at ≥ 85%. XP is awarded **once per rank**. Cooldown of 24h after a fail.
- Rarity goal "Elo improvement since joining" uses the max of puzzle, placement and online rating deltas. Rename the tiers with original names (for example Arabic-inspired "Sand, Bronze, Silver, Gold, Emerald, Sapphire, Royal").
- Server-side validation: the rank is recomputed from synced position events (prevents leaderboard spoofing; see audit S6).

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A5-a | Single source of truth `opening_rank_service.dart`: per-system rank from position mastery; overall = f(1W, 2B). Delete the inline ladder | new + `openings_screen.dart:957-1063`, `ranks_and_badges.dart` | M | P0 | No hard-coded rank list remains in `openings_screen.dart`; 1 review/line ≠ rank-up (test) |
| A5-b | Rank test v2: personalised deck (≤ 50 positions of the target tier), pass ≥ 85%, XP once per rank, 24h fail cooldown | `board_vision_and_rank_screen.dart:320-600`, `app_storage.dart:566-581` | M | P0 | Repeating a passed test grants 0 XP (test); the deck contains only the user's positions |
| A5-c | Rarity: replace `repertoireLinesCount*2` with mastered positions plus "Elo gained since joining"; add a 7th tier; original names | `app_storage_models.dart:450-462`, `player_rarity.dart` | S | P0 | Generating lines does not change rarity (test) |
| A5-d | Rank-up interstitial and original rank emblems (`RankShieldEmblem` already exists, so no Lotus SVGs) | `ranks_and_badges.dart:122-255` | S | P2 | Shown once per rank; AR/EN |

---

### A6. Line book notes and explanation feedback

**(1) Lotus.**
- Files [V]: `learning/lines/{line_book_note,line_book_sheet,line_explanation,line_notes_store,explanation_feedback}.dart`, `content/line_note_content.dart`.
- Identifiers [V]: `LineBookArrowSteps`, `LineBookRingSteps`, `LineBookBothWays`, `LineBookEvaluation`, `LineBookHint(Bubble)`, `LineBookVoiced`, `LineNotesIndex/Course/Line/Entry/Move` (JSON, with `fromJson`), `LineNoteArrow`, `LineNoteCircle`.
- Strings [V]: "Explanations", "Tap here to get this line explained", "The plan", "Prefer another move? Play it on the board to switch lines", plus good/bad explanation, "What was wrong with it?", Send.
- [I]: a downloadable JSON index of curated per-move notes with arrows, circles and voice. The user rates each explanation; feedback goes to the server.

**(2) ChessMind [V].**
- Per line, there is only `ideaAr/En` plus `keyTrapAr/En`, which are template strings for the ~3,000 ECO lines (`eco_database_loader.dart:610-613`). Real text exists only for the 80 curated `kOpeningLines`.
- `line_notes` storage, sync and backup exist (`app_storage.dart:57,999-1010,1152,1679,1996,2197`), but **no screen reads or writes them** (dead feature).
- No explanation feedback.

**(3) Gaps.**
- **Med**: no per-move explanations.
- **Low**: dead `line_notes` code.

**(4) Pro.**
- **Generated, then curated, bilingual explanations per position.** Templates are driven by engine PV, pawn-structure classification (IQP, Carlsbad, Maroczy…), piece activity and a threats diff. They render arrows and circles on the board.
- Fusha Arabic voice via the existing TTS pack.
- User **personal notes** per position (uses the existing synced store).
- Thumbs up/down plus a reason. This creates a quality queue for the editor team; works offline and syncs later.
- "Both ways" view: why the opponent's alternatives are worse.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A6-a | `LineBookSheet` with per-position note (text, arrows, circles, eval) + "The plan" header | new `features/openings/line_book/*` | M | P1 | Opens from the learn and flash screens; RTL layout correct |
| A6-b | Explanation generator (engine PV + structure templates, AR/EN) with cache in `position_eval_cache` | new + `core/engine` | L | P2 | ≥ 90% of positions in the top-20 systems get a non-template note |
| A6-c | Personal notes UI wired to the existing `_kLineNotes` store | `app_storage.dart` (add setter), line book UI | S | P1 | A note survives sync to a second device |
| A6-d | Explanation feedback (thumbs + reason) → server endpoint `/v1/feedback/explanation` | client + `server/app/main.py` | S | P2 | Stored with explanation id and version; rate-limited |

---

### A7. Move feedback (book / saved / recommended / engine move) and change-move course

**(1) Lotus.**
- Strings [V], 10 templates:
  - online vs training;
  - good / ok ("slight mistake") / bad;
  - "We recommend X" vs "You saved X";
  - for example "You recently played {played}, which is a mistake. {recommended} is much better", and "{played} is a good move… do you want to switch?".
- Identifiers [V]: `ChangeMoveCourse` (`logic/exercise/change_move_course.dart`), `canChangeUserMove`, `changeBookMove`, `goodOrSavedBookMove`, `setUserMove`, `migrateOldUserMoves`, `FlashBookMove`, `recommendedMove`, `engineMove`, `lotusEngineMove`.
- [I]: when the user plays a move that differs from the line during training, Lotus classifies it as {good, ok, bad} with the engine. If it is good or ok, it offers to *switch the course to that move* and regenerates the dependent lines ("Changing the move will automatically update and tailor the lines").

**(2) ChessMind [V].**
- Flash is binary (`openings_controller.dart:894-937`). A strong alternative is "wrong".
- A "preferred move" per `fen4` exists (`setPreferredMove` `:679-695`, explorer long-press `openings_screen.dart:551`). It only affects *future* course generation; it does not re-tailor existing lines.

**(3) Gaps.**
- **Med**: punishing good alternatives harms trust. No classification and no switch flow.

**(4) Pro.**
- Classify with the engine: Δeval ≤ 30 cp = good, ≤ 90 cp = inaccuracy, otherwise mistake. Combine with book popularity in the user's band.
- Show "book / saved / recommended / engine-best" badges on the board.
- **One-tap switch** that rewrites every line through that `fen4`, with a diff preview ("3 lines change, 2 positions lose progress").

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A7-a | `MoveJudge` service (eval delta + book share + saved/preferred) returning `{good, ok, bad, notInBook}` | new `features/openings/move_judge.dart` | M | P1 | Fixture positions classify as expected; ≤ 150 ms with cached eval |
| A7-b | Flash/learn feedback UI with original AR/EN copy for the 4 classes; "good" ≠ failure for SRS (graded as "Hard", not "Again") | `openings_controller.dart:899-937`, flash UI | S | P1 | Playing a book-equal alternative does not create a mistake card |
| A7-c | `switchLineMove(fen4, uci)`: re-tailor the system lines, migrate overlapping position progress, show a diff dialog | controller + system tree | M | P2 | Lines downstream of `fen4` regenerate; progress of unchanged positions is kept |

---

### A8. Deviations ("You deviated from what you learned")

**(1) Lotus** [V]: `deviated_from_learned_single/multiline`, `deviatedFromLearned`, and `opening_lookback.dart` under profile stats. [I]: after each imported or online game, the first user move that differs from their learned system is shown in review and fed into training.

**(2) ChessMind [V].**
- `game_review_service.dart:425-444` `buildRepertoireLookup` maps **every** position of every repertoire line, including the opponent's moves and both colours' lines.
- `:664-680` flags the first ply where `repMap` exists and the played move is not in it, **regardless of whose move it was**.
- Result: when the opponent leaves the user's prepared line, or when the user's White position also appears as an opponent node in a Black line, the review reports a "theory deviation" by the user [I, from code reading; needs a test to confirm].

**(3) Gaps.**
- **Med**: false deviation reports.
- **Med**: deviations are not fed back into the flash deck.

**(4) Pro.**
- Distinguish **"you deviated"** (prioritise that position, +importance) from **"opponent deviated"** (prompt: "add this reply to your system?").
- Weekly "Prep accuracy %" across games.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A8-a | Side-aware lookup: include only nodes where `line.side == pos.turn`; compare only plies of the user's colour | `game_review_service.dart:425-444,664-680,834` | S | P1 | Unit test: an opponent leaving the book is not reported as a user deviation |
| A8-b | Push user deviations into SRS as priority position cards; opponent novelties produce an "extend system?" CTA | review + srs | M | P1 | Card due immediately; CTA adds a branch |

---

### A9. Session selection and session summaries

**(1) Lotus.**
- Strings [V]: `session_new_positions` NEW, `session_positions_trained` TRAINED, "Continue or switch to discovery?", "There is nothing more you can rehearse for now", rehearse vs discover choices with footnotes, `session_summary_mastery_increased_*`, "worked on your mastery in {count} lines".
- Identifiers [V]: `SessionItemSelection`, `SessionItem`, `SessionStartChoice`, `SessionTrainingType`, `SessionSummaryStep/TaskType`.
- [I]: each session mixes due reviews with a capped number of new positions. When reviews run out, Lotus offers discovery.

**(2) ChessMind [V].** `startFlashSession` queues all due lines in repertoire order (`openings_controller.dart:763-788`), with no cap, no interleaving and no summary. The session end silently returns to idle (`:852-868`).

**(3) Gaps.** **Med**: overwhelming queues (30–100 cards after generation) and no closure or feedback loop.

**(4) Pro.**
- Session budget by **time** ("5 / 10 / 15 min") instead of card count. The selector orders by overdue × importance (encounter probability) × lapse count.
- New-position cap (for example 8 per session) and interleaving across systems.
- Summary shows new/trained counts, mastery delta, positions promoted, streak, and next due time (feeds a notification).

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A9-a | `session_item_selector.dart` (time budget, new cap, priority score) | new | M | P1 | A 10-minute session never contains more than 8 new positions; deterministic with a seeded RNG |
| A9-b | Session summary sheet (NEW/TRAINED, mastery Δ, next due) reusing `session_summary_dialog.dart` | `openings_screen.dart`, `core/widgets/session_summary_dialog.dart` | S | P1 | Shown at session end; numbers match SRS events |

---

### A10. Opening database, names, translations, search

**(1) Lotus.**
- Data [V]: `assets/databases/database.bin` (49 MB, binary); `opening_names.txt` (2,981 `FEN;Name` rows, matched by position so transpositions resolve); `opening_moves.txt` (86 family → moves rows); 16 translation JSONs.
- Code [V]: `logic/database/{database,opening_names,opening_name_display,opening_name_normalization}.dart`, `views/opening_search.dart`, plus the string "This position is not in our opening database".

**(2) ChessMind [V]**
- CC0 ECO TSV with about 3,400 lines and moves. Line IDs are `cc0_${eco}_$index`, where index = row number after de-duplication (`eco_database_loader.dart:602`).
- `BinaryOpeningBook` (983k positions, Elo-banded) plus `opening_stats_cc0` plus shards, and an optional Lichess explorer (`lichess_explorer_service.dart:95-119`).
- Arabic names: the copied Lotus dictionary first, then the in-house translator (`:529-567`).
- Search: lowercase `contains` on ECO/EN/AR (`:500-527`), with no Arabic normalisation.
- Detection: castling-encoding tolerant (N6 fix).

**(3) Gaps**
- **Critical**: IP-1.
- **High**: row-index IDs. Any TSV update reorders the IDs and silently re-maps users' repertoires and SM-2 progress, both locally and through sync.
- **Med**: Arabic search fails on alef/hamza (أ/إ/آ/ا), taa marbuta (ة/ه), alif maqsura (ى/ي), tashkeel, and Latin/Arabic transliteration ("najdorf" vs "نايدورف").
- **Low**: name detection is by move list, not by position, so transposed orders get no name. The `_inferSide` heuristic from the name is fragile.

**(4) Pro.**
- Position-keyed naming: build an in-house `fen4 → name` index from the CC0 ECO TSV by replaying moves.
- Fuzzy bilingual search with Arabic normalisation and transliteration aliases, plus search by moves ("e4 c5 Nf3").
- "Not in database" state, with an engine fallback and an offer to extend the system.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A10-a | Delete `arabic_openings.json.gz`; generate `opening_names_ar.json` from the in-house translator, then a reviewer edits it; add a provenance header `"source":"chessmind-original"` | `assets/data/`, `eco_database_loader.dart:13,529-567`, a build script in `tools/` | M | **P0** | 0 entries equal Lotus `ar.json` (CI check script); every family name is reviewed |
| A10-b | Stable IDs = `eco_` + fnv1a64(side+moves). One-time migration map from old index IDs (repertoire, SM-2, sync) | `eco_database_loader.dart:595-602`, `openings_controller.dart:381-420`, `app_storage.dart` sync | M | **P0** | Shuffling TSV rows does not change any ID (test); migration test on a fixture |
| A10-c | `fen4 → name` index plus transposition-aware `detect()` | `eco_database_loader.dart` | S | P1 | `1.c4 e6 2.d4 Nf6 3.Nc3 d5` is named QGD |
| A10-d | Arabic normaliser plus transliteration aliases plus move search | `eco_database_loader.dart:500-527`, new `core/text/arabic_normalize.dart` | S | P1 | "اليخين", "أليخين" and "alekhine" all find the Alekhine Defense |

---

### A11. Opening win-rate stats per system

**(1) Lotus.**
- Files [V]: `views/opening_win_rates_view.dart`, `profile/stats/{opening_performance,opening_lookback,profile_openings_view}.dart`, `widgets/opening_stats_card.dart`.
- Strings [V]: "Opening Win Rates", "win rate – last {count}", Best/Worst, "Play an opening {count} times to see how it goes", "{opening} as {side}", and card templates such as "Gained an advantage in the {opening} of {eval} pawns by move {n}" and "Won playing the {opening} against a +{diff} opponent".

**(2) ChessMind [V].** `guided_coach_plan.dart:180-245`:
- keyed on the PGN `[Opening]` / `ECOUrl` / `ECO` header and split at `:`;
- **not per side**;
- draws count as 0;
- local/AI games without headers are skipped;
- results are used only for coach text. No dedicated view.

**(3) Gaps.** **Med**: wrong grouping (side-agnostic), invisible to the user, no trend.

**(4) Pro.**
- Per system and side: score % (W=1, D=0.5), performance rating vs opponent rating, **eval at move 12/15** (prep quality, separate from the result), a last-N trend, and a confidence interval for small samples (Wilson).
- Deep link from "worst system" to "train it now".

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| A11-a | `opening_performance_service.dart`: classify every saved game by system (A1 tree / `fen4` detection), per side, score %, last-N, eval@ply 24 (when reviewed) | new; reuse `resolvePlayerOutcome` | M | P1 | Local/AI games are included; White and Black are separated |
| A11-b | Profile "Opening performance" screen (best/worst, min-games hint, Wilson CI) | new widget in `profile/` | M | P2 | RTL; empty state |

---

## B. PUZZLES

### B1. 24 puzzle types × rating bands (dataset)

**(1) Lotus** [V]:
- 312 CSVs = 24 types × 13 bands (200–400 present for 1 type; 400–600 for 23), 18,044 rows, about 58 per file, format `FEN,rating,moves`, the FEN being the position before the opponent's setup move (Lichess convention).
- Types: advanced_pawn, bishop_endgame, capturing_defender, clearance, deflection, discovered_attack, double_check, exposed_king, fork, intermezzo, kingside_attack, knight_endgame, mate, pawn_endgame, pin, queen_endgame, queen_rook_endgame, quiet_move, rook_endgame, sacrifice, skewer, trapped_piece, x_ray_attack, zugzwang.
- Ordering via `PuzzleTypeOrder`. Strings advertise "100,000+ puzzles".

**(2) ChessMind [V].**
- `chessmind_local.db` has 181,309 puzzles (rating 399–3200; 5.7k–20k per 200-band).
- `puzzle_themes` table: 283k rows, PK `(theme, rating, puzzle_id)`, so theme+band queries are indexed (EXPLAIN shows a PK search, about 32 ms on desktop with `ORDER BY RANDOM()`).
- The UI chips use `kAll24PuzzleThemes` (`puzzles_database_loader.dart:17-42`), which is a **different 24** (mateIn1/2/3, backRankMate, attraction, hangingPiece, interference, opening, promotion, smotheredMate, endgame…).
- Gap counts in the DB:
  - intermezzo: **0**
  - capturingDefender: 47
  - knightEndgame: 73
  - queenRookEndgame: 80
  - queenEndgame: 129
  - bishopEndgame: 149
  - exposedKing: 282
  - advancedPawn: 7,064
- Several of these have 0–5 puzzles in some bands, for example capturingDefender is 0 in 400–800.
- There is also redundancy: `puzzles_cc0.tsv.gz` (9,999), 25 theme shards and the SQLite DB all ship, adding APK weight (`assets/data` = 35 MB).

**(3) Gaps.**
- **Med**: taxonomy parity. Lotus's endgame subtypes, intermezzo, exposed king, capturing defender and advanced pawn are missing from the UI.
- **Med**: thin coverage per type×band.
- **Low**: triple storage.

**(4) Pro.**
- A **superset taxonomy**: all 24 Lotus-equivalent motifs plus ChessMind extras (mate-in-N, back rank, smothered, hanging piece, promotion, interference, attraction, opening), grouped as Tactics / Mates / Endgames / Phases.
- Fill thin cells from the **full Lichess CC0 puzzle dump** (about 5M puzzles, own extraction; it includes `intermezzo`, `capturingDefender` and the endgame tags). Aim for ≥ 60 per cell for the 13 core bands, Lotus-like, plus the tail.
- Puzzle quality filter: popularity ≥ 80, NbPlays ≥ 500, RD ≤ 80.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| B1-a | Extraction script `tools/build_puzzle_db.py` from the Lichess CC0 dump with quality filters and per (theme, band) quotas; rebuild `chessmind_local.db`; drop `puzzles_cc0.tsv.gz` and shards if the DB is present | `tools/`, `assets/data/` | M | P1 | Every theme×band cell for 400–2800 has ≥ 40 rows; APK asset size does not grow (old blobs removed) |
| B1-b | Theme catalog v2 (grouped, superset, AR/EN labels authored in-house, motif icons) | `puzzles_database_loader.dart:17-42`, `puzzles_screen.dart:760-787`, `l10n` | S | P1 | Endgame subtypes and intermezzo appear and return puzzles |

---

### B2. Puzzle level search and rating

**(1) Lotus** [V]: `logic/puzzles/puzzle_level_search.dart` (`PuzzleLevelSearch`), `puzzle_attempt.dart` (`PuzzleAttempt`), `EloBucket`/`eloBucket`, `puzzleElo`, `puzzleEloThreshold`, `puzzleEloSyncBase`, `hasUnsyncedPuzzleElo`, `setPuzzleElo`, `expectedScore`, plus the "Reach {n} rating" goal and the "Puzzle Rating" stat. [I]:
- level search = an initial adaptive placement (bisection over Elo buckets during the first puzzles);
- puzzles are served from the bucket nearest the current rating;
- `puzzleEloSyncBase` lets offline deltas merge with the server.

**(2) ChessMind [V].**
- `app_storage.dart:295-338` Elo: K=28, clamp 100–2800; a previously solved puzzle gives 0 on success; +15 XP for a new solve, +2 XP even on a fail.
- Selection: ±300 around the rating (`puzzles_controller.dart:298-331,400-406`).
- `_ratedPuzzleIds` is **in memory only** (`:165-178`).

**(3) Gaps and defects**
- **High (farm)**:
  1. Open a hard puzzle and press Show Solution. The fail costs about 0 (e.g. 2000-rated puzzle vs 1200 user: expected ≈ 0.01, so the loss rounds to 0).
  2. Restart the app, so the session set is cleared, then solve it cleanly for +28.
  3. Repeat indefinitely.
  Failures are not persisted as "attempted".
- **Med**: Hint sets `madeMistakeInAttempt` (`:750`), and a solve after a hint is then never recorded (`:884-887`). Pressing hint first is a free "no-loss" mode, and the streak is not reset.
- **Med**: no provisional phase (fixed K). New users take 30+ puzzles to converge. `placementEstimatedElo` is not used to seed the puzzle rating.
- **Low**: the sync `_buildFilteredList` path does not exclude solved IDs (only the async shard path does, `:306`), and `nextPuzzle` wraps with modulo (`:697-712`), so the user cycles through solved puzzles.
- **Server** (audit §10.4): the leaderboard puzzle Elo can be spoofed with fake IDs.

**(4) Pro.**
- **Glicko-2** (RD, volatility) with RD shown as "±". A provisional "?" for the first 12–20 puzzles, as Lotus Online does.
- **Level search**: the first 8 puzzles bisect the 400–2800 range (or start from placement Elo).
- Target success rate is user-selectable (Relaxed 85% / Balanced 75% / Challenge 60%). Puzzles are picked with rating = R + 400·log10(p/(1−p)) for the target p.
- Persist an `attempts` log `{id, ts, result, hintsUsed, timeMs}` (also needed for the SRS of failed puzzles and for server verification).

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| B2-a | Persist `puzzleAttemptedIds` (any first attempt is rated once, forever). Show Solution / Hint before the first move = fail, with full expected-score loss | `app_storage.dart:295-338`, `puzzles_controller.dart:165-178,733-778` | S | **P0** | Test: fail → restart → solve gives 0 rating gain; hint → solve gives a fail recorded |
| B2-b | Glicko-2 engine + provisional flag + seed from placement Elo | new `core/rating/glicko2.dart`, `app_storage.dart` | M | P1 | Converges within ±100 of a simulated true rating in ≤ 15 puzzles in a simulation test |
| B2-c | Level search plus target-success selector | `puzzles_controller.dart:288-407` | M | P1 | Empirical solve rate within ±7% of the target over a 200-puzzle simulation |
| B2-d | Exclude solved/attempted IDs on the sync path; refill instead of wrapping | `puzzles_controller.dart:381-407,697-712` | S | P1 | No repeated puzzle within 500 nexts |
| B2-e | Server: accept puzzle results only for IDs in the server puzzle table, plus a plausibility check (time ≥ 1 s, rate limit); recompute Elo server-side | `server/app/main.py`, `db.py`, `sync_merge.py` | M | P1 | Fake-ID spoof test from the audit fails |

---

### B3. Puzzle attempt flow, retry setting, show solution, hints

**(1) Lotus** [V]: "Puzzles: try again after a mistake" setting, "Show Solution", "Here is the solution", `PuzzleMoveResult`, `PuzzleExplanation(Data)`, `MistakeExplanation`, `tryAgain`, `subtle_retry.svg`.

**(2) ChessMind [V].**
- The retry setting exists (`settings_screen.dart:448`, `puzzles_controller.dart:840-849`).
- Show solution autoplays the line (`:753-778`).
- Alternative mates are accepted (`:799-802`).
- Hints: circle, then arrow.
- The H9/H10 fixes are present.
- **The motif title is visible before solving** ("Tactical Fork · 1520", `puzzles_screen.dart:505-507,971`).
- Rush uses the same ascending-rating order every run (`:365-369`), so the sequence can be memorised and rush scores and leaderboards inflate. A wrong move in Rush keeps the user on the same puzzle (`:821-833`).

**(3) Gaps.**
- **Med**: motif spoiler in mixed mode.
- **Med**: deterministic Rush.
- **Low**: no "why your move fails" explanation, which Lotus has via `MistakeExplanation`.

**(4) Pro.**
- **Refutation line**: when the user's wrong move loses, auto-play the engine's punishment (1–2 plies) with "this is why", then reset.
- Hide the motif until solved (setting).
- Time-to-solve stats.
- Failed puzzles go into the unified SRS (A4) as "revenge" puzzles after 1d/3d/7d.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| B3-a | Hide the theme title until solved (unless a theme is explicitly selected) | `puzzles_screen.dart:502-508,962-975` | S | P1 | In "All" mode the title shows only rating and side to move |
| B3-b | Refutation playback on a wrong move (local engine, depth 12, ≤ 300 ms) | `puzzles_controller.dart:807-849` | M | P2 | Shows a 1–2 ply refutation, then resets |
| B3-c | Rush: random order within a rising band schedule (seeded per run), skip to the next puzzle on a wrong move | `puzzles_controller.dart:365-369,821-833,545-565` | S | P1 | Two runs differ; a strike advances the puzzle |
| B3-d | Failed puzzles → SRS position cards ("revenge") | srs + controller | S | P2 | A failed puzzle comes back after ≥ 1 day |

---

### B4. Puzzle snippets (motif teaching cards)

**(1) Lotus** [V]: `logic/puzzles/puzzle_snippets.dart`, `widgets/puzzle_snippet_board.dart`, `Snippet`, `SnippetContent`, `SnippetType`, `SnippetElementColor`, `TransparentBoardSnippet`, `BoardSnippet`. [I]: each puzzle type has a short illustrated mini-lesson (a small board with highlighted elements) shown before or with the type, plus a home-screen puzzle card preview.

**(2) ChessMind [V].** One hint sentence per theme (`_kThemeCopy` in `puzzles_database_loader.dart:65+`, `daily_puzzle_service.dart:1-30`). No illustrated intro and no per-theme stats.

**(3) Gaps.** **Med**: no teaching layer on top of the drills, and no per-theme weakness tracking.

**(4) Pro.**
- Per-theme **"motif card"**: original definition (AR/EN), 1 static diagram with arrows, 2 warm-up puzzles at R−300, then the drill.
- **Theme radar**: accuracy and time per theme.
- "Weakest theme" adaptive mix of 30% weakest + 70% normal. Lotus does not show such a radar [I].

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| B4-a | `motif_cards.dart` (24+ cards, original copy and diagrams as FEN + shapes) + an intro sheet on first theme selection | new `features/puzzles/motif_cards.dart` | M | P2 | All themes covered; RTL; voice optional |
| B4-b | Per-theme stats (attempts, solve %, avg time) stored and synced + radar widget + weakest-theme mix | `app_storage*.dart`, `puzzles_controller.dart`, profile | M | P1 | Stats update per rated attempt; the mix contains ≥ 25% weakest-theme puzzles |

---

### B5. Daily puzzles

**(1) Lotus** [V]: "Daily Puzzles", "Solve daily…", group perk "2x more free daily puzzles", "The free courses and daily puzzles are still yours". [I]: a small daily allotment (free tier) rather than one global puzzle.

**(2) ChessMind [V].**
- `dailyPuzzleProvider`: cloud server → Lichess `/api/puzzle/daily` → offline deterministic pick from the 1100–2100 band (`daily_puzzle_service.dart`, `local_chess_db_io.dart:382-395`).
- Daily *completion is not persisted locally*. Grep finds no daily solved/date key.
- Failures are never submitted (`_maybeSubmitDailyAttempt` runs only on success, `puzzles_controller.dart:658-678,916`).
- The server leaderboard exists, and N9 (past-day attempt) is fixed.

**(3) Gaps.**
- **Med**: no completed state or daily streak, and the same puzzle can be "completed" repeatedly.
- **Low**: not rating-personalised offline.

**(4) Pro.**
- **"Daily 3"**: one shared global puzzle (social and leaderboard) plus two personalised ones (weakest theme, plus a revenge/SRS puzzle).
- Persisted completion, a daily puzzle streak, and a local notification at the user's habitual time.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| B5-a | Persist `dailyPuzzleDoneDate` + result; submit fails too; show the solved state | `app_storage.dart`, `puzzles_controller.dart:658-678` | S | P1 | Re-opening today's daily shows "solved"; a fail is submitted once |
| B5-b | Daily 3 (global + weakest theme + revenge) | `daily_puzzle_service.dart`, controller | M | P2 | 3 cards; deterministic per user per day |

---

### B6. Sharing

**(1) Lotus** [V]:
- `interfaces/puzzle_link.dart`, `game_link.dart`, `share_origin.dart`, `deep_link_service.dart`;
- strings "{player} shared this puzzle with you", "A friend shared this puzzle with you", "Nice! The puzzle was shared", "Share your card", "Share your highlights".

**(2) ChessMind [V].** No share capability anywhere: no `share_plus` in the code or `pubspec.yaml`, and no `/puzzle/:id` route (`app_router.dart:98` has only `/puzzles`).

**(3) Gaps.** **Med**: a missing virality loop.

**(4) Pro.**
- Share a **rendered board image** (RTL-aware caption) plus a deep link `chessmind://puzzle/<id>` and an https universal link.
- Shared puzzles **do not affect the recipient's rating** unless it is their first attempt.
- Also share an opening line (PGN + image) and the player/rarity card.

**(5) Tasks**

| ID | Task | Files | Effort | Pri | Acceptance |
|---|---|---|---|---|---|
| B6-a | Add `share_plus`; a `ShareService` rendering a board PNG (RepaintBoundary) + text + link | `pubspec.yaml`, new `core/share/share_service.dart` | M | P2 | Works on Android/iOS/web (web falls back to clipboard) |
| B6-b | Routes `/puzzle/:id` and `/line/:hash` + intent filters / associated domains; whitelist routes (audit M22) | `app_router.dart`, `AndroidManifest.xml`, iOS entitlements | M | P2 | A cold-start deep link opens the puzzle; unknown routes are rejected |

---

## C. Cross-cutting architecture recommendation

1. **One learning engine.** A `PositionCard` with an append-only `PositionEvent` log and FSRS scheduling, shared by opening lines, game mistakes, failed puzzles and endgame drills. Lines, systems, ranks, mastery and rarity become *views* over it. This removes three inconsistent models (SM-2 lines, untimed mistake points, Elo-only puzzles) and every farming path at once.
2. **Data keyed by `fen4`**, never by row index or move-string IDs.
3. **Integrity by construction.** XP and ranks are awarded on state transitions (first-time mastery, first rank), never on repeatable actions. The server recomputes ranks and ratings from synced events.
4. **Original content pipeline.** Generators (engine + templates) produce explanations, translations and traps, and humans curate the output. A CI script asserts zero overlap with any file in `lotus_readable/` (hash and key-value diff).
5. **Split giant files** while touching them: `openings_screen.dart` (2,218 lines), `puzzles_screen.dart` (1,366), `puzzles_controller.dart` (1,047). Audit D8.

---

## D. Prioritised task list (top 12)

1. **P0 · M:** Replace the copied `arabic_openings.json.gz` (1767/1767 identical to Lotus `ar.json`) with in-house generated and reviewed names, and add a CI overlap check. (A10-a)
2. **P0 · M:** Stable content-hash opening line IDs plus migration of repertoire, SM-2 and sync data (today's IDs are TSV row indices). (A10-b)
3. **P0 · L:** Unified `PositionCard` + FSRS engine with time-gated confidence (5m→1mo ladder) and 0–10 mastery; migrate SM-2 line cards and mistake cards (also closes audit M13). (A4-a, A4-b)
4. **P0 · M:** Progression integrity: single opening-rank service (per system, 1W + 2B rule); rank test with a personalised deck, ≥ 85% pass and XP once per rank; rarity based on mastered positions and Elo gain instead of `repertoireLinesCount*2`. (A5-a/b/c)
5. **P0 · S:** Puzzle rating exploits: persist attempted IDs forever; Show Solution or Hint before a move = rated fail; remove the fake "Crushing" filter. (B2-a, A2-a)
6. **P1 · L:** Learn-line flow (arrow → unguided → fix difficult moves → replay → learned); only learned positions enter flash; cap new positions per session; session summary. (A3, A9)
7. **P1 · L:** Systems from user games v2: `fen4` tree, correct side detection, engine-checked corrections of the user's mistakes, persisted systems with variations and reset. (A1-a..e)
8. **P1 · M:** `MoveJudge` (book/saved/recommended/engine; good/ok/bad) in learn and flash; good alternatives are not failures; "switch line" re-tailoring. (A7)
9. **P1 · M:** Deviation fix (side-aware repertoire lookup) and feeding deviations from imported games into SRS as priority cards. (A8)
10. **P1 · L:** Real crushing lines from a trap miner (book frequency × engine swing, ≤ move 15), with an "occurs in X% of games" label. (A2-b)
11. **P1 · M:** Puzzle catalog v2: 24 Lotus-equivalent motifs plus extras, cells filled from the Lichess CC0 dump (≥ 40 per type×band, intermezzo included); Glicko-2 with level search and target-success selector; per-theme stats; hide motif until solved; randomised Rush. (B1, B2-b/c, B3-a/c, B4-b)
12. **P2 · M:** Line book (per-position notes, arrows, plan, Fusha voice), wiring the dead `line_notes` store, explanation feedback; plus sharing (`share_plus` + `/puzzle/:id` deep links) and a persisted daily puzzle. (A6, B6, B5-a)

Also tracked (not in the top 12): A1-f overall-analysis funnel, A10-c/d transposition naming and Arabic search normalisation, A11 opening performance screen, B2-e server-side puzzle verification, B3-b refutation playback, B4-a motif cards, B5-b Daily 3, IP-2/IP-3 renames.

---

## E. Parity verdict

- **Data parity is high (≈70%)**: 181k CC0 puzzles in 13 bands and a 983k-position book both exceed Lotus's on-device data. The **training logic is not there (≈20%)**: line SM-2 with no learn phase, no position confidence, fake crushing lines, gameable ranks, mastery and rarity, and no move feedback or sharing.
- Two blockers come before any "Pro" claim: the Arabic opening names copied verbatim from Lotus (legal), and progression metrics that can be farmed in minutes (credibility and leaderboards).
- With the P0 and P1 items above (about 8–10 engineer-weeks), ChessMind can surpass Lotus on original work: a unified FSRS position engine, error-corrected personal systems, traps labelled with how often they happen, Glicko-2 puzzles with target difficulty, and Arabic-first explanations and voice.
