import 'dart:math' as math;

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/play/human_bot_selector.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubMultiPvEngine extends LocalDartEngineService {
  @override
  String get engineDisplayName => 'StubMultiPv';

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 9,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    return const EngineEvaluation(
      centipawns: 25,
      bestMoveUci: 'e2e4',
      pv: ['e2e4'],
      depth: 8,
    );
  }

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int depth = 9,
    int multiPv = 3,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    // At ply 7 (after 1.e4 e5 2.Nf3 Nc6 3.Bc4 Bc5) return a sharp >=220cp Only Move gap on g1f3/c2c3.
    final boardOnly = fen.split(' ').first;
    if (boardOnly == 'r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R') {
      return const [
        EnginePvLine(rank: 1, centipawns: 260, pv: ['c2c3'], depth: 10),
        EnginePvLine(rank: 2, centipawns: 20, pv: ['d2d3'], depth: 10),
      ];
    }
    return const [
      EnginePvLine(rank: 1, centipawns: 25, pv: ['e2e4'], depth: 8),
      EnginePvLine(rank: 2, centipawns: 15, pv: ['d2d4'], depth: 8),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase C — Human Bot, Clocks, Draw/Rematch & MultiPV 2 Review', () {
    test('HumanBotMoveSelector picks stronger moves cleanly at higher Elo & protects mates', () {
      const lines = [
        EnginePvLine(rank: 1, centipawns: 120, pv: ['g1f3'], depth: 8),
        EnginePvLine(rank: 2, centipawns: -180, pv: ['a2a4'], depth: 8),
      ];
      // High Elo always picks top line outside time trouble.
      expect(
        HumanBotMoveSelector.pickMove(
          lines: lines,
          sideToMove: Side.white,
          botElo: 2150,
          random: math.Random(42),
        ),
        'g1f3',
      );

      // Forced mate in <= 2 is protected for >= 900 Elo bots.
      const mateLines = [
        EnginePvLine(rank: 1, mateIn: 1, pv: ['f3f7'], depth: 8),
        EnginePvLine(rank: 2, centipawns: 50, pv: ['f3e2'], depth: 8),
      ];
      expect(
        HumanBotMoveSelector.pickMove(
          lines: mateLines,
          sideToMove: Side.white,
          botElo: 1000,
          random: math.Random(7),
        ),
        'f3f7',
      );
    });

    test('PlayController supports Bullet/Blitz/Rapid, 2P offerDraw, and rematch', () async {
      SharedPreferences.setMockInitialValues({
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(playControllerProvider.notifier);
      ctrl.startNewGame(
        isLocalTwoPlayer: true,
        timeControl: TimeControlOption.bullet1,
      );
      expect(container.read(playClockProvider).whiteRemainingMs, 60000);
      expect(container.read(playControllerProvider).timeControl.category, 'bullet');

      await ctrl.onUserMove(NormalMove.fromUci('e2e4'));
      await ctrl.onUserMove(NormalMove.fromUci('e7e5'));
      expect(ctrl.offerDraw(), isTrue);
      expect(container.read(playControllerProvider).isDrawAgreed, isTrue);
      expect(container.read(playControllerProvider).isGameOver, isTrue);

      ctrl.rematch();
      final afterRematch = container.read(playControllerProvider);
      expect(afterRematch.isGameOver, isFalse);
      expect(afterRematch.history, isEmpty);
      expect(afterRematch.timeControl, TimeControlOption.bullet1);
    });

    test('GameReviewService detects Only Move via MultiPV 2, Your Theory deviation, Highlights & Badges', () async {
      const pgn = '''
[White "Player"]
[Black "Rival"]
[WhiteElo "1200"]
[BlackElo "1450"]
[Opening "Italian Game"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 5. d4 exd4 6. cxd4 Bb4+ 7. Bd2 Bxd2+ 8. Nbxd2 d5 9. exd5 Nxd5 10. Qb3# 1-0
''';

      const italianSample = OpeningLine(
        id: 'italian_rep',
        eco: 'C50',
        nameAr: 'الإيطالي',
        nameEn: 'Italian Game',
        category: 'open',
        ideaAr: 'تحكم بالوسط',
        ideaEn: 'Control center',
        keyTrapAr: 'فخ مبكر',
        keyTrapEn: 'Early trap',
        side: Side.white,
        movesUci: ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'd2d3'],
        movesSan: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'd3'],
      );
      final repLookup = GameReviewService.buildRepertoireLookup([italianSample]);

      final report = await GameReviewService.analyzePgn(
        pgn: pgn,
        engine: _StubMultiPvEngine(),
        userRepertoireByFenKey: repLookup,
        userSide: Side.white,
      );

      // Ply 7 White played c2c3 instead of repertoire's d2d3
      expect(report.firstTheoryDeviationPly, 7);
      expect(report.theoryDeviationExpectedSan, 'd3');
      // Early moves matching repertoire get Your Theory (`book`)
      expect(report.moves.first.classification, MoveClassification.book);
      // Ply 7 had >= 240cp gap over second-best -> Only Move: "great" (!) when
      // there is no material sacrifice, whereas "brilliant" (!!) requires one.
      expect(report.moves[6].isOnlyMove, isTrue);
      expect(report.moves[6].classification, MoveClassification.great);
      // Highlights & Post-game badges populated
      expect(report.highlights, isNotEmpty);
      expect(report.badges, contains(PostGameBadgeKind.giantSlayer));
      expect(report.badges, contains(PostGameBadgeKind.sprinter));
    });

    test('LocalOpeningStatsHelper summarizes strongest & weakest openings offline', () {
      const games = [
        SavedGame(
          id: 'g1',
          title: 'vs Bot',
          white: 'You',
          black: 'Bot',
          result: '1-0',
          pgn: '[Opening "Italian Game"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
          playedAtIso: '2026-12-08T10:00:00Z',
          mode: 'ai',
          moveCount: 2,
        ),
        SavedGame(
          id: 'g2',
          title: 'vs Bot',
          white: 'You',
          black: 'Bot',
          result: '0-1',
          pgn: '[Opening "Sicilian Defense"]\n[Result "0-1"]\n\n1. e4 c5 0-1',
          playedAtIso: '2026-12-08T11:00:00Z',
          mode: 'ai',
          moveCount: 2,
        ),
      ];

      final summary = LocalOpeningStatsHelper.summarize(games);
      expect(summary, isNotNull);
      expect(summary!.totalGamesAnalyzed, 2);
      expect(summary.strongest.name, 'Italian Game');
      expect(summary.strongest.winRatePct, 100.0);
      expect(summary.weakest?.name, 'Sicilian Defense');
      expect(summary.weakest?.winRatePct, 0.0);
    });
  });
}
