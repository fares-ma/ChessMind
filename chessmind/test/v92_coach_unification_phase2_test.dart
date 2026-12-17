import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/coach/coach_orchestrator.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/router/app_router.dart';
import 'package:chessmind/core/services/external_ai_coach_service.dart';
import 'package:chessmind/core/services/local_chess_coach_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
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

class _FixedMultiPvEngine extends LocalDartEngineService {
  @override
  bool get isNativeStockfish => true;

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const [
        EnginePvLine(
          rank: 1,
          centipawns: 210,
          pv: ['g1f3', 'b8c6', 'f1b5'],
          depth: 12,
        ),
        EnginePvLine(
          rank: 2,
          centipawns: 140,
          pv: ['d2d4', 'd7d5'],
          depth: 12,
        ),
      ];
}

class _RecordingByokService extends ExternalAiCoachService {
  _RecordingByokService({required this.reply});

  final ExternalAiReply reply;
  AiCoachPositionContext? capturedContext;

  @override
  Future<ExternalAiReply> askCoach({
    required ExternalAiProvider provider,
    required String apiKey,
    String? model,
    String? customEndpoint,
    required AiCoachPositionContext context,
    required String question,
  }) async {
    capturedContext = context;
    return reply;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2 — CoachBoardFactsBuilder', () {
    test('uciToSan converts legal moves and rejects illegal/bad inputs', () {
      expect(CoachBoardFactsBuilder.uciToSan(kInitialFEN, 'e2e4'), 'e4');
      expect(CoachBoardFactsBuilder.uciToSan(kInitialFEN, 'g1f3'), 'Nf3');
      expect(CoachBoardFactsBuilder.uciToSan(kInitialFEN, 'e2e5'), isNull);
      expect(CoachBoardFactsBuilder.uciToSan('not_a_fen', 'e2e4'), isNull);
      expect(CoachBoardFactsBuilder.uciToSan(kInitialFEN, null), isNull);
    });

    test('pvToSanList formats numbered SAN and stops at first illegal move', () {
      final res = CoachBoardFactsBuilder.pvToSanList(
        kInitialFEN,
        const ['e2e4', 'c7c5', 'g1f3', 'e1e8', 'd2d4'],
      );
      expect(res, ['1. e4', 'c5', '2. Nf3']);
    });

    test('hangingPieces detects undefended attacked piece and describe reports check & facts', () {
      // White king e1 in check from Rook e8, White knight b5 attacked by a6 pawn & undefended.
      const fen = '4r2k/8/p7/1N6/8/8/8/4K3 w - - 0 1';
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      final hanging = CoachBoardFactsBuilder.hangingPieces(pos, Side.white);
      expect(
        hanging.any((h) => h.role == Role.knight && h.square == Square.b5),
        isTrue,
      );

      final desc = CoachBoardFactsBuilder.describe(
        fen,
        bestMoveUci: 'e1f2',
        playedSan: 'Nb5',
        refutationMoves: const ['4... Re8+'],
      );
      expect(desc, contains('Side to move: White'));
      expect(desc, contains('White king is in check'));
      expect(desc, contains('knight on b5'));
      expect(desc, contains('Verified best move facts: Kf2'));
      expect(desc, contains('Played move: Nb5 | Refutation line: 4... Re8+'));
    });
  });

  group('Phase 2 — LocalChessCoachService Refutation & Register Consistency', () {
    const sampleFen =
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 2 3';
    final service = LocalChessCoachService(_FixedMultiPvEngine());

    test('Egyptian Arabic cites playedSan, refutationMoves & bestSan consistently', () async {
      final reply = await service.askOffline(
        context: const AiCoachPositionContext(
          fen: sampleFen,
          playedSan: 'Qh5',
          bestMoveSan: 'Nf3',
          refutationMoves: ['3... g6', '4. Qf3', 'Nf6'],
          isArabic: true,
        ),
        question: 'ليه نقلتي غلط؟',
        isArabic: true,
        isEgyptian: true,
      );

      expect(reply.answer, contains('Qh5'));
      expect(reply.answer, contains('3... g6'));
      expect(reply.answer, contains('Nf3'));
      expect(reply.answer, contains('عشان'));
      expect(reply.answer, isNot(contains('التكملة الرئيسية المتوقعة')));
    });

    test('Fusha Arabic cites playedSan, refutationMoves & bestSan cleanly', () async {
      final reply = await service.askOffline(
        context: const AiCoachPositionContext(
          fen: sampleFen,
          playedSan: 'Qh5',
          bestMoveSan: 'Nf3',
          refutationMoves: ['3... g6', '4. Qf3'],
          isArabic: true,
        ),
        question: 'لماذا هذه النقلة خاطئة؟',
        isArabic: true,
        isEgyptian: false,
      );

      expect(reply.answer, contains('Qh5'));
      expect(reply.answer, contains('3... g6'));
      expect(reply.answer, contains('Nf3'));
      expect(reply.answer, contains('لأنها'));
    });

    test('English addresses playedSan + refutationMoves directly', () async {
      final reply = await service.askOffline(
        context: const AiCoachPositionContext(
          fen: sampleFen,
          playedSan: 'Qh5',
          bestMoveSan: 'Nf3',
          refutationMoves: ['3... g6', '4. Qf3'],
          isArabic: false,
        ),
        question: 'Why was my move wrong?',
        isArabic: false,
        isEgyptian: false,
      );

      expect(reply.answer, contains('Qh5'));
      expect(reply.answer, contains('3... g6'));
      expect(reply.answer, contains('Nf3'));
    });
  });

  group('Phase 2 — ChessCoachOrchestrator & Router Cleanup', () {
    test('orchestrator auto-computes boardFacts and falls back gracefully on BYOK error', () async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_ai_provider': 'openai',
      });
      final prefs = await SharedPreferences.getInstance();
      final byok = _RecordingByokService(
        reply: const ExternalAiReply(
          success: false,
          text: '',
          errorMessage: 'API key rejected',
        ),
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(_FixedMultiPvEngine()),
          externalAiCoachProvider.overrideWithValue(byok),
        ],
      );
      addTearDown(container.dispose);

      // Enable BYOK API key through SettingsNotifier so hasPersonalByok == true.
      container.read(settingsProvider.notifier).setExternalAiConfig(
            provider: ExternalAiProvider.openai,
            apiKey: 'sk-test-1234',
          );

      final updates = await container
          .read(chessCoachOrchestratorProvider)
          .ask(
            context: const AiCoachPositionContext(
              fen: kInitialFEN,
              playedSan: 'a3',
              refutationMoves: ['1... d5'],
              isArabic: false,
            ),
            question: 'Why was my move wrong?',
          )
          .toList();

      expect(byok.capturedContext, isNotNull);
      expect(byok.capturedContext!.boardFacts, contains('Side to move: White'));
      expect(byok.capturedContext!.boardFacts, contains('Played move: a3'));

      expect(updates.any((u) => u.byokWarning == 'API key rejected'), isTrue);
      final finalUpdate = updates.last;
      expect(finalUpdate.answer, isNotNull);
      expect(finalUpdate.answer!, contains('a3'));
      expect(finalUpdate.answer!, contains('1... d5'));
      expect(finalUpdate.providerTag, contains('Stockfish NNUE'));
    });

    testWidgets('/learn route redirects cleanly to TrainHomeScreen', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_onboarding_done': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSound()),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            locale: const Locale('en'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.light(isArabic: false),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      router.go('/learn');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(tester.takeException(), isNull);
      expect(router.routeInformationProvider.value.uri.path, '/train');
      expect(find.byType(TrainHomeScreen), findsOneWidget);
    });
  });
}
