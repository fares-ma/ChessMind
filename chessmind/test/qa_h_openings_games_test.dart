import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/training/repertoire_from_games.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

SavedGame _game(String id, String white, String black, String result, String moves,
    {String opening = '', String mode = 'lichess'}) {
  final pgn = '[White "$white"]\n[Black "$black"]\n[Result "$result"]\n'
      '${opening.isEmpty ? '' : '[Opening "$opening"]\n[ECO "C50"]\n'}\n$moves $result';
  return SavedGame(
    id: id,
    title: '$white vs $black',
    white: white,
    black: black,
    result: result,
    pgn: pgn,
    playedAtIso: '2026-12-0${id.length}T10:00:00Z',
    mode: mode,
    moveCount: 10,
  );
}

OpeningLine _italian() => const OpeningLine(
      id: 'rep_italian',
      eco: 'C50',
      nameAr: 'الإيطالية',
      nameEn: 'Italian Game',
      side: Side.white,
      category: 'custom',
      movesUci: ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4'],
      movesSan: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4'],
      ideaAr: 'x',
      ideaEn: 'x',
      keyTrapAr: 'x',
      keyTrapEn: 'x',
    );

void main() {
  group('My repertoire from my games', () {
    final games = [
      _game('g1', 'fares', 'opp1', '0-1', '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 5. d4 exd4',
          opening: 'Italian Game: Giuoco Piano'),
      _game('g22', 'Fares', 'opp2', '0-1', '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 5. d3 d6',
          opening: 'Italian Game: Giuoco Piano'),
      _game('g333', 'fares', 'opp3', '1-0', '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6'),
      _game('g4444', 'opp4', 'fares', '1/2-1/2', '1. d4 Nf6 2. c4 e6 3. Nc3 Bb4'),
      _game('g55555', 'someone', 'else', '1-0', '1. e4 e5 2. Nf3 Nc6', mode: 'local'),
      _game('g666666', 'fares', 'opp6', '0-1', '1. e4 c5 2. Nf3 d6 3. d4 cxd4'),
    ];

    test('side detection never guesses White for unknown games', () {
      expect(detectUserSide(games[0], {'fares'}), Side.white);
      expect(detectUserSide(games[3], {'fares'}), Side.black);
      expect(detectUserSide(games[4], {'fares'}), isNull);
    });

    test('report: systems, weakest, deviations and gaps', () {
      final r = buildRepertoireFromGames(
        games: games,
        handles: {'fares'},
        repertoire: [_italian()],
      );
      expect(r.gamesAnalyzed, 5);
      expect(r.gamesSkipped, 1);
      expect(r.wins, 1);
      expect(r.draws, 1);
      expect(r.losses, 3);

      final weakest = r.weakest.first;
      expect(weakest.games, 2);
      expect(weakest.losses, 2);
      expect(weakest.scorePct, 0);
      expect(weakest.label, 'Italian Game');
      // Most common continuation, ending on a White (user) move.
      expect(weakest.lineUci,
          ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'c2c3']);
      expect(weakest.covered, isFalse);

      expect(r.deviations, hasLength(1));
      final d = r.deviations.single;
      expect(d.playedSan, 'Bb5');
      expect(d.repertoireSan, 'Bc4');
      expect(d.moveNumber, 3);
      expect(d.side, Side.white);

      expect(r.gaps, hasLength(1));
      final g = r.gaps.single;
      expect(g.prefixSan, ['e4', 'c5']);
      expect(g.bestReply!.san, 'Nf3');
      expect(g.losses, 1);
      expect(g.moveNumber, 1);
    });

    test('a repertoire line that matches the games is marked covered', () {
      const giuoco = OpeningLine(
        id: 'rep_giuoco',
        eco: 'C53',
        nameAr: 'جوكو بيانو',
        nameEn: 'Giuoco Piano',
        side: Side.white,
        category: 'custom',
        movesUci: ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'c2c3'],
        movesSan: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'c3'],
        ideaAr: 'x',
        ideaEn: 'x',
        keyTrapAr: 'x',
        keyTrapEn: 'x',
      );
      final r = buildRepertoireFromGames(
        games: games,
        handles: {'fares'},
        repertoire: [giuoco],
      );
      expect(r.weakest.first.covered, isTrue);
    });

    test('no games -> empty report', () {
      final r = buildRepertoireFromGames(
        games: const [],
        handles: {'fares'},
        repertoire: [_italian()],
      );
      expect(r.gamesAnalyzed, 0);
      expect(r.systems, isEmpty);
    });
  });
}
