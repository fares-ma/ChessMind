> **[Historical Design Spec — v7.x/v8.0]** Superseded by the final 3-tab (`Learn` / `Play` / `Games`) navigation shell and `v8.9.0+17` implementation (`CHESSMIND_GUIDE.md`, `GLOSSARY.md`, and `chessmind/pubspec.yaml` are authoritative).

# ChessMind Premium UX Redesign & Lotus Parity — Design Document

ChessMind (`chessmind/` Flutter app) will be redesigned from its current cluttered alpha layout into a calm, pure Swiss/Apple minimalist experience modeled after the architecture of Lotus Chess 4.0.6, using a direct 5-tab navigation shell (**التدريب / الألغاز / اللعب / المباريات / الحساب**), a neutral monochrome System Light/Dark palette without gold accents, a calm two-pane tablet layout (`WideReadingColumn` + 60/40 `BoardSplit`), root-cause fixes for chessboard drag/slide animations and Stockfish evaluation contention, unified `.wav` wooden audio, real Lichess OAuth 2.0 PKCE and Chess.com In-App WebView account login with silent 50-game background sync, and a lightweight Windows Desktop interactive Phone/Tablet live preview loop for staged real-time iteration. An interactive clickable prototype of this finalized design is saved alongside this document at [chessmind-ux-redesign-visual.html](chessmind-ux-redesign-visual.html).

---

## Terms

- **Lotus Calm Layout**: A calm, minimalist layout inspired by our REA analysis of Lotus Chess 4.0.6 (`views_main.dart/home_tabs.dart`, `wide_reading_column.dart`, `board_split.dart`): direct task-first tabs with segmented sub-views, a single primary focus card, tactile elevated surfaces, generous whitespace, and a balanced two-pane tablet layout replacing the old 3-column dashboard.
  - *Avoid*: `SplitTelemetryCockpit`, لوحة تحكم مطورين, شبكة الـ Chips.
- **Board Sync Glitch**: The piece-movement defect in `ChessBoardWrapper` and `PlayController` caused by ignoring `viaDragAndDrop` (re-animating dropped pieces), firing `_controller.updatePosition(animate: true)` on unrelated state rebuilds, and running live Coach engine evaluations concurrently with bot move selection on the single Stockfish instance.
  - *Avoid*: مشكلة سرعة عشوائية.
- **Live Preview Loop**: The lightweight Windows Desktop Flutter preview with an interactive Phone / 10" Tablet device frame and sub-second Hot Reload that lets the user watch and steer UI edits in real time.
  - *Avoid*: بناء APK كل مرة.

---

## Why

The user opened the initial Flutter mobile build (`chessmind/`) on a tablet and experienced severe UX, visual, and interaction defects:

- The interface feels "cheap" and crowded ("تصميم بربع جنيه", "الصفحة الأساسية زحمة أوي") rather than calm, simple, minimalist, and premium like Lotus Chess — making it hard even to test the app.
- Some buttons are broken or feel awkward.
- Chessboard piece movement is inconsistent: some moves happen too fast, others too slow, and pieces sometimes get stuck/hang during play.
- Audio feels rough and needs improvement, even though the app itself is lightweight and fast.
- Lichess and Chess.com integration currently forces the user to type a username manually instead of opening a real account sign-in/authorization flow and syncing automatically.
- The user wants a lightweight live emulator/preview setup on Windows so they can visually inspect the app while changes are coded directly and resolve defects together.

---

## Locked decisions

### Q1 — Live Preview & Emulator Workflow

**Decision: Option A — Enable Windows Desktop Preview inside an interactive Phone / 10" Tablet emulator frame (~150MB RAM, sub-second Hot Reload, no tablet cable required).**

| Option | User experience | Technical correctness | Risk | Recurring cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. Windows Desktop Preview with interactive Phone + 10" Tablet + rotation frame** | **good** | **mixed** | **good** | **good** |
| B. Real tablet mirror via `scrcpy` + `flutter run` (USB / Wi-Fi ADB) | good | good | mixed | good |
| C. Install official Android Emulator (Tablet AVD API 34) in `C:\Android\Sdk` | mixed | good | mixed | poor |
| D. Combine Windows Preview for UI + `scrcpy` real tablet check | good | good | good | mixed |

- **Weakest axis of chosen option**: `Technical correctness` (`mixed`) — on Windows Desktop, native Android plugins (`multistockfish` and mobile `sqflite`) require a lightweight desktop compatibility layer (`sqflite_common_ffi` + built-in Dart chess engine fallback + `audioplayers` desktop playback), so final Stockfish/SoundPool verification still happens on Android APK builds.
- **Why rejected options lost**:
  - **B (`scrcpy` + real tablet)**: Requires keeping the physical tablet connected via USB/Wi-Fi ADB during every coding session (`risk: mixed` from ADB/wireless disconnects).
  - **C (Official Android Emulator AVD)**: Heavyweight (~3 GB download, ~3 GB continuous RAM usage, slower cold boot and UI lag — `cost: poor`, `ux: mixed`), contradicting the user's explicit request for a lightweight preview solution.
  - **D (Hybrid Windows + `scrcpy`)**: Unnecessary extra setup friction upfront (`cost: mixed`) when pure Windows Desktop Preview with an interactive Phone/Tablet frame already delivers instant visual feedback.

### Q2 — Visual Design Language & Palette Philosophy

**Decision: Option B — Pure Lotus Swiss/Apple Minimalism with neutral crisp monochrome Light/Dark surfaces (no gold accents), segmented sub-tabs, and a single primary focus card.**

| Option | User experience | Technical correctness | Risk | Recurring cost |
| :--- | :--- | :--- | :--- | :--- |
| A. Lotus Calm Layout with Warm Atelier Gold + Emerald accents | good | good | good | good |
| **B. Pure Lotus Swiss/Apple Monochrome Minimalism (neutral light/dark, no gold, single focus card + segmented sub-tabs)** | **good** | **good** | **good** | **good** |
| C. Keep current Apple Obsidian palette and only clean up 3-column clutter | mixed | good | good | good |

- **Consistency note**: Best/tied on every axis; this choice prioritizes pure calm neutrality and timeless Swiss/Apple restraint (matching Lotus Chess's actual visual DNA) without decorative gold clutter.
- **Why rejected options lost**:
  - **A (Warm Atelier Gold + Emerald)**: Adds ornamental gold accents that diverge from Lotus Chess's clean, neutral monochrome elegance.
  - **C (Keep current Apple Obsidian and just trim cards)**: Leaves the harsh `#000000` background, generic Material borders, and unpolished button styling intact (`ux: mixed`).

### Q3 — Functional Overhaul: Real Lichess/Chess.com Login, Board Movement, and Audio

**Decision: Option A — Complete functional fix: real Lichess OAuth 2.0 PKCE + Chess.com In-App WebView auto-login (with live handle search fallback) + root-cause Board Sync Glitch fix + pure `.wav` instant audio.**

| Option | User experience | Technical correctness | Risk | Recurring cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. Full fix: Lichess OAuth 2.0 PKCE + Chess.com In-App WebView auto-login (with handle search fallback) + board animation/Stockfish queue fix + pure `.wav` audio** | **good** | **good** | **mixed** | **good** |
| B. Lichess OAuth 2.0 + Chess.com handle search with avatar/rating preview (no WebView login) + board/audio fixes | mixed | good | good | good |
| C. Fix UI, board, audio, and buttons first; defer real Lichess/Chess.com login | poor | good | good | good |

- **Weakest axis of chosen option**: `Risk` (`mixed`) — Chess.com does not offer public third-party OAuth registration, so capturing the signed-in username via an In-App WebView (`chess.com/login`) could break if Chess.com changes its login DOM/cookies in the future. Mitigation: keep live Chess.com username search with instant avatar/rating preview as an always-available fallback inside the same sheet.
- **Why rejected options lost**:
  - **B (Chess.com search-only)**: Falls short of the user's explicit request to sign in directly to Chess.com rather than typing a handle (`ux: mixed`).
  - **C (Defer account login)**: Leaves a top user complaint unresolved (`ux: poor`).

### Q4 — Primary Navigation & Information Architecture

**Decision: Option C — Pure Lotus Direct 5-Tab Navigation (التدريب / الألغاز / اللعب / المباريات / الحساب), opening directly on the user's next training task with no generic welcome dashboard.**

| Option | User experience | Technical correctness | Risk | Recurring cost |
| :--- | :--- | :--- | :--- | :--- |
| A. 4-tab layout (الرئيسية / التعلّم / اللعب / الملف) with segmented Home | good | good | good | good |
| B. Keep current 5 tabs (الرئيسية / التعلّم / اللعب / الألغاز / المراجعة) and clean up | mixed | good | good | good |
| **C. Pure Lotus direct 5 tabs (التدريب / الألغاز / اللعب / المباريات / الحساب) — task-first entry, no generic welcome page, all courses/endgames/advanced tools organized cleanly inside التدريب** | **good** | **good** | **mixed** | **good** |

- **Weakest axis of chosen option**: `Risk` (`mixed`) — restructuring routes from `/home`, `/learn`, `/play`, `/puzzles`, `/review` to `/train`, `/puzzles`, `/play`, `/games`, `/account` requires updating internal `context.go(...)` references and deep links carefully so no button hits a stale route.
- **Why rejected options lost**:
  - **A (4-tab generic Home)**: Retains a wrapper "Home" tab instead of dropping the user straight into actionable training like Lotus Chess.
  - **B (Current 5 tabs)**: Keeps the redundant welcome/home screen that caused the cluttered dashboard problem (`ux: mixed`).

### Q7 — Tablet Layout Across the 5 Lotus Tabs

**Decision: Option A — Lotus Balanced Layout: Slim NavigationRail + centered calm `WideReadingColumn` (`maxWidth: 760`) on «التدريب» and «الحساب», plus a clean 60/40 Board Split on «اللعب», «الألغاز», and «المباريات».**

| Option | User experience | Technical correctness | Risk | Recurring cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. Slim Rail + centered `WideReadingColumn` (maxWidth 760) on التدريب/الحساب + 60/40 Board Split on اللعب/الألغاز/المباريات** | **good** | **good** | **good** | **good** |
| B. Permanent Master-Detail split across all 5 tabs | mixed | mixed | mixed | good |
| C. Floating bottom bar on tablets too (no Rail) + centered column / 60-40 board split | good | good | good | good |

- **Consistency note**: Best/tied on every axis; mirrors Lotus Chess's exact REA-verified tablet layout primitives (`wide_reading_column.dart`, `wide_home_pane.dart`, `board_split.dart`).
- **Why rejected options lost**:
  - **B (Permanent Master-Detail everywhere)**: Adds density and layout complexity to browse/account tabs that should feel calm and breathable (`ux: mixed`, `correct: mixed`, `risk: mixed`).
  - **C (Floating bottom bar on tablets)**: Sacrifices natural horizontal thumb reach on 10-inch landscape tablets compared to a slim vertical rail.

### Q8 — Post-Login Lichess / Chess.com Sync & Cloud Account Role

**Decision: Option A — Silent instant background sync fetching the last 50 games, ratings, and opening stats straight into «المباريات» (with pull-to-refresh), while keeping the ChessMind cloud account quietly optional inside «الحساب».**

| Option | User experience | Technical correctness | Risk | Recurring cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. Silent instant background sync (last 50 games, ratings, opening stats) straight into «المباريات» + pull-to-refresh; ChessMind cloud account stays optional/quiet in «الحساب»** | **good** | **good** | **good** | **good** |
| B. Sync + auto-analyze last 10 games immediately to generate Mistake Flashcards (~20–30s compute) | mixed | good | mixed | mixed |
| C. Save token/handle only; require manual "Import" tap in «المباريات» | poor | good | good | good |

- **Consistency note**: Best on every axis; gives instant Lotus-style gratification without blocking the UI or forcing extra account sign-up friction.
- **Why rejected options lost**:
  - **B (Immediate 10-game Stockfish auto-analysis)**: Burns CPU/battery and makes first login feel slow (`ux: mixed`, `risk: mixed`, `cost: mixed`).
  - **C (Manual import tap)**: Adds pointless friction after signing in (`ux: poor`).

---

## Routine choices

- **Q5 (Board animation cadence & sound pack)**: Option **A** — Lotus balanced cadence: smooth `140ms` piece slide animation, instant drop with zero re-animation when `viaDragAndDrop == true`, both drag-and-drop and tap-to-move enabled, steady `320ms` bot response cadence, detached background coach-eval queue (runs only after bot move settles), and unified warm wooden `.wav` SFX (neural voice coach optional, off by default on routine moves).
- **Q6 (Default theme & surface palette)**: Option **C** — System Light/Dark auto mode (`ThemeMode.system`) with both neutral Lotus monochrome palettes polished identically: Dark soft charcoal `#121316` / surface `#1C1E22` / elevated `#26292E` / crisp white primary actions, and Light soft gray `#F5F5F7` / pure white `#FFFFFF` cards with subtle elevation / charcoal primary actions; Chessnut piece set + classic warm wood/green board themes.
- **Q9 (Staged execution & live review order)**: Option **A** — **Stage 1**: Enable Windows Desktop Preview with interactive Phone/10" Tablet frame + build the redesigned 5-Tab Lotus Shell, neutral theme system, calm «التدريب» tab, and complete Board + Audio fixes → pause for live visual review and direct tweaks with the user → **Stage 2**: Polish the remaining 4 tabs («الألغاز», «اللعب», «المباريات», «الحساب»), wire Lichess OAuth 2.0 PKCE + Chess.com In-App WebView auto-login with 50-game background sync, audit every button, and build the final Android APK.

---

## Verified facts

1. **Lotus Chess 4.0.6 Reference Analysis (via REA on `reference/Lotus+Chess+–+Trainer_4.0.6_APKPure/com.lotuschess.app.apk` & `config.arm64_v8a.apk`)**:
   - Lotus Chess is a **Flutter** application (Dart 3.13.3, `libapp.so` 14.6 MB, `package:chess_learning/` with 599 Dart library URIs, 1,080 Flutter assets).
   - **Home & Navigation**: Uses segmented sub-views (`views_main.dart/home_tabs.dart`, `home_openings.dart`, `home_puzzles.dart`, `home_endgames.dart`, `home_beginners.dart`, `home_games.dart`, `my_navigation_bar.dart`, `bar_morph.dart`), a single focal card (`system_focus_card.dart`, `mastery_task_card.dart`), and calm wide layouts (`wide_reading_column.dart`, `wide_home_pane.dart`, `duo_frame.dart`, `board_split.dart`).
   - **Design System**: `HelveticaNeue` (Roman, Medium, Bold, Heavy), `elevated_card.dart`, `elevated_button.dart`, `liquid_glass.dart`, `edge_blur.dart`, `scroll_fade.dart`, `tap_guard.dart`, `edge_space.dart`.
   - **Board**: Custom modular board engine (`widgets/board/board_core.dart`, `board_pointer.dart`, `board_pieces.dart`, `board_moves.dart`, `board_effects.dart`, `board_premove.dart`).
   - **Audio**: 17 pure uncompressed `.wav` assets (`move.wav`, `capture.wav`, `castle.wav`, `check.wav`, `correct.wav`, `wrong.wav`, `hint.wav`, `illegal.wav`, `premove.wav`, `lesson_done.wav`, `low_time.wav`, `game_start.wav`, `game_win.wav`, `game_loss.wav`, `game_draw.wav`, `rank_up.wav`, `streak.wav`) played via `flutter_soloud`.
   - **Online Accounts**: Uses `lotus_account/oauth_sign_in.dart`, `browser_approve.dart`, `logic/online_user/request_lichess.dart`, and `request_chesscom.dart`.
2. **Current `chessmind/` Codebase Audit**:
   - `lib/features/home/home_screen.dart` renders a dense 3-column `SplitTelemetryCockpit` on tablets (`>= 1024px`) with 25+ competing cards, duplicated quick links, 5 visible `ActionChip`s, and an `ExpansionTile` holding 6 more chips.
   - `lib/core/widgets/chess_board_wrapper.dart` ignores `viaDragAndDrop` (dropped by `play_screen.dart` line 257), triggers `_controller.updatePosition(animate: true)` on non-move state rebuilds (such as `isEngineThinking` or `evaluation` updates), sets no explicit `animationDuration`, and checks `validMoves.length` instead of content equality.
   - `lib/features/play/play_controller.dart` returns book moves in `260ms` for ply < 10, then fires `_evaluateUserMoveForCoach` (2 Stockfish `evaluate()` calls) concurrently with `chooseBotMove()` on the same single Stockfish instance — causing unpredictable fast/slow responses and board lockups while `isEngineThinking == true`.
   - `lib/core/audio/chess_sound_service.dart` mixes `.mp3` (`move.mp3`, `capture.mp3`, `illegal.mp3`, `low_time.mp3`, `game_start.mp3`) with `.wav`, causing inconsistent Android `SoundPool` latency.
   - `lib/features/review/online_import_service.dart` and `lib/features/auth/onboarding_and_auth_screen.dart` only accept manually typed usernames.
3. **Host Environment Verification**:
   - Flutter SDK (`flutter.bat`), `adb.exe`, `node.exe`, `java.exe`, and `C:\Android\Sdk` (`cmdline-tools`, `platform-tools`, `build-tools`, `ndk`) are installed. No Android AVD/emulator is currently installed. `flutter devices` detects `windows` (`windows-x64`) and `edge` (`web-javascript`); `chessmind/windows` is not yet generated and can be added cleanly via `flutter create --platforms=windows .`.

---

## Risks

- **Chess.com WebView login fragility**: Because Chess.com does not publish an open OAuth 2.0 API for third-party apps, detecting the signed-in username from an in-app `chess.com/login` WebView depends on Chess.com's web session/profile page structure. Keep instant live username search (via `api.chess.com/pub/player/<user>`) as a first-class fallback inside the same connect sheet.
- **Lichess OAuth redirect URI on Windows vs. Android**: Android uses a custom URI scheme deep link (`chessmind://auth/lichess`), whereas Windows Desktop preview should support a local loopback callback (`http://127.0.0.1:<port>/callback`) so OAuth can be tested cleanly on both Windows Preview and Android APK.
- **Windows Desktop plugin compatibility**: `multistockfish` and mobile `sqflite` are Android/iOS plugins; on Windows Desktop, guard native calls with `Platform.isAndroid || Platform.isIOS`, use `sqflite_common_ffi` for local SQLite, and route engine evaluation cleanly to the built-in Dart alpha-beta fallback so Windows Preview never crashes while Android keeps full Stockfish 17 + Rust FFI.
- **Route refactoring regressions**: Moving from `/home`, `/learn`, `/review` to `/train`, `/puzzles`, `/play`, `/games`, `/account` touches navigation calls across 15+ screens; add route aliases/redirects in `app_router.dart` and update widget tests so zero buttons dead-end.

---

## Deferred

None — all 9 design decisions were resolved during the interview.

---

## Open threads

None.
