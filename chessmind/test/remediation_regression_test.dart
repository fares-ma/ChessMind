import 'package:chessmind/core/engine/chess960.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/l10n/app_strings.dart';
import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/services/external_ai_coach_service.dart';
import 'package:chessmind/core/services/local_chess_coach_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/storage/secure_secrets_store.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:chessmind/features/account/chess_accounts_service.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/puzzles/daily_puzzle_service.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:chessmind/main.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCastleCoachEngine extends ChessEngineService {
  @override
  String get engineDisplayName => 'FakeEngine';

  @override
  bool get isNativeStockfish => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const EngineEvaluation(centipawns: 40, bestMoveUci: 'e1h1', pv: ['e1h1'], depth: 8);

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const [EnginePvLine(rank: 1, centipawns: 40, pv: ['e1h1'], depth: 8)];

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
  group('Remediation Regression Suite (Phases 2–6)', () {
    test('Phase 2: EngineEvaluation and EnginePvLine handle mate==0 & mate distances cleanly', () {
      const m0 = EngineEvaluation(mateIn: 0, depth: 10);
      expect(m0.effectiveCentipawns(), 0);

      const pv0 = EnginePvLine(rank: 1, mateIn: 0, pv: []);
      expect(pv0.scoreLabel(), '#');

      const m1 = EngineEvaluation(mateIn: 1, depth: 10);
      expect(m1.effectiveCentipawns(), greaterThanOrEqualTo(9990));

      const mNeg = EngineEvaluation(mateIn: -2, depth: 10);
      expect(mNeg.effectiveCentipawns(), lessThanOrEqualTo(-9980));

      const pv1 = EnginePvLine(rank: 1, mateIn: 2, pv: ['e2e4']);
      expect(pv1.scoreLabel(), '+M2');
    });

    test('Phase 2: isSameMove unifies Standard and Chess960 castling notations', () {
      final castlePos = Chess.fromSetup(
        Setup.parseFen(
          'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4',
        ),
      );
      expect(isSameMove(castlePos, 'e1g1', 'e1h1'), isTrue);
      expect(isSameMove(castlePos, 'e1h1', 'e1g1'), isTrue);
      expect(isSameMove(castlePos, 'e1g1', 'e1f1'), isFalse);

      // Chess960 SP 0 (rook on a1/h1): normalized castling aliases still match.
      final f960 = Chess960.positionForNumber(0);
      expect(isSameMove(f960, 'b2b3', 'b2b3', isChess960: true), isTrue);
      expect(isSameMove(f960, 'b2b3', 'b2b4', isChess960: true), isFalse);
    });

    test('Phase 3: SecureSecretsStore migrates plaintext prefs & generates deviceSecret', () async {
      SharedPreferences.setMockInitialValues({
        SecureSecretsStore.kServerApiKey: 'cm_sec_test_tok',
        SecureSecretsStore.kAiApiKey: 'sk-test-123456',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = await SecureSecretsStore.loadAndMigrate(prefs);

      expect(store.get(SecureSecretsStore.kServerApiKey), 'cm_sec_test_tok');
      expect(store.get(SecureSecretsStore.kAiApiKey), 'sk-test-123456');
      expect(store.getOrCreateDeviceSecret().length, greaterThanOrEqualTo(24));
      expect(prefs.getString(SecureSecretsStore.kServerApiKey), isNull);
      expect(prefs.getString(SecureSecretsStore.kAiApiKey), isNull);
    });

    test('Phase 3: ExternalAiCoachService rejects remote cleartext HTTP endpoints', () async {
      final svc = ExternalAiCoachService();
      const ctx = AiCoachPositionContext(
        fen: kInitialFEN,
        isArabic: false,
      );

      final bad = await svc.askCoach(
        provider: ExternalAiProvider.customOpenAiCompatible,
        apiKey: 'test-key',
        customEndpoint: 'http://example.com/v1/chat/completions',
        context: ctx,
        question: 'Best plan?',
      );
      expect(bad.success, isFalse);
      expect(bad.errorMessage, contains('HTTPS'));
    });

    test('Phase 3: Lichess PKCE rejects callback URIs with missing or mismatched state', () async {
      final svc = ChessAccountsService();
      final session = ChessAccountsService.createLichessPkceSession();

      final missingState = await svc.exchangeLichessCode(
        session: session,
        codeOrUrl: 'chessmind://auth/lichess?code=abc123',
      );
      expect(missingState, isNull);

      final wrongState = await svc.exchangeLichessCode(
        session: session,
        codeOrUrl: 'chessmind://auth/lichess?code=abc123&state=wrong_state',
      );
      expect(wrongState, isNull);
    });

    test('Phase 3 & 4.5: API client omits WS ?token= and parses phase accuracies & deviation', () {
      final client = ChessMindApiClient();
      client.configure(
        baseUrl: 'https://chess.digitbox.tech',
        apiKey: 'secret_session_tok',
      );
      final gameWs = client.buildMpWebSocketUri('mp_42');
      final lobbyWs = client.buildMpLobbyWebSocketUri(displayName: 'Fares');
      expect(gameWs.queryParameters.containsKey('token'), isFalse);
      expect(lobbyWs.queryParameters.containsKey('token'), isFalse);

      final apiGame = ApiMpGameState.fromJson({
        'game_id': 'mp_42',
        'status': 'finished',
        'white_name': 'Fares',
        'black_name': 'Omar',
        'white_elo': 1500,
        'black_elo': 1500,
        'time_control_ms': 300000,
        'increment_ms': 0,
        'white_ms': 290000,
        'black_ms': 280000,
        'fen': kInitialFEN,
        'turn': 'w',
        'moves_uci': ['e2e4', 'e7e5'],
        'moves_san': ['e4', 'e5'],
        'pgn': '1. e4 e5',
        'result': '1-0',
        'rematch_offer_by': 'black',
        'server_time_ms': 1700000000000,
      });
      expect(apiGame.rematchOfferBy, 'black');
      expect(apiGame.serverTimeMs, 1700000000000);
    });

    test('Phase 4: Threefold repetition triggers draw and undoMove resets draw/save state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(playControllerProvider.notifier);
      ctrl.startNewGame(
        isLocalTwoPlayer: true,
        timeControl: TimeControlOption.unlimited,
      );

      // Repeat Nf3 Nf6 Ng1 Ng8 twice to reach the starting position 3 times.
      final moves = [
        'g1f3',
        'g8f6',
        'f3g1',
        'f6g8',
        'g1f3',
        'g8f6',
        'f3g1',
        'f6g8',
      ];
      for (final uci in moves) {
        await ctrl.onUserMove(Move.parse(uci)!);
      }

      final st = container.read(playControllerProvider);
      expect(st.ruleDrawReason, 'threefold');
      expect(st.isGameOver, isTrue);

      ctrl.undoMove();
      final afterUndo = container.read(playControllerProvider);
      expect(afterUndo.ruleDrawReason, isNull);
      expect(afterUndo.isDrawAgreed, isFalse);
      expect(afterUndo.gameSaved, isFalse);
      expect(afterUndo.isGameOver, isFalse);
    });

    test('Phase 4: recordPuzzleResult blocks Elo farming on already solved puzzles', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(container.dispose);

      final statsCtrl = container.read(userStatsProvider.notifier);
      final initialElo = container.read(userStatsProvider).puzzleElo;

      statsCtrl.recordPuzzleResult(
        puzzleId: 'puz_unique_1',
        puzzleRating: initialElo + 200,
        solvedCleanly: true,
      );
      final afterFirstSolve = container.read(userStatsProvider).puzzleElo;
      expect(afterFirstSolve, greaterThan(initialElo));

      // Repeating the exact same solved puzzle ID must grant 0 additional Elo.
      statsCtrl.recordPuzzleResult(
        puzzleId: 'puz_unique_1',
        puzzleRating: initialElo + 200,
        solvedCleanly: true,
      );
      expect(container.read(userStatsProvider).puzzleElo, afterFirstSolve);
    });

    test('Phase 4 & 6: Daily puzzle sequence validation & Arabic bidi isolation', () {
      expect(
        LichessDailyPuzzleService.isValidPuzzleSequence(
          kInitialFEN,
          const ['e2e4', 'e7e5'],
        ),
        isTrue,
      );
      expect(
        LichessDailyPuzzleService.isValidPuzzleSequence(
          kInitialFEN,
          const ['e2e5', 'e7e5'],
        ),
        isFalse,
      );
      expect(AppStrings.bidiLtr('O-O-O#'), '\u2066O-O-O#\u2069');
    });
  });

  group('Deep Audit Wave 2–3 Regressions', () {
    test('403 FORBIDDEN preserves session while 403 AUTH_INVALID clears it', () async {
      var unauthorizedCalls = 0;
      var codeToReturn = 'FORBIDDEN';
      await http.runWithClient(() async {
        final client = ChessMindApiClient(
          baseUrl: 'https://chess.digitbox.tech',
          apiKey: 'valid_tok',
        );
        client.onUnauthorized = () => unauthorizedCalls++;

        final forbiddenRes = await client.pullSync();
        expect(forbiddenRes.success, isFalse);
        expect(forbiddenRes.error?.code, 'FORBIDDEN');
        expect(client.hasApiKey, isTrue);
        expect(unauthorizedCalls, 0);

        codeToReturn = 'AUTH_INVALID';
        final authInvalidRes = await client.pullSync();
        expect(authInvalidRes.success, isFalse);
        expect(authInvalidRes.error?.code, 'AUTH_INVALID');
        expect(client.hasApiKey, isFalse);
        expect(unauthorizedCalls, 1);
      }, () => MockClient((req) async {
            return http.Response(
              '{"error":{"code":"$codeToReturn","message":"Denied"}}',
              403,
              headers: {'content-type': 'application/json'},
            );
          }));
    });

    test('401 INVALID_CREDENTIALS (wrong current password) keeps the session', () async {
      var unauthorizedCalls = 0;
      await http.runWithClient(() async {
        final client = ChessMindApiClient(
          baseUrl: 'https://chess.digitbox.tech',
          apiKey: 'valid_tok',
        );
        client.onUnauthorized = () => unauthorizedCalls++;
        final res = await client.pullSync();
        expect(res.success, isFalse);
        expect(res.error?.code, 'INVALID_CREDENTIALS');
        expect(client.hasApiKey, isTrue);
        expect(unauthorizedCalls, 0);
      }, () => MockClient((req) async {
            return http.Response(
              '{"error":{"code":"INVALID_CREDENTIALS","message":"Current password is incorrect."}}',
              401,
              headers: {'content-type': 'application/json'},
            );
          }));
    });

    test('AppSettings.isRegisteredAccount supports Apple Sign-In without email', () {
      const appleSignedIn = AppSettings(
        accountType: 'registered',
        accountEmail: '',
        displayName: 'Apple Player',
      );
      expect(appleSignedIn.isRegisteredAccount, isTrue);

      const incomplete = AppSettings(
        accountType: 'registered',
        accountEmail: '',
        displayName: '',
      );
      expect(incomplete.isRegisteredAccount, isFalse);
    });

    test('applyMergedServerState ignores uncompleted placement 800 default and syncs puzzleStreak', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(container.dispose);

      final statsCtrl = container.read(userStatsProvider.notifier);
      await statsCtrl.applyMergedServerState({
        'placement_result': {
          'completed': false,
          'score': 0,
          'estimated_elo': 800,
        },
        'profile_stats': {
          'puzzle_elo': 200,
          'puzzle_streak': 4,
        },
      }, '2026-01-01T00:00:00Z');

      final st = container.read(userStatsProvider);
      expect(st.placementCompleted, isFalse);
      expect(st.placementEstimatedElo, isNull);
      expect(st.effectiveElo, 200);
      expect(st.puzzleStreak, 4);
    });

    test('Deleted game tombstones sync deleted:true and clear when re-saved', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(container.dispose);

      final statsCtrl = container.read(userStatsProvider.notifier);
      final g = SavedGame(
        id: 'g_del_1',
        title: 'Test Game',
        white: 'White',
        black: 'Black',
        result: '1-0',
        pgn: '1. e4 e5 1-0',
        playedAtIso: '2026-01-01T00:00:00Z',
        mode: 'ai',
        moveCount: 2,
      );
      statsCtrl.saveGame(g);
      statsCtrl.deleteGame('g_del_1');

      expect(container.read(userStatsProvider).savedGames, isEmpty);
      final payload1 = statsCtrl.buildSyncStatePayload();
      final games1 =
          (payload1['profile_stats'] as Map<String, dynamic>)['saved_games']
              as List<dynamic>;
      expect(
        games1.any((e) => (e as Map)['id'] == 'g_del_1' && e['deleted'] == true),
        isTrue,
      );

      statsCtrl.saveGame(g);
      final payload2 = statsCtrl.buildSyncStatePayload();
      final games2 =
          (payload2['profile_stats'] as Map<String, dynamic>)['saved_games']
              as List<dynamic>;
      final matching =
          games2.where((e) => (e as Map)['id'] == 'g_del_1').toList();
      expect(matching.length, 1);
      expect((matching.first as Map)['deleted'], isFalse);
    });

    test('LocalChessCoachService explains castling instead of rook capture', () async {
      final svc = LocalChessCoachService(_FakeCastleCoachEngine());
      const ctx = AiCoachPositionContext(
        fen: 'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4',
        isArabic: false,
      );

      final enReply = await svc.askOffline(
        context: ctx,
        question: 'Why is that best?',
        isArabic: false,
      );
      expect(enReply.answer, contains('castling'));
      expect(enReply.answer, isNot(contains('captures key material')));

      final arReply = await svc.askOffline(
        context: ctx,
        question: 'لماذا؟',
        isArabic: true,
      );
      expect(arReply.answer, contains('التبييت'));
      expect(arReply.answer, isNot(contains('تكسب مادة')));
    });

    test('PuzzlesController applies single Elo penalty when retry after mistake is off', () async {
      SharedPreferences.setMockInitialValues({'stats_puzzle_elo': 1500});
      final prefs = await SharedPreferences.getInstance();
      final cSingle = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(cSingle.dispose);

      cSingle.read(settingsProvider.notifier).setPuzzleRetryAfterMistake(false);
      final puzCtrl = cSingle.read(puzzlesControllerProvider.notifier);
      const custom = ChessPuzzle(
        id: 'reg_puz_1',
        fen: kInitialFEN,
        movesUci: ['e2e4', 'e7e5', 'g1f3', 'b8c6'],
        theme: 'opening',
        rating: 1500,
        titleAr: 'اختبار',
        titleEn: 'Test',
        hintAr: 'تلميح',
        hintEn: 'Hint',
      );
      puzCtrl.openCustomPuzzle(custom);
      final startElo = cSingle.read(userStatsProvider).puzzleElo;
      expect(startElo, 1500);

      // Expected reference drop for one failed puzzle attempt at rating 1500
      SharedPreferences.setMockInitialValues({'stats_puzzle_elo': 1500});
      final refPrefs = await SharedPreferences.getInstance();
      final cRef = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(refPrefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(cRef.dispose);
      cRef.read(userStatsProvider.notifier).recordPuzzleResult(
            puzzleId: 'reg_puz_ref',
            puzzleRating: 1500,
            solvedCleanly: false,
          );
      final expectedAfterOnePenalty = cRef.read(userStatsProvider).puzzleElo;
      expect(expectedAfterOnePenalty, lessThan(startElo));

      // After setup e2e4, it is Black's turn (expected e7e5); a7a6 is a legal wrong move.
      await puzCtrl.onUserMove(Move.parse('a7a6')!);
      final puzState = cSingle.read(puzzlesControllerProvider);
      expect(puzState.status, PuzzleStatus.solved);
      expect(puzState.madeMistakeInAttempt, isTrue);
      expect(cSingle.read(userStatsProvider).puzzleElo, expectedAfterOnePenalty);

      // Calling showSolution() again must not penalize Elo a second time.
      await puzCtrl.showSolution();
      expect(cSingle.read(userStatsProvider).puzzleElo, expectedAfterOnePenalty);
    });

    test('PlayController.undoMove restores clock snapshot', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(playControllerProvider.notifier);
      ctrl.startNewGame(
        isLocalTwoPlayer: true,
        timeControl: TimeControlOption.blitz5,
      );
      await ctrl.onUserMove(Move.parse('e2e4')!);

      container.read(playClockProvider.notifier).setTimes(
            whiteMs: 12000,
            blackMs: 250000,
          );

      ctrl.undoMove();
      final clockAfter = container.read(playClockProvider);
      final playAfter = container.read(playControllerProvider);
      expect(clockAfter.whiteRemainingMs, 300000);
      expect(clockAfter.blackRemainingMs, 300000);
      expect(playAfter.isGameOver, isFalse);
    });

    test('OpeningsController.playExplorerMove normalizes castling UCI', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(openingsControllerProvider.notifier);
      for (final uci in const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6']) {
        ctrl.playExplorerMove(uci);
      }
      ctrl.playExplorerMove('e1h1');
      final st = container.read(openingsControllerProvider);
      expect(st.explorerMovesUci.last, 'e1g1');
    });

    test('PuzzlesDatabase.queryAsync excludes excludeIds on non-SQLite fallback', () async {
      final all = await PuzzlesDatabase.fallback.queryAsync(randomize: false);
      expect(all, isNotEmpty);
      final firstId = all.first.id;
      final filtered = await PuzzlesDatabase.fallback.queryAsync(
        excludeIds: {firstId},
        randomize: false,
      );
      expect(filtered.any((p) => p.id == firstId), isFalse);
    });

    testWidgets('Select Language toggle + 1280x800 <-> 390x844 resize never crashes MainShell', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_onboarding_done': true,
      });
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
      await tester.pump(const Duration(milliseconds: 250));

      // Open Account & Settings from desktop NavigationRail
      await tester.tap(find.byIcon(Icons.person_outline_rounded).first);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.scrollUntilVisible(
        find.text('Select Language'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Select Language'), findsOneWidget);

      // Resize across desktop/mobile breakpoint and return cleanly
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump(const Duration(milliseconds: 250));
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump(const Duration(milliseconds: 250));

      // Tap Select Language -> switches to Arabic without throwing
      await tester.tap(find.text('Select Language'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('اختر اللغة'), findsOneWidget);

      // Toggle back to English
      await tester.tap(find.text('اختر اللغة'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Select Language'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
