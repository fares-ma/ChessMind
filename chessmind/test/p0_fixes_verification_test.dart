import 'package:chessground/chessground.dart';
import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/core/widgets/mini_chess_board.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/post_game_service.dart';
import 'package:chessmind/features/social/social_controller.dart';
import 'package:chessmind/features/social/social_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSound extends ChessSoundService {
  @override
  Future<void> preloadCoreSfx() async {}
  @override
  Future<void> play(
    ChessSoundType type, {
    bool soundEnabled = true,
    bool hapticsEnabled = true,
  }) async {}
  @override
  Future<void> dispose() async {}
}

class _FixedEvalEngine implements ChessEngineService {
  _FixedEvalEngine({
    required this.evalsByFen,
    this.isNative = false,
    this.throwOnEval = false,
  });

  final Map<String, EngineEvaluation> evalsByFen;
  final bool isNative;
  final bool throwOnEval;

  @override
  String get engineDisplayName => 'FixedEval';
  @override
  bool get isNativeStockfish => isNative;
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
    if (throwOnEval) throw StateError('Engine crashed');
    return evalsByFen[fen] ??
        const EngineEvaluation(centipawns: 0, depth: 4, bestMoveUci: null);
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
  }) async =>
      evalsByFen[fen]?.bestMoveUci;

  @override
  Future<void> dispose() async {}
}

class _OfflineSocialController extends SocialController {
  @override
  SocialState build() => const SocialState(
        errorMessage: 'Network unreachable',
        isLoading: false,
      );

  @override
  Future<void> loadAll() async {}
}

Widget _wrapApp({
  required Widget home,
  required Locale locale,
  required SharedPreferences prefs,
  List<dynamic> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      soundServiceProvider.overrideWithValue(_NoopSound()),
      ...extraOverrides.cast(),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  );
}

void main() {
  testWidgets(
    'P0.1a EndgamePlayScreen hint stages match graded_hints (text -> circle -> arrow)',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      const drill = EndgameDrill(
        id: 'p0_hint_stage_test',
        category: 'checkmates',
        fen: '8/8/8/4k3/8/8/3Q4/4K3 w - - 0 1',
        playerSide: Side.white,
        goal: EndgameGoal.win,
        difficulty: 1,
        titleAr: 'كش مات بالوزير',
        titleEn: 'Queen Mate',
        goalAr: 'أنهِ المباراة بمات.',
        goalEn: 'Deliver checkmate.',
        tipAr: 'احصر الملك بالوزير.',
        tipEn: 'Box the king in.',
      );

      final engine = _FixedEvalEngine(
        evalsByFen: {
          drill.fen: const EngineEvaluation(
            centipawns: 900,
            mateIn: 8,
            bestMoveUci: 'd2d3',
            depth: 8,
          ),
        },
        isNative: false,
      );

      await tester.pumpWidget(
        _wrapApp(
          home: const EndgamePlayScreen(drill: drill, allDrills: [drill]),
          locale: const Locale('ar'),
          prefs: prefs,
          extraOverrides: [chessEngineProvider.overrideWithValue(engine)],
        ),
      );
      await tester.pumpAndSettle();

      Set<Shape> boardShapes() {
        final cb = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper));
        return cb.shapes;
      }

      // Stage 0 -> no shapes
      expect(boardShapes(), isEmpty);

      // Stage 1 -> text idea ONLY (0 shapes!)
      await tester.tap(find.byKey(const ValueKey('endgame_hint_button')));
      await tester.pumpAndSettle();
      expect(boardShapes(), isEmpty);

      // Stage 2 -> amber Circle on d2 + "المحاط بالدائرة" text
      await tester.tap(find.byKey(const ValueKey('endgame_hint_button')));
      await tester.pumpAndSettle();
      expect(boardShapes().whereType<Circle>().length, 1);
      expect(boardShapes().whereType<Arrow>(), isEmpty);
      expect(find.textContaining('الدائرة'), findsOneWidget);

      // Stage 3 -> emerald Arrow d2->d3 + button disabled
      await tester.tap(find.byKey(const ValueKey('endgame_hint_button')));
      await tester.pumpAndSettle();
      expect(boardShapes().whereType<Arrow>().length, 1);
      expect(boardShapes().whereType<Circle>(), isEmpty);
      final btn = tester.widget<FilledButton>(
        find.byKey(const ValueKey('endgame_hint_button')),
      );
      expect(btn.onPressed, isNull);
    },
  );

  testWidgets(
    'P0.1b EndgamePlayScreen catches blunders on non-native (Web) engine',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      const startFen = '8/8/8/4k3/8/8/3Q4/4K3 w - - 0 1';
      final pos = Chess.fromSetup(Setup.parseFen(startFen));
      final badMove = Move.parse('d2a2')! as NormalMove;
      final afterBadFen = pos.playUnchecked(badMove).fen;

      const drill = EndgameDrill(
        id: 'p0_web_blunder_test',
        category: 'checkmates',
        fen: startFen,
        playerSide: Side.white,
        goal: EndgameGoal.win,
        difficulty: 1,
        titleAr: 'اختبار الخطأ على الويب',
        titleEn: 'Web Blunder Test',
        goalAr: 'فز بالمباراة.',
        goalEn: 'Win.',
        tipAr: 'حافظ على الوزير.',
        tipEn: 'Keep the queen safe.',
      );

      final engine = _FixedEvalEngine(
        evalsByFen: {
          startFen: const EngineEvaluation(
            centipawns: 900,
            bestMoveUci: 'd2d3',
            depth: 4,
          ),
          afterBadFen: const EngineEvaluation(
            centipawns: 0,
            bestMoveUci: 'e5e4',
            depth: 4,
          ),
        },
        isNative: false,
      );

      await tester.pumpWidget(
        _wrapApp(
          home: const EndgamePlayScreen(drill: drill, allDrills: [drill]),
          locale: const Locale('ar'),
          prefs: prefs,
          extraOverrides: [chessEngineProvider.overrideWithValue(engine)],
        ),
      );
      await tester.pumpAndSettle();

      // Trigger the board's onMove directly like a player drag/tap.
      final cb = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper));
      cb.onMove!(badMove);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('endgame_go_back_button')), findsOneWidget);
    },
  );

  testWidgets(
    'P0.2 MiniChessBoard renders bundled Image assets (no Unicode tofu)',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MiniChessBoard(
              fen: '4r1k1/8/3N4/7r/8/8/8/8 w - - 0 1',
              size: 140,
              highlightedSquares: {Square.d6},
              arrows: [MiniBoardArrow(from: Square.d6, to: Square.e8)],
            ),
          ),
        ),
      );
      await tester.pump();
      // 4 pieces in FEN -> 4 Image widgets (no Text/Unicode piece glyphs).
      expect(find.byType(Image), findsNWidgets(4));
      expect(find.byType(Text), findsNothing);
    },
  );

  test(
    'P0.2 MiniBoardArrow equality supports content-based shouldRepaint',
    () {
      const a1 = MiniBoardArrow(from: Square.e2, to: Square.e4);
      const a2 = MiniBoardArrow(from: Square.e2, to: Square.e4);
      const b1 = MiniBoardArrow(from: Square.d2, to: Square.d4);
      expect(a1, equals(a2));
      expect(a1.hashCode, equals(a2.hashCode));
      expect(a1, isNot(equals(b1)));
    },
  );

  testWidgets(
    'P0.3 PuzzlesScreen active drill with filters open does not overflow at 390x844 @1.3x',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSound()),
          ],
          child: const MediaQuery(
            data: MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(1.3),
            ),
            child: MaterialApp(
              locale: Locale('ar'),
              supportedLocales: [Locale('ar'), Locale('en')],
              localizationsDelegates: [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: PuzzlesScreen(inShell: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('puzzles_start')));
      await tester.pumpAndSettle();

      // Open filters bar if tune icon is visible.
      final tune = find.byIcon(Icons.tune_rounded);
      if (tune.evaluate().isNotEmpty) {
        await tester.tap(tune.first);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'P0.4 Unclean endgame attempt & early resign never trigger daily streak activity',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSound()),
        ],
      );
      addTearDown(container.dispose);

      final statsCtrl = container.read(userStatsProvider.notifier);
      statsCtrl.recordEndgameAttempt('eg_miss', clean: false, mistakeCount: 2);
      var st = container.read(userStatsProvider);
      expect(st.streakScore, 0);
      expect(st.trainedDates, isEmpty);

      // Early resignation (< 12 plies) saves the game without XP/streak.
      final playCtrl = container.read(playControllerProvider.notifier);
      playCtrl.startNewGame(
        isLocalTwoPlayer: false,
        botLevel: kBotLevels.first,
        playerSide: Side.white,
        timeControl: TimeControlOption.unlimited,
      );
      await playCtrl.onUserMove(Move.parse('e2e4')!);
      playCtrl.resign();

      st = container.read(userStatsProvider);
      expect(st.savedGames, isNotEmpty);
      expect(st.streakScore, 0);
      expect(st.trainedDates, isEmpty);
    },
  );

  test('P0.7 ReviewController distinguishes engine failures from invalidPgn & gameKey is JS-safe', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final engine = _FixedEvalEngine(evalsByFen: const {}, throwOnEval: true);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(engine),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(reviewControllerProvider.notifier);
    await ctrl.analyzePgn('1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 1/2-1/2');
    expect(container.read(reviewControllerProvider).errorKey, isNot('invalidPgn'));

    // Verify gameKey produces a stable non-empty key.
    final report = GameReviewReport(
      initialFen: Chess.initial.fen,
      initialEval: const EngineEvaluation(centipawns: 20, depth: 4),
      whiteName: 'W',
      blackName: 'B',
      result: '1/2-1/2',
      moves: const [],
      whiteAccuracy: 90,
      blackAccuracy: 90,
    );
    final k = PostGameService.gameKey(report);
    expect(k, startsWith('g'));
    expect(k.length, greaterThan(4));
    expect(PostGameService.gameKey(report), equals(k));
  });

  testWidgets(
    'P0.8 SocialScreen shows clear offline retry state when server is unreachable',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        _wrapApp(
          home: const SocialScreen(initialTab: 1),
          locale: const Locale('ar'),
          prefs: prefs,
          extraOverrides: [
            socialControllerProvider.overrideWith(_OfflineSocialController.new),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('تعذّر الاتصال'), findsOneWidget);
      expect(find.textContaining('تعذّر تحميل المتصدرين'), findsOneWidget);
      expect(find.text('لا توجد نتائج مصنفة بعد.'), findsNothing);
    },
  );
}
