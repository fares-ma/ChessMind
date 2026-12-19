import 'package:chessmind/core/coach/impulse_detector_service.dart';
import 'package:chessmind/core/config/app_edition.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/account/habit_detector_service.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_cache_store.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

GameReviewReport _makeReport({List<AnalyzedMove> moves = const [], int initialCp = 0}) {
  return GameReviewReport(
    whiteName: 'White',
    blackName: 'Black',
    result: '*',
    initialFen: Chess.initial.fen,
    initialEval: EngineEvaluation(centipawns: initialCp),
    moves: moves,
    whiteAccuracy: 100,
    blackAccuracy: 100,
  );
}

void main() {
  test('AppEditionConfig.enableApkSelfUpdate defaults to false for Play builds', () {
    expect(AppEditionConfig.enableApkSelfUpdate, isFalse);
  });

  test('ReviewCacheStore preserves [FEN] and [Variant] headers to avoid collisions', () {
    final store = ReviewCacheStore();
    const pgn1 = '[Event "A"]\n[FEN "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"]\n\n1. e4 e5 *';
    const pgn2 = '[Event "B"]\n[FEN "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"]\n\n1. e4 e5 *';
    const pgn3 = '[Event "C"]\n[Variant "Chess960"]\n[FEN "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"]\n\n1. e4 e5 *';

    expect(canonicalPgnKey(pgn1), isNot(equals(canonicalPgnKey(pgn2))));
    expect(canonicalPgnKey(pgn1), isNot(equals(canonicalPgnKey(pgn3))));

    store.put(pgn1, _makeReport());
    expect(store.get(pgn1), isNotNull);
    expect(store.get(pgn2), isNull);
    expect(store.get(pgn3), isNull);
  });

  test('UserStatsNotifier.resetAll clears newly added SRS/endgame/daily/rated keys', () async {
    SharedPreferences.setMockInitialValues({
      'stats_puzzle_srs_v1': '{"p1":{"puzzleId":"p1"}}',
      'stats_priority_endgame_drills_v1': ['end1'],
      'stats_daily_puzzles_date': '2026-12-19',
      'stats_daily_puzzles_count': 7,
      'puzzles_rated_attempt_ids': ['p1', 'p2'],
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    container.read(userStatsProvider.notifier).resetAll();

    expect(prefs.getString('stats_puzzle_srs_v1'), isNull);
    expect(prefs.getStringList('stats_priority_endgame_drills_v1'), isNull);
    expect(prefs.getString('stats_daily_puzzles_date'), isNull);
    expect(prefs.getInt('stats_daily_puzzles_count'), isNull);
    expect(prefs.getStringList('puzzles_rated_attempt_ids'), isNull);
  });

  test('HabitDetectorService detects opponent back-rank mate and respects online handles', () {
    final cache = ReviewCacheStore();
    const pgn = '1. e4 e5 2. Qh5 Nc6 3. Qxf7#';
    final oppBackRankMate = AnalyzedMove(
      ply: 2,
      san: 'Re1#',
      uci: 'e8e1',
      move: Move.parse('e8e1')!,
      fenBefore: Chess.initial.fen,
      fenAfter: Chess.initial.fen,
      moverSide: Side.black,
      evalBefore: const EngineEvaluation(centipawns: 0),
      evalAfter: const EngineEvaluation(mateIn: -1),
      centipawnLoss: 0,
      classification: MoveClassification.best,
      bestMoveUci: 'e8e1',
    );
    cache.put(pgn, _makeReport(moves: [oppBackRankMate]));

    const game = SavedGame(
      id: 'g1',
      title: 'Online',
      white: 'FaresHandle',
      black: 'Opponent',
      result: '0-1',
      pgn: pgn,
      playedAtIso: '2026-12-19T10:00:00Z',
      mode: 'lichess',
      moveCount: 1,
    );

    final habits = HabitDetectorService.detectHabits(
      games: const [game],
      mistakeCards: const [],
      reviewCache: cache,
      usernames: const {'fareshandle'},
    );
    expect(habits.any((h) => h.kind == HabitKind.backRankWeakness), isTrue);
  });

  test('ImpulseSessionNotifier auto-clears brake cleanly and disposes timer', () async {
    final container = ProviderContainer();
    final notifier = container.read(impulseSessionProvider.notifier);

    notifier.recordMove(
      thinkTime: const Duration(milliseconds: 500),
      wasMistake: true,
      smartBrakeEnabled: true,
    );
    notifier.recordMove(
      thinkTime: const Duration(milliseconds: 600),
      wasMistake: true,
      smartBrakeEnabled: true,
    );
    expect(container.read(impulseSessionProvider).isBrakeActive, isTrue);

    notifier.clearBrake();
    expect(container.read(impulseSessionProvider).isBrakeActive, isFalse);

    notifier.recordMove(
      thinkTime: const Duration(milliseconds: 500),
      wasMistake: true,
      smartBrakeEnabled: true,
    );
    notifier.recordMove(
      thinkTime: const Duration(milliseconds: 500),
      wasMistake: true,
      smartBrakeEnabled: true,
    );
    expect(container.read(impulseSessionProvider).isBrakeActive, isTrue);
    container.dispose();
  });

  test('ReviewState handles empty moves list without throwing ArgumentError', () {
    final state = ReviewState(
      pgnInput: '',
      report: _makeReport(initialCp: 15),
      selectedPly: 3,
    );
    expect(state.displayedPosition.fen, equals(Chess.initial.fen));
    expect(state.currentEval.centipawns, equals(15));
  });
}
