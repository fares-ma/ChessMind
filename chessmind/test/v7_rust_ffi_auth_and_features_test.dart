import 'dart:io';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/engine/material_balance_helper.dart';
import 'package:chessmind/core/native/chessmind_rust_bridge.dart';
import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/review/online_analytics_service.dart';
import 'package:chessmind/features/review/online_import_service.dart';
import 'package:chessmind/main.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  group('v7.0 Native Rust FFI Bridge (chessmind_rs)', () {
    test('loads native library and runs position cache + move coach + batch PGN analytics', () {
      final bridge = ChessMindRustBridge.instance;
      expect(bridge.isAvailable, isTrue, reason: 'chessmind_rs.dll should load on Windows');

      // 1. Position Eval Cache O(1) roundtrip
      final tmpDir = Directory.systemTemp.createTempSync('cm_rust_test_');
      try {
        final cachePath = '${tmpDir.path}${Platform.pathSeparator}pos_cache.bin';
        expect(bridge.openPositionCache(cachePath), greaterThanOrEqualTo(0));

        const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1';
        bridge.putCachedEval(
          fen,
          evalCp: 32,
          bestMove: 'c7c5',
          pv: const ['c7c5', 'g1f3'],
          depth: 12,
        );
        final hit = bridge.getCachedEval(fen);
        expect(hit, isNotNull);
        expect(hit!.evalCp, 32);
        expect(hit.depth, 12);
        expect(hit.bestMove, 'c7c5');
        expect(bridge.flushPositionCache(), greaterThanOrEqualTo(0));
      } finally {
        tmpDir.deleteSync(recursive: true);
      }

      // 2. Move Coach 64-bit bitboard motif & classification
      final blunder = bridge.analyzeMove(
        fenBefore: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        moveUci: 'e7e5',
        bestMoveUci: 'c7c5',
        evalBeforeCp: 20,
        evalAfterCp: 420,
      );
      expect(blunder, isNotNull);
      expect(blunder!.classification, 'blunder');
      expect(blunder.reasonAr, isNotEmpty);
      expect(blunder.reasonEn, isNotEmpty);

      // 3. Batch PGN Analytics via exact 10-column TSV (2 White Italian wins -> strongest_opening)
      final tsv = [
        'Fares\tRivalA\t1550\t1650\t1-0\tC50\tItalian Game\trapid\t2026-01-01\t32',
        'Fares\tRivalA\t1560\t1680\t1-0\tC50\tItalian Game\trapid\t2026-01-02\t28',
        'Fares\tRivalB\t1570\t1700\t0-1\tB20\tSicilian Defense\trapid\t2026-01-03\t41',
        'RivalA\tFares\t1640\t1565\t1-0\tB20\tSicilian Defense\trapid\t2026-01-04\t35',
      ].join('\n');
      final batch = bridge.analyzeGamesTsv(tsv, 'Fares');
      expect(batch, isNotNull);
      expect(batch!['recent_wins'], 2);
      expect(batch['recent_losses'], 2);
      expect(batch['longest_win_streak'], 2);
      expect((batch['strongest_opening'] as Map)['name'], 'Italian Game');
    });
  });

  group('v7.0 Zero-Config Auto-Guest, Coaching Mode & Online Analytics', () {
    test('ChessMindApiClient is configured by default without manual API key', () {
      final client = ChessMindApiClient();
      expect(client.baseUrl, ChessMindApiClient.defaultBaseUrl);
      expect(client.isConfigured, isTrue);
    });

    test('SettingsNotifier toggles Coaching/Match mode and applies/clears Auth sessions', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(settingsProvider.notifier);
      // Fresh calm default starts in match mode (no eval bar / live coach).
      expect(container.read(settingsProvider).isCoachingMode, isFalse);

      notifier.setPlayMode('coaching');
      expect(container.read(settingsProvider).isCoachingMode, isTrue);

      notifier.setPlayMode('match');
      expect(container.read(settingsProvider).isCoachingMode, isFalse);

      notifier.applyAuthSession(
        const ApiAuthResponse(
          accountType: 'registered',
          userId: 'usr_123',
          email: 'gm@example.com',
          displayName: 'GM Fares',
          sessionToken: 'cm_usr_test_token',
        ),
      );
      expect(container.read(settingsProvider).isRegisteredAccount, isTrue);
      expect(container.read(settingsProvider).accountEmail, 'gm@example.com');
      expect(container.read(settingsProvider).displayName, 'GM Fares');

      notifier.clearAuthToGuest();
      expect(container.read(settingsProvider).isRegisteredAccount, isFalse);
      expect(container.read(settingsProvider).accountType, 'guest');
    });

    test('PlayClockNotifier updates independently of PlayController state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final clock = container.read(playClockProvider.notifier);
      clock.reset(initialMs: 180000, isUnlimited: false);
      expect(container.read(playClockProvider).whiteRemainingMs, 180000);
      clock.setTimes(whiteMs: 179000, blackMs: 180000);
      expect(container.read(playClockProvider).whiteRemainingMs, 179000);
    });

    test('OnlineAnalyticsService summarizes games with Rust FFI rivals and openings', () {
      final games = [
        const OnlineImportedGame(
          id: '1',
          source: 'chess.com',
          white: 'Fares',
          black: 'OpponentX',
          whiteRating: 1500,
          blackRating: 1620,
          result: '1-0',
          timeClass: 'rapid',
          openingName: 'London System',
          playedAtIso: '2026-01-01T10:00:00Z',
          pgn: '1. d4 d5 1-0',
          moveCount: 25,
        ),
        const OnlineImportedGame(
          id: '2',
          source: 'chess.com',
          white: 'OpponentX',
          black: 'Fares',
          whiteRating: 1600,
          blackRating: 1510,
          result: '0-1',
          timeClass: 'rapid',
          openingName: 'London System',
          playedAtIso: '2026-01-02T10:00:00Z',
          pgn: '1. d4 d5 0-1',
          moveCount: 30,
        ),
      ];
      final summary = OnlineAnalyticsService.analyzeImportedGames(
        games,
        username: 'Fares',
      );
      expect(summary, isNotNull);
      expect(summary!.totalGames, 2);
      expect(summary.wins, 2);
      expect(summary.strongestOpening, 'London System');
    });

    test('MaterialBalance computes captured pieces and signed material advantage', () {
      // Position where Black is missing a knight and a pawn (White +4)
      final pos = Chess.fromSetup(
        Setup.parseFen('r1bqkbnr/ppppppp1/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'),
      );
      final bal = MaterialBalance.fromBoard(pos.board);
      expect(bal.whiteAdvantage, 4);
      expect(bal.advantageFor(Side.white), 4);
      expect(bal.advantageFor(Side.black), -4);
      expect(bal.capturedBy(Side.white), containsAll([Role.knight, Role.pawn]));
    });

    test('Offline Circuit Breaker trips on unreachable host and fails fast in 0ms', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = ChessMindApiClient(
          baseUrl: 'http://127.0.0.1:1',
          apiKey: 'cm_gst_test',
        );
        expect(client.isInOfflineCooldown, isFalse);
        final first = await client.analyzePosition(
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        );
        expect(first.success, isFalse);
        expect(client.isInOfflineCooldown, isTrue);

        final sw = Stopwatch()..start();
        final second = await client.analyzePosition(
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        );
        sw.stop();
        expect(second.success, isFalse);
        expect(second.error?.code, 'OFFLINE_COOLDOWN');
        expect(sw.elapsedMilliseconds, lessThan(50));
      }, _RealHttpOverrides());
    });

    testWidgets('Fresh install opens Pure Lotus Onboarding with Lotus Monochrome theme', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          ],
          child: const ChessMindApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(AppAccentTheme.values.first, AppAccentTheme.lotusOrange);
      expect(
        AppAccentTheme.values.contains(AppAccentTheme.lotusMonochrome),
        isTrue,
      );
      expect(
        find.textContaining('أدخل اسم حسابك'),
        findsOneWidget,
      );
      expect(find.text('متابعة'), findsOneWidget);
      expect(find.text('تخطي والبدء بدون ربط حساب'), findsOneWidget);
    });
  });
}
