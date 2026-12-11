# ChessMind vs Lotus Chess 4.0.6: Learning Core Teardown

Scope: the Foundations and Endgame courses, the lesson player and its snippet/exercise types, playouts vs the engine, cups, checkpoints and sections, repetition and step scheduling, course flow, navigator and interstitials, lesson voice-over, onboarding (proficiency quick check, entry point, Foundations plan, Elo projection), Today's Workout, the streak (calendar and recovery), and achievements and ranks earned through learning.

Method: I read the ChessMind code and data directly. For Lotus I read the decompiled course JSON (`lotus_readable/course/**`), the 1,365 UI strings (`lotus_en_flat.json`), the 41k strings from the compiled Dart library (`lotus_libapp_strings.txt`, including the `package:chess_learning/...` source map and class/field names), and the assets (`re/base/assets/flutter_assets/assets/icons/**`). I checked data claims with python-chess (scratchpad venv). The scripts are in `scratchpad/work/scripts/`. The libapp strings are sorted alphabetically, so neighbouring lines do not show behaviour. Any Lotus behaviour that rests only on class, field or string names is marked **(inferred)**.

Severity scale: **critical** blocks core use or is a legal/store blocker; **high** breaks a promised feature or teaches wrongly; **med** degrades UX or pedagogy; **low** is polish.
Effort: S ≤ 1 day, M 2–5 days, L 1–3 weeks, XL more than 3 weeks or content production.
Priority: P0 before any release, P1 to reach parity, P2 for "Pro" differentiation.

---

## 0. Executive summary

1. **Legal blocker (critical).** `chessmind/assets/data/courses_14ch.json.gz` declares `"source": "lotus_chess_4.0.6"`. It holds Lotus's 14 chapters, 42 sections, 162 elements and 5,297 snippets, and keeps the same `beginner_3` gap. `assets/data/arabic_course_translations.json.gz` (`"source": "lotus_chess_4.0.6"`, 3,005 entries) is Lotus's Arabic localisation, including the Foundations checkpoint names and plan texts. None of this can ship. The QA audit (§1) already confirms 4,375/4,375 identical FENs and 2,610/2,612 verbatim comments. Section 1 sets out an original replacement path.
2. **The course engine copies Lotus's data but not its mechanics, and several exercise types are broken.** I verified each of these:
   - **All 22 `move_to_square` exercises are unsolvable.** Every one needs 2–4 moves, but the player rejects any move that doesn't land on a circled square. That softlocks 6 of the first 12 lessons of Chapter 1. Because the Continue CTA always opens the first unfinished lesson, it stays stuck on `the_rook_exercise`.
   - **All 206 `playable_exercise` playouts (the core of the Endgame course and the "Play with an Advantage" levels) complete after any single legal move.**
   - **All 60 `move_to_play` tasks accept any legal move.** In the 53 kingless ones, the king may move into check.
   - **All 381 `key_position` exercises are shown as passive slides, with the solution arrows already drawn.**
   - **The board flips 3,606 times across the 162 lessons**, because orientation follows the side to move.
3. **Missing systems.** Lotus wraps the content in systems ChessMind does not have:
   - section intros (ChessMind loads them but never shows them);
   - cups (end-of-section review);
   - Foundations checkpoints with Elo levels;
   - Foundations chapter interleaving (endgame_1 after beginner_4, endgame_2 after beginner_7);
   - course-level spaced repetition ("Strengthen" vs "Discover" sessions);
   - entry points and section skipping;
   - interstitials;
   - downloadable pre-recorded lesson voice in 6 languages.
4. **ChessMind is already ahead in some places:**
   - account calibration from Chess.com and Lichess games;
   - an endgame drill engine with Syzygy and Stockfish mistake detection (`features/endgames/endgames_screen.dart:443-563`);
   - game-mistake flashcards;
   - a guided daily plan built from the player's own games;
   - Arabic as a first-class language.

   These are the foundations of the "Pro" version. The work is wiring them into the course.

---

## 1. Course content and IP: replacing the copied course with original content

### 1.1 How Lotus does it
- Course data: `assets/course/index.json` plus `assets/course/chapters/{beginner_1,2,4,5,6,7,8, endgame_1..7}.json`. Each chapter holds `sections[] {section_title, display_title, introduction[], elements[]}`, and each element is `{type:"lesson", data:{name, display_name, snippets[]}}`.
- Snippet shapes:
  - `lesson {fen, comment, arrows, circles, quiz{options, correct_option_index}, is_resolution, material, new_example}`
  - `move_to_play {fen, comment, arrows, circles}`
  - `move_to_square {fen, circles}`
  - `move_four_times`
  - `puzzle {moves, puzzle_explanation{index, arrows}}`
  - `key_position {arrows, circles}`
  - `playable_exercise {fen}`

  The beta format in `course_debug/endgame_8.json` adds `moves, reasons[], alternatives[{ply, moves}], mode:"strict", goal, source_page`.
- Counts (shipping chapters): 4,832 lesson, 431 key_position, 221 playable_exercise, 188 puzzle, 60 move_to_play, 22 move_to_square and 5 move_four_times snippets; 176 elements; 45 sections (including debug).
- Foundations order and checkpoints are carried in ChessMind's copy at `courses_14ch.json.gz → foundations.chapters = [beginner_1, beginner_2, beginner_4, endgame_1, beginner_5, beginner_6, beginner_7, endgame_2, beginner_8]` and `checkpoints {the_rules:4, the_first_wins:10, the_advantage:18, the_whole_game:27}`. The indices are cumulative section counts along that order: 3+1=4; 3+2+4+1=10; and so on. 27 is the total number of Foundations sections.

### 1.2 How ChessMind does it now
- `lib/data/lotus_courses_loader.dart:322-465` decodes `courses_14ch.json.gz` and `arabic_course_translations.json.gz`. Chapter titles are hard-coded at `:208-223`. The provider is pinned to `loadFromAssets()` at `:772-782`, because `loadLazy()` (`:226-296`) reads the wrong keys and ids (QA N2).
- Internal names still say Lotus: `LotusCourseSnippet`, `LotusLessonPlayerPage`, and `lotus_lesson_player.dart`.
- The original legacy course is `lib/data/courses_data.dart`: 14 chapters and 42 lessons, but only **94 steps** in total (about 2 per lesson), so it is far too thin to replace the copied course. It is used only as a fallback (`courses_screen.dart:42-58`).

### 1.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| C1 | critical | Lotus's proprietary text, Arabic translation, position selection, ordering and section structure ship in the app bundle (`pubspec` asset plus loader). This is a store-takedown and claim risk. (Not legal advice.) |
| C2 | high | The checkpoint plan texts and Arabic titles in `arabic_course_translations.json.gz → checkpoints` are translations of Lotus `foundations_plan_*` strings, and the legacy checkpoint names ("Rules Mastery", "First Wins") echo them. |
| C3 | med | The legacy original course (94 steps) is not a viable fallback. Removing the copied asset today would leave about 2 steps per lesson. |

### 1.4 "Pro" replacement design (original, better than Lotus)
**Principles:**
- Write in Arabic first, adapt to English, and author all text from scratch.
- Do not import Lotus FENs or sequences in bulk. Rule-demonstration positions (a rook on an empty board) are trivial facts and can be rebuilt freely. Tactical and endgame positions must come from licensed or CC0 sources or be generated.
- Positions may coincide with Lotus by accident, but the selection and arrangement must be ours.

**Sources:**
- Hand-built rule demonstrations.
- The Lichess puzzle DB (CC0, already bundled as `assets/data/puzzles_cc0.tsv.gz`), filtered by theme (`mateIn1`, `fork`, `pin`, `skewer`, `discoveredAttack`, `trappedPiece`, `deflection`, `intermezzo`, `hangingPiece`) and rating band.
- Programmatically generated endgame positions, checked with Syzygy WDL/DTZ (the app already has `syzygy_tablebase_service.dart`). For example: KQvK starts with DTM 8–14, KRvK with DTM 12–18, and KP-vs-K key-square drills.
- CC0/PD master games for "understanding a game". First confirm the licence of `master_games_17.json.gz`, which carries no licence field.

**Schema `cm_course` v2.** Text fields carry `ar`, `ar_tts` (fully vocalised), `en` and a `voice_id`.
- Nesting is `chapter → section {intro[], objectives[], est_minutes, elo_band, concept_tags[]} → unit {kind: lesson|exercise_set|playout_set|cup|checkpoint_exam} → step`.
- Step types are a superset of Lotus's:
  - `explain`;
  - `quiz` (mcq, yes/no, count, tap-square);
  - `play_move` (accepted set, with a `why_wrong` text per common wrong move);
  - `route_to_square` (`max_moves`, piece filter);
  - `free_moves(n)`;
  - `find_move` (hidden solution, 1..n accepted moves);
  - `puzzle` (line, `explanation_steps`, `concept`);
  - `playout` (goal `mate|win|draw|reach_eval|survive_n`, `stop_eval_cp`, `opponent {engine_level|humanlike_elo}`, `max_moves`, `hint_budget`, `side`);
  - `material_bar`;
  - `resolution` (shown after an answer).

**Build pipeline:** `tools/course_build/`, in Python with python-chess and Stockfish, run in CI. It validates:
- legal FENs, with kingless tutorial positions explicitly flagged;
- that every expected move is legal;
- BFS solvability within `max_moves` for route tasks;
- puzzle uniqueness (no alternative move within 150 cp unless it is accepted);
- winnability of every playout (tablebase win, or depth-20 eval ≥ +300 for the player);
- mobile text length;
- that `ar`, `en` and `ar_tts` are all present;
- **anti-copy gates**: zero shared 8-word n-grams with `lotus_en_flat.json` and the Lotus chapter comments, under 2% FEN overlap with Lotus chapters (excluding trivial rule demos), and no identical move sequences.

It outputs a gzipped JSON bundle plus a SQLite table, with ids `cm.{chapter}.{section}.{unit}`.

**Curriculum (original names and framing)**, aligned to observed learner difficulties rather than Lotus's list:

Foundations (target 0 → about 1000), 4 stages:
1. "حركة القطع والقواعد / Moves & Rules": piece movement, check, mate, stalemate, special moves, notation.
2. "اكسب المادة / Win Material": values, hanging pieces, safe exchanges, counting attackers, forks, pins, skewers, discovered attacks, trapped pieces.
3. "حوّل الأفضلية / Convert the Advantage": basic mates (Q, RR, R), passed pawns, opening principles, playouts with material up.
4. "المباراة كاملة / The Whole Game": plans, intermediate moves, traps, equal-material playouts.

The Endgame course is 7 chapters (key squares and opposition, the square rule, breakthroughs, rook endings (Lucena and Philidor), minor pieces, Q vs pawn, R vs pawns), with Syzygy-graded playouts.

**Migration:** map old ids (`chapter:section:name`) to new units by `concept_tags` and grant equivalent credit, so existing users keep their progress.

### 1.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-01 | Remove `courses_14ch.json.gz` and `arabic_course_translations.json.gz` from release builds (keep them behind a `--dart-define=DEV_REFERENCE_COURSE` flag for parity QA only), and rename the `Lotus*` course classes and files to `Course*` | `pubspec.yaml`, `lib/data/lotus_courses_loader.dart`, `lib/features/courses/lotus_lesson_player.dart`, `courses_screen.dart`, `train_home_screen.dart` | M | P0 | A release APK/IPA contains neither file (CI greps the asset manifest); `grep -ri lotus lib/` returns only the dev-flag loader |
| LC-02 | Course build pipeline and validator, including anti-copy gates | new `tools/course_build/{schema.json,build.py,validate.py}`, `.github/workflows/course.yml` | L | P0 | CI fails on an illegal FEN, an unsolvable route, a non-unique puzzle, an unwinnable playout, a missing `ar`/`en`, or an 8-gram overlap with Lotus text |
| LC-03 | Author original Foundations Stage 1–2 (about 12 sections) and Endgame chapter 1 as the MVP release content | `content/course/*.yaml` → `assets/data/cm_course_v2.json.gz` | XL (content) | P0 | Each section has ≥ 1 lesson, ≥ 1 exercise set (≥ 8 checked tasks) and ≥ 1 playout set; reviewed by a titled or experienced coach; Arabic proofread |
| LC-04 | New loader and model for `cm_course` v2, plus a progress-id migration | `lib/data/course_repository.dart` (new), `app_storage.dart` (`completedLessonIds` migration) | M | P0 | Old completed ids map to new units; a unit test covers migration of every legacy id prefix |
| LC-05 | Complete the remaining Foundations Stage 3–4 and Endgame chapters 2–7 | content | XL | P1 | Parity in unit count (≥ 160 units) and better exercise density (≥ 1 checked task per 4 explain steps) |

---

## 2. Lesson player and snippet/exercise types

### 2.1 How Lotus does it
- Source map: `learning/lesson/lesson_controller.dart`, `course/lesson.dart`, `course/exercise.dart`, `course/course_snippet.dart`, `course/ui/course_lesson_view.dart`, `course/ui/course_lesson_feedback.dart`, `course/ui/material_{sum,rows,flight}.dart`, `widgets/board/training_{board,marks,moves,annotation}.dart`, `course/mistake_explanation.dart`, `course/engine_judgement.dart`.
- Onboarding strings describe the lesson anatomy:
  - `lesson_onboarding_lesson_2` "We teach the concepts in bite-sized pieces";
  - `lesson_onboarding_lesson_3` "At the end of each lesson, you can practice what you learned with exercises";
  - `lesson_onboarding_lesson_exercises`, `lesson_onboarding_lesson_flashcards`, `lesson_onboarding_lesson_repetition`.
- The data confirms the anatomy. Endgame lessons are `lesson×N → key_position×4-11 → playable_exercise×3` (for example `endgame_3/fencing_in_the_opponents_king`: 41/6/3). Beginner sections alternate lesson and `*_exercise` elements.
- **Key positions are exercises** (inferred from their order and `KeyPositionsStep`): find a green-arrow move. Several green arrows mean several accepted answers. The arrows are the answer key and are probably hidden until solved (inferred).
- `move_to_play`: play the green-arrow move; a yellow arrow marks the threat or context. 18 of the 60 also carry a target circle, which means a multi-move route.
- `move_to_square`: reach the non-origin circle with the piece in N moves. The comment says "in two/three/four moves", and every instance needs 2–4 moves (verified).
- `move_four_times`: make any 4 moves with the lone piece.
- `quiz` plus `is_resolution`: the snippets after a quiz resolve it. `new_example` marks example boundaries.
- `material` (e.g. `"XqN"`) drives the material-balance widget (`MaterialSum`, `material_flight`).
- `puzzle_explanation {index, arrows}` shows why the solution works, after move `index` (179 of 188 puzzles).
- Mistake flow strings: `move_is_mistake_recommended_green`, `click_through_to_understand_mistake`, `last_move_was_mistake_play_green_arrow`, `show_explanation`, `explain_engine_info`. Leaving mid-exercise asks for confirmation (`leave_exercise_progress_not_saved`).

### 2.2 How ChessMind does it now (`lib/features/courses/lotus_lesson_player.dart`)
- Interactivity rules, `isInteractive` (loader `:83-100`):
  - `keyPosition` is interactive only if it has `movesUci`, and the data has none, so all **381 are passive**;
  - `moveToPlay` counts as interactive if it has arrows.
- Board orientation is reset to the side to move on every snippet (`:143`).
- `move_four_times` (`:195-218`) works, using kingless move generation from `TutorialBoardState` (loader `:576-770`).
- **`move_to_square` (`:220-246`): a move is accepted only if its destination is a circled square; anything else is "wrong" and the board does not change.**
- **An empty expected list means any legal move completes the step (`:248-265`).** This covers `playable_exercise`, every `move_to_play`, and puzzles without moves.
- Puzzles (`:267-357`) are checked move by move, with an automatic opponent reply after 280 ms. A wrong move shows a banner with unlimited retries. `puzzle_explanation` is dropped by the parser (loader `:467-528`, which also drops `is_resolution`, `material` and `new_example`).
- Quiz (`:360-382`): retry until correct, with no reveal or explanation.
- The hint (`:538-553`, `:173-182`) draws the next `movesUci` move. That is empty for every non-puzzle type, so **the hint does nothing for 293 of the 481 interactive non-quiz snippets** (all move_to_play, move_to_square, move_four_times and playable_exercise).
- The "Show explanation" AI sheet (`:703-716`) passes a UCI string as `bestMoveSan`.
- Completion (`:384-399`) calls `markLessonCompleted` and sets `guided_lesson` done.
- The finish sheet (`:850-965`) offers the next lesson in linear chapter order, Playout, or Back.
- No resume mid-lesson: the sync payload always sends `lesson_steps: {}` (`app_storage.dart:1159`). There is no leave confirmation.

### 2.3 Gaps and defects
| # | Severity | Finding (verified) |
|---|---|---|
| P1 | **critical** | **All 22 `move_to_square` snippets are unsolvable.** The BFS minimum is 2–4 moves (script `work/scripts/mts.py`), but `:220-246` requires the first move to land on a circle. That softlocks `the_rook_exercise`, `the_bishop_exercise`, `the_queen_exercise`, `the_knight_exercise`, `the_pawn_exercise` and `the_king_exercise`, which are lessons 2, 4, 6, 8, 10 and 12 of the whole course. Next is disabled (`:559`) and the hint is empty. Combined with N1 below, the hero "Continue" button sends every new user into this dead end |
| P2 | **critical** | `playable_exercise` (206 in the asset): one legal move completes it (`:250-264`). The Endgame course's playouts and Foundations' 17 "Play with an Advantage / Equal Material" levels do nothing. See §3 |
| P3 | high | `move_to_play` (60): any legal move completes it, so the green arrow isn't enforced and 18 multi-move routes to a target circle are not checked. 53 of them are kingless, so `TutorialBoardState._computeTutorialMoves` (`:727-739`) lets the king step into check. This happens in "escaping_checks_exercise", where escaping check is the whole lesson |
| P4 | high | `key_position` (381) is non-interactive, and its arrows (the answers) are drawn immediately. The "exercises after each lesson" stage of every endgame lesson is lost |
| P5 | high | The board flips whenever the side to move changes: 143 of 162 lessons mix sides, **3,606 flips** in total. Beginners lose spatial orientation mid-explanation |
| P6 | med | Puzzles: `puzzle_explanation` is dropped. A wrong move has no consequence (no first-try tracking and no reveal after N tries). Both are needed for spaced repetition |
| P7 | med | The `material` balance (404 snippets, the core of "Value of Material" and "Exchanging") is dropped. `is_resolution`/`new_example` are dropped, so quiz resolutions read as ordinary steps |
| P8 | med | Hint is useless for every type except puzzles; it never shows anything for route or arrow tasks |
| P9 | med | No mid-lesson resume (lessons run up to 90 snippets) and no leave confirmation |
| P10 | low | The AI coach receives UCI as SAN (`:710`). Lesson-start clip is cut off: `lesson_start` plays at `:76`, then `VoiceCoachService.speak` stops all clips (`voice_coach_service.dart:48`) |

### 2.4 "Pro" improvements
- One step-type state machine (`StepRunner`) per type, with explicit success predicates. Every exercise records `firstTry`, `hintsUsed`, `timeMs` and `mistakeMoves[]`, which feed spaced repetition and mastery.
- **Teach-back mistakes:** for a wrong move in `play_move`/`find_move`, show the opponent's refutation for 2 plies with arrows. This reuses `PlayoutAdvisor.computeRefutationLine` (`playout_and_position_lab_screen.dart:60-92`) and goes beyond Lotus's "play the green arrow".
- Fixed orientation per unit (the learner's side), with an explicit "flip" icon and a subtle "Black to move" chip.
- A graded hint ladder: (1) highlight the piece; (2) highlight the target or line; (3) show the arrow. Hints lower the mastery credit.
- Material bar with animated capture "flight" (our own visuals). Resolution steps auto-advance after a correct quiz answer, with an explanation card.
- Resume at the exact step (persist `lesson_steps`). Arabic-first explanation cards with an inline glossary (tap a term such as "تثبيت" to open `GLOSSARY.md`-backed tooltips).

### 2.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-06 | Fix `move_to_square`: allow intermediate moves for the piece and keep the side to move. Succeed when a target (non-origin) circle is reached within `max_moves` (default = BFS minimum + 1); fail or reset otherwise; hint shows the first step of the BFS path | `lotus_lesson_player.dart:220-246`, `lotus_courses_loader.dart:619-661` | S | P0 | All 22 reference snippets solvable in a widget test that plays the BFS path; a wrong route resets with feedback |
| LC-07 | `move_to_play`: accept only green-arrow moves; with a circle, use route semantics; kingless move generation must reject king moves into attacked squares and illegal pins | `lotus_lesson_player.dart:248-265`, loader `:663-770` | M | P0 | Test: `8/8/8/8/Kq6/8/8/8 w` accepts only `a4b4`; the king cannot move to an attacked square |
| LC-08 | `key_position` becomes a `find_move` exercise: hide the arrows until solved or the hint is used, accept any green arrow, then reveal all arrows plus a text resolution | player, loader | S | P0 | 381 key positions are interactive; arrows hidden before solving; first-try recorded |
| LC-09 | Fixed orientation per lesson (side of the first interactive snippet, or white), with a flip button | player `:143` | S | P0 | No automatic flip between steps; widget test |
| LC-10 | Parse and render `puzzle_explanation`, `material` (material bar), `is_resolution` and `new_example` (example divider) | loader `:467-528`, new `lib/features/courses/widgets/material_bar.dart` | M | P1 | Puzzle shows explanation arrows after solving; material bar matches the `material` code on 404 snippets |
| LC-11 | Graded hint ladder and exercise telemetry (`ExerciseResult{firstTry,hints,timeMs,wrongMoves}`) persisted per step | player, new `lib/core/storage/course_progress_store.dart` | M | P1 | Results persist across restarts and sync (`lesson_steps` no longer empty) |
| LC-12 | Resume mid-lesson and confirm on leave | player, `app_storage.dart:1154-1161` | S | P1 | Killing the app mid-lesson resumes at the same step |
| LC-13 | Wrong-move refutation preview (2 plies, arrows, voice line) | player, reuse `PlayoutAdvisor` | M | P2 | On a wrong `find_move`, the refutation animates and an explanation is shown |

---

## 3. Playouts vs the engine (advantage, score, prompts)

### 3.1 How Lotus does it
- Source map: `course/playout_controller.dart`, `playout_exercise.dart`, `playout_mode.dart`, `playout_opponent.dart`, `playout_prompt_run.dart`, `playout_score.dart`, `playout_advantage.dart`, `engine_judgement.dart`, `endgame_mates.dart`, `lotus_engine.dart`, `move_graph_computer.dart`, `ui/playout_view.dart`.
- Classes and fields: `PlayoutPhase`, `PlayoutHint`, `PlayoutMode`, opponents `LotusEngineOpponent`/`StockfishOpponent`/`MaiaOpponent`/`MockOpponent`, `reachedStopAdvantage`, `stopAdvantages`, `recapPlayouts`, `generateLotusEngineMove`, `mistakeScore`.
- Strings:
  - `lesson_onboarding_playout_1/2` "This is playout mode. Apply what you learned against the engine… Play the position without mistakes";
  - `lesson_onboarding_playout_hint` (lightbulb);
  - `reached_overwhelming_advantage`, `get_advantage`;
  - `last_move_was_mistake_play_green_arrow`, `move_is_mistake_recommended_green`, `click_through_to_understand_mistake`;
  - `endgame_onboarding_playout_done_1/3` "first of three playouts… completed all playouts";
  - `playouts_caps`, icons `playout_active/inactive/hint.svg`, `recap_playouts.svg`.
- Inferred rules:
  - every endgame lesson ends with 3 playouts;
  - a playout succeeds on mate, promotion, a tablebase win, or reaching a stop advantage (`reachedStopAdvantage`);
  - a mistake (judged by eval drop) stops play and asks the learner to play the green-arrow recommended move, with "click through" to see why;
  - the score is based on mistakes;
  - the opponent can be human-like (Maia) for the "play with advantage" levels.
- The beta `endgame_8` adds `mode:"strict"` with `moves`, `reasons[]` and `alternatives[]`: scripted model solutions with a reason per move.

### 3.2 How ChessMind does it now
- In-course: there is no playout (P2 above). The app-bar button and the finish sheet push a free `PlayoutScreen` from the current FEN (`lotus_lesson_player.dart:667-679,936-952`).
- `PlayoutScreen` (`lib/features/train/playout_and_position_lab_screen.dart:96-516`):
  - modes `freeCoach`, `playWithAdvantage`, `equalPosition`, `surviveDraw25` (`:20-54`);
  - eval depth 4 / 180 ms before and after each move (`:172-227`);
  - a "slip" at ≥ 120 cp loss, with Show Why (`:234-242,276-300`);
  - the reply is the engine's best move (`:257`);
  - **no goal, no stop advantage, no success state, no progress record, no hint, no takeback, no scoring.** Game end only says "Game Over!" (`:215-219`).
- The reusable asset is `EndgamePlayScreen` (`lib/features/endgames/endgames_screen.dart:224+`). It has win/draw goals, survive-25 (`:470-485`), a Syzygy WDL drop as a mistake (`:487-525`), a Stockfish 220 cp drop as a mistake (`:527-553`, **native Stockfish only**), recommended move before the mistake, rule draws (`:596-620`), and records `markEndgameMastered`.

### 3.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| PO1 | critical | The course has no functional playouts (see P2). The Endgame course's purpose ("convert winning positions") is unmet |
| PO2 | high | `PlayoutScreen` has no completion criteria, so it cannot be a course step. Depth 4 / 180 ms gives noisy mistake calls (a false "slip" in quiet positions) |
| PO3 | med | Endgame mistake detection is skipped when not on native Stockfish (`endgames_screen.dart:528`), which covers web and fallback engines |
| PO4 | med | No hint (lightbulb) or "recap playouts" concept; no 1-of-3 progress |

### 3.4 "Pro" improvements
- A `PlayoutRunner`, shared by the course, endgame drills and Today's Workout, with:
  - goal predicates: `mate | promote | tablebaseWin | reachEval(cp) | holdDraw(nMoves, tablebaseDraw) | surviveN`;
  - opponent profiles: `perfect` (tablebase/Stockfish best), `humanlike(elo)` (Stockfish skill plus a candidate-sampling temperature, offline, so a Maia-like feel without a network), `stubborn` (maximises DTM/DTZ, for endgames);
  - mistake judge: Syzygy WDL drop (≤ 7 pieces), else eval drop ≥ max(150 cp, 25% of the advantage) at depth ≥ 12, or a time-boxed 300 ms; for mate goals, a DTM regression of more than 2 is an "inaccuracy" (Lotus does not grade DTM; this is a Pro differentiator);
  - mistake UX: pause, explain in one sentence (template driven by the motif detector, e.g. "you allowed the king to escape the box"), show the refutation, then retry from before the mistake;
  - stars: 3 for clean, 2 for ≤ 1 hint or retry, 1 for completed;
  - a "model solution" replay of the authored line plus its `reasons[]`.
- Adaptive difficulty: if two playouts in a row fail, switch the opponent to `humanlike(-200)` and offer a guided replay. If the learner gets 3 stars quickly, offer a harder variant (fewer pieces or the "stubborn" opponent).

### 3.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-14 | Extract `PlayoutRunner` (goal predicates, mistake judge, opponents, stars) from `EndgamePlayScreen` and `PlayoutScreen` | new `lib/features/playout/playout_runner.dart`, refactor `endgames_screen.dart:443-620`, `playout_and_position_lab_screen.dart:165-300` | L | P0 | Unit tests: KQvK mate success; a blunder into a draw is flagged by Syzygy; a WASM/web fallback still flags drops of ≥ 300 cp |
| LC-15 | Embed playouts in the lesson player as steps (`playable_exercise` → `playout`; goal from authoring, or for legacy data derived from tablebase/eval: win if WDL=win or eval ≥ +500, else draw) with the 1/3 progress UI | `lotus_lesson_player.dart`, `PlayoutRunner` | M | P0 | The 206 reference playouts cannot be completed by one move; completing all 3 marks the lesson done |
| LC-16 | Lightbulb hint (best-move arrow, costs a star) and pause/explain/retry flow on mistakes | `PlayoutRunner` UI | M | P1 | A mistake shows the recommended move and lets the learner retry from before it |
| LC-17 | Human-like opponent profile (skill plus temperature sampling over the top N moves) for "advantage" playouts | `lib/core/engine/chess_engine_service.dart` | M | P2 | At equal material vs `humanlike(800)`, a 1000-rated test bot wins about 60–70% in simulation |

---

## 4. Course structure: sections, cups, checkpoints, navigator, flow and interstitials

### 4.1 How Lotus does it
- Source map:
  - `course/{course.dart, chapter.dart, section.dart, sections.dart, cup.dart, foundations_checkpoint.dart, availability.dart, completion_handler.dart, course_flow.dart, course_navigator.dart, course_interstitials.dart, course_type.dart}`;
  - `course/ui/{course_overview_*.dart, section_intro_view.dart, session_start_view.dart, course_summary.dart, elo_level_view.dart}`;
  - `widgets/course_path/{item_snake, node_ring, path_node, start_bubble}.dart`.
- Classes: `CourseCup`, `SystemLineCupItem`, `generateCupLesson`, `currentCup`, `inCup`, `cupItem`, `FoundationsCheckpoint`, `checkpoints`, `CourseFlow`, `CourseFlowFlags`, `CourseNavigator`, `CourseInterstitial(s)`, `SectionIntroInterstitial`, `SubSummaryInterstitial`, `StreakInterstitial`, `EloInterstitial`, `AchievementInterstitial`, `StopAtLockedInterstitial`, `RatingInterstitial`, `NotificationsAskInterstitial`, `SectionSkip`, `isLocked`/`nextItemIsLocked`/`canUnlock`, `EloBucket`, `EloMilestone`.
- Strings:
  - `lesson_onboarding_cup_1/2` "This is the cup, the collection of all exercises from this section. Complete the cup to reinforce your knowledge once more";
  - `checkpoint_start/the_rules/the_first_wins/the_advantage/the_whole_game`;
  - `your_elo_level`, `elo_level`, `chapter_with_index`, `section_label`, `course_skip_section*` ("This is too easy for me… counts as done");
  - `endgame_chapter_reset_confirmation`;
  - `end_of_foundations_course_description`, `end_of_endgame_course_description`;
  - `recommend_foundations_first`.
  - Icons: `cup_active/inactive.svg`, `lesson_active/inactive/next/finish.svg`, `lock_*.svg`.
- Inferred flow:
  - Opening a section shows its intro card (the `introduction[]` lines).
  - The path then runs lesson → exercises → (playouts) → next lesson, with the next node locked until the previous is done or the section is skipped.
  - The section ends with a **Cup** built from that section's exercises.
  - Crossing a Foundations checkpoint (after cumulative sections 4, 10, 18 and 27) shows an Elo interstitial ("Your Elo Level").
  - Foundations interleaves endgame_1 and endgame_2 into the beginner chapters.

### 4.2 How ChessMind does it now
- Two navigators that disagree:
  1. `CoursesScreen` (`lib/features/courses/courses_screen.dart:18-241`):
     - 14 linear chapters as `ExpansionTile`s (`:319-474`);
     - "Continue" = the first unfinished lesson globally (`:53-58`);
     - hard-coded '14 Chapters' (`:77-78`);
     - no locks, no section intros, no cup, playout or checkpoint nodes.
  2. The Train home ladder (`lib/features/train/train_home_screen.dart:533-1115`):
     - a snake path per *chapter* labelled "FOUNDATIONS, SECTION n" (`:966-968`), including endgame chapters;
     - start chapter = the Elo bracket (`:720-727`, `player_calibration_service.dart:63-94`);
     - `isPractice = i.isOdd` (`:1087-1088`, a heuristic that mislabels e.g. `stalemates`).
- `LotusCourseSection.introduction` is loaded (loader `:150-153`) but **never shown** (grep finds no caller).
- Chapter titles (loader `:208-223`) misdescribe their content. For example `beginner_7` is called "Tactical Motifs I" but holds advanced mates, repetition and play_3; `endgame_3` is called "Edge Pawns & Opposition" but holds edge pawns, K+R mate and the square rule, with no opposition.
- The `foundations` metadata in its own asset (order and checkpoints) is ignored.
- Checkpoints exist only in the legacy course (`courses_controller.dart:309-319`), where any one lesson in a checkpoint chapter marks the checkpoint done. The `checkpoint_1` achievement (`ranks_and_badges.dart`) can never be earned on the Lotus-data course.
- Sync placeholders are always empty: `completed_foundations`, `completed_cups` (`app_storage.dart:1157-1158`).

### 4.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| N1 | **critical** | "Continue" (`courses_screen.dart:53-58`) and the ladder's active node (`train_home_screen.dart:730-741`) pick the first unfinished lesson. Combined with P1, every user is sent to the unsolvable `the_rook_exercise` |
| N2 | high | No cups (end-of-section consolidation) and no checkpoints with Elo levels: the motivational spine of Foundations is missing |
| N3 | high | Wrong pedagogical order: beginners hit opening traps and gambits (`beginner_8`) before learning K+Q mate (`endgame_1`), because the Foundations interleave is ignored |
| N4 | med | Section intros are never shown, and there is no section-complete summary or interstitial |
| N5 | med | Two inconsistent course UIs with different "current position" logic; "Section" is used for chapters; Elo brackets up to 2100 are claimed for endgame chapters (`player_calibration_service.dart:63-77`), contradicting the Foundations "→ 1000" positioning |
| N6 | med | No locking or soft gating. Free access is fine for a Pro app, but there is no "test out" and no "mark section done" either, so progress and entry point cannot be expressed |
| N7 | low | `isPractice` odd/even heuristic; misleading chapter titles |

### 4.4 "Pro" improvements
- **One** `CourseNavigator` service (pure Dart, testable). It owns:
  - the path order (Foundations interleave; Endgames recommended after Foundations);
  - unit states `locked|available|current|done|skipped|tested-out`;
  - the entry point;
  - next-action resolution, consumed by both the Courses tab and the Train ladder.
- **Cups v2, "كأس القسم / Section Cup":** an adaptive mix of up to 12 tasks drawn from the section's exercises:
  - first-try failures first;
  - new isomorphic variants generated from the same template (e.g. a different square for a route task, a mirrored fork) so learners cannot just memorise;
  - pass ≥ 80% to earn the cup, with gold, silver and bronze.
- **Checkpoint exams:** a 10-task mixed exam plus one playout at each Foundations stage boundary. Passing unlocks an "Elo Level" milestone card with an honest wording ("مستوى تقريبي / approximate level") and a calibrated band from §7.
- **Test-out:** "This is too easy" launches a 5-task section quiz. ≥ 4/5 skips the section with credit; otherwise suggest the weakest lesson. This beats Lotus's honor-system skip.
- Interstitials as a queue (`CourseInterstitialQueue`): section intro → section summary (accuracy, time, stars) → cup → checkpoint/Elo → streak/achievement. Each can be dismissed and shown once.

### 4.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-18 | `CourseNavigator` (path order, unit states, next action, entry point), used by `CoursesScreen` and the Train ladder; delete the duplicate logic | new `lib/features/courses/course_navigator.dart`; `courses_screen.dart:52-97`; `train_home_screen.dart:713-1115` | M | P0 | Both UIs show the same "next" unit; the Foundations order matches the authored path; unit tests |
| LC-19 | Section intro interstitial and section summary | new `section_intro_view.dart`, `section_summary_view.dart` | S | P1 | Intro is shown once per section; summary shows accuracy, stars and time |
| LC-20 | Cups: generator, UI node and persistence (`completed_cups` synced) | new `cup_generator.dart`, `app_storage.dart:1157-1158`, server `sync_merge.py` | M | P1 | A cup appears after the last unit of a section; ≥ 80% earns it; syncs across devices |
| LC-21 | Foundations checkpoint exams and Elo-level milestone screen; fix the legacy rule "any lesson completes the checkpoint" | new `checkpoint_exam.dart`, `courses_controller.dart:309-319`, `ranks_and_badges.dart` (`checkpoint_1`) | M | P1 | 4 checkpoints at stage boundaries; `checkpoint_1` achievement reachable |
| LC-22 | Test-out skip for a section | navigator, quiz runner | S | P1 | Skip marks the section `tested-out` only after ≥ 4/5 |
| LC-23 | Path UI: one snake path per section with node types (lesson, exercises, playouts ×3, cup, checkpoint) and a start bubble; RTL-mirrored path | `train_home_screen.dart:1802-2050` (reuse), `courses_screen.dart` | M | P1 | Golden tests in LTR and RTL; node icons distinguish types |

---

## 5. Repetition and step scheduling

### 5.1 How Lotus does it
- Source map: `course/repetition_scheduler.dart`, `course/course_repetition.dart`, `learning/step_scheduler.dart`, `learning/flash/{flash_controller, flash_sources, learning_flash_positions, flash_voice_cue}.dart`, `learning/flash_deck.dart`, `logic/exercise/{session.dart, session_item_selection.dart, course_items.dart}`, `course/ui/{course_session.dart, session_start_view.dart, course_flashposition_view.dart}`.
- Classes and fields: `CourseFlashcardRepetitionHandler`, `ExerciseRepetitionRecord`, `FlashcardRepetitionItem`, `RepetitionItem/Step/ChoiceStep/SummaryStep`, `RepetitionConfidenceLevel`, `repetitionInterval`, `repetitionSchedule`, `mergeRepetitionSchedule`/`syncRepetitionSchedule`, `PositionConfidence.computeConfidence/isCorrectEvent/mistakeScore`, `fiveMinutesConfidence`, `oneMonthConfidence`, `shouldRecommendRepetition`, `getCompletedRepetitionItems`, `SessionItemSelection`, `CourseSessionItemType`, `recapLessons`, `recapPlayouts`.
- Strings:
  - `lesson_onboarding_lesson_repetition` "Repetition Mode, using spaced repetition for long-term memory";
  - `session_strengthen_subtitle` "Solidify your knowledge by training completed lessons";
  - `session_discover_subtitle`, `session_continue_or_switch_to_discovery`;
  - `session_suggestion_explanation` "A short rehearsal will lock in what you've learned";
  - `session_nothing_more_rehearse`, `session_new_positions`/`session_positions_trained`;
  - `session_footnote_discover/rehearse`.
  - The confidence ladder from the openings mastery strings: 5 min, 30 min, 2 h, 8 h, 24 h, 3 d, 7 d, 1 month. **(inferred: the course uses the same `PositionConfidence` ladder.)**
- Step scheduler (inferred from the `learning_feedback_*` strings): guided (green arrow) → unguided → review difficult moves → "a last time" replay.

### 5.2 How ChessMind does it now
- **No spaced repetition for course content at all.** SM-2 exists only for openings (`app_storage.dart:879-923,1604-1640`) and game-mistake flashcards (`lib/features/train/mistake_flashcards_service.dart`).
- "Flash Positions" (`lib/features/train/flash_positions_screen.dart:63-95`) are 8 **random** rating-band puzzles with a 12 s timer, unrelated to anything the learner studied, and not scheduled.

### 5.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| R1 | high | Learning is not consolidated: no rehearsal of completed lessons and no Strengthen/Discover choice. Retention for 0–1000 learners depends on this |
| R2 | med | Flash Positions isn't tied to the curriculum, so it doesn't reinforce anything taught |

### 5.4 "Pro" improvements
- **Concept-level mastery model.** Every task carries `concept_tags`. Track recall per item with an FSRS-style or Leitner-8 ladder (5m → 30m → 2h → 8h → 1d → 3d → 7d → 30d) and per-concept mastery (a recency-weighted success rate). Lotus tracks positions; we track **concepts**, which enables:
- **Cross-feature remediation.** Game-review blunder motifs (`auto_blunder_service.dart`, `move_explainer_service.dart`) map to concepts. For example, "You missed a fork twice this week" schedules fork exercises and their lesson recap into Today's Workout.
- Isomorphic variants on review, so learners can't memorise the answer.
- Step scheduler for multi-move tasks: guided → unguided → review misses → final run (mirroring the Lotus openings flow, applied to course exercises).

### 5.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-24 | `CourseRepetitionScheduler` (8-step ladder, per item and concept, offline-first, synced) | new `lib/features/courses/repetition/{scheduler.dart, store.dart}`, `app_storage.dart` sync, server `sync_merge.py` | M | P1 | Unit tests on interval progression and lapse reset; merge is conflict-free (max-progress wins) |
| LC-25 | Strengthen vs Discover session start, with a due count and recommendation | new `session_start_view.dart`, Train home | S | P1 | When ≥ 5 items are due, Strengthen is recommended; the footnote explains the choice |
| LC-26 | Re-base Flash Positions on due course items (and game mistakes), with a random fallback only when nothing is due | `flash_positions_screen.dart:63-95` | S | P1 | The deck contains due items first |
| LC-27 | Game-mistake → concept mapping feeding the scheduler | `auto_blunder_service.dart`, scheduler | M | P2 | A blunder tagged "fork" schedules ≥ 2 fork tasks the next day |

---

## 6. Voice-over for lessons

### 6.1 How Lotus does it
- Source map: `learning/lesson/{course_voice_pack, course_voice_store, lesson_voice, lesson_voice_clips, lesson_voice_plan, voice_toggle}.dart`, `course/course_voice_prefetch.dart`, `learning/flash/flash_voice_cue.dart`.
- Strings: `CourseVoiceStore evict`, `CourseVoicePrefetch plan failed`, `VoiceManifest`, `VoiceUnit`, `headerVoice`, the CDN `https://voice.lotus-chess-edge.net/course_voice`, and `whats_new_3_1_4_voice_*` ("Over 2,800 Foundations and Endgames texts, voiced in 6 languages… mute the voice at the top right").
- Lotus streams pre-recorded clips per text from a CDN, prefetches a lesson's plan (`LessonVoicePlan`), and evicts with an LRU store. `review_voice` is a separate review-narration asset.

### 6.2 How ChessMind does it now
- Device TTS through a platform channel (`lib/core/audio/voice_coach_service.dart:11-60`). Lesson auto-read requires `voiceAutoRead`, **which defaults to false** (`app_storage_settings.dart:128`; player `:103-107`).
- The app-bar toggle flips `voiceCoachEnabled`, not auto-read (`lotus_lesson_player.dart:681-702`). Turning voice "on" reads one step, and the next steps stay silent.
- The only pre-recorded audio is 60 generic coach clips per language (`assets/audio/voice/{ar,en}`, `manifest.json`), including `lesson_start`/`lesson_complete`. There is no lesson narration.
- Arabic TTS quality depends on the device (many Android devices lack an offline Arabic voice), and the lesson Arabic has no diacritics, which hurts pronunciation.

### 6.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| V1 | high | Lessons are silent by default, and the toggle semantics are wrong. Lotus advertises "courses you can hear" |
| V2 | med | No pre-recorded narration; Arabic TTS is unreliable offline |
| V3 | low | The `lesson_start` clip is cut by TTS `stopAllVoiceClips` |

### 6.4 "Pro" improvements
- **Offline, Arabic-first narration packs.** Every authored text has `ar_tts` (fully vocalised Fusha). The team already produced a "studio Fusha … full Tashkeel" pack (commit `59687eb`), so the same pipeline can render about 3,000 clips per language at build time. Ship them as **per-chapter downloadable packs** (Opus 24–32 kbps, ≈ 4–6 MB per chapter) that work fully offline. Lotus streams from a CDN.
- Word-level highlighting synced to the audio (timings exported by the TTS pipeline as JSON). This also helps reading-skill accessibility.
- Speed control (0.8×/1×/1.25×), "voice only on new content", and an optional Egyptian-dialect pack for kids (the git history mentions AR-EG).
- Fallback order: pack clip → device TTS (if a voice exists) → silent, with a one-time toast.

### 6.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-28 | Fix the semantics: lesson voice toggle = `lessonVoiceEnabled`, default ON for new installs; auto-advance optional; don't cut the start clip | `lotus_lesson_player.dart:103-127,681-702`, `app_storage_settings.dart:127-128` | S | P0 | Voice persists across steps after the toggle; widget test |
| LC-29 | Narration pipeline: `voice_id` per text, batch TTS render (ar Fusha with tashkeel, en), manifest plus per-chapter packs | `tools/voice_build/`, `assets/voice_packs/` or on-demand download | L | P1 | 100% of chapter-1 texts have clips; offline playback; pack size ≤ 6 MB per chapter |
| LC-30 | `LessonVoicePlayer` with prefetch of the next 3 steps, LRU cache and synced text highlight | new `lib/core/audio/lesson_voice_player.dart` | M | P1 | No gap above 300 ms between steps; highlight follows the audio |

---

## 7. Onboarding: proficiency quick check, entry point, Foundations plan and Elo projection

### 7.1 How Lotus does it
- Source map: `onboarding/{flow, onboarding_choice, onboarding_answers, foundations_plan, card_onboarding, starting, launch_interstitials}.dart`, `course/ui/{proficiency_test, endgame_onboarding, elo_level_view}.dart`.
- Classes and fields: `ProficiencyQuestion`, `ProficiencyTestView`, `EntryPointAvailability`, `setEntryPoint`, `isBeforeEntryPoint`, `sectionsAfterEntryPoint`, `placeDefaultEntryPoints`, `placeEndgamesFromLateRating`, `_course_entry_point_section4`, `FoundationsPlanView`, `EloStep`, `EloMilestone`, `EloBucket`, `Level after day {n}`.
- Strings:
  - `onboarding_choice_*`: Foundations / Endgames / Openings, each with an audience badge (`best_for_under_1000_elo`, `best_for_800_1800_elo`, `best_for_over_1200_elo`);
  - `proficiency_intro_description`;
  - 5 questions: `proficiency_question_piece_movement` (yes/no), `_pawn_promotion` (yes/no), `_can_win_as_white` (board), `_can_draw_as_white` (board), `_knight_pinned` (board);
  - `proficiency_entry_point_description` "we recommend starting with Section {section}", `your_entry_point`;
  - `foundations_plan_title_*` "From zero to 1,000 Elo Level in {weeks} weeks", `foundations_plan_week`, the four checkpoint outcome sentences, `foundations_plan_footnote` "Based on {count} lessons a day";
  - `elo_projection` "If you continue doing {count} lessons a day you'll reach {elo} Elo Level by {date}";
  - `paywall_title_foundations` "beginner to 1,000 Elo in 10 minutes a day";
  - `beginner_onboarding_*` and `endgame_onboarding_*` story cards (mini-boards: "The rook moves in straight lines", "Build the 'bridge'").

### 7.2 How ChessMind does it now
- `OnboardingScreen` (`lib/features/auth/onboarding_and_auth_screen.dart:26-1084`):
  - Step 0 (`:398-603`): link Chess.com/Lichess (calibration from rating and last 50 games), "Start from Zero (Stage 1)", or "Placement Test";
  - Step 1 reveal (`:605-930`) shows a projection hard-coded to `totalItems: 162, lessonsPerDay: 2` (`:615-621`);
  - no course or focus choice and no daily goal.
- Placement test (`lib/features/train/placement_test_screen.dart`, `placement_and_roadmap.dart:135-408`):
  - experience band, play style, then 8 tactic positions (650–1860 "Elo");
  - one try each, no partial credit; with a hint used the answer still counts (`placement_test_screen.dart:69-88`);
  - 75/25 blend into an Elo, then `recommendedChapterIndexForElo` (`player_calibration_service.dart:63-94`).
  - `savePlacementResult` gives **+40 XP on every retake** (`app_storage.dart:503-520`).
- **Three inconsistent placement mappings:** `startingSectionForElo` (`placement_and_roadmap.dart:291-296`, synced to the server at `app_storage.dart:1290`), `recommendedChapterIndexForElo` (13 Elo bounds up to 2100), and `kLearningRoadmapStages` (6 stages with their own bands, `:441-526`).
- `effectiveElo = placementEstimatedElo ?? puzzleElo` (`app_storage_models.dart:447-448`): a one-off placement result overrides real progress forever.
- Elo projection (`placement_and_roadmap.dart:553-593`): `gain90d = lessonsPerDay*35+45`, `weeks = remaining/(daily*7)` clamped to 2–16. Arbitrary, with no date and no link to checkpoints.

### 7.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| O1 | high | **Placement Q8 is wrong** (`placement_and_roadmap.dart:263-278`). In `6k1/6p1/6K1/8/8/8/5r2/4R3 w`, Re8+ Rf8 Rxf8+ is answered by **Kxf8** (verified with python-chess). There is no mate, yet the item claims "forced mate in 2" and scores Re8+ as the only right answer |
| O2 | med | Q7's explanation says "pushing e7 draws", but the pawn is blocked by its own king on e6, so the move is impossible. Q6 (Bg4) is a quiet move with several equal alternatives, which is a poor single-answer item |
| O3 | high | No entry point into the course. Placement sets a "stage" used only by the ladder default, while Courses "Continue" ignores it. Three different stage mappings. Absolute beginners are shown tactics puzzles instead of "do you know how pieces move?" |
| O4 | med | `effectiveElo` is frozen at the placement value, so recommendations never advance with real improvement |
| O5 | med | No course choice (Foundations/Endgames/Openings) and no daily goal; the projection and Foundations plan are not evidence-based and have no target date |
| O6 | low | Placement retake farms +40 XP and a streak day |

### 7.4 "Pro" improvements
- **Adaptive quick check (about 2 minutes, at most 8 items, CAT-style).** It starts with 2 self-report items (moves, promotion) and branches:
  - board items for rules (castle legality, en passant, stalemate recognition);
  - then hanging piece, fork, mate-in-1, K+Q mate, the square rule;
  - each item maps to a **section** (entry point) rather than a vague Elo.
  - Output: an entry point, with the earlier sections marked `tested-out`, and an initial per-concept mastery prior (feeds §5).
- Choosing a focus (Foundations / Endgames / Openings / "Analyse my games") with honest audience bands. Online-account calibration (already built) is a ChessMind advantage. Use it to *suggest* rather than force.
- **Personal plan:** the learner picks a daily goal (5, 10, 15 or 20 minutes). The plan lists the 4 Foundations stages with week numbers derived from the authored `est_minutes` and the goal, plus target dates (Hijri/Gregorian display option for Arabic users).
- **An honest projection:** after 7 days, re-estimate pace from actual minutes per day and accuracy. Show a range ("≈ 850–950 by 12 Mar") labelled "مستوى تقريبي / approximate level", sourced from checkpoint results and the puzzle/playout Elo rather than lesson counts.

### 7.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-31 | Fix placement items Q8 (replace with a real forced line verified by the validator), Q7 text and Q6 accepted set; add the python-chess check to CI | `placement_and_roadmap.dart:225-278`, `tools/course_build/validate.py` | S | P0 | The validator proves each accepted move is best within 50 cp and that the claimed mates are forced |
| LC-32 | Unify placement → one `EntryPoint` (section id) consumed by `CourseNavigator`; delete `startingSectionForElo` and `recommendedChapterIndexForElo`, or derive them from it | `placement_and_roadmap.dart:281-296`, `player_calibration_service.dart:63-103`, `app_storage.dart:1290`, navigator | M | P0 | One function maps results to a section; the Courses CTA and the ladder both start there |
| LC-33 | Adaptive quick check with rules items and section mapping; set `tested-out` sections | rewrite `placement_test_screen.dart`, `placement_and_roadmap.dart` | M | P1 | A beginner who answers "no" to piece movement lands on section 1 within 2 items; the median completion time is under 2.5 minutes |
| LC-34 | Onboarding: focus choice, daily-goal picker, Foundations plan screen with weeks and dates | `onboarding_and_auth_screen.dart:398-930`, new `foundations_plan_view.dart` | M | P1 | The plan recomputes when the goal changes; RTL golden test |
| LC-35 | Evidence-based projection (pace from trailing 14 days plus checkpoint and puzzle/playout performance) with a range; `effectiveElo` decays the placement prior toward the measured Elo | `placement_and_roadmap.dart:528-593`, `app_storage_models.dart:447-448` | M | P2 | The projection shows a range and a date; after 20 rated puzzles the placement weight is under 30% |
| LC-36 | Placement XP only on the first completion | `app_storage.dart:503-520` | S | P1 | Retake gives 0 XP; unit test |

---

## 8. Today's Workout and daily training

### 8.1 How Lotus does it
- Source map: `logic/training/daily_training.dart`, `logic/exercise/{session, session_item_selection, course_items}.dart`, `views/session_sumary.dart`, `course/ui/course_summary.dart`.
- Classes and fields: `DailyTraining`, `dailyTrainingChanged`, `FocusWorkout`, `workoutPosition`/`allWorkoutPosition`, `lockTodaysWorkout` (icon `lock_todays_workout.svg`), `recapLessons`/`recapPlayouts`, `SessionSummaryStep`, `SubSummaryStep`, `NextUpStep`.
- Strings: `todays_workout`, `training_that_adapts_to_you`, `daily_puzzles`, `daily_analysis`, `session_*` (see §5).
- **(inferred)** Today's Workout is an adaptive session of positions drawn from completed content (recap lessons and playouts) plus new material. It is locked until enough content exists, or for premium.

### 8.2 How ChessMind does it now
- The "Today's Workout" card (`train_home_screen.dart:804-963`) shows `PlayerGuidedPlan` steps (`lib/features/account/guided_coach_plan.dart:470-525`): fix mistakes, review a game, play a calibration game, tactical drills, a guided lesson, a weak opening, chained with optional locking.
- Step completion is stored under `guided_chain_done_<date>`, and `_todayKey` is evaluated when the provider builds (`:144-147,529,535-541`).
- Strengths: it uses the learner's real games and openings, which Lotus's course workout does not.
- Gaps: it never includes course spaced-repetition items (none exist) or playout recaps, has no time estimate or goal, and has no session summary.

### 8.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| W1 | med | The workout isn't adaptive to course retention and has no duration or goal. Completing "guided_lesson" by finishing *any* lesson can be trivial |
| W2 | low | The provider's date key is captured at build time, so after midnight without a restart, yesterday's completions still show |

### 8.4 "Pro" improvements
- **A 10-minute composed workout (the default; it scales with the daily goal):**
  1. Warm-up: 3 due course items.
  2. Discover: 1 new unit at the entry point.
  3. One playout recap (the lowest-star playout).
  4. Fix: 2 tasks from the latest game mistakes.
  5. Optional bonus: the daily puzzle.

  Each block shows estimated minutes. The whole session runs offline. An end summary shows NEW/TRAINED counts, accuracy, streak progress and the "next up" item.
- "Focus workout": the learner chooses one concept (e.g. pins) for a 5-minute drill drawn from that concept's lesson, cup and puzzle pool.

### 8.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-37 | `WorkoutComposer` (due items + new unit + playout recap + mistake fixes, time-boxed) and a session runner with a summary | new `lib/features/train/workout/{composer.dart, session_screen.dart}`, `train_home_screen.dart:804-963`, `guided_coach_plan.dart` | L | P1 | The session's total estimated time is within ±20% of the goal; works in airplane mode; the summary shows NEW/TRAINED counts |
| LC-38 | Midnight rollover for the guided chain (recompute the key on resume or on a timer) | `guided_coach_plan.dart:535-541` | S | P2 | After a simulated midnight, the step state resets |

---

## 9. Streak, streak calendar and recovery

### 9.1 How Lotus does it
- Source map: `logic/training/{streak, training_streak, streak_completion_view, year_bitmap_encoding}.dart`, `logic/training/streak_calendar/{calendar_run, dotted_ring, streak_calendar, streak_day_cell, streak_fill, streak_month}.dart`, `widgets/streak_progress.dart`.
- Classes and fields: `StreakCompletionType`, `canMakeStreakProgress`, `streakIsCompleted`, `setStreakCompleted`, `streakStartAndScore`, `streakStartIsRecovery`, `_RecoveredStreak`, `recoveredStreakScore`, `migrateLegacyStreakReturningRecovery`, `canSaveStreak`, `reachedYesterday`, `reachedTheDayBeforeYesterday`, `StreakDayReveal`, `StreakWeekCard`.
- Strings:
  - `streak_score_explanation`: +1 per trained day, −1 per missed day, reset at 0;
  - `streak_reach_count` "Learn a new line or solve a puzzle to reach a {count} day streak!" (a meaningful action is required);
  - `streak_complete_yesterday_prompt` "Train a bit more to complete the streak for yesterday", and `streak_completed_yesterday`, which together suggest **earned** recovery by extra training today **(inferred)**;
  - `streak_recovered_lost_streak` (migration recovery), `streak_was_born_message`, `streak_week_overview_message`;
  - `days_trained`, `streak_misses`, `best_streak`.
  - Calendar: a month view with continuous run fills and dotted rings; full history encoded as a year bitmap.

### 9.2 How ChessMind does it now
- The forgiving score model is the same as Lotus's (`lib/features/profile/player_rarity.dart:180-216`), applied in `_recordTodayActivity` (`app_storage.dart:200-226`). **Any XP event counts**: a failed puzzle, replaying a lesson (+5), a placement retake.
- Recovery: a one-tap button (`train_home_screen.dart:922-959`) that restores yesterday's day at most once every 7 days, only if the day before was trained (`player_rarity.dart:221-266`; QA H8 fix).
  - Edge case: after a miss and then training today, recovery yields score+1 where the correct value is +2, because yesterday's −1 decay is never reversed. Low.
- Calendar: a 16-week heat map (`ranks_and_badges.dart:456-499`, `profile_screen.dart:141`). `trainedDates` is trimmed to 90 days (`app_storage.dart:214-217`).

### 9.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| S1 | med | No minimum daily activity: one failed puzzle keeps the streak, which undermines the habit loop and the rarity tiers that depend on the streak |
| S2 | med | Recovery is free (1/7 days) rather than earned, and there is no "streak born" or weekly milestone interstitial |
| S3 | low | The off-by-one in recovery; the calendar is limited to 16 weeks and 90 stored days (no best-streak history audit) |

### 9.4 "Pro" improvements
- **The daily goal defines a streak day.** The day counts when the goal is met (default 5 minutes, or 1 lesson, or 3 puzzles solved). A ring shows progress.
- **Earned repair:** a missed day can be repaired by doing 2× the goal today, within 48 h, at most twice per month. A "freeze" is earned by a 7-day run. Both are transparent in the calendar (a "repaired" dotted ring).
- **Context-aware reminders:** an optional Ramadan mode moves reminders after iftar, plus "travel mode". Data stays local; the server only receives the daily bitmap.
- Year bitmap storage (365 bits per year) synced to the server, with a month calendar UI showing runs.

### 9.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-39 | Daily goal and qualifying-activity rules; `_recordTodayActivity` adds goal progress, and the streak increments only when the goal is met | `app_storage.dart:200-226`, `player_rarity.dart:180-216`, settings | M | P1 | A failed puzzle alone doesn't count; tests for goal thresholds |
| LC-40 | Earned repair (2× goal within 48 h) replacing the free button; fix the off-by-one | `app_storage.dart:230-274`, `player_rarity.dart:221-266`, `train_home_screen.dart:922-959` | S | P1 | The repair UI shows progress toward 2×; property test: the streak can't grow without qualifying days |
| LC-41 | Year-bitmap persistence and month calendar with runs; "streak born" and weekly interstitials | `app_storage.dart:214-217`, `profile_screen.dart:141`, new `streak_calendar.dart` | M | P2 | 2+ years of history kept in ≤ 100 bytes per year; RTL month layout |

---

## 10. Achievements and ranks earned through learning

### 10.1 How Lotus does it
- Ranks: Beginner, Novice, Apprentice, Adept, Graduate, Expert, Master, Grandmaster, Legend (`achievement_*` strings; icons `assets/icons/achievements/{name}_{active|inactive}[_in_course].svg` plus `starter.svg`).
- These are **opening ranks** earned by learning the "Top N positions" of openings (`new_achievement_learned_rank_prefix`, `rank_progression_info` "goes up once one White and two Black openings reach the next rank", `learning_feedback_rank_test_intro` "rank test… up to 50 positions").
- Course progress is shown as checkpoints and Elo level. Rarity goals (`rarity_goal_games/streak/elo`) are separate.

### 10.2 How ChessMind does it now
- `ranks_and_badges.dart:25-120`: 10 ranks reusing the same names, but **driven purely by XP** (`rankForXp`, `:259-287`). XP is farmable: lesson replays +5 (`app_storage.dart:359-380`), placement +40, and the QA-listed N5 Undo/resign loop. The order also differs from Lotus (Graduate comes before Adept).
- Achievements (`:289-440`) are threshold badges. `checkpoint_1` can't be reached on the current course (§4).

### 10.3 Gaps and defects
| # | Severity | Finding |
|---|---|---|
| A1 | med | XP-driven ranks reward grinding rather than learning; replay XP and placement XP inflate them |
| A2 | low | `checkpoint_1` unreachable; rank names mirror Lotus's ladder (generic words, but the identical 9-name set plus "starter" reads as derivative; consider ChessMind-original Arabic-first names) |

### 10.4 "Pro" improvements
- Course ranks earned by **demonstrated mastery**: passing checkpoint exams, earning cups, 3-star playouts and retention (concept mastery ≥ 0.8 after 7 days). XP stays a "level" number for fun but doesn't decide rank.
- Original rank identity, e.g. Arabic-first names inspired by chess history ("بيدق، فارس، فيل، رخ، وزير، شاه"), with our own emblem art (the existing `RankShieldEmblem` painter).
- Badges tied to the curriculum: "Section Cup gold ×5", "Converted 10 winning endgames without a mistake", "Recalled 50 positions after 30 days".

### 10.5 Tasks
| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-42 | Remove repeat-completion XP (0 instead of +5) and cap XP per unit per day | `app_storage.dart:359-399` | S | P0 | Replaying a lesson gives no XP; test |
| LC-43 | Mastery-based course ranks (checkpoints, cups, stars, retention) with original names and emblems; XP becomes a level | `ranks_and_badges.dart:25-287`, `profile_screen.dart`, `train_home_screen.dart:309-503` | M | P2 | Rank changes only on mastery events; migration keeps current users at ≥ their equivalent rank |
| LC-44 | Curriculum badges and a fix for `checkpoint_1` | `ranks_and_badges.dart:289-440` | S | P2 | Every badge is reachable in a scripted e2e run |

---

## 11. Endgame course specifics

- **Lotus:** 7 chapters × 3 sections. Each lesson has 4–11 key positions and 3 playouts. `recommend_foundations_first` applies. Separate onboarding (`endgame_onboarding_*`, "Simple start… mating with two queens"), `endgame_chapter_reset_confirmation` (resets the chapter and all later ones), `endgame_level_state.dart` (synced), and `placeEndgamesFromLateRating` **(inferred: stronger players get a later entry point)**. The beta `endgame_8` adds strict model lines with `reasons[]` and `alternatives[]`.
- **ChessMind:** the endgame chapters are the last 7 of the linear course, with no separate entry, onboarding or reset. A separate 60/64-drill product (`endgames_screen.dart`, `assets/data/endgames_60.json.gz`) has a real playout engine but isn't linked to the course lessons.
- **Pro:** one Endgame course built on the drill engine.
  - Every playout is Syzygy-graded (≤ 7 pieces) with DTM-aware "precision" stars.
  - "Model line" replay with reasons, authored in Arabic.
  - Chapter reset (this chapter only, not all later ones, an improvement on Lotus).
  - Entry point from the quick check or the account rating.

| ID | Task | Files | Effort | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| LC-45 | Endgame course as its own path (entry point, onboarding cards, per-chapter reset), merging the drills into units | navigator, `endgames_screen.dart`, new `endgame_course_view.dart` | M | P1 | The drills appear as playout units; resetting chapter N leaves N+1 untouched |
| LC-46 | Strict model-line playouts (`moves`, `reasons`, `alternatives`) in `PlayoutRunner` | `PlayoutRunner`, schema | M | P2 | Alternatives accepted; reason text shown per move |

---

## 12. Prioritised backlog (all areas)

**P0** (release blockers and broken core):
- LC-01 remove the Lotus assets;
- LC-02 pipeline and anti-copy validator;
- LC-03 original MVP content;
- LC-04 v2 loader and migration;
- LC-06 the `move_to_square` softlock;
- LC-07 `move_to_play` correctness and kingless legality;
- LC-08 key positions as exercises;
- LC-09 fixed orientation;
- LC-14/15 `PlayoutRunner` and in-course playouts;
- LC-18 one navigator and "Continue";
- LC-28 voice toggle semantics;
- LC-31 placement item fixes;
- LC-32 unified entry point;
- LC-42 XP farm fix.

**P1** (parity):
- LC-05, LC-10, LC-11, LC-12, LC-16, LC-19 to LC-26, LC-29, LC-30, LC-33, LC-34, LC-36, LC-37, LC-39, LC-40, LC-45.

**P2** (Pro differentiation):
- LC-13, LC-17, LC-27, LC-35, LC-38, LC-41, LC-43, LC-44, LC-46.

Suggested sequencing:
1. **Week 1:** LC-06, LC-07, LC-08, LC-09, LC-28, LC-31, LC-42, LC-18 (these make the current build coherent for internal QA).
2. **Weeks 2–3:** LC-14 and LC-15 (`PlayoutRunner`), LC-02 and LC-04 (pipeline and schema).
3. **Weeks 3–8 (parallel content track):** LC-03 authoring.
4. **Weeks 4–6:** LC-20, LC-21, LC-24, LC-25, LC-37, LC-39, LC-40 (retention spine).
5. **Then:** voice packs (LC-29, LC-30) and P2.

## 13. Verdict on parity in this area
- **Data parity is about 100%, but only because the content is copied, and it can't ship. Mechanics parity is about 35%.** The lesson player covers explanation steps and puzzles. Three of the seven exercise types are broken (`move_to_square` unsolvable; `move_to_play` and playouts accept any move), and `key_position` is passive. Cups, checkpoints, section intros, Foundations ordering, entry points, course repetition and lesson narration are absent.
- **Retention systems (spaced repetition, workout composition, streak rules) are at about 40%.** ChessMind's game-driven coaching, Syzygy/Stockfish drill engine and Arabic-first stack are real advantages that Lotus lacks, and fixing P0, building `PlayoutRunner` and adding a concept-level repetition model would make this area clearly better than Lotus, once original content replaces the copied course.
