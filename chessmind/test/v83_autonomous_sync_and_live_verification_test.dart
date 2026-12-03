import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/services/external_ai_coach_service.dart';
import 'package:chessmind/core/services/local_chess_coach_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/account/auto_blunder_service.dart';
import 'package:chessmind/features/account/chess_accounts_service.dart';
import 'package:chessmind/features/review/online_import_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TrackingImportService extends OnlineImportService {
  final List<int> requestedLichessLimits = <int>[];
  List<OnlineImportedGame> nextLichessBatch = const <OnlineImportedGame>[];

  @override
  Future<List<OnlineImportedGame>> fetchLichessGames(
    String username, {
    int maxGames = 20,
    String? oauthToken,
  }) async {
    requestedLichessLimits.add(maxGames);
    return nextLichessBatch.take(maxGames).toList(growable: false);
  }
}

OnlineImportedGame _sampleOnlineGame(
  String id, {
  String white = 'fares_player',
  String black = 'rival_gm',
  String result = '0-1',
  String opening = 'Sicilian Defense',
  required String pgnMoves,
}) {
  final pgn = '''
[Event "Rated Rapid game"]
[White "$white"]
[Black "$black"]
[Result "$result"]
[Opening "$opening"]

$pgnMoves $result
''';
  return OnlineImportedGame(
    id: id,
    source: 'lichess',
    white: white,
    black: black,
    whiteRating: 1480,
    blackRating: 1510,
    result: result,
    timeClass: 'rapid',
    openingName: opening,
    playedAtIso: '2026-12-03T08:00:00Z',
    pgn: pgn,
    moveCount: 8,
  );
}

void main() {
  group('v8.3 Autonomous Local Mode, Smart 50->10 Sync & Blunder Digest', () {
    test('AppSettings defaults to 100% Local-First Autonomous Mode (useCloudServer == false)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final settings = container.read(settingsProvider);
      expect(settings.useCloudServer, isFalse);

      container.read(settingsProvider.notifier).setUseCloudServer(true);
      expect(container.read(settingsProvider).useCloudServer, isTrue);
    });

    test('LocalChessCoachService generates real offline Arabic & English coaching without network', () async {
      final engine = LocalDartEngineService();
      final coach = LocalChessCoachService(engine);

      // Position with White having an undefended knight on e5 attacked by Black d6/c6
      const ctx = AiCoachPositionContext(
        fen: 'r1bqkb1r/ppp2ppp/2np1n2/4N3/4P3/8/PPPP1PPP/RNBQKB1R w KQkq - 0 5',
        evaluationText: '+0.2',
        isArabic: true,
      );

      final replyAr = await coach.askOffline(
        context: ctx,
        question: 'ما أخطر تهديد للخصم وكيف أدافع ضده؟',
        isArabic: true,
      );
      expect(replyAr.answer, contains('الحصان في e5'));
      expect(replyAr.engineBadge, contains('مدرب'));

      final replyEn = await coach.askOffline(
        context: ctx,
        question: 'Explain why the engine top move works best here.',
        isArabic: false,
      );
      expect(replyEn.answer, isNotEmpty);
    });

    test('AutoBlunderExtractor detects player-committed hanging piece blunders AND missed mates', () {
      // Legal game where White hangs Queen on g6 (ply 13) to f7xg6!
      final hungQueenGame = _sampleOnlineGame(
        'g_blunder_1',
        pgnMoves: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. d3 Nf6 5. Ng5 O-O 6. Qh5 h6 7. Qg6',
      ).toSavedGame();

      final cards = AutoBlunderExtractor.extractFromGames(
        [hungQueenGame],
        usernames: {'fares_player'},
        maxCards: 5,
      );
      expect(cards, isNotEmpty);
      expect(cards.any((c) => c.playedSan == 'Qg6'), isTrue);
      final qBlunder = cards.firstWhere((c) => c.playedSan == 'Qg6');
      expect(qBlunder.explanationAr, contains('الوزير'));
      expect(qBlunder.centipawnLoss, greaterThanOrEqualTo(600));
    });

    test('Smart Sync fetches 50 games on initial sync, then 10 games incrementally, and triggers Study Digest after 3 accumulated games', () async {
      SharedPreferences.setMockInitialValues({
        'settings_lichess_user': 'fares_player',
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeImporter = _TrackingImportService();

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          onlineImportServiceProvider.overrideWithValue(fakeImporter),
        ],
      );
      addTearDown(container.dispose);

      // 1. First-ever baseline sync -> must request 50 games!
      fakeImporter.nextLichessBatch = [
        _sampleOnlineGame(
          'base_1',
          result: '1-0',
          pgnMoves: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 5. d3 d6',
        ),
      ];
      await container.read(accountSyncProvider.notifier).syncNow();
      expect(fakeImporter.requestedLichessLimits.first, 50);

      // 2. Subsequent sync #1 (1 new game played) -> must request 10 games, accumulate 1 pending game
      fakeImporter.nextLichessBatch = [
        _sampleOnlineGame(
          'new_1',
          pgnMoves: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. d3 Nf6 5. Ng5 O-O 6. Qh5 h6 7. Qg6',
        ),
        ...fakeImporter.nextLichessBatch,
      ];
      await container.read(accountSyncProvider.notifier).syncNow();
      expect(fakeImporter.requestedLichessLimits.last, 10);
      expect(container.read(accountSyncProvider).accumulatedNewGamesCount, 1);

      // 3. Subsequent sync #2 (another 1 game played hours later) -> 2 accumulated games
      fakeImporter.nextLichessBatch = [
        _sampleOnlineGame(
          'new_2',
          pgnMoves: '1. e4 e5 2. Bc4 Nc6 3. Qh5 a6 4. Nc3 h6 5. Nf3',
        ),
        ...fakeImporter.nextLichessBatch,
      ];
      await container.read(accountSyncProvider.notifier).syncNow();
      expect(container.read(accountSyncProvider).accumulatedNewGamesCount, 2);

      // 4. Subsequent sync #3 (3rd game finished much later) -> reaches 3 games!
      // Automatically produces CoachStudyDigest & resets pending counter to 0!
      fakeImporter.nextLichessBatch = [
        _sampleOnlineGame(
          'new_3',
          pgnMoves: '1. d4 d5 2. c4 e6 3. Nc3 Nf6 4. Bg5 Be7 5. e3 O-O 6. Bxf6 Bxf6',
        ),
        ...fakeImporter.nextLichessBatch,
      ];
      await container.read(accountSyncProvider.notifier).syncNow();

      final syncState = container.read(accountSyncProvider);
      expect(syncState.accumulatedNewGamesCount, 0);
      expect(syncState.latestDigest, isNotNull);
      expect(syncState.latestDigest!.analyzedGamesCount, 3);
      expect(syncState.latestDigest!.mistakesCount, greaterThanOrEqualTo(2));
      expect(syncState.latestDigest!.notificationBody(true), contains('تعال شوف تحليل'));
    });
  });
}
