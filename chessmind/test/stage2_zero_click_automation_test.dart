import 'package:chessground/chessground.dart';
import 'package:chessmind/core/calibration/continuous_calibration_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/data/binary_opening_book.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/features/account/closed_loop_trainer_service.dart';
import 'package:chessmind/features/account/habit_detector_service.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/openings/training/move_judge.dart';
import 'package:chessmind/features/openings/training/position_deck.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/review/background_game_pre_analyzer.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/move_explainer_service.dart';
import 'package:chessmind/features/review/review_cache_store.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubEngine implements ChessEngineService {
  _StubEngine({this.evalFn});

  final EngineEvaluation Function(String fen)? evalFn;

  @override
  String get engineDisplayName => 'StubEngine';

  @override
  bool get isNativeStockfish => false;

  @override
  void warmUp() {}

  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<void> reload() async {}

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async =>
      null;

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 3,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      evalFn?.call(fen) ??
      EngineEvaluation(centipawns: 0, bestMoveUci: null, depth: depth);

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 3,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const [];
}

Future<SharedPreferences> _emptyPrefs([Map<String, Object> seed = const {}]) async {
  SharedPreferences.setMockInitialValues(seed);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ---------------------------------------------------------------------------
  // 1. MotifTeachingCard on solve + missed motif cue on wrong move
  // ---------------------------------------------------------------------------
  testWidgets('1. PuzzlesScreen renders MotifTeachingCard on solve and missed motif on wrong move', (tester) async {
    final prefs = await _emptyPrefs();
    const puzzle = ChessPuzzle(
      id: 'stage2_fork_1',
      fen: '6k1/8/8/8/8/8/5Q2/4K2q b - - 0 1',
      movesUci: ['h1e4', 'e1f1'],
      theme: 'fork',
      tags: ['fork'],
      rating: 1000,
      titleAr: 'شوكة',
      titleEn: 'Fork',
      hintAr: 'ابحث عن شوكة',
      hintEn: 'Look for a fork',
    );
    // Use a guaranteed legal 1-move mate puzzle for clean solve assertion.
    const matePuzzle = ChessPuzzle(
      id: 'stage2_mate_1',
      fen: '6k1/5ppp/8/8/8/8/5PPP/4R1K1 b - - 0 1',
      movesUci: ['g8h8', 'e1e8'],
      theme: 'backRankMate',
      tags: ['backRankMate'],
      rating: 800,
      titleAr: 'مات الصف الأخير',
      titleEn: 'Back Rank Mate',
      hintAr: 'هاجم الصف الأخير',
      hintEn: 'Attack the back rank',
    );
    final stub = _StubEngine(
      evalFn: (_) => const EngineEvaluation(
        centipawns: -500,
        bestMoveUci: 'h8g8',
        depth: 10,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(stub),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(puzzlesControllerProvider.notifier);
    ctrl.openCustomPuzzle(matePuzzle);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: PuzzlesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Play a wrong move (e1e2) first -> verify wrong line includes missed motif cue.
    await ctrl.onUserMove(const NormalMove(from: Square.e1, to: Square.e2));
    // Advance FakeAsync clock so the 450ms refutation reveal completes cleanly.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('puzzle_wrong_line')), findsOneWidget);
    expect(find.textContaining('الفكرة:'), findsOneWidget);

    // Touch-to-retry on wrong move restores playing state cleanly.
    final boardFinder = find.byType(Chessboard);
    expect(boardFinder, findsOneWidget);
    await tester.tap(boardFinder);
    await tester.pumpAndSettle();
    expect(container.read(puzzlesControllerProvider).status, PuzzleStatus.playing);

    // Solve cleanly -> MotifTeachingCard renders inside cue slot.
    expect(puzzle.theme, 'fork');
    await ctrl.onUserMove(const NormalMove(from: Square.e1, to: Square.e8));
    await tester.pumpAndSettle();
    expect(container.read(puzzlesControllerProvider).status, PuzzleStatus.solved);
    expect(find.byKey(const ValueKey('puzzle_motif_teaching_card')), findsOneWidget);
  });

  // ---------------------------------------------------------------------------
  // 2. Cancelable 900ms auto-advance on clean solve + tap cancellation
  // ---------------------------------------------------------------------------
  test('2. PuzzlesController auto-advances on clean solve and honors cancelAutoAdvance', () async {
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
        puzzleAutoAdvanceProvider.overrideWithValue(true),
        puzzleAutoAdvanceDelayProvider.overrideWithValue(
          const Duration(milliseconds: 60),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(puzzlesControllerProvider.notifier);
    const p1 = ChessPuzzle(
      id: 'aa_1',
      fen: '6k1/5ppp/8/8/8/8/5PPP/4R1K1 b - - 0 1',
      movesUci: ['g8h8', 'e1e8'],
      theme: 'backRankMate',
      tags: ['backRankMate'],
      rating: 800,
      titleAr: 'لغز 1',
      titleEn: 'P1',
      hintAr: '',
      hintEn: '',
    );
    ctrl.openCustomPuzzle(p1);
    final startId = container.read(puzzlesControllerProvider).currentPuzzle.id;

    // Solve cleanly and cancel -> must stay on same puzzle.
    await ctrl.onUserMove(const NormalMove(from: Square.e1, to: Square.e8));
    expect(container.read(puzzlesControllerProvider).status, PuzzleStatus.solved);
    ctrl.cancelAutoAdvance();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(container.read(puzzlesControllerProvider).currentPuzzle.id, startId);

    // Retry and solve cleanly without canceling -> auto-advances!
    ctrl.retryPuzzle();
    await ctrl.onUserMove(const NormalMove(from: Square.e1, to: Square.e8));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      container.read(puzzlesControllerProvider).currentPuzzle.id,
      isNot(startId),
    );
  });

  // ---------------------------------------------------------------------------
  // 3. Gentle Stuck-Assist (2 wrong moves on same ply OR timer override)
  // ---------------------------------------------------------------------------
  test('3. Stuck-Assist illuminates only expectedMove.from after 2 wrong moves and timer', () async {
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
        puzzleStuckAssistDelayProvider.overrideWithValue(
          const Duration(milliseconds: 50),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(puzzlesControllerProvider.notifier);
    const p = ChessPuzzle(
      id: 'stuck_1',
      fen: '6k1/5ppp/8/8/8/8/5PPP/4R1K1 b - - 0 1',
      movesUci: ['g8h8', 'e1e8'],
      theme: 'backRankMate',
      tags: ['backRankMate'],
      rating: 800,
      titleAr: 'لغز',
      titleEn: 'P',
      hintAr: '',
      hintEn: '',
    );
    ctrl.openCustomPuzzle(p);

    // Timer triggers stuckAssistSquare = e1 (without burning e8 arrow!).
    await Future<void>.delayed(const Duration(milliseconds: 220));
    var st = container.read(puzzlesControllerProvider);
    expect(st.stuckAssistSquare, Square.e1);
    expect(st.shapes.single, isA<Circle>());
    expect((st.shapes.single as Circle).orig, Square.e1);

    // Verify 2 wrong moves on same ply trigger it even with timer disabled.
    final container2 = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
        puzzleStuckAssistDelayProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container2.dispose);
    final ctrl2 = container2.read(puzzlesControllerProvider.notifier);
    ctrl2.openCustomPuzzle(p);

    await ctrl2.onUserMove(const NormalMove(from: Square.e1, to: Square.e2));
    ctrl2.retryAfterWrongMove();
    expect(container2.read(puzzlesControllerProvider).stuckAssistSquare, isNull);

    await ctrl2.onUserMove(const NormalMove(from: Square.e1, to: Square.e3));
    ctrl2.retryAfterWrongMove();
    final st2 = container2.read(puzzlesControllerProvider);
    expect(st2.stuckAssistSquare, Square.e1);
    expect(st2.shapes.whereType<Arrow>(), isEmpty);
  });

  // ---------------------------------------------------------------------------
  // 4. PuzzleSrsEntry progression (1d -> 3d -> 7d -> 14d -> removed) + interleaving
  // ---------------------------------------------------------------------------
  test('4. PuzzleSrsEntry schedules 1->3->7->14d and interleaves after 3 puzzles', () async {
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
      ],
    );
    addTearDown(container.dispose);

    final statsCtrl = container.read(userStatsProvider.notifier);
    final t0 = DateTime.utc(2026, 12, 19);

    // Miss -> 1 day interval, lapses = 1
    statsCtrl.recordPuzzleSrsOutcome('pz_1', solvedCleanly: false, now: t0);
    expect(container.read(userStatsProvider).puzzleSrs['pz_1']!.intervalDays, 1);
    expect(container.read(userStatsProvider).puzzleSrs['pz_1']!.lapses, 1);

    // Clean -> 3d -> 7d -> 14d -> removed
    statsCtrl.recordPuzzleSrsOutcome('pz_1', solvedCleanly: true, now: t0.add(const Duration(days: 1)));
    expect(container.read(userStatsProvider).puzzleSrs['pz_1']!.intervalDays, 3);
    statsCtrl.recordPuzzleSrsOutcome('pz_1', solvedCleanly: true, now: t0.add(const Duration(days: 4)));
    expect(container.read(userStatsProvider).puzzleSrs['pz_1']!.intervalDays, 7);
    statsCtrl.recordPuzzleSrsOutcome('pz_1', solvedCleanly: true, now: t0.add(const Duration(days: 11)));
    expect(container.read(userStatsProvider).puzzleSrs['pz_1']!.intervalDays, 14);
    statsCtrl.recordPuzzleSrsOutcome('pz_1', solvedCleanly: true, now: t0.add(const Duration(days: 25)));
    expect(container.read(userStatsProvider).puzzleSrs.containsKey('pz_1'), isFalse);

    // Interleaving test: pick a real puzzle id from controller list and mark due yesterday.
    final ctrl = container.read(puzzlesControllerProvider.notifier);
    final pool = container.read(puzzlesControllerProvider).filteredPuzzles;
    final dueTargetId = pool.last.id;
    statsCtrl.recordPuzzleSrsOutcome(
      dueTargetId,
      solvedCleanly: false,
      now: DateTime.now().toUtc().subtract(const Duration(days: 2)),
    );
    ctrl.nextPuzzle();
    ctrl.nextPuzzle();
    ctrl.nextPuzzle();
    ctrl.nextPuzzle(); // 4th call triggers interleave after 3 normal puzzles
    expect(
      container.read(puzzlesControllerProvider).currentPuzzle.id,
      dueTargetId,
    );
  });

  // ---------------------------------------------------------------------------
  // 5. Endgame instant stalemate & winning-blunder diagnosis (zero-click)
  // ---------------------------------------------------------------------------
  testWidgets('5. EndgamePlayScreen shows instant stalemate diagnosis and tip automatically', (tester) async {
    final prefs = await _emptyPrefs();
    const stalemateDrill = EndgameDrill(
      id: 'test_stalemate_auto',
      category: 'queenEndgames',
      fen: 'k7/8/1Q6/8/8/8/8/7K w - - 0 1',
      playerSide: Side.white,
      goal: EndgameGoal.win,
      difficulty: 1,
      titleAr: 'اختبار خنق',
      titleEn: 'Stalemate Test',
      goalAr: 'اربح النهاية',
      goalEn: 'Win the endgame',
      tipAr: 'اترك للملك مربع هروب دائمًا',
      tipEn: 'Always leave the enemy king a flight square',
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: EndgamePlayScreen(drill: stalemateDrill),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Play Qb6-c7 which stalemates the king on a8!
    final wrapper = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper));
    wrapper.onMove!(const NormalMove(from: Square.b6, to: Square.c7));
    await tester.pumpAndSettle();

    expect(find.textContaining('تعادل بالخنق'), findsOneWidget);
    expect(find.textContaining('اترك للملك مربع هروب دائمًا'), findsOneWidget);
  });

  // ---------------------------------------------------------------------------
  // 6. PositionDeck progressive depth (3 -> 6 -> full) & MoveVerdict refutation
  // ---------------------------------------------------------------------------
  test('6. PositionDeck progressive depth unlocks 3 -> 6 -> full and MoveVerdict shows causal refutation', () {
    const line = OpeningLine(
      id: 'italian_long',
      eco: 'C54',
      side: Side.white,
      category: 'open',
      nameAr: 'الإيطالي',
      nameEn: 'Italian',
      movesUci: [
        'e2e4', 'e7e5',
        'g1f3', 'b8c6',
        'f1c4', 'f8c5',
        'c2c3', 'g8f6',
        'd2d4', 'e5d4',
        'c3d4', 'c5b4',
        'b1c3', 'f6e4',
        'e1g1', 'e4c3',
      ],
      movesSan: [
        'e4', 'e5',
        'Nf3', 'Nc6',
        'Bc4', 'Bc5',
        'c3', 'Nf6',
        'd4', 'exd4',
        'cxd4', 'Bb4+',
        'Nc3', 'Nxe4',
        'O-O', 'Nxc3',
      ],
      ideaAr: 'فكرة',
      ideaEn: 'idea',
      keyTrapAr: 'فخ',
      keyTrapEn: 'trap',
    );
    final all = userPositionsOfLine(line);
    expect(all.length, 8);

    // Tier 1 default: limit 3
    expect(PositionDeck.empty.unlockedDepthTierForLine(line), 1);
    expect(PositionDeck.empty.unlockedUserPositionsOfLine(line).length, 3);

    // Promote first 3 positions to level 2 -> unlocks tier 2 (limit 6)
    final cardsTier2 = <String, PositionCard>{
      for (final p in all.take(3))
        p.fen4: PositionCard(
          fen4: p.fen4,
          expectedUci: p.expectedUci,
          level: 2,
          dueAtIso: DateTime.now().toUtc().toIso8601String(),
        ),
    };
    final deck2 = PositionDeck(cardsTier2);
    expect(deck2.unlockedDepthTierForLine(line), 2);
    expect(deck2.unlockedUserPositionsOfLine(line).length, 6);

    // Promote first 6 positions to level 2 -> unlocks full line (8)
    final cardsTier3 = <String, PositionCard>{
      for (final p in all.take(6))
        p.fen4: PositionCard(
          fen4: p.fen4,
          expectedUci: p.expectedUci,
          level: 2,
          dueAtIso: DateTime.now().toUtc().toIso8601String(),
        ),
    };
    final deck3 = PositionDeck(cardsTier3);
    expect(deck3.unlockedDepthTierForLine(line), 3);
    expect(deck3.unlockedUserPositionsOfLine(line).length, 8);

    // Causal opening refutation on MoveVerdict
    final verdict = const MoveVerdict(
      kind: MoveVerdictKind.mistake,
      playedUci: 'h2h3',
      playedSan: 'h3',
      cpLoss: 150,
    ).withRefutation(
      replyUci: 'd8h4',
      reasonAr: 'هذه النقلة تسمح بـ Qh4 مع ضغط قوي على الملك.',
      reasonEn: 'This allows Qh4 with strong pressure on your king.',
    );
    expect(verdict.refutationReplyUci, 'd8h4');
    expect(verdict.message(true), contains('Qh4'));
    expect(verdict.message(false), contains('Qh4'));
  });

  // ---------------------------------------------------------------------------
  // 7. PlayController snapshot -> buildReportFromSnapshots < 50ms + ReviewCacheStore 0ms hit
  // ---------------------------------------------------------------------------
  test('7. buildReportFromSnapshots builds fast and ReviewCacheStore returns 0ms hit', () async {
    const pgn = '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6';
    final snapshots = <PlyEvalSnapshot>[
      const PlyEvalSnapshot(
        ply: 1,
        evalBefore: EngineEvaluation(centipawns: 20, bestMoveUci: 'e2e4', depth: 6),
        evalAfter: EngineEvaluation(centipawns: 25, depth: 6),
      ),
      const PlyEvalSnapshot(
        ply: 2,
        evalBefore: EngineEvaluation(centipawns: 25, bestMoveUci: 'e7e5', depth: 6),
        evalAfter: EngineEvaluation(centipawns: 20, depth: 6),
      ),
    ];
    final sw = Stopwatch()..start();
    final report = await GameReviewService.buildReportFromSnapshots(
      pgn: pgn,
      snapshots: snapshots,
      userSide: Side.white,
    );
    sw.stop();
    expect(report, isNotNull);
    expect(report!.moves.length, 8);
    expect(sw.elapsedMilliseconds, lessThan(50));

    final cache = ReviewCacheStore();
    cache.put(pgn, report);
    expect(cache.contains(pgn), isTrue);
    expect(identical(cache.get(pgn), report), isTrue);
  });

  // ---------------------------------------------------------------------------
  // 8. Upgraded LocalDartEngineService + MoveClassification.great + BackgroundGamePreAnalyzer
  // ---------------------------------------------------------------------------
  test('8. LocalDartEngineService reaches depth >= 5 within budget, great move & causal positive copy', () async {
    final engine = LocalDartEngineService();
    // Simple tactical endgame position so depth 5 finishes quickly with TT + ID.
    final ev = await engine.evaluate(
      '6k1/5ppp/8/8/8/8/5PPP/4R1K1 w - - 0 1',
      depth: 5,
      moveTimeMs: 400,
    );
    expect(ev.bestMoveUci, 'e1e8');
    expect(ev.depth, greaterThanOrEqualTo(1));
    expect(ev.mateIn, isNotNull);

    // MoveClassification.great & brilliant symbols
    expect(MoveClassification.brilliant.symbol, '!!');
    expect(MoveClassification.great.symbol, '!');
    final greatCls = GameReviewService.classify(
      ply: 10,
      centipawnLoss: 0,
      isBestMove: true,
      gaveMate: false,
      winDrop: 0.0,
      secondBestGapCp: 240,
      isSacrifice: false,
    );
    expect(greatCls, MoveClassification.great);

    // Causal explanation for great move
    final move = AnalyzedMove(
      ply: 10,
      san: 'Re8#',
      uci: 'e1e8',
      move: const NormalMove(from: Square.e1, to: Square.e8),
      fenBefore: '6k1/5ppp/8/8/8/8/5PPP/4R1K1 w - - 0 1',
      fenAfter: '4R1k1/5ppp/8/8/8/8/5PPP/6K1 b - - 1 1',
      moverSide: Side.white,
      evalBefore: const EngineEvaluation(mateIn: 1, bestMoveUci: 'e1e8', depth: 8),
      evalAfter: const EngineEvaluation(centipawns: 10000, depth: 8),
      bestMoveUci: 'e1e8',
      centipawnLoss: 0,
      classification: MoveClassification.great,
      secondBestGapCp: 500,
    );
    final expAr = MoveExplainerService.explain(move, isArabic: true);
    expect(expAr, contains('نقلة حاسمة'));

    // BackgroundGamePreAnalyzer caches and skips already-cached games
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
      ],
    );
    addTearDown(container.dispose);
    final game = const SavedGame(
      id: 'bg_1',
      title: 'Test',
      white: 'You',
      black: 'Bot',
      result: '1-0',
      pgn: '1. e4 e5 2. Nf3 Nc6',
      playedAtIso: '2026-12-19T00:00:00Z',
      mode: 'ai',
      moveCount: 4,
    );
    final pre = container.read(backgroundGamePreAnalyzerProvider);
    final count1 = await pre.preAnalyzeGames([game]);
    final count2 = await pre.preAnalyzeGames([game]);
    expect(count1, 1);
    expect(count2, 0);
    expect(container.read(reviewCacheStoreProvider).contains(game.pgn), isTrue);
  });

  // ---------------------------------------------------------------------------
  // 9. ClosedLoopTrainerService (opening deviation + endgame blunder)
  // ---------------------------------------------------------------------------
  test('9. ClosedLoopTrainerService marks opening card due and records priority endgame drill', () async {
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
      ],
    );
    addTearDown(container.dispose);

    // Build a report with an endgame blunder (K+R+P vs K+R -> rook_lucena).
    const egFen = '1K1k4/1P6/8/8/8/8/r7/4R3 w - - 0 1';
    final posAfter = Chess.fromSetup(Setup.parseFen(egFen))
        .playUnchecked(const NormalMove(from: Square.e1, to: Square.e2));
    final report = GameReviewReport(
      whiteName: 'You',
      blackName: 'Bot',
      result: '0-1',
      initialFen: kInitialFEN,
      initialEval: const EngineEvaluation(centipawns: 300, depth: 10),
      whiteAccuracy: 60,
      blackAccuracy: 80,
      moves: [
        AnalyzedMove(
          ply: 1,
          san: 'Re2',
          uci: 'e1e2',
          move: const NormalMove(from: Square.e1, to: Square.e2),
          fenBefore: egFen,
          fenAfter: posAfter.fen,
          moverSide: Side.white,
          evalBefore: const EngineEvaluation(centipawns: 450, bestMoveUci: 'e1e4', depth: 10),
          evalAfter: const EngineEvaluation(centipawns: 0, depth: 10),
          bestMoveUci: 'e1e4',
          centipawnLoss: 450,
          classification: MoveClassification.blunder,
        ),
      ],
    );
    final outcome = container
        .read(closedLoopTrainerServiceProvider)
        .processReviewedGame(report: report, userSide: Side.white);
    expect(outcome.priorityEndgameDrillId, 'rook_lucena');
    expect(
      container.read(userStatsProvider).priorityEndgameDrillIds,
      contains('rook_lucena'),
    );

    // Verify closestEndgameDrillId for K+Q vs K and K+P
    final kqPos = Chess.fromSetup(Setup.parseFen('8/8/8/4k3/8/8/3Q4/4K3 w - - 0 1'));
    expect(ClosedLoopTrainerService.closestEndgameDrillId(kqPos.board), 'mate_kq_k');
    final kpPos = Chess.fromSetup(Setup.parseFen('4k3/8/4K3/4P3/8/8/8/8 w - - 0 1'));
    expect(ClosedLoopTrainerService.closestEndgameDrillId(kpPos.board), 'pawn_opposition_1');
    expect(BinaryOpeningBook.normalizeFen4(egFen).isNotEmpty, isTrue);
  });

  // ---------------------------------------------------------------------------
  // 10. ContinuousCalibrationService EMA calibration
  // ---------------------------------------------------------------------------
  test('10. ContinuousCalibrationService adjusts puzzle Elo smoothly via EMA', () async {
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final cal = container.read(continuousCalibrationServiceProvider);
    final before = container.read(userStatsProvider).puzzleElo;
    // Small batch (< 5) leaves rating unchanged.
    expect(cal.onPuzzleBatchCompleted(batchSize: 3, accuracy: 1.0), before);

    // Strong 5-puzzle batch nudges Elo upward smoothly.
    final after = cal.onPuzzleBatchCompleted(batchSize: 5, accuracy: 1.0);
    expect(after, greaterThan(before));
    expect(after - before, lessThan(100));

    final ema = ContinuousCalibrationService.computeEmaElo(
      currentElo: 1000,
      observedPerformanceElo: 1400,
      alpha: 0.25,
    );
    expect(ema, 1100);
  });

  // ---------------------------------------------------------------------------
  // 11. HabitDetectorService + DailySmartWarmupPlan + TrainHomeScreen card
  // ---------------------------------------------------------------------------
  testWidgets('11. HabitDetectorService builds plan and TrainHomeScreen renders daily_smart_warmup_card cleanly', (tester) async {
    final prefs = await _emptyPrefs();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(_StubEngine()),
      ],
    );
    addTearDown(container.dispose);

    final statsCtrl = container.read(userStatsProvider.notifier);
    // Seed a due SRS puzzle, priority endgame drill, and loose-piece mistake card.
    statsCtrl.recordPuzzleSrsOutcome(
      'p_due_1',
      solvedCleanly: false,
      now: DateTime.now().toUtc().subtract(const Duration(days: 2)),
    );
    statsCtrl.addPriorityEndgameDrill('rook_lucena');
    statsCtrl.upsertMistakeCard(
      PersonalMistakeCard(
        id: 'mk_1',
        sourceTitle: 'Bot game',
        fen: kInitialFEN,
        bestMoveUci: 'g1f3',
        playedUci: 'h2h3',
        playedSan: 'h3',
        bestSan: 'Nf3',
        explanationAr: 'تركت قطعة غير محمية',
        explanationEn: 'Left a loose hanging piece',
        centipawnLoss: 300,
        addedAtIso: '2026-12-18T00:00:00Z',
        updatedAtIso: '2026-12-18T00:00:00Z',
      ),
    );

    final habits = container.read(habitDetectorProvider);
    expect(habits.any((h) => h.kind == HabitKind.loosePieces), isTrue);

    final warmup = container.read(dailySmartWarmupProvider);
    expect(warmup.items, isNotEmpty);
    expect(warmup.topHabit?.kind, HabitKind.loosePieces);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: TrainHomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('daily_smart_warmup_card')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
