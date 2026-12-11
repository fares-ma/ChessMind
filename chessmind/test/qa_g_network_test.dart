import 'dart:convert';

import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  const base = 'http://127.0.0.1:8091';

  test('getMpActiveGame returns the live game, or null when there is none', () async {
    var hasGame = true;
    final paths = <String>[];
    await http.runWithClient(() async {
      final api = ChessMindApiClient(baseUrl: base, apiKey: 'tok');
      final live = await api.getMpActiveGame();
      expect(live.success, isTrue);
      expect(live.data?.gameId, 'mp_live');
      expect(live.data?.status, 'playing');
      expect(live.data?.mySide, 'black');

      hasGame = false;
      final none = await api.getMpActiveGame();
      expect(none.success, isTrue);
      expect(none.data, isNull);
    }, () => MockClient((req) async {
          paths.add('${req.method} ${req.url.path}');
          expect(req.headers['authorization'], 'Bearer tok');
          return _json({
            'game': hasGame
                ? {'game_id': 'mp_live', 'status': 'playing', 'my_side': 'black', 'moves_uci': ['e2e4']}
                : null,
          });
        }));
    expect(paths, ['GET /v1/mp/active', 'GET /v1/mp/active']);
  });

  test('getRivalry hits the friend endpoint and surfaces NOT_FRIENDS errors', () async {
    var status = 200;
    await http.runWithClient(() async {
      final api = ChessMindApiClient(baseUrl: base, apiKey: 'tok');
      final ok = await api.getRivalry('gst_friend/1');
      expect(ok.success, isTrue);
      expect(ok.data?.wins, 3);
      expect(ok.data?.weeklyLeader, 'friend');

      status = 403;
      final denied = await api.getRivalry('gst_other');
      expect(denied.success, isFalse);
      expect(denied.error?.code, 'NOT_FRIENDS');
      // A NOT_FRIENDS 403 must not log the user out.
      expect(api.hasApiKey, isTrue);
    }, () => MockClient((req) async {
          if (status == 200) {
            expect(req.url.path, '/v1/social/rivalry/gst_friend%2F1');
            return _json({
              'friend': {'user_id': 'gst_friend/1', 'display_name': 'Omar'},
              'head_to_head': {'games': 5, 'wins': 3, 'draws': 0, 'losses': 2},
              'leader': 'me',
              'weekly': {'leader': 'friend', 'metrics': []},
            });
          }
          return _json({
            'error': {'code': 'NOT_FRIENDS', 'message': 'Rivalries are only available between friends.'},
          }, 403);
        }));
  });

  test('rematch actions go through the REST fallback and expose rematch_game_id', () async {
    Map<String, dynamic>? sent;
    await http.runWithClient(() async {
      final api = ChessMindApiClient(baseUrl: base, apiKey: 'tok');
      final res = await api.sendMpGameAction('mp_old', 'accept_rematch');
      expect(res.success, isTrue);
      expect(res.data?.rematchGameId, 'mp_new');
    }, () => MockClient((req) async {
          expect(req.url.path, '/v1/mp/games/mp_old/action');
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return _json({'game_id': 'mp_old', 'status': 'finished', 'rematch_game_id': 'mp_new'});
        }));
    expect(sent, {'type': 'accept_rematch'});
  });
}
