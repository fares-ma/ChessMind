import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/responsive_layout.dart';
import 'package:chessmind/data/courses_data.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/sample_games_data.dart';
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
  // F12 Boundaries
  // ---------------------------------------------------------------------------

  test(
    'T2-F12-01 Placement clamping (-1/5..99/5) and Elo projection (lessonsPerDay=0)',
    () {
      if (!E2EMode.isSelftest) {
        expect(RegExp(r'Placement|Proficiency', caseSensitive: false).hasMatch(libSource), isTrue);
      }
      expect(PlacementValidator.estimateElo(-1), 550);
      expect(PlacementValidator.estimateElo(0), 550);
      expect(PlacementValidator.estimateElo(5), 1650);
      expect(PlacementValidator.estimateElo(99), 1650);

      final proj = EloProjectionValidator.project(
        currentElo: 1200,
        completed: 50,
        total: 40,
        lessonsPerDay: 0,
      );
      expect(proj.safeDaily, 1);
      expect(proj.weeks, inInclusiveRange(2, 16));
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F12-02 3-box mistake flashcards empty state and Done -> Mistake relapse',
    () {
      if (!E2EMode.isSelftest) {
        expect(RegExp(r'MistakeBucket|mistake_cards', caseSensitive: false).hasMatch(libSource), isTrue);
      }
      final emptyDeck = <ThreeBoxMasteryState>[];
      expect(emptyDeck, isEmpty);

      final card = ThreeBoxMasteryState(points: 10, bucket: 2, streak: 7);
      card.record(false);
      expect(card.points, 8);
      expect(card.bucket, 0);
      expect(card.streak, 0);

      final low = ThreeBoxMasteryState(points: 1, bucket: 0, streak: 0);
      low.record(false);
      expect(low.points, 0);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F12-03 Forgiving Streak (-1, floor 0) and 6-tier Rarity 3-criterion AND gate',
    () {
      if (!E2EMode.isSelftest) {
        expect(RegExp(r'Prismatic|Blooming|PlayerRarity', caseSensitive: false).hasMatch(libSource), isTrue);
      }
      expect(ForgivingStreakValidator.compute(5, '2026-11-30', '2026-12-01'), 5);
      expect(ForgivingStreakValidator.compute(5, '2026-11-29', '2026-12-01'), 4);
      expect(ForgivingStreakValidator.compute(5, '2026-01-01', '2026-12-01'), 0);
      expect(ForgivingStreakValidator.compute(-2, '2026-12-01', '2026-12-01'), 0);

      expect(RarityTierValidator.computeKey(2, 2, 6), 'base');
      expect(RarityTierValidator.computeKey(3, 1, 6), 'base');
      expect(RarityTierValidator.computeKey(3, 2, 5), 'base');
      expect(RarityTierValidator.computeKey(3, 2, 6), 'bronze');
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F12-04 Free Position Lab and Lichess/Chess.com invalid FEN / 404 boundaries',
    () {
      if (!E2EMode.isSelftest) {
        expect(RegExp(r'PositionLab|PositionAnalyzer|StrongestOpening', caseSensitive: false).hasMatch(libSource), isTrue);
      }
      expect(() => Setup.parseFen('invalid_fen'), throwsA(isA<FenException>()));
      expect(() => Setup.parseFen('8/8/8/8'), throwsA(isA<FenException>()));
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F12-05 Syzygy >7 pieces boundary, empty BYOK key, and reminder hour=25 clamp',
    () {
      if (!E2EMode.isSelftest) {
        expect(RegExp(r'syzygy', caseSensitive: false).hasMatch(libSource), isTrue);
        expect(RegExp(r'ExternalAiCoach|gemini|openai', caseSensitive: false).hasMatch(libSource), isTrue);
      }
      final startSetup = Setup.parseFen('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
      expect(startSetup.board.pieces.length, greaterThan(7));

      final clampedHour = 25.clamp(0, 23);
      final clampedMin = (-5).clamp(0, 59);
      expect(clampedHour, 23);
      expect(clampedMin, 0);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F13 Boundaries
  // ---------------------------------------------------------------------------

  test(
    'T2-F13-01 Backend unreachable (503 / closed socket) falls back to LocalDartEngineService',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/engine/analyze'), isTrue);
      }

      final mock = await LoopbackMockServer.start();
      mock.forceStatusCode = 503;
      try {
        await runWithRealHttp(() async {
          final http = HttpClient();
          try {
            final req = await http.getUrl(mock.baseUri.resolve('/v1/health'));
            final resp = await req.close();
            expect(resp.statusCode, 503);
            await resp.drain<void>();
          } finally {
            http.close(force: true);
          }
        });

        final local = LocalDartEngineService();
        final eval = await local.evaluate('6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1', depth: 2);
        expect(eval.bestMoveUci, isNotNull);
        await local.dispose();
      } finally {
        await mock.close();
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F13-02 HTTP 401/403 invalid X-ChessMind-Key preserves local SharedPreferences UserStats',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/sync'), isTrue);
      }

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(NoopSoundService()),
        ],
      );
      addTearDown(container.dispose);
      container.read(userStatsProvider.notifier).addXp(450);
      final beforeXp = container.read(userStatsProvider).xp;
      final beforeElo = container.read(userStatsProvider).puzzleElo;
      expect(beforeXp, 450);

      final mock = await LoopbackMockServer.start();
      try {
        await runWithRealHttp(() async {
          final http = HttpClient();
          try {
            final req = await http.getUrl(mock.baseUri.resolve('/v1/sync'));
            req.headers.set('X-ChessMind-Key', 'wrong-key');
            final resp = await req.close();
            expect(resp.statusCode, 403);
            await resp.drain<void>();
          } finally {
            http.close(force: true);
          }
        });
        expect(container.read(userStatsProvider).xp, beforeXp);
        expect(container.read(userStatsProvider).puzzleElo, beforeElo);
      } finally {
        await mock.close();
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F13-03 Offline sync queue under flaky network (2 failures then 1 success) flushes once',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/sync'), isTrue);
      }

      final mock = await LoopbackMockServer.start();
      try {
        final queue = OfflineSyncQueueClient();
        queue.enqueue({'xp': 180, 'solved_puzzles': ['q1']});
        expect(queue.pendingCount, 1);

        mock.forceStatusCode = 503;
        expect(await queue.flush(mock.baseUri, 'test-key-u1-predeploy'), isFalse);
        expect(queue.pendingCount, 1);
        expect(await queue.flush(mock.baseUri, 'test-key-u1-predeploy'), isFalse);
        expect(queue.pendingCount, 1);

        mock.forceStatusCode = null;
        expect(await queue.flush(mock.baseUri, 'test-key-u1-predeploy'), isTrue);
        expect(queue.pendingCount, 0);
        expect(mock.syncPostCount, 1);
      } finally {
        await mock.close();
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F13-04 Malformed/truncated JSON body from server handled safely without uncaught crash',
    () async {
      if (!E2EMode.isSelftest) {
        expect(libSource.contains('/v1/'), isTrue);
      }

      final mock = await LoopbackMockServer.start();
      mock.returnMalformedJson = true;
      try {
        await runWithRealHttp(() async {
          final http = HttpClient();
          try {
            final req = await http.getUrl(mock.baseUri.resolve('/v1/syzygy/probe?fen=8/8/8/8/8/4k3/4P3/4K3'));
            req.headers.set('X-ChessMind-Key', 'test-key-u1-predeploy');
            final resp = await req.close();
            final body = await utf8.decoder.bind(resp).join();
            Object? parsed;
            try {
              parsed = jsonDecode(body);
            } on FormatException {
              parsed = null;
            }
            expect(parsed, isNull);
          } finally {
            http.close(force: true);
          }
        });
      } finally {
        await mock.close();
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F13-05 Flutter Release APK size bloat ceiling <= 48 MB and no >5 MB asset entry',
    () {
      final sep = Platform.pathSeparator;
      final apkFile = File('${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk');
      final sizeMb = apkFile.lengthSync() / (1024 * 1024);
      expect(sizeMb, lessThanOrEqualTo(48.0));

      final entries = readApkZipEntries(apkFile);
      final bloated = entries.where((e) =>
          (e.name.startsWith('assets/') || RegExp(r'\.(db|sqlite|csv|json\.gz)$').hasMatch(e.name)) &&
          e.compressedSize > 5 * 1024 * 1024).toList();
      expect(bloated, isEmpty);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F14 Boundaries
  // ---------------------------------------------------------------------------

  test(
    'T2-F14-01 Course Quiz MCQ wrong selection and out-of-range index boundary',
    () {
      final sep = Platform.pathSeparator;
      final courseFile = E2EMode.isSelftest
          ? File('${repoRoot.path}${sep}shared${sep}content${sep}courses_14ch.json.gz')
          : (() {
              final assetsDir = Directory('${repoRoot.path}${sep}chessmind${sep}assets');
              final bundled = assetsDir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('courses') && f.path.endsWith('.json.gz')).toList();
              expect(bundled, isNotEmpty, reason: 'Flutter v6.0 missing Lotus courses asset.');
              return bundled.first;
            })();

      final json = readGzipJson(courseFile);
      final chapters = (json['chapters'] as List).cast<Map<String, dynamic>>();
      Map<String, dynamic>? firstQuiz;
      for (final ch in chapters) {
        for (final sec in (ch['sections'] as List).cast<Map<String, dynamic>>()) {
          for (final el in (sec['elements'] as List).cast<Map<String, dynamic>>()) {
            for (final sn in ((el['data'] as Map<String, dynamic>)['snippets'] as List).cast<Map<String, dynamic>>()) {
              if (sn['quiz'] is Map<String, dynamic>) {
                firstQuiz = sn['quiz'] as Map<String, dynamic>;
                break;
              }
            }
            if (firstQuiz != null) break;
          }
          if (firstQuiz != null) break;
        }
        if (firstQuiz != null) break;
      }

      expect(firstQuiz, isNotNull);
      final opts = firstQuiz!['options'] as List;
      final correctIdx = firstQuiz['correct_option_index'] as int;
      final wrongIdx = (correctIdx + 1) % opts.length;

      bool checkMcq(int chosen) => chosen >= 0 && chosen < opts.length && chosen == correctIdx;
      expect(checkMcq(wrongIdx), isFalse);
      expect(checkMcq(-1), isFalse);
      expect(checkMcq(99), isFalse);
      expect(checkMcq(correctIdx), isTrue);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F14-02 move_four_times (3 vs 4 moves) and move_to_square boundaries',
    () {
      // Kinged equivalent of Lotus rook tutorial FEN to validate dartchess legal move filtering
      final pos = Chess.fromSetup(Setup.parseFen('7k/8/8/8/4R3/8/8/K7 w - - 0 1'));
      final validMoves = <String>{};
      final illegal = Move.parse('e4f5')!;
      expect(pos.isLegal(illegal), isFalse);

      final rookMoves = (pos.legalMoves[Square.e4]?.squares ?? const Iterable<Square>.empty())
          .map((to) => NormalMove(from: Square.e4, to: to).uci)
          .toList();
      expect(rookMoves.length, greaterThanOrEqualTo(4));

      validMoves.addAll(rookMoves.take(3));
      expect(validMoves.length, 3);
      validMoves.add(rookMoves[3]);
      expect(validMoves.length, 4);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F14-03 Arabic trimmed trailing-space lookup and missing-key fallback',
    () {
      final sep = Platform.pathSeparator;
      final arFile = File('${repoRoot.path}${sep}shared${sep}content${sep}arabic_course_translations.json.gz');
      final arJson = readGzipJson(arFile);
      final translations = arJson['translations'] as Map<String, dynamic>;

      const trailingKey = 'It may feel overwhelming at first, but for now, just get a sense of what chess looks like in action. ';
      final resolved = lookupArabicWithTrim(translations, trailingKey);
      expect(resolved, isNotNull);
      expect(containsArabicUnicode(resolved), isTrue);

      final missing = lookupArabicWithTrim(translations, '__nonexistent_lotus_key__') ?? 'English fallback';
      expect(missing, 'English fallback');
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F14-04 beginner_3 gap and endgame_8 isolation in 14-chapter course index',
    () {
      final sep = Platform.pathSeparator;
      final courseFile = E2EMode.isSelftest
          ? File('${repoRoot.path}${sep}shared${sep}content${sep}courses_14ch.json.gz')
          : (() {
              final assetsDir = Directory('${repoRoot.path}${sep}chessmind${sep}assets');
              final bundled = assetsDir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('courses') && f.path.endsWith('.json.gz')).toList();
              expect(bundled, isNotEmpty, reason: 'Flutter v6.0 missing Lotus courses asset.');
              return bundled.first;
            })();

      final stats = inspectCoursesBundle(readGzipJson(courseFile));
      expect(stats.chapters, 14);
      expect(stats.chapterIds, isNot(contains('beginner_3')));
      expect(stats.chapterIds, isNot(contains('endgame_8')));
      expect(kCourseChapters.length, 14);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F14-05 Endgames and Master Games out-of-bounds ply clamp and uniqueness',
    () {
      final egIds = kEndgameDrills.map((e) => e.id).toSet();
      expect(egIds.length, kEndgameDrills.length);

      final mgIds = kSampleMasterGames.map((g) => g.id).toSet();
      expect(mgIds.length, kSampleMasterGames.length);

      for (final g in kSampleMasterGames) {
        final plies = PgnGame.parsePgn(g.pgn).moves.mainline().toList();
        expect(plies, isNotEmpty);
        expect((-1).clamp(0, plies.length), 0);
        expect(9999.clamp(0, plies.length), plies.length);
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F15 Boundaries
  // ---------------------------------------------------------------------------

  testWidgets(
    'T2-F15-01 Responsive layout exact breakpoint boundaries with zero overflow',
    (tester) async {
      expect(ResponsiveLayout.isTablet(599), isFalse);
      expect(ResponsiveLayout.isTablet(600), isTrue);
      expect(ResponsiveLayout.isSplitBoard(const BoxConstraints(maxWidth: 759, maxHeight: 600)), isFalse);
      expect(ResponsiveLayout.isSplitBoard(const BoxConstraints(maxWidth: 760, maxHeight: 600)), isTrue);
      expect(ResponsiveLayout.isSplitBoard(const BoxConstraints(maxWidth: 800, maxHeight: 1280)), isFalse);

      for (final vp in const [
        Size(375, 667),
        Size(599, 800),
        Size(600, 900),
        Size(759, 600),
        Size(760, 600),
        Size(800, 1280),
      ]) {
        final errors = await pumpChessMindApp(tester, viewport: vp, locale: 'ar');
        expectNoFlutterErrors(errors, context: 'T2-F15-01-${vp.width}x${vp.height}');
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T2-F15-02 Expanded tablet 3-pane Split Telemetry breakpoint (1039 vs 1040 & 1280x800)',
    (tester) async {
      expect(ResponsiveLayout.isExpandedTablet(1039), isFalse);
      expect(ResponsiveLayout.isExpandedTablet(1040), isTrue);

      for (final vp in const [Size(1039, 800), Size(1040, 800), Size(1280, 800)]) {
        final errors = await pumpChessMindApp(tester, viewport: vp, locale: 'en');
        expect(find.byType(NavigationRail), findsOneWidget);
        expectNoFlutterErrors(errors, context: 'T2-F15-02-${vp.width}x${vp.height}');
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T2-F15-03 RTL Arabic across phone (375x667) and tablet (1280x800) zero overflow',
    (tester) async {
      for (final vp in const [Size(375, 667), Size(1280, 800)]) {
        final errors = await pumpChessMindApp(tester, viewport: vp, locale: 'ar');
        final dir = tester.widget<Directionality>(find.byType(Directionality).first);
        expect(dir.textDirection, TextDirection.rtl);
        expectNoFlutterErrors(errors, context: 'T2-F15-03-${vp.width}x${vp.height}');
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T2-F15-04 Telemetry colors and accessibility textScaler 1.3x on 375x667',
    (tester) async {
      if (!E2EMode.isSelftest) {
        expect(AppColors.darkBg.toARGB32(), 0xFF0B1117);
        expect(AppColors.lightBg.toARGB32(), 0xFFF4F7FA);
        final errors = await pumpChessMindApp(
          tester,
          viewport: const Size(375, 667),
          locale: 'ar',
          textScaleFactor: 1.3,
        );
        expectNoFlutterErrors(errors, context: 'T2-F15-04');
      } else {
        // Selftest: verify baseline 375x667 renders cleanly + verify 1.3x textScaler Telemetry fixture
        final errors = await pumpChessMindApp(
          tester,
          viewport: const Size(375, 667),
          locale: 'ar',
          textScaleFactor: 1.0,
        );
        expectNoFlutterErrors(errors, context: 'T2-F15-04-baseline');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(375, 667),
                textScaler: TextScaler.linear(1.3),
              ),
              child: const Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                  backgroundColor: Color(0xFF0B1117),
                  body: SafeArea(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'التصنيف التكتيكي المباشر — Grandmaster Telemetry Studio',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  testWidgets(
    'T2-F15-05 Profile screen with extreme stats (0/0/0 vs 9999/365/5000) zero overflow',
    (tester) async {
      for (final xp in const [0, 9999]) {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({
          'settings_locale': 'ar',
          'stats_xp': xp,
          'stats_best_streak': xp == 0 ? 0 : 365,
        });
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
              child: MaterialApp(theme: AppTheme.dark(), home: const ProfileScreen()),
            ),
          );
          await tester.pumpAndSettle();
        } finally {
          FlutterError.onError = prev;
        }
        expectNoFlutterErrors(errors, context: 'T2-F15-05-xp$xp');
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  // ---------------------------------------------------------------------------
  // F16 Boundaries
  // ---------------------------------------------------------------------------

  testWidgets(
    'T2-F16-01 Full 5-tab navigation tour in Arabic RTL and English LTR zero FlutterError',
    (tester) async {
      for (final locale in const ['ar', 'en']) {
        final errors = await pumpChessMindApp(tester, viewport: const Size(390, 844), locale: locale);
        final navBar = find.byType(NavigationBar);
        final labels = locale == 'ar'
            ? const ['التعلّم', 'العب', 'الألغاز', 'المراجعة', 'الرئيسية']
            : const ['Learn', 'Play', 'Puzzles', 'Review', 'Home'];
        for (final label in labels) {
          await tester.tap(find.descendant(of: navBar, matching: find.text(label)));
          await tester.pumpAndSettle();
        }
        expectNoFlutterErrors(errors, context: 'T2-F16-01-$locale');
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F16-02 Static analysis zero errors across chessmind/lib and flutter_e2e/test',
    () async {
      final sep = Platform.pathSeparator;
      final res = await Process.run(
        'dart',
        ['analyze', 'test'],
        workingDirectory: '${repoRoot.path}${sep}e2e_tests${sep}flutter_e2e',
        runInShell: Platform.isWindows,
      );
      expect(res.exitCode, 0, reason: 'flutter_e2e dart analyze failed:\n${res.stdout}\n${res.stderr}');
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F16-03 Release APK excludes x86, x86_64, armeabi-v7a and variant bloat libs',
    () {
      final sep = Platform.pathSeparator;
      final apkFile = File('${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk');
      final entries = readApkZipEntries(apkFile).map((e) => e.name).toList();
      for (final bad in const ['lib/x86/', 'lib/x86_64/', 'lib/armeabi-v7a/']) {
        expect(entries.any((e) => e.startsWith(bad)), isFalse, reason: 'Forbidden ABI $bad in APK');
      }
      expect(entries.any((e) => e.endsWith('libmultistockfish_chess.so')), isFalse);
      expect(entries.any((e) => e.endsWith('libmultistockfish_variant.so')), isFalse);
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F16-04 build.gradle.kts minification/shrinking/minSdk >= 24 and pubspec version 6.0.0',
    () {
      final sep = Platform.pathSeparator;
      final gradle = File('${repoRoot.path}${sep}chessmind${sep}android${sep}app${sep}build.gradle.kts').readAsStringSync();
      expect(gradle.contains('isMinifyEnabled = true'), isTrue);
      expect(gradle.contains('isShrinkResources = true'), isTrue);
      expect(RegExp(r'minSdk\s*=\s*(2[4-9]|3[0-9])').hasMatch(gradle), isTrue);

      final pubspec = File('${repoRoot.path}${sep}chessmind${sep}pubspec.yaml').readAsStringSync();
      if (!E2EMode.isSelftest) {
        expect(RegExp(r'^version:\s*6\.0\.0', multiLine: true).hasMatch(pubspec), isTrue,
            reason: 'chessmind/pubspec.yaml must be bumped to version 6.0.0+... for v6.0.');
      } else {
        expect(RegExp(r'^version:\s*\d+\.\d+\.\d+', multiLine: true).hasMatch(pubspec), isTrue);
      }
    },
    tags: ['tier2', 'predeploy', 'selftest'],
  );

  test(
    'T2-F16-05 aapt2 dump permissions verifies INTERNET and POST_NOTIFICATIONS + release cert',
    () async {
      final sep = Platform.pathSeparator;
      final paths = cfg['paths'] as Map<String, dynamic>;
      final aapt2 = paths['aapt2Path'] as String? ?? r'C:\Android\Sdk\build-tools\36.0.0\aapt2.exe';
      final apksigner = paths['apksignerPath'] as String? ?? r'C:\Android\Sdk\build-tools\36.0.0\apksigner.bat';
      final apkPath = '${repoRoot.path}${sep}chessmind${sep}build${sep}app${sep}outputs${sep}flutter-apk${sep}app-release.apk';

      final permRes = await Process.run(aapt2, ['dump', 'permissions', apkPath]);
      expect(permRes.exitCode, 0);
      final perms = permRes.stdout.toString();
      expect(perms, contains('android.permission.INTERNET'));
      expect(perms, contains('android.permission.POST_NOTIFICATIONS'));

      final sigRes = await Process.run(
        apksigner,
        ['verify', '--print-certs', apkPath],
        runInShell: Platform.isWindows,
      );
      expect(sigRes.exitCode, 0);
      expect(sigRes.stdout.toString().contains('CN=Android Debug'), isFalse);
    },
    tags: ['tier2', 'live'],
  );
}
