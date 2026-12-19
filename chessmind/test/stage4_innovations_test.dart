import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:chessmind/core/coach/impulse_detector_service.dart';
import 'package:chessmind/core/coach/inline_what_if_controller.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/boss_battles/boss_catalog.dart';
import 'package:chessmind/features/boss_battles/engine/boss_engine_dart.dart';
import 'package:chessmind/features/boss_battles/engine/boss_models.dart';
import 'package:chessmind/features/boss_battles/nemesis_boss_generator.dart';
import 'package:chessmind/features/boss_battles/review/boss_review.dart';
import 'package:chessmind/features/boss_battles/screens/boss_map_screen.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_summary_dialog.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/play/shadow_self_bot_service.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:chessmind/features/review/story_review_extractor.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEngine implements ChessEngineService {
  _FakeEngine({
    this.evalReplyUci = 'e7e5',
    this.evalCp = -180,
    this.botMoveUci = 'g8f6',
  });

  final String evalReplyUci;
  final int evalCp;
  final String botMoveUci;
  int evalCalls = 0;
  BotLevel? lastBotRequested;
  String? lastBotFen;

  @override
  String get engineDisplayName => 'fake-stage4';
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
  }) async {
    evalCalls++;
    return EngineEvaluation(
      centipawns: evalCp,
      bestMoveUci: evalReplyUci,
      pv: [evalReplyUci],
      depth: depth,
    );
  }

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
  }) async {
    lastBotFen = fen;
    lastBotRequested = bot;
    return botMoveUci;
  }

  @override
  Future<void> dispose() async {}
}

class _FixedReviewController extends ReviewController {
  _FixedReviewController(this._preset);
  final ReviewState _preset;

  @override
  ReviewState build() => _preset;
}

GameReviewReport _buildSampleReport({
  int plies = 8,
  List<MoveClassification>? classes,
  List<int>? cpLosses,
  int? deviationPly,
}) {
  const line = [
    'e2e4',
    'e7e5',
    'g1f3',
    'b8c6',
    'f1b5',
    'a7a6',
    'b5a4',
    'g8f6',
  ];
  Position pos = Chess.initial;
  final moves = <AnalyzedMove>[];
  for (var i = 0; i < plies && i < line.length; i++) {
    final mv = Move.parse(line[i])!;
    final fenBefore = pos.fen;
    final played = pos.makeSan(mv);
    final after = played.$1;
    final san = played.$2;
    final cls = classes != null && i < classes.length
        ? classes[i]
        : (i == 0 ? MoveClassification.book : MoveClassification.good);
    final loss = cpLosses != null && i < cpLosses.length ? cpLosses[i] : 15;
    moves.add(
      AnalyzedMove(
        ply: i + 1,
        san: san,
        uci: mv.uci,
        move: mv,
        fenBefore: fenBefore,
        fenAfter: after.fen,
        moverSide: pos.turn,
        evalBefore: EngineEvaluation(centipawns: 20 + i * 5),
        evalAfter: EngineEvaluation(centipawns: 20 - loss),
        bestMoveUci: mv.uci,
        centipawnLoss: loss,
        classification: cls,
      ),
    );
    pos = after;
  }
  return GameReviewReport(
    whiteName: 'You',
    blackName: 'Bot',
    result: '1-0',
    initialFen: kInitialFEN,
    initialEval: const EngineEvaluation(centipawns: 20),
    moves: moves,
    whiteAccuracy: 82.0,
    blackAccuracy: 74.0,
    firstTheoryDeviationPly: deviationPly,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
  });

  group('Package 4.1 — Inline What-If Sandbox', () {
    test('evaluateUserBranch returns legal branch, reply arrow, and verdict', () async {
      final engine = _FakeEngine(evalReplyUci: 'e7e5', evalCp: -210);
      final move = Move.parse('e2e4')!;
      final state = await InlineWhatIfService.evaluateUserBranch(
        currentPos: Chess.initial,
        anchorFen: kInitialFEN,
        previousBranch: const [],
        userMove: move,
        engine: engine,
      );

      expect(state.active, isTrue);
      expect(state.branchMoves.length, 1);
      expect(state.lastMove?.uci, 'e2e4');
      expect(state.engineReplyMove?.uci, 'e7e5');
      expect(state.verdictAr, isNotNull);
      expect(state.verdictAr!.isNotEmpty, isTrue);
      expect(state.verdictEn, isNotNull);
      expect(state.verdictEn!.isNotEmpty, isTrue);
      expect(engine.evalCalls, 1);
    });

    test('evaluateUserBranch handles immediate checkmate without engine call', () async {
      final engine = _FakeEngine();
      final fen =
          'rnbqkbnr/ppppp2p/5p2/6p1/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 3';
      final pos = Position.setupPosition(Rule.chess, Setup.parseFen(fen));
      final qh5Mate = Move.parse('d1h5')!;
      final state = await InlineWhatIfService.evaluateUserBranch(
        currentPos: pos,
        anchorFen: fen,
        previousBranch: const [],
        userMove: qh5Mate,
        engine: engine,
      );

      expect(state.active, isTrue);
      expect(state.currentPosition.isCheckmate, isTrue);
      expect(state.verdictAr, contains('كش مات'));
      expect(state.verdictEn, contains('checkmate'));
      expect(engine.evalCalls, 0);
    });

    testWidgets('ReviewScreen enables inline What-If and restores via what_if_return_btn', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final report = _buildSampleReport(plies: 8);
      final fakeEngine = _FakeEngine(evalReplyUci: 'd7d5', evalCp: 35);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(fakeEngine),
            reviewControllerProvider.overrideWith(
              () => _FixedReviewController(
                ReviewState(
                  pgnInput: '',
                  report: report,
                  selectedPly: 2,
                  orientation: Side.white,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const ReviewScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final board = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper).first);
      expect(board.gameData.playerSide, PlayerSide.both);
      expect(board.gameData.validMoves.isNotEmpty, isTrue);

      // Play a legal move on the Review board to enter inline What-If.
      board.onMove!(Move.parse('d2d4')!);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('what_if_return_btn')), findsOneWidget);

      // Tap return pill to restore anchor position.
      await tester.tap(find.byKey(const ValueKey('what_if_return_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('what_if_return_btn')), findsNothing);
    });
  });

  group('Package 4.2 — 30-Second Story Review', () {
    test('StoryReviewExtractor extracts chronological pivotal moments and fallback', () {
      final rich = _buildSampleReport(
        plies: 8,
        deviationPly: 3,
        classes: const [
          MoveClassification.book,
          MoveClassification.book,
          MoveClassification.inaccuracy,
          MoveClassification.good,
          MoveClassification.blunder,
          MoveClassification.good,
          MoveClassification.great,
          MoveClassification.best,
        ],
        cpLosses: const [0, 0, 70, 20, 320, 15, 0, 0],
      );
      final moments = StoryReviewExtractor.extract(rich, userSide: Side.white);
      expect(moments.length, inInclusiveRange(2, 4));
      for (var i = 1; i < moments.length; i++) {
        expect(moments[i].ply, greaterThan(moments[i - 1].ply));
      }

      // Fallback on plain 8-ply game with no tagged errors.
      final plain = _buildSampleReport(plies: 8);
      final fallbackMoments = StoryReviewExtractor.extract(plain, userSide: Side.white);
      expect(fallbackMoments.length, inInclusiveRange(2, 4));
    });

    testWidgets('ReviewScreen renders review_story_mode_btn and enters interactive Story Mode', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final report = _buildSampleReport(
        plies: 8,
        deviationPly: 3,
        classes: const [
          MoveClassification.book,
          MoveClassification.book,
          MoveClassification.mistake,
          MoveClassification.good,
          MoveClassification.blunder,
          MoveClassification.good,
          MoveClassification.great,
          MoveClassification.best,
        ],
        cpLosses: const [0, 0, 120, 20, 280, 10, 0, 0],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(_FakeEngine()),
            reviewControllerProvider.overrideWith(
              () => _FixedReviewController(
                ReviewState(
                  pgnInput: '',
                  report: report,
                  selectedPly: 1,
                  orientation: Side.white,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const ReviewScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final storyBtn = find.byKey(const ValueKey('review_story_mode_btn'));
      expect(storyBtn, findsOneWidget);
      await tester.ensureVisible(storyBtn);
      await tester.tap(storyBtn);
      await tester.pumpAndSettle();

      final storyCard = find.byKey(const ValueKey('story_mode_card'));
      expect(storyCard, findsOneWidget);
      expect(
        find.descendant(
          of: storyCard,
          matching: find.textContaining('1 /'),
        ),
        findsOneWidget,
      );
    });
  });

  group('Package 4.3 — Impulse vs Knowledge Detector', () {
    test('parsePgnThinkTimes parses %clk with increment accurately', () {
      const pgn = '''
[Event "Test"]
[TimeControl "180+2"]

1. e4 {[%clk 0:03:00]} 1... e5 {[%clk 0:03:00]}
2. Nf3 {[%clk 0:03:00.5]} 2... Nc6 {[%clk 0:02:51]}
3. Bb5 {[%clk 0:03:01.0]} 3... a6 {[%clk 0:02:52]}
''';
      final times = ImpulseDetectorService.parsePgnThinkTimes(pgn);
      expect(times.length, 6);
      expect(times[0], isNull);
      expect(times[1], isNull);
      // White ply 3: 180s + 2s - 180.5s = 1.5s
      expect(times[2]?.inMilliseconds, 1500);
      // Black ply 4: 180s + 2s - 171s = 11.0s
      expect(times[3]?.inMilliseconds, 11000);
      // White ply 5: 180.5s + 2s - 181s = 1.5s
      expect(times[4]?.inMilliseconds, 1500);
    });

    test('analyzeReport classifies impulse vs knowledgeGap errors', () {
      const pgn = '''
[Event "Test"]
[TimeControl "180+0"]

1. e4 {[%clk 0:03:00]} 1... e5 {[%clk 0:03:00]}
2. Nf3 {[%clk 0:02:59]} 2... Nc6 {[%clk 0:02:50]}
3. Bb5 {[%clk 0:02:58]} 3... a6 {[%clk 0:02:40]}
''';
      final report = _buildSampleReport(
        plies: 6,
        classes: const [
          MoveClassification.good,
          MoveClassification.good,
          MoveClassification.mistake, // White 1s -> impulse
          MoveClassification.mistake, // Black 10s -> knowledgeGap
          MoveClassification.blunder, // White 1s -> impulse
          MoveClassification.good,
        ],
        cpLosses: const [0, 0, 140, 150, 300, 0],
      );

      final whiteInsight = ImpulseDetectorService.analyzeReport(
        report,
        pgn: pgn,
        userSide: Side.white,
      );
      expect(whiteInsight.totalErrors, 2);
      expect(whiteInsight.impulseErrors, 2);
      expect(whiteInsight.knowledgeErrors, 0);
      expect(whiteInsight.shouldSuggestBrake, isTrue);

      final blackInsight = ImpulseDetectorService.analyzeReport(
        report,
        pgn: pgn,
        userSide: Side.black,
      );
      expect(blackInsight.totalErrors, 1);
      expect(blackInsight.knowledgeErrors, 1);
      expect(blackInsight.impulseErrors, 0);
      expect(blackInsight.kind, ErrorCauseKind.knowledgeGap);
    });

    test('impulseSessionProvider triggers 2.5s brake after 2 rapid errors', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final n = container.read(impulseSessionProvider.notifier);
      n.recordMove(
        thinkTime: const Duration(milliseconds: 900),
        wasMistake: true,
        smartBrakeEnabled: true,
      );
      expect(container.read(impulseSessionProvider).isBrakeActive, isFalse);

      n.recordMove(
        thinkTime: const Duration(milliseconds: 1200),
        wasMistake: true,
        smartBrakeEnabled: true,
      );
      expect(container.read(impulseSessionProvider).isBrakeActive, isTrue);
      expect(
        container.read(impulseSessionProvider).toInsight().shouldSuggestBrake,
        isTrue,
      );

      // Respects smartBrakeEnabled = false.
      n.reset();
      n.recordMove(
        thinkTime: const Duration(milliseconds: 900),
        wasMistake: true,
        smartBrakeEnabled: false,
      );
      n.recordMove(
        thinkTime: const Duration(milliseconds: 900),
        wasMistake: true,
        smartBrakeEnabled: false,
      );
      expect(container.read(impulseSessionProvider).isBrakeActive, isFalse);
    });
  });

  group('Package 4.4 — Shadow Self-Bot', () {
    test('buildProfile samples weighted opening tree and chooseShadowMove calibrates Elo', () async {
      final savedGames = [
        const SavedGame(
          id: 'g1',
          title: 'Game 1',
          white: 'You',
          black: 'Opp',
          result: '1-0',
          pgn: '[White "You"]\n[Black "Opp"]\n\n1. d4 d5 2. c4 e6 1-0',
          playedAtIso: '2026-12-18T10:00:00Z',
          mode: 'ai',
          moveCount: 4,
        ),
      ];
      final repertoire = [
        const OpeningLine(
          id: 'rep_d4',
          eco: 'D06',
          nameAr: 'جامبيت الوزير',
          nameEn: 'Queens Gambit',
          side: Side.white,
          category: 'd4',
          movesUci: ['d2d4', 'd7d5', 'c2c4'],
          movesSan: ['d4', 'd5', 'c4'],
          ideaAr: 'السيطرة على الوسط',
          ideaEn: 'Control center',
          keyTrapAr: '',
          keyTrapEn: '',
        ),
      ];

      final profile = ShadowSelfBotService.buildProfile(
        savedGames: savedGames,
        repertoire: repertoire,
        fallbackElo: 1450,
      );
      expect(profile.gamesSampled, 1);
      expect(profile.estimatedElo, 1450);

      final engine = _FakeEngine(botMoveUci: 'g8f6');
      final inBookMove = await ShadowSelfBotService.chooseShadowMove(
        pos: Chess.initial,
        profile: profile,
        engine: engine,
        rng: math.Random(0),
      );
      expect(inBookMove, 'd2d4');
      expect(engine.lastBotRequested, isNull);

      // Out of book falls back to Elo-calibrated engine move.
      const outOfBookFen =
          'rnbqkbnr/ppp2ppp/4p3/3p4/2PP4/8/PP2PPPP/RNBQKBNR b KQkq - 0 2';
      final outPos = Position.setupPosition(
        Rule.chess,
        Setup.parseFen(outOfBookFen),
      );
      final outMove = await ShadowSelfBotService.chooseShadowMove(
        pos: outPos,
        profile: profile,
        engine: engine,
      );
      expect(outMove, 'g8f6');
      expect(engine.lastBotRequested?.elo, 1450);
    });

    testWidgets('PlayScreen displays bot_shadow_self_card in New Game sheet', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(_FakeEngine()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const PlayScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final newGameBtn = find.byTooltip('مباراة جديدة');
      expect(newGameBtn, findsOneWidget);
      await tester.tap(newGameBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('bot_shadow_self_card')), findsOneWidget);
    });
  });

  group('Package 4.5 — Personal Nemesis Boss & Causal Summary', () {
    test('NemesisBossGenerator maps all 5 themes and calibrates difficulty', () {
      final now = DateTime.utc(2026, 12, 19);
      final recentIso = now.subtract(const Duration(days: 2)).toIso8601String();

      final mapping = <String, BossStageId>{
        'fork blunder': BossStageId.hexKing,
        'missed promotion': BossStageId.alienPawn,
        'knight pin': BossStageId.arcaneBoss,
        'rook skewer': BossStageId.alienUfo,
        'back rank mate': BossStageId.theWall,
      };

      mapping.forEach((phrase, expectedStage) {
        final stats = UserStats(
          puzzleElo: 1300,
          mistakeCards: {
            'k1': PersonalMistakeCard(
              id: 'k1',
              sourceTitle: 'Test',
              fen: kInitialFEN,
              bestMoveUci: 'e2e4',
              playedUci: 'a2a3',
              playedSan: 'a3',
              bestSan: 'e4',
              explanationAr: phrase,
              explanationEn: phrase,
              centipawnLoss: 200,
              addedAtIso: recentIso,
              updatedAtIso: recentIso,
            ),
          },
        );
        final challenge = NemesisBossGenerator.generate(stats: stats, now: now);
        expect(challenge.stage.id, expectedStage, reason: 'Failed for $phrase');
        expect(challenge.recommendedDifficulty, BossDifficulty.medium);
      });

      // Fresh profile fallback + easy/hard difficulty boundaries.
      final easy = NemesisBossGenerator.generate(
        stats: const UserStats(puzzleElo: 850),
        now: now,
      );
      expect(easy.stage.id, BossStageId.hexKing);
      expect(easy.recommendedDifficulty, BossDifficulty.easy);

      final hard = NemesisBossGenerator.generate(
        stats: const UserStats(puzzleElo: 1750),
        now: now,
      );
      expect(hard.recommendedDifficulty, BossDifficulty.hard);
    });

    testWidgets('BossMapScreen shows minimalist matte nemesis_boss_weekly_card', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const BossMapScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('nemesis_boss_weekly_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.shield_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('BossSummaryDialog renders causal explanation for worst move', (tester) async {
      final state = BossEngineDart.initialState(
        BossStageId.hexKing,
        BossDifficulty.easy,
      );
      final legal = BossEngineDart.legalActionsDetailed(state);
      final firstAction = legal.first.action;
      final worst = BossMoveRecord(
        ply: 1,
        before: state,
        legalBefore: legal,
        action: firstAction,
        playerMovesCount: 1,
        capturesCount: 0,
        abilitiesUsedCount: 0,
        focus: 0,
        tacticUses: 0,
        judged: true,
        bestAction: legal.length > 1 ? legal[1].action : firstAction,
        bestScore: 420,
        playedScore: 70,
      );
      final review = BossBattleReview(
        best: null,
        worst: worst,
        tacticUses: 0,
        judgedMoves: 1,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: BossSummaryDialog(
              stage: BossCatalog.byId(BossStageId.hexKing),
              difficulty: BossDifficulty.easy,
              outcome: BossOutcome.blackWin,
              outcomeReason: 'checkmate',
              turns: 12,
              captures: 2,
              abilitiesUsed: 1,
              rewardResult: null,
              isArabic: true,
              review: review,
              onRematch: () {},
              onBackToMap: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verifies exact pawn swing (3.5) and causal wording appear in Arabic.
      expect(find.textContaining('3.5'), findsOneWidget);
      expect(find.textContaining('بيدق'), findsOneWidget);
    });
  });
}
