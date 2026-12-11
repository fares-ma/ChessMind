# ChessMind vs Lotus Chess 4.0.6: UI/UX Teardown and "Pro" Design Direction

Date: 2026-12-10. Scope: the Flutter app `D:\Fares\Chess\Chess\chessmind` (Arabic RTL by default, plus English). The repo was only read, never changed.
Evidence came from the decompiled Lotus assets (`re/base/assets/flutter_assets/assets/**`), `lotus_en_flat.json` (1,365 UI strings), the gz-compressed Lotus `localizations/*.json` (33 files, 1,365 keys each), and `lotus_libapp_strings.txt` (599 `package:chess_learning/*` libraries and class symbols).
Contrast ratios were computed with the WCAG 2.1 relative-luminance formula; the script is `scratchpad/analysis/contrast.py`.

Severity scale: **S1** blocks release or users; **S2** major; **S3** minor. Priority scale: **P0** before store launch; **P1** next release; **P2** later. Effort scale: **S** ≤1 day; **M** 2–5 days; **L** more than 1 week.

---

## 0. Executive verdict

ChessMind already matches Lotus's skeleton: a calm card UI, a snake path, segmented pillars, an edge-to-edge board with cue and feedback strips, a player card, and ar/en voice. But it is a **near-clone in identity**. It uses Lotus's exact cream `#F6F4F1` and ink `#0A1219`, the `#FF8500→#FF4E00` gradient, and a rarity ladder of Base/Bronze/Silver/Gold/Blooming/Prismatic. The "Lotus" name still appears in widget, file and alias names, and the 17 SFX filenames are identical to Lotus's. At the same time it is **behind on craft**: accessibility, l10n architecture, contrast, motion, the promotion UI, colour-blind support, typography weights and RTL details.
The opportunity is real. Lotus is English-first, uses Helvetica Neue with no Arabic design, and ships only an English review voice. An **Arabic-first, accessible, original identity** would beat Lotus outright in the MENA market.

---

## 1. Information architecture & navigation

**(1) Lotus.**
- `assets/icons/tab_bar/` holds two generations of tab icons:
  - Legacy outline set, each with `_active` (gradient `#FF8500`/`#FF4E00`) and `_dark_mode` (`#F6F4F1`) variants: `foundations, openings, puzzles, endgames, games, stats, profile, groups`.
  - New `_solid` set (`#0A1219`): `learn_solid, play_solid, community_solid` plus `foundations/openings/puzzles/endgames/games_solid`.
- Code symbols: `views_main.dart/my_navigation_bar.dart`, `home_tabs.dart` (`HomeTabs`), `home_beginners/openings/puzzles/endgames/games.dart`, `bar_morph.dart`, and `play_bar.dart` (`PlayBarCard`).
- Profile has its own tabs: `profile_stats_tab.dart`, `ranks_tab.dart`, `PlayerCardTab`. Strings include `stats_tab`, `ranks_tab` and `groups_tab`.
- Inferred model: **3–4 primary tabs (Learn / Play / Community, plus Profile)**. Learn holds content sub-tabs (Foundations / Openings / Puzzles / Endgames / Games). The nav bar *morphs* into a play bar during play.

**(2) ChessMind now.**
- `core/router/app_router.dart:112-142`: a 3-branch `StatefulShellRoute` (Learn `/train`, Play `/play`, Games `/games`).
- Sub-tabs Foundations / Openings / Puzzles / Endgames are a local `_subTab` int (`features/train/train_home_screen.dart:241-253`).
- Profile, Settings, Social, Multiplayer, Openings, Endgames and Boss Battles are **push routes outside the shell** (`app_router.dart:143-236`), so the tab bar disappears.
- Profile is reachable only through a 36 dp avatar (`train_home_screen.dart:230-233`). Tools live in a `grid_view` sheet (`:217-228`).
- On tablets, Social, Online and Account are unlabeled-in-bar icon buttons in the rail trailing area (`app_router.dart:377-394`).
- The design doc decided on **5 tabs** (`docs/chessmind-ux-redesign.md:84-90`). The code ships 3. Documentation and implementation have drifted.

**(3) Gaps.**
| # | Defect | Sev |
|---|---|---|
| IA1 | Profile/Stats/Achievements (key retention surfaces) hidden behind an unlabeled 36 dp icon; Lotus gives Profile a tab | S2 |
| IA2 | `_subTab` not persisted, not deep-linkable (`/learn/puzzles` impossible); notification routes can't target a pillar; returning to tab resets to Foundations | S2 |
| IA3 | Pushed full-screen routes for primary destinations (Openings, Endgames, Social, Multiplayer) lose the tab bar → users "fall out" of the shell | S2 |
| IA4 | Games tab icon is identical in selected/unselected states (`history_rounded` twice, `app_router.dart:303`) | S3 |
| IA5 | Tools grid sheet = hidden "junk drawer" (placement, flashcards, board vision, playout lab, boss battles) — low discoverability | S2 |
| IA6 | Doc/code drift (5 vs 3 tabs) | S3 |

**(4) Pro direction.** Use **4 tabs: تعلّم Learn · العب Play · مبارياتي Games · أنا Me.**
- **Learn.** The top of the tab is a single **"Today" focus card**: Lotus's `todays_workout`, done better. It shows due reviews, the next lesson and the daily puzzle as one ordered plan with an ETA, e.g. "١٢ دقيقة". Below it sit the persistent pillar tabs: الأساسيات / الافتتاحيات / التكتيك / النهايات.
- **Play.** Bots, online play, Boss Battles and 960 as cards. During a game the bar morphs into a compact clock/actions bar, as Lotus's `bar_morph` does, but with an original form.
- **Games.** Imported and played games, review, and Insights/Stats.
- **Me.** Player card, ranks and achievements, streak calendar, Community/Clubs, Settings.
- All pillar and detail pages become `StatefulShellBranch` sub-routes (`/learn/:pillar`, `/play/boss`, `/me/settings`), so the bar persists and deep links work.

**(5) Tasks.**
- **IA-T1 (P1, M).** Rework `app_router.dart`: add a 4th branch `/me` (ProfileScreen as root), and nest `/learn/:pillar`, `/learn/openings/...`, `/play/boss-battles`, `/me/settings` and `/me/social` inside the branches.
  - *Acceptance:* the tab bar is visible on every non-board screen, and `context.go('/learn/puzzles')` selects the Puzzles pillar.
- **IA-T2 (P1, S).** Persist the pillar index in `settingsProvider`, or derive it from the route.
  - *Acceptance:* kill and relaunch restores the last pillar.
- **IA-T3 (P1, S).** Turn the tools sheet into labeled sections inside Learn ("تدريب إضافي") and Play.
  - *Acceptance:* no feature is reachable *only* via the grid icon.
- **IA-T4 (P2, S).** Distinct outline/filled icons for every tab. Update `docs/chessmind-ux-redesign.md` Q4 to match the code.

---

## 2. Screen-by-screen flows

### 2.1 Onboarding
- **Lotus:** `onboarding/flow.dart`, `onboarding_choice.dart` ("Choose your focus": Foundations / Openings / Endgames cards, each with an audience badge such as "For beginners"), `card_onboarding.dart` with `intro_card_*.svg` (personalized, 100k puzzles, streak, elo boost…), and interactive board demos ("Taking the pawn wins the game", "The rook moves in straight lines"). It also includes `foundations_plan.dart`, `proficiency_test.dart` (e.g. "Do you know how each piece moves?"), `online_handle_entry.dart`, `whats_new.dart`, `launch_interstitials.dart` and `new_language_offer.dart`.
- **ChessMind:** `features/auth/onboarding_and_auth_screen.dart:34` runs a 3-step flow: "connect Lichess/Chess.com or start" → calibrated reveal → optional email.
  - The first decision asks for an *external account username* (`:468`), which is high friction for beginners.
  - Inputs use `hintText` only, with no persistent label (`:990,1000`).
  - The locale is hard-defaulted to `ar` (`core/storage/app_storage_models.dart:60`) with no device-locale detection.
  - CTA copy is long and technical: "Start My Guided Plan Now", "Enter Training Locally Now" (`:897,1078`).
- **Gaps:**
  - OB1 (S2): no "what do you want to improve" choice and no interactive first move within 10 s. Lotus gets the user's first move on the board before any form.
  - OB2 (S2): hint-only fields fail WCAG 3.3.2 (labels).
  - OB3 (S3): no device-locale default.
- **Pro:** three screens to the first move.
  1. Language auto-detected from the device; the user confirms with a large ع / En toggle.
  2. Goal plus level picker: three illustrated cards, Arabic-first copy.
  3. The user plays a 1-move "win the queen" demo on a real board, with the coach voice in Fusha.
  Then the plan reveal shows an Elo projection chart. Account linking and email move *after* the first lesson, as a "save your progress" prompt.
- **Tasks:**
  - **OB-T1 (P1, M):** rebuild step 0 as goal → level → board demo, using `ChessBoardWrapper`.
    - *Acceptance:* time-to-first-move under 20 s in a usability test, and no text field before the first lesson.
  - **OB-T2 (P1, S):** use `InputDecoration.labelText` plus `autofillHints` on all auth fields.
  - **OB-T3 (P2, S):** seed the locale from `PlatformDispatcher.locale` on first run.

### 2.2 Home / "Today's workout"
- **Lotus:** strings `todays_workout`, `lock_todays_workout.svg`, `session_start_view.dart`, `session_strengthen_subtitle` vs `session_discover_subtitle` ("Continue or switch to discovery?"), `streak_progress.dart`, `system_focus_card.dart` and `mastery_task_card.dart`.
- **ChessMind:** the Learn header has logo, title, streak pill, tools and avatar (`train_home_screen.dart:189-236`), then the segmented pillars, then a snake path per pillar (`_SnakeChapterPath :1802-2049`). `LotusFocusCard` exists (`lotus_components.dart:314`) but the Learn root does not use it as a daily plan.
- **Gaps:**
  - H1 (S2): no single "what should I do now" across pillars; the user must choose a pillar first.
  - H2 (S3): only the active path node shows a title (`:2026-2042`); locked and completed nodes have no label or semantics.
- **Pro:** a "Today" card above the pillars that lists **3 tasks** ("راجع ٨ مواقف", "درس جديد: الشوكة", "لغز اليوم") with check-off and one primary CTA. It offers Strengthen-vs-Discover as an explicit choice, as Lotus does, but presents it as a calm, original segmented "مراجعة / جديد" toggle.
- **Task H-T1 (P1, M):** a `TodayPlanCard` widget plus a provider that merges due flashcards, the next course node and the daily puzzle.
  - *Acceptance:* one tap starts the session; completing it shows a summary with a streak increment.

### 2.3 Lesson
- **Lotus:** `course_lesson_view.dart`, `course_lesson_feedback.dart`, `mistake_explanation.dart`, `lesson_voice*.dart` (voice plan, clips, `voice_toggle`), `section_intro_view.dart`, `course_summary.dart` and `material_flight.dart`.
  - Copy: "Click through to understand the mistake." and "Your move is a mistake, recommended options are shown in green."
- **ChessMind:** `features/courses/lotus_lesson_player.dart:727-823`.
  - A linear progress bar sits on top, then the board inside a **`SingleChildScrollView`** (`:765-801`).
  - Below the board, the wrong/right banner is stacked *in addition* to the explanation bar (`:802-814`).
  - Wrong feedback is a generic "Not quite — try again", with no reason given and no best-move arrow.
- **Gaps:**
  - L1 (S2): the board sits inside a scroll view, so vertical drags of pieces compete with scrolling. Lotus uses fixed `board_page`/`learning_layout` layouts.
  - L2 (S2): wrong-move feedback has no "why".
  - L3 (S3): two strips under the board (banner plus cue) push the CTA below the fold on small phones.
- **Pro:** a fixed layout with a top bar, the board, **one** morphing cue strip (neutral → success → mistake, with an inline "لماذا؟" that plays the refutation with an arrow) and a sticky bottom CTA. Lessons get voice narration in Arabic with captions synced by phrase.
- **Task L-T1 (P1, M):** a shared `BoardPageScaffold(top, board, cue, actions)` used by lesson, puzzle, endgame and flashcard screens. The board is never inside a scrollable.
  - *Acceptance:* on a 360×640 dp viewport, board, cue and CTA all fit without scrolling at text scale 1.0. At 1.3, only the cue scrolls.

### 2.4 Flash (flashcards / spaced repetition)
- **Lotus:** `learning/flash/flash_screen.dart`, `flash_voice_cue.dart`, `flashposition_cards.dart`, and bucket icons `flash_new/unsure/mistake/correct.svg`. Copy explains the buckets ("…the position goes to 'Mistake' so you'll see it again"), and a mastery explanation covers the 5 m→30 m→2 h→…→1 mo intervals.
- **ChessMind:** `features/train/mistake_flashcards_screen.dart` and `flash_positions_screen.dart`. QA lists M11 (a card vanishes after a wrong move) and M13 (no time scheduling).
- **Pro:** buckets shown as a 4-segment bar (جديد / غير متأكد / خطأ / متقن) with counts, a "next review in 2 h" chip after each card, and an optional voice cue.
- **Task F-T1 (P1, S):** after a wrong answer, keep the card on screen with the correct-move arrow and a "حاول مرة أخرى" step before advancing.

### 2.5 Puzzle
- **Lotus:** `views/puzzle_learning.dart`, `puzzle_snippet_board.dart`, a retry setting (`puzzle_retry_setting`), shareable puzzles (`shared_puzzle_toast`), and `move_feedback.dart`/`boxed_feedback.dart`.
- **ChessMind:** `features/puzzles/puzzles_screen.dart:409-509` (cue strip states) and `:845-900` (action row).
  - Solved state: a white-on-green banner plus emerald text on an emerald tint pill (`:438-451`). The contrast is **2.02:1** on light. The green banner itself is 2.50 (`#4BBA3A`) / 2.28 (`#22C55E`).
  - The action row has prev and next chevrons that are **double-mirrored** (`:852,896`), while "Next puzzle" uses an auto-mirrored `arrow_forward_rounded` (`:874`). **In Arabic the chevron and the arrow in the same row point in opposite directions.**
- **Pro:** feedback strip states with an icon plus text plus colour (never colour alone); a "لماذا؟" button that animates the refutation; a rating delta (+12) shown with a rolling-number animation.
- **Task P-T1 (P0, S):** fix the chevrons. Covered in §12.

### 2.6 Endgame playout
- **Lotus:** `course/playout_*.dart` (advantage, opponent, score, prompt), `playout_view.dart`, `playout_hint.svg`, `hex_advantage.svg`/`hex_ko.svg`, and the copy "Play the engine recommendation indicated by the green arrow".
- **ChessMind:** `features/endgames/endgames_screen.dart:682,772-777` uses the same banner and cue bar. The strings `"Syzygy:"` are not localized (QA Low).
- **Pro:** a persistent goal chip ("اكسب في ٢٥ نقلة") with a live move counter, a tablebase verdict badge (فوز/تعادل/خسارة) drawn as icon plus word, and a mistake arrow on deviation.
- **Task E-T1 (P2, S):** a goal chip with counter, and localization of the Syzygy label.

### 2.7 Game review
- **Lotus:** `game_analysis_view.dart`, `game_analysis_statistics.dart`, `charts.dart` (fl_chart), `move_book.svg`/`move_*.svg`, `previous_mistake.svg`, and `online_review.dart`.
  - Lotus move-class colours: best/good `#52C41A`, brilliant/great `#40A9FF`, inaccuracy **and** mistake `#FFA940` (told apart by glyph only), blunder `#FF3546`.
- **ChessMind:** `features/review/review_screen.dart` (3,148 lines) uses **two different classification palettes on the same screen**:
  - SVG badges (`assets/branding/badges/*`: brilliant `#06B6D4`, best `#10B981`, inaccuracy `#FACC15`…) at `review_screen.dart:2534`.
  - `LotusMoveClassCircle` with enum colours (`game_review_service.dart:21-27`: brilliant `#3B82F6`, inaccuracy `#F59E0B`, mistake `#FB923C`, book `#FF6A00`) in the legend (`review_screen_widgets.dart:1020`).
  - Inaccuracy `#F59E0B` vs mistake `#FB923C` have a luminance ratio of **1.05**, which is indistinguishable, and both are orange to deuteranopes.
  - Inaccuracy uses glyph `?`, not the standard `?!` (`game_review_service.dart:25`). Mistake uses `✕`, not `?`.
  - Enum lacks `great` while the SVG exists.
- **Pro:** one move-class token set, **shape-coded and CVD-safe** (see §15). A "Key moments" carousel (3 turning points) before the full move list, an eval graph with tap-to-jump, and "Train this mistake" that creates a flashcard.
- **Task R-T1 (P1, S):** a single `MoveClassStyle` (colour, glyph, shape, label ar/en) consumed by both badge widgets.
  - *Acceptance:* the grep `Color(0xFF3B82F6)|#06B6D4` returns one source only, the standard glyphs are `!! ! ★ ✓ 📖 ?! ? ??`, and a CVD simulation (deuteranopia) still separates inaccuracy from mistake by shape.

### 2.8 Stats
- **Lotus:** `profile_stats_tab.dart`, `best_wins_card.dart`, `opening_performance.dart`, `opening_lookback.dart`, and `stat_*` icons. Empty-state copy is strong: "Play a few games to see your stats" and "Play an opening {count} times to see how it goes."
- **ChessMind:** analytics are spread across profile (`_OnlineAccountAnalyticsCard :493`) and review. The strings `'Rapid'`, `'Blitz'`, `'Bullet'` and `'Elo …'` are hardcoded English (`profile_screen.dart:265,582-586`).
- **Task ST-T1 (P1, M):** a "Insights" sub-tab under Games with progressive empty-state hints (Lotus pattern) and localized time-control names.

### 2.9 Profile / player card
- **Lotus:** `profile/player_card.dart`, `rarity.dart` (Base → Bronze → Silver → Gold → Blooming Lotus → Rainbow → Prismatic Lotus, with goals for games, streak days and Elo gained), `player_card/*.webp` (bands gold/rainbow/silver, clouds, grain, petals) and `share_board_picture.dart`.
- **ChessMind:** `features/profile/profile_screen.dart:138-183` has a card in a `RepaintBoundary`, share via `ShareCardService` (`core/services/share_card_service.dart`, native channel plus clipboard fallback), and `_PlayerCardBandsPainter :1034`.
  - Rarity tiers in `features/profile/player_rarity.dart:74-140` are **Base/Bronze/Silver/Gold/Blooming/Prismatic**, which is Lotus's ladder almost verbatim.
- **Gap PC1 (S1, brand):** the rarity names and concept are lifted from Lotus.
- **Pro:** an original ladder rooted in chess history and Arabic culture. For example: **حجر Stone → نحاس Copper → فضة Silver → ذهب Gold → فيروز Turquoise → زمرّد الأندلس Andalusian Emerald → "الشطرنج الذهبي" Golden Age**, with the frame art as geometric *girih* tiles that grow more complex per tier.
  - The share image becomes a 1080×1350 portrait (Instagram/WhatsApp status) with a QR and deep link.
  - Card text follows the selected language and is mirrored for Arabic.
- **Task PC-T1 (P0, M):** rename tiers and redesign the frame art (`player_rarity.dart`, `profile_screen.dart` painter).
  - *Acceptance:* no tier name or visual motif (petals, bands) matches Lotus, and the share PNG renders in both languages with correct RTL.

### 2.10 Settings
- **Lotus:** `profile_settings.dart`, `settings_card.dart`, `board_style_view.dart` (board colors, pieces), `color_blind_mode`, `appearance`/`theme_system`, `sound_effects`/`voice_over`/`vibrations`, `language_selection.dart` and `icon_page.dart`.
- **ChessMind:** `features/settings/settings_screen.dart` (1,036 lines).
  - Switch rows place `Switch.adaptive` as `trailing` of `LotusListRow` with no `onTap` (`:504-547`). Tapping the label does nothing, and the switch has **no accessible name**.
  - The colour-blind subtitle promises arrows too (`:519-520`), but the code only swaps the board to blue (`core/widgets/chess_board_wrapper.dart:173-175`).
  - "Smoother 60fps on older tablets" (`:542`) is developer jargon.
  - Server URL, AI endpoint and model name sit in the main list (`:~560-620`), mixing power-user and consumer settings.
- **Tasks:**
  - **SE-T1 (P0, S):** a `LotusSwitchRow` built on `SwitchListTile.adaptive` (or `MergeSemantics` with the whole row tappable).
    - *Acceptance:* TalkBack reads "وضع عمى الألوان، مفتاح، غير مفعّل", and a tap anywhere on the row toggles it.
  - **SE-T2 (P1, S):** move Server/AI/Diagnostics under "متقدم".
  - **SE-T3 (P1, M):** a dedicated **Accessibility** section with colour-vision mode (deuteranopia/protanopia/tritanopia), reduce motion (default follows the OS), larger board coordinates, screen-reader board mode and haptics intensity.

---

## 3. Visual language

**(1) Lotus.**
- Palette extracted from the SVGs (by frequency): ink `#0A1219` (166), cream `#F6F4F1` (142), white, orange `#FF8500` (56) / `#FF4E00` (50), system grey `#E5E5EA`, achievement golds `#FFC73F #FDC63B #FFC04A #FFB937 #FFA523`, red `#FF3546`, flame `#FF6600/#FF9F00/#FFD240`, medals `#CD7F32/#C0C0C0/#FFDF00`, Ant-Design-like signals `#52C41A #40A9FF #FFA940 #9254DE`.
- Typography: Helvetica Neue in Roman, Medium, Bold and Heavy (`assets/fonts/`). Arabic falls back to the system font.
- Achievements: a 9-rank ladder (beginner→legend) in `active`/`inactive`/`_in_course` variants, gold on ink.
- Motion assets: `animations/star_burst.json` (1125×207 at 30 fps, 1.0 s) and `light.json` (300×300, 46 frames ≈ 1.5 s).

**(2) ChessMind.**
- Colours (`core/theme/app_theme.dart:133-180`):
  - The **light palette is Lotus's own**: `lightBg #F6F4F1` and `lightText #0A1219`, with the comment "Warm Lotus Light Palette".
  - `lotusOrange #FF6A00`, `lotusOrangeLight #FF8500` and `lotusOrangeDeep #FF4E00` are Lotus's gradient.
  - `AppColors.gold = #D4D4D8` is a **grey named gold**.
- Seven accent themes (`:11-67`). The default is `appleObsidian` (blue), which contradicts the design doc's "neutral monochrome" (`docs/chessmind-ux-redesign.md:54,132`).
- Fonts: Cairo 400/600/700 and **Inter 400 only** (`pubspec.yaml:85-95`), while the code uses `w800/w900` in 152 places, which produces faux-bold.
- 178 `Color(0x…)` and 778 `Colors.*` literals across features (QA D6).
- Radii are 10/12/14/18/20/22/24 with no scale. Spacing is ad hoc (18 px gutters, with 22 px in places).

**(3) Gaps.**
| # | Defect | Sev |
|---|---|---|
| V1 | Core light palette, accent gradient, app-icon "lotus" variant, rarity ladder copied → brand/takedown risk (complements QA §1) | S1 |
| V2 | Inter regular-only → synthetic bold in EN UI | S2 |
| V3 | No token layer; 950+ raw colour literals | S2 |
| V4 | Seven accent themes multiply QA/contrast surface (most fail AA, §10) | S2 |
| V5 | Two move-class palettes (§2.7) | S2 |

**(4) Pro direction: an original identity, "Oasis & Saffron" (واحة وزعفران).**
- **Primary:** deep oasis teal `#0B6E69`. **Accent:** saffron gold `#B7791F` (icons and large text) / `#8A5A12` (text). **Canvas:** warm sand `#FAF7F2`. **Dark:** night `#0B1118`.
- Teal and gold evoke Andalusian and Ottoman tile-work, and differ from Lotus (orange), Chess.com (green) and Lichess (brown/neutral).
- **Motif:** the 8-point *khatam* star and *girih* lattice for path nodes, achievement frames, the player card and celebrations. This replaces petals and lotus shapes.
- **Mascot / brand glyph:** a stylised **الفَرَس** (the knight piece in Arabic) with geometric construction lines.
- **Type:** **IBM Plex Sans Arabic plus IBM Plex Sans** (OFL; a matched family with real 400–700 weights and harmonised metrics). Optionally **Reem Kufi** for display numerals and rank titles only.
- **One accent.** Drop the 7 accent themes to **2: Oasis (default) and Monochrome**. Keep personalisation in board, pieces and app icons, where it does not break contrast.

**(5) Tasks.**
- **V-T1 (P0, M):** replace `AppColors` with the token set in §15. Delete the `lotus*` colour constants and rename `LotusSection` → `Pillar` and `lotus_components.dart` → `cm_components.dart`.
  - *Acceptance:* `grep -ri lotus lib/` returns 0 identifiers, and no `#F6F4F1`, `#0A1219`, `#FF8500` or `#FF4E00` remain.
- **V-T2 (P0, S):** ship the IBM Plex Sans Arabic and Plex Sans 400/500/600/700 TTFs, and map `w800/w900` to 700.
  - *Acceptance:* no faux-bold, verified with a golden test at w700/w800.
- **V-T3 (P1, L):** a codemod from `Color(0x…)`/`Colors.*` to `context.cm.colors.*` (a ThemeExtension).
  - *Acceptance:* fewer than 20 literal colours outside `core/theme`.
- **V-T4 (P1, M):** an original achievement set of 9 ranks in khatam frames, in active/inactive/in-course variants, as SVG.

---

## 4. Motion

**(1) Lotus.**
- `package:lottie` (153 symbol refs) plays `star_burst.json` and `light.json`, plus `package:confetti` (`MyConfetti`).
- Custom motion widgets: `material_flight.dart` (captured pieces fly to a material tally), `FollowRollingText` (rolling numbers), `end_reveal.dart` (game-end reveal), `sparkling_trophy.dart`, `first_game_shimmer.dart`, `elevated_card_effect_shimmer.dart`/`_fade_in`, `achievement_transition.dart`, `hand_off_fade.dart`, `board_fade.dart`, `bar_morph.dart`, `scroll_fade.dart`, `edge_blur.dart`, `liquid_glass.dart`.
- Haptics use `HapticFeedbackType.lightImpact/mediumImpact/selectionClick` (`MyHapticImpact`).

**(2) ChessMind.**
- No lottie and no confetti.
- `core/widgets/starburst_celebration.dart` is a 950 ms CustomPaint, used in `session_summary_dialog.dart:117`.
- `LotusPressable` scales to 0.968 in 110 ms (`lotus_components.dart:33-76`).
- `LotusFloatingBubble` bobs forever (1.5 s repeat, `:106-109`).
- `AnimatedSwitcher` runs 220 ms between pillars (`train_home_screen.dart:259`). Board slides take 140 ms (`chess_board_wrapper.dart:26`).
- **Zero `MediaQuery.disableAnimations` checks.** `reduceVisualEffects` exists but defaults to off and only gates blur and starburst.

**(3) Gaps.**
- M-1 (S2): OS "remove animations" is ignored (WCAG 2.3.3). The infinite bubble bob is a vestibular trigger.
- M-2 (S3): no number rolling for XP and rating, and no material flight. Reward moments feel flat.

**(4) Pro direction.** A motion system with 4 durations (§15) and three signature moments:
- **"Star unfold":** a khatam star draws its 8 points (600 ms), then gold particles fall (900 ms).
- **Rating roll:** digits roll in Arabic-Indic or Latin numerals depending on the setting.
- **Piece flight:** captured pieces fly to the material bar.

All three collapse to a static state when `disableAnimations` or reduce-motion is set.

**(5) Tasks.**
- **MO-T1 (P0, S):** a `Motion.of(context)` helper that returns `Duration.zero` when `MediaQuery.disableAnimationsOf(context) || settings.reduceMotion`. Use it in `LotusPressable`, `LotusFloatingBubble` (stop repeating), `AnimatedSwitcher`, starburst and the board `animationDuration`.
  - *Acceptance:* with Android "Remove animations" on, no widget animates, while the board still updates.
- **MO-T2 (P1, M):** a `RollingNumber` widget plus a `PieceFlight` overlay.
- **MO-T3 (P2, M):** original Lottie or Rive celebrations (star unfold, rank-up). Add `lottie` or `rive` to pubspec.
  - *Acceptance:* under 60 KB per animation, and 60 fps on a mid-tier device.

---

## 5. Board UX

**(1) Lotus.**
- `widgets/board/*`: `board_core`, `board_pointer`, `board_pieces`, `board_moves`, `board_premove` (`PremoveQueue`, `QueuedPremove`), `board_marks`/`board_mark_layer` (arrows and circles), `board_effects`, `board_semantics` (`announceMove`, `semanticSquare`, `tapForScreenReader`, `promotionChoices`), `promotion_overlay.dart`, `board_skin.dart` and `BoardColors`.
- `ColorExtension.adaptForColorblind`.
- Piece sets: default plus `wood3d` (PNG), `rhosgfx`, `chessnut` and `bubblegum` (SVG).
- `online_coordinates` and `online_move_hints` settings.

**(2) ChessMind.**
- `core/widgets/chess_board_wrapper.dart` wraps `chessground` with:
  - A forced LTR board (`:181`), which is correct.
  - A `RepaintBoundary` (`:180`).
  - A 140 ms animation, or 45 ms in fast mode.
  - `PieceShiftMethod.either` (drag plus tap).
  - Drag feedback scale 1.45 (`:197-198`).
- Settings are read with `listen:false`, so changes don't propagate to an open board (QA Low).
- **No promotion UI:** the grep for `promotionMove`/`onPromotionSelection` finds nothing in `lib/`, which confirms QA M7.
- **No user arrows or circles:** `drawShape` is never enabled.
- Colour-blind mode only swaps the board scheme to blue (`:173-175`). Highlights, arrows and feedback stay green/red.
- Piece sets (`app_theme.dart:199-214`) are chessnut, cburnett, staunty, merida, california and maestro.
- Coordinates come from chessground's default inner labels.

**(3) Gaps.**
| # | Defect | Sev |
|---|---|---|
| B1 | No promotion picker / underpromotion | S1 |
| B2 | Board has no semantics (screen-reader users can't play) | S1 |
| B3 | Colour-blind mode doesn't adapt arrows/feedback/highlights | S2 |
| B4 | No user-drawn arrows/circles in analysis/review | S2 |
| B5 | Settings changes don't reach an open board | S3 |

**(4) Pro direction.**
- **Promotion:** an in-square promotion overlay (Q/N/R/B) with the queen pre-highlighted, plus an "auto-queen" setting for premoves.
- **Analysis drawing:** long-press-drag draws an arrow and a tap draws a circle, in 4 colours (CVD-safe: blue, orange, teal, magenta).
- **Board skins:** 2 original signature skins, for example "Damascus inlay" (walnut and mother-of-pearl tone) and "Nile slate" (teal/sand).
- **Coordinates:** an outside-border option at a larger size.
- **Accessibility mode:** each square is a semantic node ("e4، بيدق أبيض"). Tap a piece, then a target, and the move is announced ("حصان إلى f3، كش"), following Lotus's `BoardSemantics`.

**(5) Tasks.**
- **B-T1 (P0, M):** pass `GameData.promotionMove` and `onPromotionSelection` through `ChessBoardWrapper`, and render chessground's promotion selector themed with tokens.
  - *Acceptance:* `e7e8=N` is playable in puzzles, play and endgames, and the puzzle `e7e8n` solves.
- **B-T2 (P0, L):** `BoardSemanticsLayer`: a 64-cell `Semantics` grid overlay (`ExcludeSemantics` on the painter) with an `onTap` action per cell, `SemanticsService.announce` after each move, and localized SAN-to-speech ("الحصان يأخذ e5").
  - *Acceptance:* a full game can be played with TalkBack and VoiceOver only.
- **B-T3 (P1, S):** watch settings in the wrapper (`ref.watch` via a `Consumer`).
- **B-T4 (P1, M):** a CVD palette applied to `ChessboardColorScheme` highlights, `shapes` colours and feedback strips.
- **B-T5 (P1, S):** `drawShape: DrawShapeOptions(enable: true, newShapeColor: tokens.arrow)` on review and analysis boards.

---

## 6. Sound, haptics, voice

**(1) Lotus.**
- 17 WAVs (`move, capture, castle, check, correct, wrong, hint, illegal, premove, lesson_done, low_time, game_start/win/loss/draw, rank_up, streak`) played through `flutter_soloud`, plus `old_sounds/session_done.wav`.
- `review_voice/en/clips.bin` plus `index.json`: **English only**. Course voice packs are in `course_voice_pack.dart`.
- Haptics via `interfaces/haptics.dart`. Settings: `sound_effects`, `voice_over`, `vibrations`.

**(2) ChessMind.**
- The same 17 filenames, with different audio content (QA §1), plus 10 boss SFX (`assets/audio/sfx`).
- `audioplayers` plus a native SoundPool. Voice clips are in `assets/audio/voice/{ar,en}`.
- Haptic mapping (`core/audio/chess_sound_service.dart:248-285`): wrong, illegal and low-time all trigger **heavyImpact**; correct triggers lightImpact.
- `review_screen.dart:2377-2390` uses the *opposite* intensities (correct = medium, wrong = light).
- `social_screen.dart:61,184,245,299,341`, `settings_screen.dart:228,251,423` and others call `HapticFeedback` **without checking `hapticsEnabled`**.

**(3) Gaps.**
- SH1 (S2): haptics ignore the user setting in roughly 12 places.
- SH2 (S3): the haptic semantics are inconsistent and punitive (a heavy buzz on every mistake).
- SH3 (S3, brand): SFX filenames are identical to Lotus's.

**(4) Pro direction.** A sound identity of soft wood on felt for moves, a short *oud* pluck for correct, a muted *darbuka* tap for wrong, and a *qanun* glissando for rank-up.
- Haptics: success = light, mistake = medium, illegal = selection tick, rank-up = a double light.
- Strongest differentiator: **Arabic (Fusha) narration for lessons and reviews**, which Lotus does not have for Arabic, with captions and voice speed control.

**(5) Tasks.**
- **SH-T1 (P1, S):** a single `Haptics` service that honours the setting. Replace every direct `HapticFeedback.*` call (lint rule: ban the import outside `core/audio`).
- **SH-T2 (P2, M):** commission or record an original SFX pack and rename the files (`cm_move.wav`…).
- **SH-T3 (P1, M):** lesson narration in Arabic with captions (extends the existing voice coach).

---

## 7. Feedback states (correct / wrong / hint / explanation)

**(1) Lotus.**
- `move_feedback.dart`, `boxed_feedback.dart`, `toast.dart` (`ToastType`), `mistake_explanation.dart`, and `explanation_feedback.dart` (users rate explanations as "Good/Bad explanation" and say "What was wrong with it?").
- `playout_hint.svg` (lightbulb), `subtle_hint/next/retry/share.svg`.
- Copy is short: "Well done", "MISTAKE", "CORRECT", "Got it".

**(2) ChessMind.**
- `LotusFeedbackBanner` (`lotus_components.dart:792-847`) is a gradient strip with white text: success **2.28–2.50:1**, error **3.76–4.83:1**. It has no `Semantics(liveRegion:)`, so screen readers never hear the result.
- `LotusExplanationBar` (`:733-788`) has good contrast (15.3 and 13.9).
- Wrong-move copy is generic. "Show why" exists in puzzles (`puzzles_screen.dart:470-497`) but not in lessons.

**(3) Gaps.**
- FB1 (S1 for accessibility): no live announcement of correct or wrong.
- FB2 (S2): the success banner fails even the 3:1 large-text threshold.
- FB3 (S3): no explanation rating, and no "why" in lessons.

**(4) Pro direction.** One `CueStrip` component with 5 states: neutral, hint, success, mistake, info.
- Each state has a **glyph, a word ("صحيح" / "خطأ") and a colour**, uses dark text on a tinted background (≥7:1) rather than white on saturated colour, and is announced with `liveRegion`.
- Mistake carries a "لماذا؟" action and a 👍/👎 explanation rating. This is a learning-science edge over Lotus: elaborative feedback plus an immediate retry.

**(5) Task FB-T1 (P0, S):** rewrite `LotusFeedbackBanner` as `CueStrip`. Use `success-container #DDF3E4` with ink text (≥12:1) or the solid `#157F3B` (5.08:1), wrap it in `Semantics(liveRegion: true)`, and give it a leading glyph.
  - *Acceptance:* all states are at least 4.5:1, and TalkBack announces "صحيح" and "خطأ".

---

## 8. Empty, loading and error states

**(1) Lotus.**
- Widgets: `centered_message.dart`, `framed_message.dart`, `first_game_shimmer.dart`, `circular_progress_indicator.dart`.
- Copy: "Loading is taking longer than expected. Thanks for your patience!", "Oops! Something went wrong.", "An unexpected error occurred… You can help us by reporting the issue.", `report_bug_view.dart`, "No games yet. Pull down to look again.", "No games for this filter yet", and offline variants ("Connect to the internet to open the shared game.").

**(2) ChessMind.**
- 21 bare `CircularProgressIndicator`s, 0 shimmer/skeleton widgets, and about 20 ad-hoc empty strings.
- The router `errorBuilder` (`app_router.dart:46-71`) is decent. Many `catch (_) {}` calls swallow errors silently, for example `chess_board_wrapper.dart:59,149,176` and `main.dart:104`.
- QA M5: an engine failure freezes the game with no message.

**(3) Gap.** ES1 (S2): there is no shared empty/error/loading pattern, and silent failures leave users stuck.

**(4) Pro.**
- `CmStateView.empty/loading/error/offline`, each with a girih illustration, a one-line reason and one action.
- Skeleton cards for the path and the game list.
- A "slow" message after 4 s. Engine failure shows "المحرك توقف — أعد المحاولة" with a retry.

**(5) Task ES-T1 (P1, M):** build the component and replace the 21 spinners plus the empty strings.
  - *Acceptance:* every async screen has all 4 states covered by widget tests.

---

## 9. Dark mode

- **Lotus:** a full `_dark_mode` icon set (`#F6F4F1` strokes), `theme_system`/`theme_light`/`theme_dark`, and `stat_*_dark/_light` variants.
- **ChessMind:** `ThemeMode.system` by default (good). Dark tokens are `#101419`/`#192028`/`#232C37`, with muted text `#94A0B0` at 5.32–6.97:1 (passes).
  - Dark-mode borders `#2D3846` on `#192028` are **1.38:1**, so card edges are nearly invisible.
  - Light borders `#E5E1DA` on white are 1.30:1.
  - Both are fine for decoration, but they *are the only affordance* on outlined buttons and inputs (WCAG 1.4.11 needs 3:1).
  - The dark filled-button primary `#0A84FF` gives white text 3.65:1 (fails).
- **Task DM-T1 (P0, S):** apply the §15 dark tokens, with a separate `border-control` token (≥3:1) for inputs, outlined buttons and switch tracks.

---

## 10. Accessibility (WCAG 2.1 AA)

**(1) Lotus.** `interfaces/accessibility.dart`, `BoardSemantics` (14 members), `AnnounceSemanticsEvent`, `MergeSemantics`/`ExcludeSemantics` usage, `ColorExtension.adaptForColorblind`, `tap_guard.dart` (double-tap guard) and `FocusHighlightStrategy`.

**(2) ChessMind (measured).**
- `Semantics(` appears **2×** in all of `lib/`: `lotus_components.dart:56` and the dev-only `live_preview_frame.dart:317`.
- 0 `semanticLabel`, 0 `liveRegion`/`announce`, 0 `MergeSemantics`.
- 54 `IconButton`s against 46 tooltips. `_TopCircleIconButton` and `_TopPillButton` (`train_home_screen.dart:2051-2124`) are **36 dp and unlabeled**: the screen reader says only "button".
- `LotusSegmentedTabs` (`lotus_components.dart:427-524`) uses a raw `GestureDetector` with no `selected`/`button` semantics, about 35 dp tall.
- 388 fixed `fontSize:`s, 20 of them under 11 px (for example `chess_eval_bar.dart:88` 9.5 px, `openings_screen_widgets.dart:753-791`, `profile_screen.dart:1181`).
- 0 `textScaler` handling. Many `maxLines: 1` plus `FittedBox` (segmented tabs), so Arabic at 1.3× shrinks or clips.

**Contrast audit** of the current theme (white text unless noted; AA normal text needs 4.5, large text and UI 3.0):

| Pair | Ratio | Verdict |
|---|---|---|
| Light text `#0A1219` / bg `#F6F4F1` | 17.18 | Pass |
| Light muted `#525866` / bg | 6.49 | Pass |
| Dark muted `#94A0B0` / surface `#192028` | 6.19 | Pass |
| **Default dark primary `#0A84FF` + white button text** | **3.65** | Fail |
| **Default light primary `#007AFF` + white** (also the selected nav label on white) | **4.02** | Fail |
| Warm Orange `#FF6A00` / `#FF5500` + white | 2.87 / 3.21 | Fail |
| Emerald `#10B981` / `#059669` + white | 2.54 / 3.77 | Fail |
| Violet `#7C6CF6` + white (dark) | 3.94 | Fail |
| Crimson `#E11D48` / `#C8143C` + white | 4.70 / 5.80 | Pass |
| Success banner `#4BBA3A` / `#22C55E` + white | 2.50 / 2.28 | Fail (even large) |
| Error banner `#EF4444` → `#DC2626` + white | 3.76 → 4.83 | Partial |
| Emerald text on 14% emerald tint (light) | 2.02 | Fail |
| Endgames node `#16A34A` + white glyph | 3.30 | UI pass, text fail |
| Borders `#E5E1DA`/white, `#2D3846`/`#192028` | 1.30 / 1.38 | Fail as control boundary |
| Inaccuracy `#F59E0B` vs mistake `#FB923C` | 1.05 | Indistinguishable |

**(3) Gaps.**
- A1 (S1): the board and controls are unusable with a screen reader.
- A2 (S1): the default accent fails AA for primary buttons in both modes.
- A3 (S2): 36 dp targets.
- A4 (S2): no text-scaling resilience.
- A5 (S2): colour-only state (move classes, path completion).

**(4) Pro.** Accessibility is a headline feature: "أول تطبيق شطرنج عربي يدعم قارئ الشاشة بالكامل" ("the first Arabic chess app with full screen-reader support"). That would be a genuine first in the Arabic market.

**(5) Tasks.**
- **A-T1 (P0, M):** a semantics pass on the shared components: `LotusPressable` gets a required `semanticLabel`, `LotusSegmentedTabs` uses `Semantics(button:true, selected:…, inMutuallyExclusiveGroup:true)`, path nodes get labels ("درس ٣: الشوكة، مكتمل"), and icon buttons get tooltips.
  - *Acceptance:* the Flutter `meetsGuideline(labeledTapTargetGuideline)`, `androidTapTargetGuideline` and `textContrastGuideline` pass in widget tests for the Learn, Puzzle, Play and Settings screens.
- **A-T2 (P0, S):** minimum 48×48 hit areas (wrap with `SizedBox.square(48)` / `MaterialTapTargetSize.padded`).
- **A-T3 (P1, M):** text-scaling QA at 1.0/1.3/2.0 with goldens. Remove `FittedBox` on labels in favour of wrapping or `TextOverflow.fade` with a tooltip. Set a minimum font of 12.
- **A-T4 (P0, L):** board semantics (B-T2).

---

## 11. Localisation

- **Lotus:** 33 locales including ar and he (RTL), and a runtime JSON loader (`interfaces/language.dart`, `LanguagePlurals|pluralIndex`, `LanguageGlyphLocale`, `new_language_offer.dart`: "Lotus Chess is now available in {language}").
- **ChessMind:** 2 locales.
  - `core/l10n/app_strings.dart` has 229 getter ternaries, plus **≈920 inline ternaries in features** (`isAr ?` 559 + `isArabic ?` 364).
  - Hardcoded English remains (`'Rapid/Blitz/Bullet'`, `'Elo'`, `'Syzygy:'`, `'Local Game'`, `'You'`).
  - No ICU plurals. Arabic needs 6 categories: zero/one/two/few/many/other, as in "مباراة / مباراتان / ٣ مباريات / ١١ مباراة".
  - Only 8 `bidiLtr` isolates for mixed SAN, Elo and percentages.
- **Gaps:** L10N1 (S2) means a third language is impossible and Arabic plural grammar is wrong. L10N2 (S3) is the hardcoded English.
- **Pro:**
  - Move to `gen-l10n` ARB with ICU plurals and gender where needed.
  - Offer an Arabic numerals toggle (٠١٢٣ vs 0123) for UI numbers, with chess notation always Latin inside isolates.
  - Write copy in Fusha with a warm, concise voice. Hit Lotus's brevity bar: ≤4 words for buttons and ≤1 line for cues.
  - Next locales by market: fr (Maghreb), tr, ur, fa (RTL), id.
- **Tasks:**
  - **L-T1 (P1, L):** extract to `lib/l10n/app_ar.arb` and `app_en.arb` (codemod over the ternaries, screen by screen).
    - *Acceptance:* zero `isAr ?` for user-visible strings, and `flutter gen-l10n` builds.
  - **L-T2 (P1, S):** ICU plurals for counts (games, puzzles, days, lines).
  - **L-T3 (P1, S):** wrap every interpolated SAN, rating or score in `bidiLtr` (lint helper).

---

## 12. RTL correctness

**Verified defect (double mirroring).** In the Flutter SDK, `Icons.chevron_left_rounded`, `chevron_right_rounded`, `arrow_back/forward_rounded` and `navigate_next_rounded` all have `matchTextDirection: true` (`/d/flutter/packages/flutter/lib/src/material/icons.dart:5496,5524,2304,2496,17090`). The code swaps them manually on top of that:
- `core/widgets/lotus_components.dart:687` (`LotusChevron`, used in **every** `LotusListRow`, so every settings and list row chevron points the wrong way in Arabic)
- `features/play/play_screen.dart:513-526` (Prev/Next move)
- `features/puzzles/puzzles_screen.dart:852,896` (next to an auto-mirrored `arrow_forward_rounded :874`, so opposite directions appear in one row)
- `features/train/train_home_screen.dart:406-408,490-492`
- `features/review/review_screen.dart:1297-1299`

**Other RTL issues.**
- `app_router.dart:357` `SafeArea(right:false)` on the NavigationRail: in RTL the rail sits on the **right**, so landscape cutouts overlap it. Use `SafeArea` with directional logic or `left: !isRtl, right: isRtl`.
- `LotusFloatingBubble` forces LTR for the side pointer (`lotus_components.dart:172-180`). This is correct, but `pointerOnRight` is computed from physical position. That is acceptable, but document it.
- Android `AndroidManifest.xml` lacks `android:supportsRtl="true"`. This is minor for Flutter, but it affects native share sheets and notifications.
- The board is correctly forced LTR (`chess_board_wrapper.dart:181`). The eval bar and move-list SAN need isolates (§11).

**Pro.** An RTL checklist in PR review, plus golden tests in `ar` for every component.

**Tasks.**
- **RTL-T1 (P0, S):** delete the manual swaps, always use the "forward" glyph semantically (`chevron_right_rounded` = forward), and let `matchTextDirection` mirror it.
  - *Acceptance:* in `ar`, every "next" control points left, every "back" points right, and the golden tests pass.
- **RTL-T2 (P1, S):** fix the rail `SafeArea` and add `supportsRtl`.
- **RTL-T3 (P1, S):** a lint (custom `analysis_options` rule or grep CI) that forbids `isAr ? Icons.chevron_` / `isRtl ? Icons.`.

---

## 13. Tablet and large screens

- **Lotus:** `wide_column.dart`, `wide_home_pane.dart`, `wide_top.dart`, `wide_streak.dart`, `wide_announcement.dart`, `wide_reading_column.dart`, `board_split.dart`, `split_page.dart`, `duo_frame/duo_page/duo_geometry.dart` (foldables) and `phone_width.dart`.
- **ChessMind:**
  - Breakpoints are inconsistent: 600 (`responsive_layout.dart:10`), 720 (rail, `app_router.dart:294`), 760 (board split in puzzles `:47`, endgames `:682`, lesson `:730`, openings `:271`) and 1040 (`responsive_layout.dart:12`).
  - The legacy `SplitTelemetryCockpit` remains.
  - Flashcards and boss battles have no split.
  - `WideReadingColumn(760)` is used for Learn.
- **Pro:**
  - Material 3 window classes: compact under 600, medium 600–839, expanded ≥ 840.
  - Medium: rail plus single column. Expanded: rail plus board split (board ≤ 60% of width), with a move list or coach as the side pane.
  - Foldables: a hinge-aware split (`DisplayFeature`).
- **Task T-T1 (P2, M):** a `WindowClass` enum and `BoardSplitScaffold` used by every board screen. Delete `SplitTelemetryCockpit`.
  - *Acceptance:* goldens at 360, 700, 1024 and 1366 widths.

---

## 14. Performance

- **Lotus:** `interfaces/device_performance.dart` (gates effects), `svg_raster.dart` (pre-rasterised SVGs), `first_frame.dart`/`startup_trace.dart`, `liquid_glass.dart`/`edge_blur.dart` used selectively.
- **ChessMind:**
  - A full-width `BackdropFilter` blur at sigma 18 under the bottom bar on every frame of every scroll (`app_router.dart:344-349`). It is on by default, and `reduceVisualEffects` defaults to false.
  - Two more blurs: `FloatingNavBarContainer :455-461` (legacy) and `ai_coach_sheet.dart:545`.
  - The snake path builds every node eagerly in a `Stack` with per-node `BoxShadow` (`train_home_screen.dart:1847-1876`).
  - `RepaintBoundary` appears 8×, on the board (good).
  - `LotusFloatingBubble` repaints continuously while visible.
  - `ChessgroundImages.instance.clear()` on a piece-set change (`chess_board_wrapper.dart:144`) evicts every set.
- **Tasks:**
  - **PF-T1 (P1, S):** auto-enable reduce effects when `MediaQuery.disableAnimations`, on low-RAM devices (`ActivityManager.isLowRamDevice` via the channel), or on frame-time regressions. Otherwise replace the blur with an opaque surface at 0.96 alpha plus a hairline.
    - *Acceptance:* `flutter run --profile` on a 3 GB Android shows a raster thread under 8 ms while scrolling Learn.
  - **PF-T2 (P2, M):** virtualise the path (`ListView.builder` of rows with a `CustomPainter` connector), `RepaintBoundary` per node, and pause the bubble animation when off-screen (`TickerMode`/`VisibilityDetector`).

---

## 15. Brand surfaces: app icons, player card share, what's new, rate-us

- **App icons.** Lotus has 7 icons (`app_icons/blue, gold, jade, lotus, pink, silver, wood.png`, 180×180) plus `icon_page.dart`. ChessMind has 7 aliases (`AndroidManifest`: Classic/Lotus/Blue/Emerald/Violet/Gold/Crimson; `app_theme.dart:217-283`), including **`.MainActivityAliasLotus` with Lotus's exact gradient** (S1 brand). Task **AI-T1 (P0, S):** rename it to "Saffron" and change its colours. Keep the alias migration so existing users don't lose their icon.
- **Player card share.** It exists (`profile_screen.dart:30-60`). Task **PC-T2 (P1, S):** a 1080×1350 export with a language-aware layout, plus a "share game GIF/PNG of key moment" option (Lotus has `share_board_picture.dart`).
- **What's new.** Lotus has `WhatsNewView` with Home, Board, Lesson, Play, Stats and Bar slides. ChessMind has none (grep = 0). Task **WN-T1 (P2, S):** a version-gated 2–3 slide sheet driven by JSON.
- **Rate-us.** Lotus has `rate_in_app.dart` and "Enjoy LotusChess? Take a moment to rate us!". ChessMind has none. Task **RU-T1 (P2, S):** add `in_app_review`, triggered only after a *positive* moment (third session-complete with ≥80% accuracy, or a rank-up), at most once per 90 days, and never after a loss or mistake.

---

## 16. Proposed ChessMind design tokens ("Oasis & Saffron")

All ratios were computed (`scratchpad/analysis/contrast.py`). Implement as a `ThemeExtension<CmTokens>` in `lib/core/theme/tokens.dart`.

### 16.1 Colour, light
| Token | Hex | Use | Contrast |
|---|---|---|---|
| `canvas` | `#FAF7F2` | scaffold (warm sand; not Lotus `#F6F4F1`) | — |
| `surface` | `#FFFFFF` | cards | — |
| `surface2` | `#F1ECE3` | segmented track, chips | — |
| `text` | `#0E1B2A` | primary text | 16.26 on canvas |
| `textMuted` | `#4A5566` | secondary | 7.06 canvas / 7.55 white |
| `textSubtle` | `#5F6B7A` | inactive nav, captions | 5.43 on white |
| `primary` | `#0B6E69` | buttons, selected | white on it 6.09; as text on canvas 5.70 |
| `primaryContainer` | `#E3EFEE` | tinted selected bg | text on it 14.76 |
| `accent` (saffron) | `#B7791F` | icons, large numerals, stars | 3.41 (large/UI only) |
| `accentStrong` | `#8A5A12` | accent text/fills w/ white | 5.91 |
| `success` | `#157F3B` | correct | white 5.08 |
| `error` | `#C4322B` | wrong | white 5.47 |
| `warningText` | `#9A5B00` | warnings | 5.43 on white |
| `info` | `#1F6FD1` | brilliant/info | white 4.94 |
| `borderDecor` | `#D9D3C7` | card hairlines (decorative only) | 1.39 |
| `borderControl` | `#8A8F98` | inputs, outlined buttons, switch track | 3.25 on white |
| Pillars | Foundations `#4F46E5` · Openings `#B4232C` · Tactics `#1F6FD1` · Endgames `#157F3B` | node fills w/ white glyph | 6.29 / 6.53 / 4.94 / 5.08 |

### 16.2 Colour, dark
| Token | Hex | Contrast |
|---|---|---|
| `canvas` | `#0B1118` | — |
| `surface` / `surface2` | `#141C26` / `#1C2633` | — |
| `text` | `#EEF2F6` | 16.85 on canvas |
| `textMuted` | `#A3AFBF` | 7.71 surface / 6.87 surface2 |
| `textSubtle` | `#8B97A8` | 6.40 canvas |
| `primary` / `onPrimary` | `#4FD1C5` / `#0B1118` | 10.17 |
| `accent` | `#E3B341` | 9.74 |
| `success` / `error` / `info` | `#3DD68C` / `#FF7A70` / `#60A5FA` | 10.11 / 7.47 / 7.46 |
| Pillars | `#818CF8` / `#F87171` / `#60A5FA` / `#4ADE80` | 6.36 / 6.85 / 7.46 / 10.88 |
| `borderControl` | `#5B6878` | ≥3:1 vs surface (verify in CI) |

### 16.3 Move classification (CVD-safe: shape + glyph + colour, Okabe-Ito-derived)
| Class | Glyph | Shape | Colour (light) |
|---|---|---|---|
| brilliant | `!!` | hexagon | `#1F6FD1` |
| great | `!` | hexagon | `#3B9EDB` |
| best | `★` | circle | `#157F3B` |
| good | `✓` | circle | `#4C9A6A` |
| book | `📖` / book icon | rounded square | `#8A5A12` |
| inaccuracy | `?!` | triangle | `#C98A00` (glyph dark) |
| mistake | `?` | triangle | `#D55E00` |
| blunder | `??` | octagon | `#C4322B` |

The rule: inaccuracy, mistake and blunder differ by **glyph and shape**, never colour alone.

### 16.4 Typography (Arabic-first)
- Families: **IBM Plex Sans Arabic** (ar) and **IBM Plex Sans** (en), weights 400/500/600/700. Numerals and notation use tabular figures. Display uses Reem Kufi 600 (optional, ranks and hero numbers only).
- Arabic sizes are +1 px with a taller line height, for diacritics and descenders.

| Role | EN size/line | AR size/line | Weight |
|---|---|---|---|
| display | 32/40 | 34/52 | 700 |
| headline | 26/32 | 28/42 | 700 |
| title-lg | 22/28 | 23/36 | 600 |
| title | 18/24 | 19/30 | 600 |
| body-lg | 16/24 | 17/28 | 400 |
| body | 14/20 | 15/24 | 400 |
| label (buttons, tabs) | 14/20 | 15/22 | 600 |
| caption (minimum) | 12/16 | 12.5/20 | 500 |

- No letter-spacing on Arabic (it breaks joining). Negative tracking is for EN headings only.
- Nothing below 12 px. All sizes scale with `TextScaler` up to 2.0 (layouts tested at 1.3 and 2.0).

### 16.5 Spacing, radii, elevation, targets
- **Spacing (4-pt):** 4, 8, 12, 16, 20, 24, 32, 40, 56. Screen gutter 16 (compact) or 24 (medium+). Card padding 16/20.
- **Radii:** xs 6 (chips), sm 10 (inputs), md 14 (buttons), lg 20 (cards), xl 28 (sheets), pill 999. Board 8, or 0 when edge-to-edge.
- **Elevation:** e0 = hairline `borderDecor`; e1 = `0 2 8 rgba(14,27,42,.06)`; e2 = `0 8 24 rgba(14,27,42,.10)`. Dark mode uses surface steps instead of shadows.
- **Targets:** at least 48×48 dp. Visual icon buttons are 40 within a 48 hit area. The segmented tab height is 44 within a 48 hit area.

### 16.6 Motion
| Token | Duration | Curve | Use |
|---|---|---|---|
| `instant` | 90 ms | easeOut | press scale 0.97 |
| `fast` | 140 ms | easeOutCubic | piece slide, toggles |
| `base` | 220 ms | Cubic(0.2,0,0,1) | tab/pillar switch, cue-strip state |
| `slow` | 320 ms | Cubic(0.2,0,0,1) | page, sheet |
| `celebrate` | 600–1200 ms | spring (damping 0.7) | star unfold, rank-up |
| `exit` | ×0.75 of enter | easeInCubic | dismissals |

- Every token becomes 0 under `disableAnimations` or reduce motion.
- Infinite loops are banned, except progress indicators.

---

## 17. Prioritised backlog (all tasks)

| ID | Task | Files | P | Effort |
|---|---|---|---|---|
| V-T1 | Original palette tokens; purge Lotus colours/identifiers | `core/theme/app_theme.dart`, `core/widgets/lotus_components.dart`, all `Lotus*` | P0 | M |
| PC-T1 | Original rarity ladder + card art | `profile/player_rarity.dart`, `profile_screen.dart` | P0 | M |
| AI-T1 | Rename/recolour "Lotus" app icon alias | `app_theme.dart:225-231`, `AndroidManifest.xml`, `MainActivity.kt`, iOS plist | P0 | S |
| V-T2 | Plex Sans Arabic/Latin real weights | `pubspec.yaml`, `assets/fonts`, `app_theme.dart` | P0 | S |
| RTL-T1 | Fix double-mirrored chevrons (5 sites) | `lotus_components.dart:687`, `play_screen.dart:513-526`, `puzzles_screen.dart:852,896`, `train_home_screen.dart:406,490`, `review_screen.dart:1297` | P0 | S |
| FB-T1 | Accessible `CueStrip` (contrast + liveRegion + glyph) | `lotus_components.dart:792-847` + 6 call sites | P0 | S |
| B-T1 | Promotion picker | `core/widgets/chess_board_wrapper.dart`, controllers | P0 | M |
| A-T1/A-T2 | Semantics + 48 dp targets on shared components | `lotus_components.dart`, `train_home_screen.dart:2051-2124` | P0 | M |
| SE-T1 | Labeled switch rows | `settings_screen.dart:470-547` | P0 | S |
| MO-T1 | Honour OS reduce-motion | `lotus_components.dart`, `starburst_celebration.dart`, board | P0 | S |
| DM-T1 | Dark tokens + control borders ≥3:1 | `app_theme.dart` | P0 | S |
| B-T2/A-T4 | Board screen-reader layer | new `core/widgets/board_semantics.dart` | P0 | L |
| IA-T1/T2/T3 | 4-tab shell, nested routes, persistent pillar | `core/router/app_router.dart`, `train_home_screen.dart` | P1 | M |
| L-T1/T2/T3 | ARB + ICU plurals + bidi isolates | `core/l10n/`, all features | P1 | L |
| R-T1 | Unified CVD-safe move-class style | `game_review_service.dart:21-27`, `brand_widgets.dart`, badges | P1 | S |
| L-T1b | `BoardPageScaffold` (no board in scroll) | lesson/puzzle/endgame/flash screens | P1 | M |
| H-T1 | Today plan card | `train_home_screen.dart` + provider | P1 | M |
| OB-T1/T2 | Board-first onboarding; labeled fields | `auth/onboarding_and_auth_screen.dart` | P1 | M |
| SH-T1 | Haptics service honouring setting | `chess_sound_service.dart`, 12 call sites | P1 | S |
| B-T3/T4/T5 | Live settings, CVD board palette, user arrows | `chess_board_wrapper.dart` | P1 | M |
| ES-T1 | Empty/loading/error/offline component | new `core/widgets/cm_state_view.dart` | P1 | M |
| A-T3 | Text scaling ≥2.0 goldens; min 12 px | global | P1 | M |
| PF-T1 | Blur gating / device perf | `app_router.dart:342-349` | P1 | S |
| SE-T2/T3 | Advanced section; Accessibility section | `settings_screen.dart` | P1 | M |
| ST-T1 | Insights sub-tab with progressive empty hints | review/profile | P1 | M |
| RTL-T2/T3 | Rail SafeArea, supportsRtl, lint | `app_router.dart:357`, manifest | P1 | S |
| MO-T2/T3 | Rolling numbers, piece flight, original Lottie/Rive | new widgets | P1/P2 | M |
| V-T3/V-T4 | Colour-literal codemod; original achievement art | global, `assets/branding` | P1 | L/M |
| SH-T2/T3 | Original SFX pack; Arabic lesson narration | `assets/audio` | P2/P1 | M |
| T-T1 | Window classes + `BoardSplitScaffold` | `responsive_layout.dart` | P2 | M |
| PF-T2 | Virtualised path | `train_home_screen.dart:1802-2049` | P2 | M |
| WN-T1/RU-T1 | What's new; respectful rate-us | new | P2 | S |
| PC-T2 | Portrait share export + key-moment share | `share_card_service.dart` | P1 | S |

---

## 18. Top 12 prioritised tasks

1. **V-T1 + AI-T1 + PC-T1 (P0):** original identity ("Oasis & Saffron" tokens), purging Lotus colours, the "Lotus" icon alias, `Lotus*` identifiers and the Lotus-derived rarity ladder.
2. **B-T1 (P0):** promotion and underpromotion picker on every board.
3. **RTL-T1 (P0):** remove the manual chevron swaps at 5 sites, including `LotusChevron`, so every list row points correctly in Arabic.
4. **FB-T1 (P0):** an accessible `CueStrip` (≥4.5:1, glyph plus word, `liveRegion`) replacing the 2.3:1 success banner.
5. **A-T1/A-T2 + SE-T1 (P0):** semantics and 48 dp targets on shared components, plus labeled switch rows.
6. **V-T2 (P0):** real font weights (IBM Plex Sans Arabic/Latin 400–700) to end faux-bold.
7. **DM-T1 + contrast (P0):** primary/on-primary pairs ≥4.5:1 in both modes, and control borders ≥3:1. Cut the accents from 7 to 2.
8. **MO-T1 (P0):** honour OS reduce-motion and stop the infinite loops.
9. **B-T2 (P0, L):** board screen-reader layer (square semantics plus spoken moves in ar/en).
10. **IA-T1/T2/T3 (P1):** 4-tab shell (Learn / Play / Games / Me), nested routes, persistent and deep-linkable pillars, no hidden tools drawer.
11. **L-T1/T2/T3 (P1):** ARB/gen-l10n with Arabic ICU plurals and bidi isolates, replacing about 920 inline ternaries.
12. **L-T1b + R-T1 (P1):** `BoardPageScaffold` (the board is never inside a scroll view; one morphing cue strip with a "why" button) plus one CVD-safe move-classification system.

## 19. Three-line verdict
ChessMind already has Lotus's skeleton (snake path, pillars, edge-to-edge board, player card, ar/en voice), but it ships Lotus's colours, gradient, rarity ladder and naming. That is a brand and takedown risk, and it makes the app read as a clone.
Its craft gaps are concrete and fixable in roughly 3–4 sprints: 2 `Semantics(` usages in the whole app, a default accent that fails AA (3.65:1 and 4.02:1), faux-bold Inter, no promotion UI, double-mirrored RTL chevrons, and about 920 l10n ternaries.
Ship an original Arabic-first identity (Oasis teal and saffron, khatam motifs, Plex Arabic, Fusha narration) with full screen-reader play and CVD-safe feedback, and ChessMind beats Lotus where Lotus is weakest instead of trailing it where Lotus is strongest.
