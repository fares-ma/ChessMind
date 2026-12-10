import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/multiplayer/multiplayer_controller.dart';
import 'package:chessmind/features/multiplayer/multiplayer_screen.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';

void main() {
  group('Wave 2 — Multiplayer, Daily Percentiles & Share Links', () {
    test('API Wave 2 models and WebSocket URI builder parse accurately', () {
      final api = ChessMindApiClient();
      api.configure(baseUrl: 'https://chess.digitbox.tech/', apiKey: 'tok_abc');
      final wsUri = api.buildMpWebSocketUri('mp_123');
      expect(wsUri.scheme, 'wss');
      expect(wsUri.host, 'chess.digitbox.tech');
      expect(wsUri.path, '/v1/mp/ws/mp_123');
      expect(wsUri.queryParameters.containsKey('token'), isFalse);

      api.configure(baseUrl: 'http://127.0.0.1:8000', apiKey: 'k1');
      expect(api.buildMpWebSocketUri('mp_1').scheme, 'ws');

      final game = ApiMpGameState.fromJson({
        'game_id': 'mp_123',
        'room_code': '7K4P2M',
        'status': 'playing',
        'white_name': 'Fares',
        'black_name': 'Omar',
        'white_elo': 1216,
        'black_elo': 1184,
        'time_control_ms': 180000,
        'increment_ms': 2000,
        'white_ms': 175000,
        'black_ms': 180000,
        'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        'turn': 'b',
        'moves_uci': ['e2e4'],
        'moves_san': ['e4'],
        'pgn': '1. e4 *',
        'result': '*',
        'my_side': 'white',
      });
      expect(game.roomCode, '7K4P2M');
      expect(game.mySide, 'white');
      expect(game.movesSan, ['e4']);

      final daily = ApiDailyStats.fromJson({
        'day_utc': '2026-12-09',
        'total_players': 120,
        'solved_count': 90,
        'solve_rate_percent': 75.0,
        'faster_than_percent': 88,
        'user_rank': 11,
      });
      expect(daily.fasterThanPercent, 88);
      expect(daily.userRank, 11);

      final link = ApiSharedGameLink.fromJson({
        'share_id': 'abc123XYZ0',
        'path': '/g/abc123XYZ0',
        'url': 'https://chess.digitbox.tech/g/abc123XYZ0',
      });
      expect(link.shareId, 'abc123XYZ0');
      expect(link.url, endsWith('/g/abc123XYZ0'));

      final lobbyWs = api.buildMpLobbyWebSocketUri(displayName: 'Fares');
      expect(lobbyWs.scheme, 'ws');
      expect(lobbyWs.path, '/v1/mp/lobby/ws');
      expect(lobbyWs.queryParameters.containsKey('token'), isFalse);
      expect(lobbyWs.queryParameters['name'], 'Fares');

      final online = ApiOnlinePlayer.fromJson({
        'user_id': 'u_2',
        'display_name': 'Omar',
        'elo': 1340,
        'status': 'online',
      });
      expect(online.displayName, 'Omar');
      expect(online.elo, 1340);

      final ch = ApiMpChallenge.fromJson({
        'challenge_id': 'ch_1',
        'from_user_id': 'u_2',
        'from_name': 'Omar',
        'from_elo': 1340,
        'to_user_id': 'u_1',
        'to_name': 'Fares',
        'time_control_ms': 180000,
        'increment_ms': 2000,
      });
      expect(ch.timeControlLabel, '3+2');
    });

    testWidgets('MultiplayerScreen Lobby renders cleanly in Arabic RTL and English LTR with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_onboarding_done': true,
        'settings_locale': 'en',
      });
      final enPrefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('mp_en'),
          overrides: [sharedPreferencesProvider.overrideWithValue(enPrefs)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: MultiplayerScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quick Online Match'), findsOneWidget);
      expect(find.text('Create Friend Room'), findsOneWidget);
      expect(find.text('Live Elo 1200'), findsOneWidget);

      SharedPreferences.setMockInitialValues({
        'settings_onboarding_done': true,
        'settings_locale': 'ar',
      });
      final arPrefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('mp_ar'),
          overrides: [sharedPreferencesProvider.overrideWithValue(arPrefs)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: MultiplayerScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('مطابقة سريعة أونلاين'), findsOneWidget);
      expect(find.textContaining('اللاعبون المتصلون الآن'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MultiplayerScreen shows online players & incoming challenge accept/decline cards', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_onboarding_done': true,
        'settings_locale': 'en',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: MultiplayerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final ctrl = container.read(multiplayerControllerProvider.notifier);
      ctrl.setOnlinePlayersForTest(const [
        ApiOnlinePlayer(
          userId: 'u_online',
          displayName: 'Nadia',
          elo: 1410,
          status: 'online',
        ),
      ]);
      ctrl.setIncomingChallengesForTest(const [
        ApiMpChallenge(
          challengeId: 'ch_99',
          fromUserId: 'u_online',
          fromName: 'Nadia',
          fromElo: 1410,
          toUserId: 'u_me',
          toName: 'You',
          timeControlMs: 180000,
          incrementMs: 2000,
        ),
      ]);
      await tester.pump();

      expect(find.text('Players Online Now (1)'), findsOneWidget);
      expect(find.text('Nadia (1410)'), findsOneWidget);
      expect(find.text('Challenge'), findsOneWidget);
      expect(find.text('Challenge from Nadia (1410)'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PuzzlesScreen renders Daily Percentile chip when dailyStats populated on solved puzzle', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_onboarding_done': true,
        'settings_locale': 'en',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: PuzzlesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final ctrl = container.read(puzzlesControllerProvider.notifier);
      await ctrl.showSolution();
      ctrl.setDailyStatsForTest(
        const ApiDailyStats(
          dayUtc: '2026-12-09',
          totalPlayers: 50,
          solvedCount: 40,
          solveRatePercent: 80.0,
          fasterThanPercent: 92,
          userRank: 4,
        ),
      );
      await tester.pump();

      expect(find.text('Faster than 92% today • Rank #4'), findsOneWidget);
    });
  });
}
