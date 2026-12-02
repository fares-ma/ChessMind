import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/data/sample_games_data.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Puzzles dataset verification', () {
    test('contains 144 puzzles across 12 themes (12 each)', () {
      expect(kChessPuzzles.length, 144);
      expect(kPuzzleThemes.length, 12);
      for (final theme in kPuzzleThemes) {
        final count = kChessPuzzles.where((p) => p.theme == theme).length;
        expect(count, 12, reason: 'Theme $theme should have 12 puzzles');
      }
    });

    test('every puzzle FEN and move sequence is legal under dartchess', () {
      for (final puzzle in kChessPuzzles) {
        Position pos = Chess.fromSetup(Setup.parseFen(puzzle.fen));
        expect(
          puzzle.movesUci.length,
          greaterThanOrEqualTo(2),
          reason: 'Puzzle ${puzzle.id} needs at least setup + player move',
        );
        expect(
          puzzle.movesUci.length.isEven,
          isTrue,
          reason: 'Puzzle ${puzzle.id} must end on a player move',
        );

        for (var i = 0; i < puzzle.movesUci.length; i++) {
          final uci = puzzle.movesUci[i];
          final move = Move.parse(uci);
          expect(move, isNotNull, reason: 'Puzzle ${puzzle.id} bad UCI $uci');
          expect(
            pos.isLegal(move!),
            isTrue,
            reason: 'Puzzle ${puzzle.id} illegal move $uci at index $i (fen=${pos.fen})',
          );
          pos = pos.playUnchecked(move is NormalMove ? pos.normalizeMove(move) : move);
        }

        if (puzzle.theme == 'mateIn1' ||
            puzzle.theme == 'mateIn2' ||
            puzzle.theme == 'mateIn3' ||
            puzzle.theme == 'backRank') {
          expect(
            pos.isCheckmate,
            isTrue,
            reason: '${puzzle.theme} puzzle ${puzzle.id} did not end in checkmate (fen=${pos.fen})',
          );
        }
      }
    });
  });

  group('Endgames dataset verification', () {
    test('contains 60 valid non-terminal endgame drills', () {
      expect(kEndgameDrills.length, 60);
      expect(kEndgameDrills.map((d) => d.id).toSet().length, 60);
      for (final drill in kEndgameDrills) {
        final pos = Chess.fromSetup(Setup.parseFen(drill.fen));
        expect(
          pos.isGameOver,
          isFalse,
          reason: 'Endgame ${drill.id} starts already game over',
        );
      }
    });
  });

  group('Master Sample Games dataset verification', () {
    test('contains 17 valid PGN master games under dartchess', () {
      expect(kSampleMasterGames.length, 17);
      expect(kSampleMasterGames.map((g) => g.id).toSet().length, 17);
      for (final g in kSampleMasterGames) {
        final parsed = PgnGame.parsePgn(g.pgn);
        Position pos = Chess.initial;
        var movesCount = 0;
        for (final node in parsed.moves.mainline()) {
          final m = pos.parseSan(node.san);
          expect(m, isNotNull, reason: '${g.id}: illegal SAN ${node.san}');
          expect(pos.isLegal(m!), isTrue, reason: '${g.id}: illegal move ${node.san}');
          pos = pos.playUnchecked(m is NormalMove ? pos.normalizeMove(m) : m);
          movesCount++;
        }
        expect(movesCount, greaterThanOrEqualTo(6), reason: '${g.id} too short');
      }
    });
  });
}
