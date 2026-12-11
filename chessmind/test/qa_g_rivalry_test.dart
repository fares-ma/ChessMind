import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/features/social/rivalry_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _rivalryJson({String leader = 'friend'}) => {
      'me': {'user_id': 'u_me', 'display_name': 'Fares', 'online_elo': 1234},
      'friend': {'user_id': 'u_fr', 'display_name': 'Omar', 'online_elo': 1301},
      'head_to_head': {'games': 4, 'wins': 1, 'draws': 1, 'losses': 2, 'my_score': 1.5, 'friend_score': 2.5},
      'streak': {'holder': 'friend', 'count': 2},
      'leader': leader,
      'last_games': [
        {
          'game_id': 'mp_1',
          'played_at': '2026-12-10T20:00:00Z',
          'my_side': 'white',
          'result': '0-1',
          'outcome': 'loss',
          'termination': 'resignation',
          'plies': 24,
          'time_control_ms': 300000,
          'increment_ms': 2000,
          'variant': 'standard',
        },
        {
          'game_id': 'mp_0',
          'played_at': '2026-12-09T20:00:00Z',
          'my_side': 'black',
          'result': '0-1',
          'outcome': 'win',
          'plies': 40,
          'time_control_ms': 180000,
          'increment_ms': 0,
        },
      ],
      'weekly': {
        'week_key': '2026-W50',
        'starts_at': '2026-12-07T00:00:00Z',
        'ends_at': '2026-12-14T00:00:00Z',
        'metrics': [
          {'key': 'puzzles_solved', 'me': 12, 'friend': 7, 'leader': 'me'},
          {'key': 'daily_puzzles', 'me': 2, 'friend': 3, 'leader': 'friend'},
          {'key': 'h2h_wins', 'me': 1, 'friend': 1, 'leader': 'tied'},
          {'key': 'xp_gained', 'me': 300, 'friend': 120, 'leader': 'me'},
        ],
        'my_points': 2,
        'friend_points': 1,
        'leader': 'me',
        'h2h_games_this_week': 2,
      },
    };

void main() {
  test('ApiRivalry parses head-to-head, streak, last games and weekly challenge', () {
    final r = ApiRivalry.fromJson(_rivalryJson());
    expect(r.friendName, 'Omar');
    expect(r.friendUserId, 'u_fr');
    expect([r.games, r.wins, r.draws, r.losses], [4, 1, 1, 2]);
    expect(r.leader, 'friend');
    expect(r.streakHolder, 'friend');
    expect(r.streakCount, 2);
    expect(r.lastGames.map((g) => g.outcome), ['loss', 'win']);
    expect(r.lastGames.first.incrementMs, 2000);
    expect(r.weeklyMetrics, hasLength(4));
    expect(r.weeklyMetrics.first.me, 12);
    expect(r.weeklyLeader, 'me');
    expect(r.weeklyMyPoints, 2);
  });

  test('ApiRivalry tolerates an empty / partial payload', () {
    final r = ApiRivalry.fromJson(const {});
    expect(r.games, 0);
    expect(r.leader, 'tied');
    expect(r.streakHolder, isNull);
    expect(r.lastGames, isEmpty);
    expect(r.weeklyMetrics, isEmpty);
  });

  test('friends list h2h and rematch_game_id are parsed', () {
    final p = ApiSocialPlayer.fromJson(const {
      'user_id': 'u_fr',
      'display_name': 'Omar',
      'online_elo': 1300,
      'games_played': 9,
      'presence': 'online',
      'h2h': {'wins': 3, 'draws': 1, 'losses': 2, 'games': 6},
    });
    expect([p.h2hWins, p.h2hDraws, p.h2hLosses, p.h2hGames], [3, 1, 2, 6]);
    final noH2h = ApiSocialPlayer.fromJson(const {'user_id': 'x'});
    expect(noH2h.h2hGames, 0);

    final g = ApiMpGameState.fromJson(const {
      'game_id': 'mp_a',
      'status': 'finished',
      'rematch_game_id': 'mp_b',
      'rematch_offer_by': null,
    });
    expect(g.rematchGameId, 'mp_b');
    expect(ApiMpGameState.fromJson(const {'game_id': 'mp_c'}).rematchGameId, isNull);
  });

  test('rivalry copy helpers cover leader / streak / weekly states (AR+EN)', () {
    final r = ApiRivalry.fromJson(_rivalryJson());
    expect(RivalryView.leaderText(r, false), 'Omar leads the rivalry');
    expect(RivalryView.leaderText(r, true), contains('يتصدّر'));
    expect(RivalryView.streakText(r, false), 'Omar has won 2 in a row');
    expect(RivalryView.weeklyLeaderText(r, false), 'You are winning this week');
    final mine = ApiRivalry.fromJson(_rivalryJson(leader: 'me'));
    expect(RivalryView.leaderText(mine, false), 'You lead the rivalry!');
    final empty = ApiRivalry.fromJson(const {});
    expect(RivalryView.leaderText(empty, false), contains('No games yet'));
    expect(RivalryView.streakText(empty, false), isNull);
    for (final key in ['puzzles_solved', 'daily_puzzles', 'h2h_wins', 'xp_gained']) {
      expect(RivalryView.metricLabel(key, false), isNot(key));
      expect(RivalryView.metricLabel(key, true), isNot(key));
    }
  });

  for (final isAr in [false, true]) {
    testWidgets('RivalryView renders scoreboard, weekly challenge and games (isAr=$isAr)', (tester) async {
      var challenged = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: SingleChildScrollView(
                child: RivalryView(
                  rivalry: ApiRivalry.fromJson(_rivalryJson()),
                  isArabic: isAr,
                  onChallenge: () => challenged = true,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('rivalry_view')), findsOneWidget);
      expect(find.text(isAr ? 'تحدي الأسبوع الودّي' : 'Weekly Friendly Challenge'), findsOneWidget);
      expect(find.text(isAr ? 'ألغاز محلولة' : 'Puzzles solved'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(4));
      expect(find.text(isAr ? 'خسارة' : 'Loss'), findsWidgets);
      expect(tester.takeException(), isNull);
      final btn = find.byType(FilledButton);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      expect(challenged, isTrue);
    });
  }
}
