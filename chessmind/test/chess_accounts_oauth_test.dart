import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/account/auto_blunder_service.dart';
import 'package:chessmind/features/account/chess_accounts_service.dart';
import 'package:chessmind/features/account/player_calibration_service.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Lichess OAuth 2.0 PKCE & Account Helpers', () {
    test('generates valid S256 PKCE session and authorize URI', () {
      final session = ChessAccountsService.createLichessPkceSession(
        redirectUri: 'chessmind://auth/lichess',
      );
      expect(session.codeVerifier.length, greaterThanOrEqualTo(43));
      expect(session.codeChallenge.length, greaterThanOrEqualTo(43));
      expect(session.codeChallenge.contains('='), isFalse);
      expect(session.authorizeUri.host, 'lichess.org');
      expect(session.authorizeUri.path, '/oauth');
      expect(session.authorizeUri.queryParameters['response_type'], 'code');
      expect(
        session.authorizeUri.queryParameters['code_challenge_method'],
        'S256',
      );
      expect(
        session.authorizeUri.queryParameters['code_challenge'],
        session.codeChallenge,
      );
      expect(
        session.authorizeUri.queryParameters['redirect_uri'],
        'chessmind://auth/lichess',
      );
    });

    test('extracts OAuth code from both deep-link URL and raw code string', () {
      expect(
        ChessAccountsService.extractCodeFromInput(
          'chessmind://auth/lichess?code=abc_123&state=xyz',
        ),
        'abc_123',
      );
      expect(
        ChessAccountsService.extractCodeFromInput(
          'https://chess.digitbox.tech/auth/lichess?code=tok_999',
        ),
        'tok_999',
      );
      expect(
        ChessAccountsService.extractCodeFromInput('  rawCode42  '),
        'rawCode42',
      );
      expect(ChessAccountsService.extractCodeFromInput('   '), isNull);
    });

    test(
      'saveImportedGamesBatch deduplicates, sorts newest-first, caps at 60, and does not inflate XP',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(userStatsProvider.notifier);
        final initialXp = container.read(userStatsProvider).xp;

        final batch = List<SavedGame>.generate(65, (i) {
          final day = (i % 28) + 1;
          final hour = i ~/ 28;
          return SavedGame(
            id: 'chess.com_g_$i',
            title: 'hikaru vs opp_$i',
            white: 'hikaru',
            black: 'opp_$i',
            result: '1-0',
            pgn: '1. e4 e5 2. Nf3 Nc6 1-0',
            playedAtIso:
                '2026-05-${day.toString().padLeft(2, '0')}T${hour.toString().padLeft(2, '0')}:00:00.000Z',
            mode: 'chess.com',
            moveCount: 2,
          );
        });
        // Add a duplicate id to verify deduplication.
        batch.add(batch.first);

        ctrl.saveImportedGamesBatch(batch);

        final stats = container.read(userStatsProvider);
        expect(stats.savedGames.length, 60);
        expect(stats.xp, initialXp);
        expect(
          stats.savedGames.first.playedAtIso.compareTo(
            stats.savedGames.last.playedAtIso,
          ),
          greaterThanOrEqualTo(0),
        );
      },
    );

    test(
      'PlayerCalibrationService places players by Elo and extracts opening insights from synced games',
      () {
        expect(PlayerCalibrationService.recommendedChapterIndexForElo(600), 0);
        expect(PlayerCalibrationService.recommendedChapterIndexForElo(1200), 5);
        expect(PlayerCalibrationService.recommendedChapterIndexForElo(1600), 8);
        expect(
          PlayerCalibrationService.recommendedChapterIndexForElo(2500),
          13,
        );

        const games = [
          SavedGame(
            id: 'c1',
            title: 'Fares vs Opp1',
            white: 'Fares',
            black: 'Opp1',
            result: '1-0',
            pgn: '[WhiteElo "1580"]\n[Opening "Italian Game: Classical"]\n1. e4 e5 1-0',
            playedAtIso: '2026-12-01T10:00:00.000Z',
            mode: 'chess.com',
            moveCount: 25,
          ),
          SavedGame(
            id: 'c2',
            title: 'Fares vs Opp2',
            white: 'Fares',
            black: 'Opp2',
            result: '1-0',
            pgn: '[WhiteElo "1590"]\n[Opening "Italian Game: Two Knights"]\n1. e4 e5 1-0',
            playedAtIso: '2026-12-01T11:00:00.000Z',
            mode: 'chess.com',
            moveCount: 30,
          ),
          SavedGame(
            id: 'c3',
            title: 'Opp3 vs Fares',
            white: 'Opp3',
            black: 'Fares',
            result: '1-0',
            pgn: '[BlackElo "1570"]\n[Opening "Sicilian Defense: Najdorf"]\n1. e4 c5 1-0',
            playedAtIso: '2026-12-01T12:00:00.000Z',
            mode: 'chess.com',
            moveCount: 22,
          ),
          SavedGame(
            id: 'c4',
            title: 'Opp4 vs Fares',
            white: 'Opp4',
            black: 'Fares',
            result: '1-0',
            pgn: '[BlackElo "1565"]\n[Opening "Sicilian Defense: Dragon"]\n1. e4 c5 1-0',
            playedAtIso: '2026-12-01T13:00:00.000Z',
            mode: 'chess.com',
            moveCount: 20,
          ),
        ];

        final summary = PlayerCalibrationService.analyzeSavedGames(
          games,
          usernames: {'fares'},
        );
        expect(summary, isNotNull);
        expect(summary!.totalGames, 4);
        expect(summary.wins, 2);
        expect(summary.losses, 2);
        expect(summary.winRate, 50);
        expect(summary.estimatedElo, 1580);
        expect(summary.strongestOpening?.name, 'Italian Game');
        expect(summary.strongestOpening?.winRate, 100);
        expect(summary.weakestOpening?.name, 'Sicilian Defense');
        expect(summary.weakestOpening?.winRate, 0);
      },
    );

    test(
      'PlayController.closestBotForElo matches bot strength automatically to player Elo',
      () {
        expect(PlayController.closestBotForElo(620).elo, 600);
        expect(PlayController.closestBotForElo(1380).elo, 1350);
        expect(PlayController.closestBotForElo(1620).elo, 1600);
        expect(PlayController.closestBotForElo(1950).elo, 1900);
      },
    );

    test(
      'AutoBlunderExtractor detects missed Mate-in-1 and missed free piece capture from synced PGNs',
      () {
        // White (fares) misses Qxf7# on ply 9 (plays Nf3 instead after 1.e4 e5 2.Bc4 Nc6 3.Qh5 a6 4.Nc3 g6? -> wait let's construct exact legal missed Qxf7# on ply 9!)
        // 1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6? wait Nf6 blocks? No, 3... a6 4. Nc3 h6 5. Nf3 (missed 5. Qxf7#!)
        const mateGame = SavedGame(
          id: 'c_mate',
          title: 'Fares vs Opp',
          white: 'Fares',
          black: 'Opp',
          result: '1-0',
          pgn: '1. e4 e5 2. Bc4 Nc6 3. Qh5 a6 4. Nc3 h6 5. Nf3 1-0',
          playedAtIso: '2026-12-01T14:00:00.000Z',
          mode: 'chess.com',
          moveCount: 5,
        );
        final cards = AutoBlunderExtractor.extractFromGames(
          const [mateGame],
          usernames: {'fares'},
          maxCards: 3,
        );
        expect(cards.length, 1);
        expect(cards.first.bestSan, 'Qxf7#');
        expect(cards.first.playedSan, 'Nf3');
        expect(cards.first.centipawnLoss, 900);
      },
    );
  });
}
