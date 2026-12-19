import 'dart:convert';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/features/boss_battles/engine/boss_engine_dart.dart';
import 'package:chessmind/features/boss_battles/engine/boss_models.dart';
import 'package:chessmind/features/boss_battles/screens/boss_map_screen.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_board_widget.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_piece_art.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/puzzles/puzzle_progress_store.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/puzzles/weakness_radar_screen.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopEngine implements ChessEngineService {
  @override
  String get engineDisplayName => 'noop';
  @override
  bool get isNativeStockfish => false;
  @override
  void warmUp() {}
  @override
  Future<void> initialize() async {}
  @override
  Future<void> reload() async {}
  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const EngineEvaluation(centipawns: 0, depth: 3);
  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const [];
  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async =>
      null;
  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 3.3 — Lazy v2 PGN Storage', () {
    test('500 games cold-load in < 80ms via v2 meta index and resolve PGN lazily',
        () async {
      final metaList = <Map<String, dynamic>>[];
      final prefsData = <String, Object>{};
      for (var i = 0; i < 500; i++) {
        final id = 'g_$i';
        final pgn =
            '[Event "Game $i"]\n[White "Alice"]\n[Black "Bob"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0';
        metaList.add({
          'id': id,
          'title': 'Game $i',
          'white': 'Alice',
          'black': 'Bob',
          'result': '1-0',
          'playedAtIso': '2026-01-01T00:00:00.000Z',
          'mode': 'lichess',
          'moveCount': 6,
        });
        prefsData[UserStatsNotifier.gamePgnKey(id)] = pgn;
      }
      prefsData[UserStatsNotifier.kGamesMetaIndex] = jsonEncode(metaList);

      // Warm up Riverpod/JSON paths once so timing reflects v2 parsing rather
      // than Dart VM JIT compilation under parallel test load.
      SharedPreferences.setMockInitialValues(const {});
      final warmPrefs = await SharedPreferences.getInstance();
      final warmContainer = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(warmPrefs)],
      );
      warmContainer.read(userStatsProvider);
      warmContainer.dispose();

      SharedPreferences.setMockInitialValues(prefsData);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final sw = Stopwatch()..start();
      final stats = container.read(userStatsProvider);
      sw.stop();

      expect(stats.savedGames.length, 500);
      expect(
        sw.elapsedMilliseconds,
        lessThan(80),
        reason: 'Cold load of 500 game headers took ${sw.elapsedMilliseconds}ms',
      );
      expect(stats.savedGames.first.isPgnLoaded, isFalse);

      final resolved = container
          .read(userStatsProvider.notifier)
          .resolveGamePgn(stats.savedGames[42]);
      expect(resolved, contains('[Event "Game 42"]'));
      expect(stats.savedGames[42].pgn, contains('[Event "Game 42"]'));
      expect(stats.savedGames[42].isPgnLoaded, isTrue);
    });

    test('legacy stats_saved_games migrates seamlessly into lazy v2 storage',
        () async {
      final legacyPgn = '1. d4 d5 2. c4 e6 1/2-1/2';
      final legacyGame = {
        'id': 'legacy_1',
        'title': 'Legacy Game',
        'white': 'W',
        'black': 'B',
        'result': '1/2-1/2',
        'pgn': legacyPgn,
        'playedAtIso': '2025-12-01T10:00:00.000Z',
        'mode': 'ai',
        'moveCount': 4,
      };
      SharedPreferences.setMockInitialValues({
        'stats_saved_games': [jsonEncode(legacyGame)],
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final stats = container.read(userStatsProvider);
      expect(stats.savedGames.length, 1);
      expect(prefs.getStringList('stats_saved_games'), isNull);
      expect(prefs.getString(UserStatsNotifier.kGamesMetaIndex), isNotNull);
      expect(
        prefs.getString(UserStatsNotifier.gamePgnKey('legacy_1')),
        legacyPgn,
      );
      expect(stats.savedGames.first.pgn, legacyPgn);

      // Verify delete removes orphaned PGN blob cleanly
      container.read(userStatsProvider.notifier).deleteGame('legacy_1');
      expect(prefs.getString(UserStatsNotifier.gamePgnKey('legacy_1')), isNull);
      expect(container.read(userStatsProvider).savedGames, isEmpty);
    });
  });

  group('Stage 3.1 — Virtualized Lists & Grids', () {
    testWidgets('PuzzlesScreen home uses lazy SliverGrid without overflow',
        (tester) async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: PuzzlesScreen(inShell: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.byType(SliverGrid), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Games Hub renders 120 saved games lazily via SliverList',
        (tester) async {
      final metaList = <Map<String, dynamic>>[];
      final prefsData = <String, Object>{
        'onboarding_done': true,
      };
      for (var i = 0; i < 120; i++) {
        final id = 'hub_$i';
        metaList.add({
          'id': id,
          'title': 'Hub Game $i',
          'white': 'PlayerA',
          'black': 'PlayerB',
          'result': i.isEven ? '1-0' : '0-1',
          'playedAtIso': '2026-01-01T00:00:00.000Z',
          'mode': 'lichess',
          'moveCount': 20 + i,
        });
        prefsData[UserStatsNotifier.gamePgnKey(id)] =
            '1. e4 e5 2. Nf3 Nc6 1-0';
      }
      prefsData[UserStatsNotifier.kGamesMetaIndex] = jsonEncode(metaList);

      SharedPreferences.setMockInitialValues(prefsData);
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(_NoopEngine()),
          ],
          child: const MaterialApp(
            home: ReviewScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.byType(SliverList), findsOneWidget);
      expect(find.byKey(const ValueKey('games_summary_strip')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Stage 3.2 — Render Isolation & Selective Rebuilds', () {
    testWidgets('BossBoardWidget is wrapped in RepaintBoundary', (tester) async {
      final init = BossEngineDart.initStage(
        BossStageId.hexKing,
        BossDifficulty.easy,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: BossBoardWidget(
                size: 320,
                state: init.state,
                legalActions: init.legalActions,
                boardTheme: BoardThemeOption.walnut,
                pieceSet: PieceSetOption.chessnut,
                reduceVisualEffects: true,
                onSquareTap: (_) {},
                onDragMove: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final boundary = find.descendant(
        of: find.byType(BossBoardWidget),
        matching: find.byType(RepaintBoundary),
      );
      expect(boundary, findsWidgets);
      final directChild = find.byWidgetPredicate(
        (w) => w is RepaintBoundary,
      );
      expect(directChild, findsWidgets);
      expect(
        find.ancestor(
          of: find.byType(ClipRRect).first,
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );
    });

    testWidgets('WeaknessRadarScreen RadarChart is wrapped in RepaintBoundary',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'onboarding_done': true,
        PuzzleThemeStatsNotifier.prefsKey: jsonEncode({
          'fork': {'a': 5, 's': 4},
          'pin': {'a': 6, 's': 2},
          'skewer': {'a': 4, 's': 3},
          'deflection': {'a': 4, 's': 1},
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: WeaknessRadarScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final radar = find.byType(RadarChart);
      expect(radar, findsOneWidget);
      final boundaryAncestor = find.ancestor(
        of: radar,
        matching: find.byType(RepaintBoundary),
      );
      expect(boundaryAncestor, findsWidgets);
    });

    testWidgets(
        'Toggling unrelated AppSettings (setDailyReminderTime) does not rebuild ChessBoardWrapper in PlayScreen',
        (tester) async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(_NoopEngine()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: PlayScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final boardBefore = tester.widget<ChessBoardWrapper>(
        find.byType(ChessBoardWrapper),
      );

      // Update unrelated setting
      container.read(settingsProvider.notifier).setDailyReminder(
            enabled: true,
            hour: 9,
            minute: 45,
          );
      await tester.pump();

      final boardAfter = tester.widget<ChessBoardWrapper>(
        find.byType(ChessBoardWrapper),
      );
      expect(identical(boardBefore, boardAfter), isTrue);
    });
  });

  group('Stage 3.0 — Minimalist Matte Boss Map Emblems', () {
    testWidgets(
        'BossMapScreen renders crisp Icons.shield_rounded emblems without BossPieceArt',
        (tester) async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossMapScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.shield_rounded), findsWidgets);
      expect(find.byType(BossPieceArt), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
