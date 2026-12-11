import 'dart:convert';

import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/social/boss_challenge_section.dart';
import 'package:chessmind/features/social/friend_play_controller.dart';
import 'package:chessmind/features/social/friend_puzzles.dart';
import 'package:chessmind/features/social/rivalry_sheet.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

// Scholar's mate puzzle: moves[0] is the opponent's setup move.
const _fen = 'r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3';
const _moves = ['g8f6', 'h5f7'];

Map<String, dynamic> _challengeJson({
  String direction = 'sent',
  String leader = 'friend',
  int myStars = 1,
  int friendStars = 2,
}) =>
    {
      'challenge_id': 'bch_1',
      'stage_id': 'alien_pawn',
      'direction': direction,
      'friend_user_id': 'u_fr',
      'friend_name': 'Omar',
      'created_at': '2026-12-11T10:00:00Z',
      'answered': friendStars > 0,
      'me': {'stars': myStars, 'best_turns': 30},
      'friend': {'stars': friendStars, 'best_turns': 18},
      'leader': leader,
    };

Map<String, dynamic> _shareJson({String direction = 'received', String status = 'pending', Map? result}) => {
      'share_id': 'pzs_1',
      'direction': direction,
      'friend_user_id': 'u_fr',
      'friend_name': 'Omar',
      'puzzle_id': 'lotus_1',
      'fen': _fen,
      'moves_uci': _moves,
      'rating': 900,
      'themes': ['mateIn1'],
      'created_at': '2026-12-11T10:00:00Z',
      'status': status,
      'result': result,
    };

void main() {
  const base = 'http://127.0.0.1:8091';

  group('API models', () {
    test('ApiBossChallenge parses records and leader; tolerates garbage', () {
      final c = ApiBossChallenge.fromJson(_challengeJson());
      expect(c.stageId, 'alien_pawn');
      expect(c.me.stars, 1);
      expect(c.friend.bestTurns, 18);
      expect(c.leader, 'friend');
      expect(c.isReceived, isFalse);
      final empty = ApiBossChallenge.fromJson(const {'me': 'x', 'friend': {'stars': 9, 'best_turns': -4}});
      expect(empty.me.stars, 0);
      expect(empty.friend.stars, 3, reason: 'clamped');
      expect(empty.friend.bestTurns, 0);
      expect(empty.leader, 'none');
    });

    test('ApiPuzzleShare / inbox parse pending and finished puzzles', () {
      final inbox = ApiPuzzleShareInbox.fromJson({
        'received': [_shareJson()],
        'sent': [
          _shareJson(direction: 'sent', status: 'solved', result: {
            'solved': true,
            'wrong_moves': 1,
            'revealed': false,
            'time_ms': 12000,
          }),
        ],
      });
      expect(inbox.received.single.isPending, isTrue);
      expect(inbox.received.single.movesUci, _moves);
      expect(inbox.sent.single.result!.wrongMoves, 1);
      expect(ApiPuzzleShareInbox.fromJson(const {}).received, isEmpty);
    });
  });

  group('API calls', () {
    test('friend play endpoints send the right paths and bodies', () async {
      final seen = <String>[];
      final bodies = <String, Map<String, dynamic>>{};
      await http.runWithClient(() async {
        final api = ChessMindApiClient(baseUrl: base, apiKey: 'tok');
        final list = await api.getBossChallenges(friendUserId: 'u_fr');
        expect(list.data!.single.challengeId, 'bch_1');
        final created = await api.createBossChallenge(
          toUserId: 'u_fr',
          stageId: 'alien_pawn',
          stars: 0,
          bestTurns: 25,
        );
        expect(created.success, isTrue);
        expect((await api.reportBossRecord(stageId: 'alien_pawn', stars: 2, bestTurns: 19)).success, isTrue);
        expect((await api.deleteBossChallenge('bch_1')).success, isTrue);
        final inbox = await api.getPuzzleShares();
        expect(inbox.data!.received, hasLength(1));
        final sent = await api.sendPuzzleToFriend(
          toUserId: 'u_fr',
          puzzleId: 'lotus_1',
          fen: _fen,
          movesUci: _moves,
          rating: 900,
          themes: const ['mateIn1'],
        );
        expect(sent.data!.shareId, 'pzs_1');
        final done = await api.finishPuzzleShare('pzs_1', solved: true, wrongMoves: 99, revealed: false, timeMs: 5000);
        expect(done.success, isTrue);
        // Errors pass through.
        final fail = await api.createBossChallenge(toUserId: 'stranger', stageId: 'hex_king', stars: 0, bestTurns: 0);
        expect(fail.success, isFalse);
        expect(fail.error!.code, 'NOT_FRIENDS');
      }, () => MockClient((req) async {
            final key = '${req.method} ${req.url.path}${req.url.query.isEmpty ? '' : '?${req.url.query}'}';
            seen.add(key);
            expect(req.headers['authorization'], 'Bearer tok');
            if (req.body.isNotEmpty) bodies[key] = jsonDecode(req.body) as Map<String, dynamic>;
            if (req.method == 'POST' && req.url.path == '/v1/social/boss-challenges') {
              final b = jsonDecode(req.body) as Map<String, dynamic>;
              if (b['to_user_id'] == 'stranger') {
                return _json({'error': {'code': 'NOT_FRIENDS', 'message': 'Only friends.'}}, 403);
              }
              return _json(_challengeJson(), 201);
            }
            return switch (req.url.path) {
              '/v1/social/boss-challenges' => _json({'items': [_challengeJson()]}),
              '/v1/social/boss-records' => _json({'updated': 1}),
              '/v1/social/puzzle-shares' => req.method == 'GET'
                  ? _json({'received': [_shareJson()], 'sent': []})
                  : _json(_shareJson(direction: 'sent'), 201),
              _ => _json(req.method == 'DELETE' ? {'status': 'deleted'} : _shareJson(status: 'solved')),
            };
          }));
      expect(seen, containsAllInOrder([
        'GET /v1/social/boss-challenges?friend_user_id=u_fr',
        'POST /v1/social/boss-challenges',
        'POST /v1/social/boss-records',
        'DELETE /v1/social/boss-challenges/bch_1',
        'GET /v1/social/puzzle-shares',
        'POST /v1/social/puzzle-shares',
        'POST /v1/social/puzzle-shares/pzs_1/result',
      ]));
      // No win yet → no move count is claimed.
      expect(bodies['POST /v1/social/boss-challenges']!['best_turns'], 0);
      expect(bodies['POST /v1/social/boss-records'], {'stage_id': 'alien_pawn', 'stars': 2, 'best_turns': 19});
      expect(bodies['POST /v1/social/puzzle-shares']!['moves_uci'], _moves);
      expect(bodies['POST /v1/social/puzzle-shares/pzs_1/result']!['wrong_moves'], 50, reason: 'clamped');
    });
  });

  group('FriendPuzzleSession', () {
    test('setup move is played, wrong moves count, the right move solves', () {
      final s = FriendPuzzleSession(fen: _fen, moves: _moves);
      expect(s.solverSide, Side.white);
      expect(s.lastMove?.uci, 'g8f6');
      expect(s.position.board.pieceAt(Square.fromName('f6'))?.role, Role.knight);
      expect(s.play(NormalMove.fromUci('h5h7')), FriendPuzzleStep.wrong);
      expect(s.wrongMoves, 1);
      expect(s.finished, isFalse);
      expect(s.play(NormalMove.fromUci('e1e8')), FriendPuzzleStep.ignored, reason: 'illegal');
      expect(s.play(NormalMove.fromUci('h5f7')), FriendPuzzleStep.solved);
      expect(s.position.isCheckmate, isTrue);
      expect(s.revealed, isFalse);
    });

    test('a different mate on the last move is accepted', () {
      // After ...b2, both Re8# and Ra8# mate on the back rank.
      const fen = '6k1/5ppp/8/8/8/1p6/5PPP/R3R1K1 b - - 0 1';
      final s = FriendPuzzleSession(fen: fen, moves: const ['b3b2', 'e1e8']);
      expect(s.play(NormalMove.fromUci('a1a8')), FriendPuzzleStep.solved);
      expect(s.position.isCheckmate, isTrue);
      final s2 = FriendPuzzleSession(fen: fen, moves: const ['b3b2', 'e1e8']);
      expect(s2.play(NormalMove.fromUci('e1e7')), FriendPuzzleStep.wrong, reason: 'not a mate');
      expect(s2.play(NormalMove.fromUci('e1e8')), FriendPuzzleStep.solved);
      expect(s2.wrongMoves, 1);
    });

    test('reveal plays the line and never counts as solved', () {
      final s = FriendPuzzleSession(fen: _fen, moves: _moves);
      s.reveal();
      expect(s.finished, isTrue);
      expect(s.revealed, isTrue);
      expect(s.position.isCheckmate, isTrue);
    });
  });

  group('texts', () {
    test('puzzle status texts', () {
      final pending = ApiPuzzleShare.fromJson(_shareJson());
      expect(puzzleShareStatusText(pending, false), 'Not solved yet');
      final sentPending = ApiPuzzleShare.fromJson(_shareJson(direction: 'sent'));
      expect(puzzleShareStatusText(sentPending, true), 'بانتظار Omar');
      final solved = ApiPuzzleShare.fromJson(_shareJson(
        direction: 'sent',
        status: 'solved',
        result: {'solved': true, 'wrong_moves': 0, 'revealed': false, 'time_ms': 9000},
      ));
      expect(puzzleShareStatusText(solved, false), 'Omar: solved first try in 9s');
      final revealed = ApiPuzzleShare.fromJson(_shareJson(
        direction: 'sent',
        status: 'failed',
        result: {'solved': false, 'wrong_moves': 2, 'revealed': true, 'time_ms': 1000},
      ));
      expect(puzzleShareStatusText(revealed, true), 'Omar: عرض الحل');
    });

    test('boss record / leader texts say only what the data shows', () {
      expect(bossRecordText(const ApiBossRecord(), false), 'no win yet');
      expect(bossRecordText(const ApiBossRecord(stars: 2, bestTurns: 18), false), '2 of 3 stars · fastest win in 18 moves');
      expect(bossRecordText(const ApiBossRecord(stars: 1), true), '1 من 3 نجوم');
      final c = ApiBossChallenge.fromJson(_challengeJson(leader: 'none', myStars: 0, friendStars: 0));
      expect(bossLeaderText(c, false), 'Neither of you has beaten this boss yet');
      expect(bossStageName('hex_king', true), isNotEmpty);
      expect(bossStageName('nope', false), 'nope');
    });

    test('safe puzzle ids, boss deep link and local records', () {
      expect(safePuzzleId('lichess/00 sHx!'), 'lichess_00_sHx_');
      expect(safePuzzleId(''), 'puzzle');
      expect(safePuzzleId('x' * 90).length, 64);
      expect(bossStageLink('the_wall'), '/boss-battles?stage=the_wall');
      const stats = UserStats(bossProgress: {
        'alien_pawn': BossStageProgress(unlocked: true, easyWon: true, mediumWon: true, bestTurns: 21),
        'hex_king': BossStageProgress(unlocked: true, bestTurns: 40),
      });
      expect(localBossRecord(stats, 'alien_pawn').stars, 2);
      expect(localBossRecord(stats, 'alien_pawn').bestTurns, 21);
      expect(localBossRecord(stats, 'hex_king').bestTurns, 0, reason: 'no win → no move count');
      expect(localBossRecord(stats, 'the_wall').stars, 0);
    });
  });

  group('widgets', () {
    Future<void> pumpWithServer(
      WidgetTester tester,
      Widget child,
      MockClient client, {
      Future<void> Function(ProviderContainer c)? inZone,
    }) async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_server_base_url': base,
        // Legacy plain-prefs session token: settings re-configures the client.
        'settings_server_api_key': 'tok',
      });
      final prefs = await SharedPreferences.getInstance();
      await http.runWithClient(() async {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessMindApiClientProvider.overrideWithValue(ChessMindApiClient(baseUrl: base, apiKey: 'tok')),
          ],
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        if (inZone != null) {
          await inZone(ProviderScope.containerOf(tester.element(find.byType(MaterialApp))));
        }
        await tester.pump(const Duration(milliseconds: 50));
      }, () => client);
    }

    testWidgets('rivalry boss section lists challenges with both records', (tester) async {
      await tester.runAsync(() async {
        await pumpWithServer(
          tester,
          const BossChallengeSection(friendUserId: 'u_fr', friendName: 'Omar'),
          MockClient((req) async => _json({'items': [_challengeJson()]})),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byKey(const ValueKey('boss_challenge_section')), findsOneWidget);
      expect(find.byKey(const ValueKey('boss_challenge_bch_1')), findsOneWidget);
      expect(find.text('Omar: 2 of 3 stars · fastest win in 18 moves'), findsOneWidget);
      expect(find.text('Omar has the better result'), findsOneWidget);
      expect(find.byKey(const ValueKey('boss_challenge_play_alien_pawn')), findsOneWidget);
      expect(find.byKey(const ValueKey('boss_challenge_new')), findsOneWidget);
    });

    testWidgets('RivalryView shows the boss section slot', (tester) async {
      final r = ApiRivalry.fromJson(const {
        'friend': {'user_id': 'u_fr', 'display_name': 'Omar'},
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RivalryView(
              rivalry: r,
              isArabic: false,
              bossSection: const Text('BOSS-SLOT'),
            ),
          ),
        ),
      ));
      expect(find.text('BOSS-SLOT'), findsOneWidget);
    });

    testWidgets('friend puzzles section lists a received puzzle and opens it', (tester) async {
      await tester.runAsync(() async {
        await pumpWithServer(
          tester,
          const FriendPuzzlesSection(),
          MockClient((req) async => _json({
                'received': [_shareJson()],
                'sent': [
                  {
                    ..._shareJson(direction: 'sent', status: 'solved', result: {
                      'solved': true,
                      'wrong_moves': 1,
                      'revealed': false,
                      'time_ms': 0,
                    }),
                    'share_id': 'pzs_2',
                  },
                ],
              })),
          inZone: (c) => c.read(friendPlayProvider.notifier).refreshPuzzles(),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byKey(const ValueKey('friend_puzzles_section')), findsOneWidget);
      expect(find.text('Puzzle from Omar'), findsOneWidget);
      expect(find.text('Omar: solved after 1 wrong move'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('friend_puzzle_pzs_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('friend_puzzle_board')), findsOneWidget);
      expect(find.text('Find the best move.'), findsOneWidget);
      expect(find.byKey(const ValueKey('friend_puzzle_reveal')), findsOneWidget);
    });
  });
}
