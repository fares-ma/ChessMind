import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/data/courses_data.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/sample_games_data.dart';
import 'package:chessmind/features/courses/courses_controller.dart';
import 'package:chessmind/features/profile/profile_screen.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/e2e_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final repoRoot = resolveRepoRoot();
  final cfg = loadE2EConfig(repoRoot);
  late String libSource;

  setUpAll(() {
    libSource = readAllChessmindLibSource(repoRoot);
  });

  // ---------------------------------------------------------------------------
  // F12 — Port of 12 MAUI Smart Features
  // ---------------------------------------------------------------------------

  testWidgets(
    'T1-F12-01 Placement Test (5 positions) + 6-stage training plan + 90-day Elo projection',
    (tester) async {
      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844));
      expectNoFlutterErrors(errors, context: 'T1-F12-01');

      if (!E2EMode.isSelftest) {
        final hasPlacement = RegExp(r'PlacementTest|ProficiencyTest|proficiency', caseSensitive: false).hasMatch(libSource);
        final hasRoadmap = RegExp(r'LearningRoadmap|6.{0,12}stage|Stage 1', caseSensitive: false).hasMatch(libSource);
        final hasProjection = RegExp(r'EloProjection|90.{0,10}day', caseSensitive: false).hasMatch(libSource);
        expect(hasPlacement, isTrue, reason: 'Flutter v6.0 missing ported 5-position Placement Test.');
        expect(hasRoadmap, isTrue, reason: 'Flutter v6.0 missing ported 6-stage training plan.');
        expect(hasProjection, isTrue, reason: 'Flutter v6.0 missing ported 90-day Elo projection.');
      }

      for (var s = 0; s <= 5; s++) {
        expect(PlacementValidator.estimateElo(s), 550 + s * 220);
      }
      final proj = EloProjectionValidator.project(currentElo: 1210, completed: 10, total: 40, lessonsPerDay: 2);
      expect(proj.targetElo, 1500);
      expect(proj.weeks, inInclusiveRange(2, 16));
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F12-02 3-box mistake flashcards (Mistake/Unsure/Done) and Rank Tests',
    (tester) async {
      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844));
      expectNoFlutterErrors(errors, context: 'T1-F12-02');

      if (!E2EMode.isSelftest) {
        final hasThreeBox = RegExp(r'MistakeBucket|mistake_cards|Unsure', caseSensitive: false).hasMatch(libSource);
        final hasRankTest = RegExp(r'RankTest|BuildRankTestDeck', caseSensitive: false).hasMatch(libSource);
        expect(hasThreeBox, isTrue, reason: 'Flutter v6.0 missing 3-box mistake flashcards.');
        expect(hasRankTest, isTrue, reason: 'Flutter v6.0 missing Rank Tests feature.');
      }

      final card = ThreeBoxMasteryState();
      card.record(false);
      expect(card.bucket, 0); // Mistake
      card.record(true);
      expect(card.bucket, 1); // Unsure (pts 2)
      card.record(true);
      card.record(true);
      card.record(true);
      expect(card.points, 6);
      expect(card.bucket, 2); // Done
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F12-03 Interactive Playout + step-by-step Show Why + Free Position Lab',
    (tester) async {
      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844));
      expectNoFlutterErrors(errors, context: 'T1-F12-03');

      if (!E2EMode.isSelftest) {
        final hasPlayout = RegExp(r'Playout|FreeCoach|SurviveDraw25|Survive.{0,5}25', caseSensitive: false).hasMatch(libSource);
        final hasShowWhy = RegExp(r'Show Why|اعرض السبب|ComputeRefutation', caseSensitive: false).hasMatch(libSource);
        final hasPosLab = RegExp(r'PositionLab|PositionAnalyzer|مختبر الوضعيات', caseSensitive: false).hasMatch(libSource);
        expect(hasPlayout, isTrue, reason: 'Flutter v6.0 missing Interactive Playout mode.');
        expect(hasShowWhy, isTrue, reason: 'Flutter v6.0 missing step-by-step Show Why.');
        expect(hasPosLab, isTrue, reason: 'Flutter v6.0 missing Free Position Lab.');
      }

      await tester.runAsync(() async {
        final engine = LocalDartEngineService();
        final eval = await engine.evaluate('6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1', depth: 2);
        expect(eval.bestMoveUci, isNotNull);
        expect(eval.pv, isNotEmpty);
        await engine.dispose();
      });
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F12-04 Deep Lichess/Chess.com analytics + Syzygy 7-piece + BYOK AI Coach',
    () {
      if (!E2EMode.isSelftest) {
        final hasDeepAnalytics =
            libSource.contains('StrongestOpening') ||
            libSource.contains('strongestOpening') ||
            libSource.contains('ExpectedEloGain90Days') ||
            libSource.contains('expectedEloGain90Days');
        final hasSyzygy = RegExp(r'syzygy|tablebase\.lichess', caseSensitive: false).hasMatch(libSource);
        final hasByok = RegExp(r'ExternalAiCoach|gemini|anthropic|openai', caseSensitive: false).hasMatch(libSource);
        expect(hasDeepAnalytics, isTrue, reason: 'Flutter v6.0 missing deep Lichess/Chess.com analytics.');
        expect(hasSyzygy, isTrue, reason: 'Flutter v6.0 missing Syzygy 7-piece integration.');
        expect(hasByok, isTrue, reason: 'Flutter v6.0 missing BYOK AI Coach.');
      }

      const syzygyFen = '8/8/8/8/8/4k3/4P3/4K3 w - - 0 1';
      final setup = Setup.parseFen(syzygyFen);
      expect(setup.board.pieces.length, lessThanOrEqualTo(7));
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F12-05 Board Vision + Blindfold + 6-tier Rarity + Forgiving Streak + Daily Reminders',
    (tester) async {
      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844));
      expectNoFlutterErrors(errors, context: 'T1-F12-05');

      if (!E2EMode.isSelftest) {
        final hasVision = RegExp(r'BoardVision|رؤية الرقعة', caseSensitive: false).hasMatch(libSource);
        final hasBlindfold = RegExp(r'blindfold|hidePieces|أعمى', caseSensitive: false).hasMatch(libSource);
        final hasRarity = RegExp(r'Prismatic|Blooming|PlayerRarity', caseSensitive: false).hasMatch(libSource);
        final hasReminder = RegExp(r'DailyReminder|POST_NOTIFICATIONS|reminderHour', caseSensitive: false).hasMatch(libSource);
        expect(hasVision, isTrue, reason: 'Flutter v6.0 missing Board Vision 30s drill.');
        expect(hasBlindfold, isTrue, reason: 'Flutter v6.0 missing Blindfold mode.');
        expect(hasRarity, isTrue, reason: 'Flutter v6.0 missing 6-tier Rarity Card.');
        expect(hasReminder, isTrue, reason: 'Flutter v6.0 missing Daily Reminders scheduler.');
      }

      expect(RarityTierValidator.computeKey(0, 0, 0), 'base');
      expect(RarityTierValidator.computeKey(3, 2, 6), 'bronze');
      expect(RarityTierValidator.computeKey(8, 5, 16), 'silver');
      expect(RarityTierValidator.computeKey(18, 10, 35), 'gold');
      expect(RarityTierValidator.computeKey(35, 18, 70), 'blooming');
      expect(RarityTierValidator.computeKey(60, 30, 120), 'prismatic');
      expect(ForgivingStreakValidator.compute(5, '2026-11-29', '2026-12-01'), 4);
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F13 — Flutter Unified Backend API + Offline-First
  // ---------------------------------------------------------------------------

  test(
    'T1-F13-01 Unified API client /v1/engine/analyze with X-ChessMind-Key',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/engine/analyze'), isTrue, reason: 'Flutter v6.0 missing /v1/engine/analyze client.');
        expect(RegExp(r'X-ChessMind-Key', caseSensitive: false).hasMatch(libSource), isTrue, reason: 'Flutter v6.0 missing X-ChessMind-Key header.');
      }

      LoopbackMockServer? mock;
      Uri baseUri;
      if (E2EMode.isLive) {
        baseUri = Uri.parse(Platform.environment['CHESSMIND_BASE_URL'] ?? 'https://chess.digitbox.tech');
      } else {
        mock = await LoopbackMockServer.start();
        baseUri = mock.baseUri;
      }

      try {
        final key = resolveLiveOrMockKey(cfg, user: 'u1');
        await runWithRealHttp(() async {
          final http = HttpClient();
          try {
            final req = await http.postUrl(baseUri.resolve('/v1/engine/analyze'));
            req.headers.set('X-ChessMind-Key', key);
            req.headers.contentType = ContentType.json;
            req.write(jsonEncode({
              'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
              'depth': 8,
              'multipv': 2,
            }));
            final resp = await req.close();
            expect(resp.statusCode, 200);
            final body = jsonDecode(await utf8.decoder.bind(resp).join()) as Map<String, dynamic>;
            expect(body['best_move_uci'], isA<String>());
            expect((body['best_move_uci'] as String).length, inInclusiveRange(4, 5));
            expect(body['pv'], isA<List>());
            expect(body['pv'] as List, isNotEmpty);
          } finally {
            http.close(force: true);
          }
        });
      } finally {
        await mock?.close();
      }
    },
    tags: ['tier1', 'predeploy', 'live', 'selftest'],
  );

  test(
    'T1-F13-02 /v1/sync push and pull (client_app: flutter) and local UserStats merge',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/sync'), isTrue, reason: 'Flutter v6.0 missing /v1/sync client.');
      }

      LoopbackMockServer? mock;
      Uri baseUri;
      if (E2EMode.isLive) {
        baseUri = Uri.parse(Platform.environment['CHESSMIND_BASE_URL'] ?? 'https://chess.digitbox.tech');
      } else {
        mock = await LoopbackMockServer.start();
        baseUri = mock.baseUri;
      }

      try {
        final key = resolveLiveOrMockKey(cfg, user: 'u1');
        await runWithRealHttp(() async {
          final http = HttpClient();
          try {
            final postReq = await http.postUrl(baseUri.resolve('/v1/sync'));
            postReq.headers.set('X-ChessMind-Key', key);
            postReq.headers.contentType = ContentType.json;
            postReq.write(jsonEncode({
              'schema_version': 1,
              'client_app': 'flutter',
              'device_id': 'flutter-e2e-tab',
              'platform': 'android',
              'client_updated_at': DateTime.now().toUtc().toIso8601String(),
              'state': {
                'xp': 320,
                'streak_score': 6,
                'solved_puzzles': ['fl_sync_p1'],
                'learned_lines': {'london_1': {'points': 5, 'bucket': 1}},
                'mistake_cards': <String, dynamic>{},
                'course_progress': <String, dynamic>{},
                'endgame_progress': <String, dynamic>{},
                'profile_stats': <String, dynamic>{},
                'settings': <String, dynamic>{},
              },
            }));
            final postResp = await postReq.close();
            expect(postResp.statusCode, 200);
            final pushed = jsonDecode(await utf8.decoder.bind(postResp).join()) as Map<String, dynamic>;
            final pushedState = pushed['state'] as Map<String, dynamic>;
            expect(pushedState['xp'] as int, greaterThanOrEqualTo(320));
            expect(pushedState['solved_puzzles'] as List, contains('fl_sync_p1'));
          } finally {
            http.close(force: true);
          }
        });

        SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(NoopSoundService()),
          ],
        );
        addTearDown(container.dispose);
        final backup = container.read(userStatsProvider.notifier).exportBackupJson();
        expect(await container.read(userStatsProvider.notifier).importBackupJson(backup), isTrue);
      } finally {
        await mock?.close();
      }
    },
    tags: ['tier1', 'predeploy', 'live', 'selftest'],
  );

  test(
    'T1-F13-03 Hybrid /v1/puzzles/query, /v1/openings/search (Arabic name_ar), /v1/syzygy/probe',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/puzzles/query'), isTrue, reason: 'Flutter v6.0 missing /v1/puzzles/query.');
        expect(libSource.contains('/v1/openings/search'), isTrue, reason: 'Flutter v6.0 missing /v1/openings/search.');
        expect(libSource.contains('/v1/syzygy/probe'), isTrue, reason: 'Flutter v6.0 missing /v1/syzygy/probe.');
      }

      LoopbackMockServer? mock;
      Uri baseUri;
      if (E2EMode.isLive) {
        baseUri = Uri.parse(Platform.environment['CHESSMIND_BASE_URL'] ?? 'https://chess.digitbox.tech');
      } else {
        mock = await LoopbackMockServer.start();
        baseUri = mock.baseUri;
      }

      try {
        final key = resolveLiveOrMockKey(cfg, user: 'u1');
        await runWithRealHttp(() async {
          final http = HttpClient();
          try {
            Future<Map<String, dynamic>> getJson(String pathAndQuery) async {
              final req = await http.getUrl(baseUri.resolve(pathAndQuery));
              req.headers.set('X-ChessMind-Key', key);
              final resp = await req.close();
              expect(resp.statusCode, 200);
              return jsonDecode(await utf8.decoder.bind(resp).join()) as Map<String, dynamic>;
            }

            final puz = await getJson('/v1/puzzles/query?theme=fork&min_elo=1000&max_elo=1400&limit=5&offset=0');
            expect((puz['items'] as List), isNotEmpty);

            final open = await getJson('/v1/openings/search?q=Sicilian&elo_band=1400_1900&limit=5');
            final openItems = open['items'] as List;
            expect(openItems, isNotEmpty);
            final firstOpen = openItems.first as Map<String, dynamic>;
            expect(containsArabicUnicode(firstOpen['name_ar'] as String?), isTrue);

            final syz = await getJson('/v1/syzygy/probe?fen=${Uri.encodeQueryComponent('8/8/8/8/8/4k3/4P3/4K3 w - - 0 1')}');
            expect(syz['category'], isNotNull);
            expect(syz['dtz'], isNotNull);
          } finally {
            http.close(force: true);
          }
        });
      } finally {
        await mock?.close();
      }
    },
    tags: ['tier1', 'predeploy', 'live', 'selftest'],
  );

  test(
    'T1-F13-04 Local engine offline fallback (LocalDartEngineService / libmultistockfish_light.so)',
    () async {
      final engine = LocalDartEngineService();
      const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      final eval = await engine.evaluate(fen, depth: 2);
      expect(eval.bestMoveUci, isNotNull);
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      final mv = Move.parse(eval.bestMoveUci!);
      expect(mv, isNotNull);
      expect(pos.isLegal(mv!), isTrue);
      await engine.dispose();
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F13-05 Flutter Release APK libmultistockfish_light.so and size ceiling <= 48 MB',
    () {
      final sep = Platform.pathSeparator;
      final apkFile = File('${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk');
      expect(apkFile.existsSync(), isTrue, reason: 'Missing Flutter Release APK at ${apkFile.path}');
      final sizeMb = apkFile.lengthSync() / (1024 * 1024);
      expect(sizeMb, lessThanOrEqualTo(48.0));

      final entries = readApkZipEntries(apkFile);
      final hasStockfish = entries.any((e) => e.name == 'lib/arm64-v8a/libmultistockfish_light.so');
      expect(hasStockfish, isTrue, reason: 'Missing lib/arm64-v8a/libmultistockfish_light.so');

      if (!E2EMode.isSelftest) {
        final manifest = File('${repoRoot.path}${sep}chessmind${sep}android${sep}app${sep}src${sep}main${sep}AndroidManifest.xml').readAsStringSync();
        expect(manifest.contains('android.permission.INTERNET'), isTrue, reason: 'Flutter v6.0 AndroidManifest.xml missing INTERNET permission.');
      }
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F14 — Flutter 14-Chapter Lotus-Depth Courses
  // ---------------------------------------------------------------------------

  test(
    'T1-F14-01 Courses match Lotus 14 chapters, 42 sections, 162 lessons, 5297 snippets',
    () {
      expect(kCourseChapters.length, 14);
      final sep = Platform.pathSeparator;
      if (E2EMode.isSelftest) {
        final sharedCourse = File('${repoRoot.path}${sep}shared${sep}content${sep}courses_14ch.json.gz');
        final stats = inspectCoursesBundle(readGzipJson(sharedCourse));
        expect(stats.chapters, 14);
        expect(stats.sections, 42);
        expect(stats.lessons, 162);
        expect(stats.snippets, 5297);
      } else {
        final assetsDir = Directory('${repoRoot.path}${sep}chessmind${sep}assets');
        final bundled = assetsDir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('courses') && f.path.endsWith('.json.gz')).toList();
        expect(bundled, isNotEmpty, reason: 'Flutter v6.0 missing bundled courses_14ch.json.gz asset.');
        final stats = inspectCoursesBundle(readGzipJson(bundled.first));
        expect(stats.chapters, 14);
        expect(stats.sections, 42);
        expect(stats.lessons, 162);
        expect(stats.snippets, 5297);
      }
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F14-02 All 7 snippet types, 148 Quiz MCQs, 3889 arrows, 325 circles',
    () {
      final sep = Platform.pathSeparator;
      File? courseFile;
      if (E2EMode.isSelftest) {
        courseFile = File('${repoRoot.path}${sep}shared${sep}content${sep}courses_14ch.json.gz');
      } else {
        final assetsDir = Directory('${repoRoot.path}${sep}chessmind${sep}assets');
        final bundled = assetsDir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('courses') && f.path.endsWith('.json.gz')).toList();
        expect(bundled, isNotEmpty, reason: 'Flutter v6.0 missing Lotus courses_14ch.json.gz asset.');
        courseFile = bundled.first;
      }

      final stats = inspectCoursesBundle(readGzipJson(courseFile));
      expect(stats.typeCounts['lesson'], 4435);
      expect(stats.typeCounts['key_position'], 381);
      expect(stats.typeCounts['playable_exercise'], 206);
      expect(stats.typeCounts['puzzle'], 188);
      expect(stats.typeCounts['move_to_play'], 60);
      expect(stats.typeCounts['move_to_square'], 22);
      expect(stats.typeCounts['move_four_times'], 5);
      expect(stats.quizzes, 148);
      expect(stats.arrows, 3889);
      expect(stats.circles, 325);
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F14-03 Arabic translations across all 14 chapters (>= 99.9%)',
    (tester) async {
      final sep = Platform.pathSeparator;
      final courseFile = E2EMode.isSelftest
          ? File('${repoRoot.path}${sep}shared${sep}content${sep}courses_14ch.json.gz')
          : (() {
              final assetsDir = Directory('${repoRoot.path}${sep}chessmind${sep}assets');
              final bundled = assetsDir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('courses') && f.path.endsWith('.json.gz')).toList();
              expect(bundled, isNotEmpty, reason: 'Flutter v6.0 missing Lotus courses bundle for Arabic validation.');
              return bundled.first;
            })();

      final stats = inspectCoursesBundle(readGzipJson(courseFile));
      expect(stats.arabicCoverage, greaterThanOrEqualTo(0.999));

      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844), locale: 'ar');
      expectNoFlutterErrors(errors, context: 'T1-F14-03');
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('التعلّم')));
      await tester.pumpAndSettle();
      expect(find.text('الكورسات'), findsWidgets);
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F14-04 Endgames (>= 60) and Master Games (>= 17) FEN and move legality via dartchess',
    () {
      expect(kEndgameDrills.length, greaterThanOrEqualTo(60));
      for (final eg in kEndgameDrills) {
        final pos = Chess.fromSetup(Setup.parseFen(eg.fen));
        expect(pos.isGameOver, isFalse, reason: 'Endgame ${eg.id} starts already game over.');
        expect(pos.turn, eg.playerSide);
        expect(containsArabicUnicode(eg.titleAr), isTrue);
      }

      expect(kSampleMasterGames.length, greaterThanOrEqualTo(17));
      for (final mg in kSampleMasterGames) {
        final parsed = PgnGame.parsePgn(mg.pgn);
        var pos = PgnGame.startingPosition(parsed.headers);
        var plyCount = 0;
        for (final node in parsed.moves.mainline()) {
          final mv = pos.parseSan(node.san);
          expect(mv, isNotNull, reason: 'Invalid SAN ${node.san} in ${mg.id}');
          expect(pos.isLegal(mv!), isTrue);
          pos = pos.playUnchecked(mv);
          plyCount++;
        }
        expect(plyCount, greaterThan(0));
        expect(containsArabicUnicode(mg.titleAr), isTrue);
      }
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F14-05 Interactive lesson progression advances to completion and records XP',
    () async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en', 'settings_sound': false, 'settings_haptics': false});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(NoopSoundService()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(coursesControllerProvider.notifier);
      final chapter = kCourseChapters.first;
      final lesson = chapter.lessons.first;
      ctrl.loadLesson(chapter, lesson);

      for (var i = 0; i < lesson.steps.length; i++) {
        final st = container.read(coursesControllerProvider);
        if (st.currentStep.isInteractive) {
          for (final uci in st.currentStep.expectedMovesUci) {
            final cur = container.read(coursesControllerProvider);
            if (!cur.stepCompleted && cur.position.turn == cur.orientation) {
              await ctrl.onUserMove(Move.parse(uci)!);
            }
          }
        }
        expect(container.read(coursesControllerProvider).canAdvance, isTrue);
        ctrl.nextStep();
      }

      expect(container.read(coursesControllerProvider).lessonCompleted, isTrue);
      expect(container.read(userStatsProvider).completedLessonIds, contains(lesson.id));
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F15 — Flutter "Grandmaster Telemetry Studio" UI
  // ---------------------------------------------------------------------------

  test(
    'T1-F15-01 Grandmaster Telemetry Studio dark/light theme colors',
    () {
      final darkTheme = AppTheme.dark();
      final lightTheme = AppTheme.light();
      expect(darkTheme.brightness, Brightness.dark);
      expect(lightTheme.brightness, Brightness.light);

      if (!E2EMode.isSelftest) {
        expect(AppColors.darkBg.toARGB32(), 0xFF0B1117, reason: 'Telemetry Studio darkBg must be #0B1117.');
        expect(AppColors.lightBg.toARGB32(), 0xFFF4F7FA, reason: 'Telemetry Studio lightBg must be #F4F7FA.');
        final emeraldHex = AppColors.emerald.toARGB32();
        expect(
          emeraldHex == 0xFF10B981 || emeraldHex == 0xFF00E59B,
          isTrue,
          reason: 'Telemetry Studio emerald must be #10B981 or #00E59B.',
        );
        expect(AppColors.sky.toARGB32(), 0xFF38BDF8);
      } else {
        // Validate existing theme contrast/structure
        expect(darkTheme.scaffoldBackgroundColor, AppColors.darkBg);
        expect(lightTheme.scaffoldBackgroundColor, AppColors.lightBg);
        expect(AppColors.sky.toARGB32(), 0xFF38BDF8);
      }
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F15-02 Courses screen curved node course path with zero overflow',
    (tester) async {
      if (!E2EMode.isSelftest) {
        final hasCurvedPath = RegExp(r'CustomPaint|Path|Curved|CoursePath', caseSensitive: false).hasMatch(libSource);
        expect(hasCurvedPath, isTrue, reason: 'Flutter v6.0 missing curved node course path painter.');
      }

      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844));
      expectNoFlutterErrors(errors, context: 'T1-F15-02-home');
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('التعلّم')));
      await tester.pumpAndSettle();
      expectNoFlutterErrors(errors, context: 'T1-F15-02-courses');
      expect(find.text('الكورسات'), findsWidgets);
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F15-03 Profile screen 6-tier spectral rarity card (Base..Prismatic)',
    (tester) async {
      if (!E2EMode.isSelftest) {
        final hasSpectral = RegExp(r'Prismatic|Blooming|Spectral', caseSensitive: false).hasMatch(libSource);
        expect(hasSpectral, isTrue, reason: 'Flutter v6.0 Profile missing 6-tier spectral rarity card.');
      }

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'en', 'user_xp': 500});
      final prefs = await SharedPreferences.getInstance();
      final errors = <FlutterErrorDetails>[];
      final prev = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              soundServiceProvider.overrideWithValue(NoopSoundService()),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      } finally {
        FlutterError.onError = prev;
      }
      expectNoFlutterErrors(errors, context: 'T1-F15-03');
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F15-04 Mobile viewport (390x844) navigation across all 5 tabs',
    (tester) async {
      if (!E2EMode.isSelftest) {
        final hasFloatingNav = RegExp(r'FloatingNav|floating.{0,12}nav|Positioned\(', caseSensitive: false).hasMatch(libSource);
        expect(hasFloatingNav, isTrue, reason: 'Flutter v6.0 missing floating bottom navigation bar.');
      }

      final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844), locale: 'ar');
      final navBar = find.byType(NavigationBar);
      expect(navBar, findsOneWidget);
      for (final tab in const ['التعلّم', 'العب', 'الألغاز', 'المراجعة', 'الرئيسية']) {
        await tester.tap(find.descendant(of: navBar, matching: find.text(tab)));
        await tester.pumpAndSettle();
      }
      expectNoFlutterErrors(errors, context: 'T1-F15-04');
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T1-F15-05 Tablet landscape (1280x800) 3-pane Split Telemetry cockpit',
    (tester) async {
      if (!E2EMode.isSelftest) {
        final hasThreePane = RegExp(r'SplitTelemetry|3-pane|telemetryPane|threePane', caseSensitive: false).hasMatch(libSource);
        expect(hasThreePane, isTrue, reason: 'Flutter v6.0 missing 3-pane Split Telemetry tablet cockpit.');
      }

      final (ecoDb, puzzlesDb) = loadFlutterAssetsDatabases(repoRoot);
      final errors = await pumpChessMindApp(
        tester,
        viewport: const Size(1280, 800),
        locale: 'en',
        ecoDb: ecoDb,
        puzzlesDb: puzzlesDb,
      );
      expect(find.byType(NavigationRail), findsOneWidget);
      expectNoFlutterErrors(errors, context: 'T1-F15-05');
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F16 — Flutter Tests & APK Verification
  // ---------------------------------------------------------------------------

  test(
    'T1-F16-01 chessmind test suite inventory and coverage health',
    () {
      final sep = Platform.pathSeparator;
      final testDir = Directory('${repoRoot.path}${sep}chessmind${sep}test');
      expect(testDir.existsSync(), isTrue);
      final testFiles = testDir.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('_test.dart')).toList();
      expect(testFiles.length, greaterThanOrEqualTo(3));

      if (!E2EMode.isSelftest) {
        expect(testFiles.length, greaterThanOrEqualTo(5), reason: 'Flutter v6.0 should add tests for ported smart features, API/sync, and UI.');
      }
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F16-02 Static analysis cleanliness (dart analyze on chessmind/lib)',
    () async {
      final sep = Platform.pathSeparator;
      final flutterDir = '${repoRoot.path}${sep}chessmind';
      final res = await Process.run(
        'dart',
        ['analyze', 'lib'],
        workingDirectory: flutterDir,
        runInShell: Platform.isWindows,
      );
      expect(res.exitCode, 0, reason: 'dart analyze failed:\n${res.stdout}\n${res.stderr}');
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F16-03 Release APK artifact presence with DEX, manifest, and resources',
    () {
      final sep = Platform.pathSeparator;
      final apkFile = File('${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk');
      expect(apkFile.existsSync(), isTrue);
      final entries = readApkZipEntries(apkFile).map((e) => e.name).toSet();
      expect(entries, contains('AndroidManifest.xml'));
      expect(entries, contains('resources.arsc'));
      expect(entries.any((e) => e.startsWith('classes') && e.endsWith('.dex')), isTrue);
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F16-04 Release APK ABI and bloat check (arm64-v8a only, <= 48 MB)',
    () {
      final sep = Platform.pathSeparator;
      final apkFile = File('${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk');
      final sizeMb = apkFile.lengthSync() / (1024 * 1024);
      expect(sizeMb, lessThanOrEqualTo(48.0));

      final entries = readApkZipEntries(apkFile).map((e) => e.name).toSet();
      expect(entries, contains('lib/arm64-v8a/libflutter.so'));
      expect(entries, contains('lib/arm64-v8a/libapp.so'));
      expect(entries, contains('lib/arm64-v8a/libmultistockfish_light.so'));
      expect(entries.any((e) => e.startsWith('lib/x86_64/') || e.startsWith('lib/armeabi-v7a/')), isFalse);
    },
    tags: ['tier1', 'predeploy', 'selftest'],
  );

  test(
    'T1-F16-05 aapt2 dump badging verifies com.chessmind.chessmind, versionName 6.0.0, SDKs',
    () async {
      final sep = Platform.pathSeparator;
      final paths = cfg['paths'] as Map<String, dynamic>;
      final aapt2 = paths['aapt2Path'] as String? ?? r'C:\Android\Sdk\build-tools\36.0.0\aapt2.exe';
      final apkPath = '${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk';
      final res = await Process.run(aapt2, ['dump', 'badging', apkPath]);
      expect(res.exitCode, 0, reason: 'aapt2 failed: ${res.stderr}');
      final out = res.stdout.toString();
      expect(out, contains("name='com.chessmind.chessmind'"));
      expect(out, contains("versionName='6.0.0'"));

      final minSdk = int.parse(RegExp(r"(?:minSdkVersion|sdkVersion):'(\d+)'").firstMatch(out)!.group(1)!);
      final targetSdk = int.parse(RegExp(r"targetSdkVersion:'(\d+)'").firstMatch(out)!.group(1)!);
      expect(minSdk, greaterThanOrEqualTo(24));
      expect(targetSdk, greaterThanOrEqualTo(35));
    },
    tags: ['tier1', 'live'],
  );
}
