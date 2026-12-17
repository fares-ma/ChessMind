import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/services/syzygy_tablebase_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:chessmind/main.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSound extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}

  @override
  Future<void> preloadCoreSfx() async {}
}

class _SpyNativeEngine extends LocalDartEngineService {
  final Map<String, int> evalCallsByFen = {};
  int chooseBotCalls = 0;

  @override
  bool get isNativeStockfish => true;

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    evalCallsByFen[fen] = (evalCallsByFen[fen] ?? 0) + 1;
    // Choose a deterministic legal reply for black on the test position.
    final setup = Setup.parseFen(fen);
    final pos = Chess.fromSetup(setup);
    String? firstLegalUci;
    for (final e in makeLegalMoves(pos).entries) {
      if (e.value.isNotEmpty) {
        firstLegalUci = NormalMove(from: e.key, to: e.value.first).uci;
        break;
      }
    }
    return EngineEvaluation(
      centipawns: 520,
      bestMoveUci: firstLegalUci,
      pv: firstLegalUci != null ? [firstLegalUci] : const [],
      depth: depth,
    );
  }

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async {
    chooseBotCalls++;
    return super.chooseBotMove(fen, bot, isChess960: isChess960);
  }
}

class _StubSyzygyService extends SyzygyTablebaseService {
  _StubSyzygyService(this._responses) : super(ChessMindApiClient(baseUrl: ''));

  final Map<String, ApiSyzygyProbeResponse> _responses;
  final Map<String, int> probeCallsByFen = {};

  @override
  Future<ApiSyzygyProbeResponse?> probe(String fen) async {
    final clean = fen.trim();
    probeCallsByFen[clean] = (probeCallsByFen[clean] ?? 0) + 1;
    return _responses[clean];
  }
}

PersonalMistakeCard _sampleCard(int index) {
  const iso = '2026-12-17T08:00:00Z';
  const moves = ['a2a3', 'b2b3', 'c2c3', 'd2d3', 'e2e4', 'f2f4'];
  final pos = Chess.initial.playUnchecked(Move.parse(moves[index % moves.length])!);
  return PersonalMistakeCard(
    id: 'card_$index',
    sourceTitle: 'Batch Test $index',
    fen: pos.fen,
    bestMoveUci: 'e7e5',
    playedUci: 'g8h6',
    playedSan: 'Nh6',
    bestSan: 'e5',
    explanationAr: 'خطأ في النقل $index',
    explanationEn: 'Mistake $index',
    centipawnLoss: 180,
    addedAtIso: iso,
    updatedAtIso: iso,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 1 — Performance & Responsiveness', () {
    test('upsertMistakeCardsBatch flushes multiple cards in one notification', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      var emissions = 0;
      container.listen<UserStats>(userStatsProvider, (_, _) => emissions++);

      final notifier = container.read(userStatsProvider.notifier);

      // Empty iterable must be a complete no-op.
      notifier.upsertMistakeCardsBatch(const []);
      expect(emissions, 0);
      expect(prefs.getString('stats_mistake_cards'), isNull);

      // 6 cards -> 1 provider notification + 1 persisted payload with all 6 keys.
      final batch = List.generate(6, _sampleCard);
      notifier.upsertMistakeCardsBatch(batch);

      expect(emissions, 1);
      final stats = container.read(userStatsProvider);
      expect(stats.mistakeCards.length, 6);
      expect(stats.pendingSyncDirty, isTrue);
      final persistedRaw = prefs.getString('stats_mistake_cards');
      expect(persistedRaw, isNotNull);
      for (final card in batch) {
        expect(stats.mistakeCards.containsKey(card.canonicalKey), isTrue);
      }
    });

    testWidgets(
      'ChessMindApp starts cleanly without pending timers and ignores unrelated settings',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSound()),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const ChessMindApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);

        final beforeUnrelated =
            tester.element(find.byType(MaterialApp)).widget as MaterialApp;

        // Changing unrelated settings must not rebuild MaterialApp.
        container.read(settingsProvider.notifier).setSoundEnabled(false);
        container.read(settingsProvider.notifier).setLichessUsername('test_user');
        await tester.pump();
        final afterUnrelated =
            tester.element(find.byType(MaterialApp)).widget as MaterialApp;
        expect(identical(beforeUnrelated, afterUnrelated), isTrue);

        // Changing locale MUST rebuild MaterialApp with the new locale.
        container.read(settingsProvider.notifier).setLocale(const Locale('en'));
        await tester.pump();
        final afterLocale =
            tester.element(find.byType(MaterialApp)).widget as MaterialApp;
        expect(identical(beforeUnrelated, afterLocale), isFalse);
        expect(afterLocale.locale, const Locale('en'));
      },
    );

    testWidgets(
      'TrainHomeScreen narrow selectors ignore unrelated settings toggles',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSound()),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(isArabic: false),
              home: const TrainHomeScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);

        final scaffoldFinder = find.descendant(
          of: find.byType(TrainHomeScreen),
          matching: find.byType(Scaffold),
        );
        final beforeScaffold = tester.widget<Scaffold>(scaffoldFinder);

        container.read(settingsProvider.notifier).setSoundEnabled(false);
        container
            .read(settingsProvider.notifier)
            .setBoardTheme(BoardThemeOption.green);
        await tester.pump();

        final afterScaffold = tester.widget<Scaffold>(scaffoldFinder);
        expect(identical(beforeScaffold, afterScaffold), isTrue);
      },
    );

    testWidgets(
      'EndgamePlayScreen Syzygy clean move skips redundant Stockfish double-eval and chooseBotMove',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
        final prefs = await SharedPreferences.getInstance();

        // 3-piece K+Q vs K position where b1b7 leaves Syzygy 'loss' for black.
        const drill = EndgameDrill(
          id: 'perf_syzygy_fast',
          category: 'basicMates',
          fen: '7k/8/5K2/8/8/8/8/1Q6 w - - 0 1',
          playerSide: Side.white,
          goal: EndgameGoal.win,
          difficulty: 1,
          titleAr: 'اختبار سريع',
          titleEn: 'Fast Syzygy Drill',
          goalAr: 'اكسب',
          goalEn: 'Win',
          tipAr: 'حافظ على الفوز',
          tipEn: 'Keep winning.',
        );
        final prevPos = Chess.fromSetup(Setup.parseFen(drill.fen));
        const userMove = NormalMove(from: Square.b1, to: Square.b7);
        final nextPos = prevPos.playUnchecked(userMove);

        final syzygy = _StubSyzygyService({
          prevPos.fen: ApiSyzygyProbeResponse(
            fen: prevPos.fen,
            category: 'win',
            bestMoveUci: 'b1b7',
            moves: const [],
            cached: true,
          ),
          nextPos.fen: ApiSyzygyProbeResponse(
            fen: nextPos.fen,
            category: 'loss',
            bestMoveUci: 'h8g8',
            moves: const [],
            cached: false,
          ),
        });
        final engine = _SpyNativeEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              soundServiceProvider.overrideWithValue(_NoopSound()),
              syzygyTablebaseProvider.overrideWithValue(syzygy),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(isArabic: false),
              home: const EndgamePlayScreen(
                drill: drill,
                allDrills: [drill],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pre-move probe cached prevFen once; pre-move eval warmed prevFen once.
        expect(syzygy.probeCallsByFen[prevPos.fen], 1);
        final prevEvalCallsBeforeMove = engine.evalCallsByFen[prevPos.fen] ?? 0;

        // Play b1b7 via the chessboard callback.
        final board = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper));
        board.onMove!.call(userMove);
        await tester.pumpAndSettle();

        // prevFen Syzygy probe reused cached status (still 1); nextFen probed once.
        expect(syzygy.probeCallsByFen[prevPos.fen], 1);
        expect(syzygy.probeCallsByFen[nextPos.fen], 1);
        // Stockfish double-eval skipped for Syzygy-clean move & chooseBotMove skipped!
        expect(engine.evalCallsByFen[prevPos.fen] ?? 0, prevEvalCallsBeforeMove);
        expect(engine.evalCallsByFen[nextPos.fen] ?? 0, 0);
        expect(engine.chooseBotCalls, 0);
      },
    );

    testWidgets(
      'EndgamePlayScreen reuses pre-warmed eval on >7 piece positions and uses precomputed reply',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
        final prefs = await SharedPreferences.getInstance();

        // 9 pieces (> 7, so Syzygy is bypassed -> Stockfish pre-warm path runs).
        const drill = EndgameDrill(
          id: 'perf_stockfish_warm',
          category: 'pawnEndgames',
          fen: '4k3/ppp5/8/8/8/8/PPP5/4K2R w K - 0 1',
          playerSide: Side.white,
          goal: EndgameGoal.win,
          difficulty: 2,
          titleAr: 'نهاية دافئة',
          titleEn: 'Warm Cache Drill',
          goalAr: 'اكسب',
          goalEn: 'Win',
          tipAr: 'نشّط الرخ',
          tipEn: 'Activate the rook.',
        );
        final prevPos = Chess.fromSetup(Setup.parseFen(drill.fen));
        const userMove = NormalMove(from: Square.h1, to: Square.h2);
        final nextPos = prevPos.playUnchecked(userMove);
        final engine = _SpyNativeEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              soundServiceProvider.overrideWithValue(_NoopSound()),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(isArabic: false),
              home: const EndgamePlayScreen(
                drill: drill,
                allDrills: [drill],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pre-move eval warmed prevPos exactly once while waiting for user.
        expect(engine.evalCallsByFen[prevPos.fen], 1);

        final board = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper));
        board.onMove!.call(userMove);
        await tester.pumpAndSettle();

        // Moving reused _cachedEval for prevPos (no second eval!) and evaluated
        // nextPos once, then played evAfter.bestMoveUci without calling chooseBotMove.
        expect(engine.evalCallsByFen[prevPos.fen], 1);
        expect(engine.evalCallsByFen[nextPos.fen], 1);
        expect(engine.chooseBotCalls, 0);
      },
    );
  });
}
