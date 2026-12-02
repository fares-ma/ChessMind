import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/sample_games_data.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('LocalDartEngineService', () {
    test('finds mate-in-1 and evaluates queen-up strongly positive', () async {
      final engine = LocalDartEngineService();
      await engine.initialize();

      // Fool's mate / Scholar's mate in 1: Qxf7#
      const mateIn1Fen =
          'r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4';
      final mateEval = await engine.evaluate(mateIn1Fen, depth: 2);
      expect(mateEval.bestMoveUci, 'f3f7');
      expect(mateEval.mateIn, isNotNull);
      expect(mateEval.mateIn!, greaterThan(0));

      // White up a clean queen
      const queenUpFen = '4k3/8/8/8/8/8/3Q4/4K3 w - - 0 1';
      final advEval = await engine.evaluate(queenUpFen, depth: 2);
      expect(advEval.effectiveCentipawns(), greaterThan(500));

      await engine.dispose();
    });

    test('LRU cache hit returns identical EngineEvaluation and keeps cacheSize == 1', () async {
      final engine = LocalDartEngineService();
      await engine.initialize();

      final startFen = Chess.initial.fen;
      final first = await engine.evaluate(startFen, depth: 2);
      expect(engine.cacheSize, 1);

      final second = await engine.evaluate(startFen, depth: 2);
      expect(engine.cacheSize, 1);
      expect(identical(first, second), isTrue);

      final third = await engine.evaluate(startFen, depth: 3);
      expect(engine.cacheSize, 2);
      expect(identical(first, third), isFalse);

      await engine.dispose();
    });

    test('evaluateMultiPv returns 3 distinct legal EnginePvLine entries ranked 1..3', () async {
      final engine = LocalDartEngineService();
      await engine.initialize();

      final startPos = Chess.initial;
      final lines = await engine.evaluateMultiPv(
        startPos.fen,
        multiPv: 3,
        depth: 2,
      );

      expect(lines.length, 3);
      expect(lines.map((l) => l.rank).toList(), [1, 2, 3]);

      final firstMoves = <String>{};
      for (final line in lines) {
        expect(line.pv, isNotEmpty);
        final move = Move.parse(line.pv.first);
        expect(move, isNotNull);
        expect(startPos.isLegal(move!), isTrue);
        firstMoves.add(line.pv.first);
        expect(line.scoreLabel(), isNotEmpty);
      }
      expect(firstMoves.length, 3);

      // Verify MultiPV LRU cache hit returns identical list
      final cached = await engine.evaluateMultiPv(
        startPos.fen,
        multiPv: 3,
        depth: 2,
      );
      expect(engine.multiPvCacheSize, 1);
      expect(identical(lines, cached), isTrue);

      await engine.dispose();
    });

    test('chooseBotMove returns legal moves for novice and master bot levels', () async {
      final engine = LocalDartEngineService();
      await engine.initialize();

      final pos = Chess.initial;
      final noviceBot = kBotLevels.first; // elo 600
      final masterBot = kBotLevels.firstWhere((b) => b.elo >= 1900 && b.elo < 2000);
      final gmBot = kBotLevels.firstWhere((b) => b.elo >= 2200);

      for (final bot in [noviceBot, masterBot, gmBot]) {
        final uci = await engine.chooseBotMove(pos.fen, bot);
        expect(uci, isNotNull);
        final move = Move.parse(uci!);
        expect(move, isNotNull);
        expect(pos.isLegal(move!), isTrue);
      }

      await engine.dispose();
    });
  });

  group('PlayController', () {
    test('computes displayedValidMoves on start and preserves identical map across flip and clock ticks', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'settings_sound': false,
        'settings_haptics': false,
        'settings_eval_bar': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        ],
      );
      addTearDown(container.dispose);

      final initialState = container.read(playControllerProvider);
      expect(initialState.displayedValidMoves, isNotEmpty);
      expect(
        initialState.displayedValidMoves[Square.e2],
        containsAll([Square.e3, Square.e4]),
      );

      final ctrl = container.read(playControllerProvider.notifier);
      ctrl.startNewGame(
        timeControl: TimeControlOption.blitz3plus2,
        isLocalTwoPlayer: true,
      );
      final startMoves = container.read(playControllerProvider).displayedValidMoves;
      expect(startMoves, isNotEmpty);

      ctrl.flipBoard();
      expect(
        identical(
          container.read(playControllerProvider).displayedValidMoves,
          startMoves,
        ),
        isTrue,
      );

      await ctrl.onUserMove(const NormalMove(from: Square.e2, to: Square.e4));
      final afterMove = container.read(playControllerProvider);
      expect(identical(afterMove.displayedValidMoves, startMoves), isFalse);
      expect(
        afterMove.displayedValidMoves[Square.e7],
        containsAll([Square.e6, Square.e5]),
      );

      // Wait for at least one 1-second clock tick; isolated playClockProvider ticks
      // while PlayState and displayedValidMoves stay completely untouched (zero board rebuilds).
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      final afterTick = container.read(playControllerProvider);
      final afterClock = container.read(playClockProvider);
      expect(afterClock.blackRemainingMs, lessThan(afterMove.blackRemainingMs));
      expect(
        identical(afterTick.displayedValidMoves, afterMove.displayedValidMoves),
        isTrue,
      );
    });
  });

  group('GameReviewService', () {
    test('analyzes Opera Game PGN and computes valid accuracy', () async {
      final engine = LocalDartEngineService();
      await engine.initialize();

      final report = await GameReviewService.analyzePgn(
        pgn: kSampleMasterGames.first.pgn,
        engine: engine,
        depth: 1,
      );

      expect(report.whiteName, 'Paul Morphy');
      expect(report.moves.length, 33);
      expect(report.whiteAccuracy, inInclusiveRange(0.0, 100.0));
      expect(report.blackAccuracy, inInclusiveRange(0.0, 100.0));
      expect(report.moves.last.san, 'Rd8#');

      await engine.dispose();
    });
  });
}
