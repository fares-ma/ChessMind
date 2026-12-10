> **[Historical Roadmap — v8.1]** Completed and superseded by `v8.9.0+17` (`CHESSMIND_GUIDE.md`, `GLOSSARY.md`, and `chessmind/pubspec.yaml` are authoritative).

# ChessMind v8.1 — Pure Lotus Final Polish & Completeness Roadmap

Saved as the permanent implementation specification & checklist for completing every remaining gap, cleanup, and high-impact upgrade cleanly in verified milestones.

---

## Milestone 1: Native Android Polish (Launcher Icon, Dark Splash, Automatic Lichess OAuth Deep-Link)
- [x] Replace old pixelated green/blue `android/app/src/main/res/mipmap-*/ic_launcher.png` across all densities (`mdpi`, `hdpi`, `xhdpi`, `xxhdpi`, `xxxhdpi`) with the sculpted Pure Lotus Monochrome **Staunton Knight** emblem.
- [x] Add Android 8+ **Adaptive Icon** (`mipmap-anydpi-v26/ic_launcher.xml` + crisp vector `drawable/ic_launcher_foreground.xml` + `#121316` monochrome background).
- [x] Update `drawable/launch_background.xml` & `drawable-v21/launch_background.xml` + `values/styles.xml` & `values-night/styles.xml` with a calm `#121316` / `#F5F5F7` Pure Lotus splash screen featuring the centered Knight emblem (eliminates white startup flash).
- [x] Wire `MainActivity.kt` (`onCreate` + `onNewIntent`) with `MethodChannel('com.chessmind.chessmind/oauth')` so incoming `chessmind://auth/lichess?code=...` intents are delivered straight to Dart and complete Lichess OAuth 2.0 PKCE automatically without manual copy/paste.
- [x] **Verification Gate:** Visually inspect rendered `ic_launcher.png`, verify Kotlin + Dart static analysis (`flutter analyze`) & tests pass.

## Milestone 2: Complete 162-Lesson Snake Ladder, Seamless "Next Lesson" Flow & Decluttered Tools
- [x] Remove the `.take(8)` cap in `lib/features/train/train_home_screen.dart` so all **162 lessons across all 14 chapters** appear directly on the Snake Path (grouped cleanly with section dividers inside each chapter).
- [x] Upgrade `lib/features/courses/lotus_lesson_player.dart` lesson completion view with a calm Pure Lotus celebration banner (XP earned + streak) and a direct **"الدرس التالي في السلم ← / Next Lesson"** CTA that advances straight to the next lesson in the chapter/ladder.
- [x] Simplify `_openToolsSheet` in `train_home_screen.dart` down to **3 focused tools** (`بطاقات أخطائك`, `رؤية الرقعة`, `مختبر المواقف / Playout`), hide Placement Test once calibrated, and place `خطة 90 يوماً` & `اختبار الترقية` cleanly inside Profile.
- [x] **Verification Gate:** `flutter analyze` (0 issues) + full `flutter test` passing.

## Milestone 3: Auto-Matched Bot Elo & Background Auto-Blunder Extractor
- [x] In `lib/features/play/play_controller.dart`, automatically initialize the default bot opponent to the `BotLevel` closest to `userStatsProvider.effectiveElo` (with manual override still available in New Game).
- [x] Create `lib/features/account/auto_blunder_service.dart`: after syncing games from Chess.com / Lichess, quietly scans the player's latest unanalyzed online games off-thread (fast tactical hanging-piece / missed-capture check) to generate up to 3 real `PersonalMistakeCard`s automatically — and surface a calm 1-line prompt on the Snake Path (`"وجدنا X فرص ضائعة في مبارياتك الأخيرة — تدرّب عليها في دقيقة!"`).
- [x] **Verification Gate:** Add dedicated unit tests for Auto-Matched Bot Elo & Auto-Blunder Extractor + run `flutter analyze` & `flutter test`.

## Milestone 4: Pure Lotus Visual Unification on Secondary Screens (Profile & Openings)
- [x] Upgrade `lib/features/profile/profile_screen.dart` to Simple-First Pure Lotus layout (clean player identity, Elo, Streak, XP, 90-Day Roadmap & Rank Test rows upfront; heavy heatmaps, rarity math, and badges grid tucked behind a clean `"إحصائيات تفصيلية ▾"` toggle).
- [x] Upgrade `lib/features/openings/openings_screen.dart` with a clean Simple-First header & `"متقدم / Advanced"` toggle hiding dense repertoire/explorer chrome until requested.
- [x] **Verification Gate:** `flutter analyze` (0 issues) + full `flutter test` (zero overflow on Phone & 10" Tablet in Arabic RTL and English LTR).

## Milestone 5: Final Build, Live Preview Verification & Release Metadata
- [x] Run complete `flutter analyze --no-pub` and `flutter test --no-pub` (100% pass).
- [x] Build final Android Release APK (`flutter build apk --release --no-pub`) and update `server/release_meta.json` (`v8.1.0`).
- [x] Restart live 64-bit WASM preview (`http://127.0.0.1:8765`) and visually verify all upgraded screens with the browser inspector.
