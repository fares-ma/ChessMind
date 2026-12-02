import 'dart:io' as io;

import 'package:chessmind/data/eco_database_loader.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CC0 ECO Openings Database', () {
    late EcoDatabase ecoDb;

    setUpAll(() {
      final bytes = io.File('assets/data/eco_openings.tsv.gz').readAsBytesSync();
      ecoDb = EcoDatabase.fromRawBytes(bytes);
    });

    test('loads >= 3500 opening lines and builds trie', () {
      expect(ecoDb.allLines.length, greaterThanOrEqualTo(3500));
      for (final line in ecoDb.allLines.take(50)) {
        expect(line.eco, isNotEmpty);
        expect(line.nameEn, isNotEmpty);
        expect(line.nameAr, isNotEmpty);
        expect(line.movesUci, isNotEmpty);
        expect(line.movesSan.length, line.movesUci.length);
      }
    });

    test('detects Najdorf via O(moves) prefix trie', () {
      final detected = ecoDb.detect([
        'e2e4',
        'c7c5',
        'g1f3',
        'd7d6',
        'd2d4',
        'c5d4',
        'f3d4',
        'g8f6',
        'b1c3',
        'a7a6',
      ]);
      expect(detected, isNotNull);
      expect(detected!.nameEn.toLowerCase(), contains('najdorf'));
      expect(detected.side, Side.black);
    });

    test('candidates returns multiple book replies sorted by popularity', () {
      final replies = ecoDb.candidates(['e2e4']);
      expect(replies.length, greaterThan(5));
      for (var i = 1; i < replies.length; i++) {
        expect(replies[i - 1].count, greaterThanOrEqualTo(replies[i].count));
      }
      final ucis = replies.map((r) => r.uci).toSet();
      expect(ucis, containsAll(['c7c5', 'e7e5', 'e7e6', 'c7c6']));
    });

    test('translateOpeningNameToArabic produces clean Arabic text', () {
      final ar = translateOpeningNameToArabic(
        'Sicilian Defense: Najdorf Variation',
      );
      expect(ar, contains('الصقلي'));
      expect(ar, contains('نايدورف'));
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(ar), isTrue);

      final londonAr = translateOpeningNameToArabic('London System');
      expect(londonAr, contains('لندن'));
    });

    test('search finds London System and supports side filter & extraLines', () {
      final londonMatches = ecoDb.search('London');
      expect(londonMatches, isNotEmpty);
      expect(
        londonMatches.any((l) => l.nameEn.toLowerCase().contains('london')),
        isTrue,
      );

      final blackOnly = ecoDb.search('Sicilian', side: Side.black);
      expect(blackOnly, isNotEmpty);
      expect(blackOnly.every((l) => l.side == Side.black), isTrue);

      const customLine = OpeningLine(
        id: 'custom_test_1',
        eco: 'C50',
        nameAr: 'خط تجريبي',
        nameEn: 'Custom Test Trap',
        side: Side.white,
        category: 'custom',
        movesUci: ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'h7h6', 'b1c3', 'a7a6'],
        movesSan: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'h6', 'Nc3', 'a6'],
        ideaAr: 'فكرة',
        ideaEn: 'Idea',
        keyTrapAr: 'فخ',
        keyTrapEn: 'Trap',
        isCustom: true,
      );
      final customDetected = ecoDb.detect(
        customLine.movesUci,
        extraLines: const [customLine],
      );
      expect(customDetected?.id, 'custom_test_1');
    });

    test('sample of 150 CC0 opening lines are legal under dartchess', () {
      final cc0Lines = ecoDb.allLines
          .where((l) => l.id.startsWith('cc0_'))
          .toList(growable: false);
      final stride = (cc0Lines.length / 150).floor().clamp(1, cc0Lines.length);
      var checked = 0;
      for (var idx = 0; idx < cc0Lines.length && checked < 150; idx += stride) {
        final line = cc0Lines[idx];
        Position pos = Chess.initial;
        for (final uci in line.movesUci) {
          final move = Move.parse(uci);
          expect(move, isNotNull, reason: '${line.id}: bad UCI $uci');
          expect(
            pos.isLegal(move!),
            isTrue,
            reason: '${line.id}: illegal $uci',
          );
          pos = pos.playUnchecked(
            move is NormalMove ? pos.normalizeMove(move) : move,
          );
        }
        checked++;
      }
      expect(checked, greaterThanOrEqualTo(150));
    });
  });

  group('CC0 Puzzles Database', () {
    late PuzzlesDatabase puzzlesDb;

    setUpAll(() {
      final bytes = io.File('assets/data/puzzles_cc0.tsv.gz').readAsBytesSync();
      puzzlesDb = PuzzlesDatabase.fromRawBytes(bytes);
    });

    test('loads >= 3000 puzzles, covers >= 18 themes, and spans wide Elo', () {
      expect(puzzlesDb.allPuzzles.length, greaterThanOrEqualTo(3000));
      expect(kAll24PuzzleThemes.length, 24);
      expect(kRatingBrackets.length, 13);

      var coveredThemes = 0;
      for (final theme in kAll24PuzzleThemes) {
        if (puzzlesDb.query(theme: theme).isNotEmpty) {
          coveredThemes++;
        }
      }
      expect(coveredThemes, greaterThanOrEqualTo(18));

      expect(puzzlesDb.query(maxElo: 899), isNotEmpty);
      expect(puzzlesDb.query(minElo: 2201), isNotEmpty);

      final backRank = puzzlesDb.query(theme: 'backRank');
      final backRankMate = puzzlesDb.query(theme: 'backRankMate');
      expect(backRank, isNotEmpty);
      expect(backRank.length, backRankMate.length);

      final forksInBand = puzzlesDb.query(
        theme: 'fork',
        minElo: 1000,
        maxElo: 1400,
      );
      expect(forksInBand, isNotEmpty);
      expect(
        forksInBand.every((p) => p.rating >= 1000 && p.rating <= 1400),
        isTrue,
      );
    });

    test('every CC0 puzzle has bilingual text and >= 220 sampled puzzles are legal under dartchess', () {
      final cc0Puzzles = puzzlesDb.allPuzzles
          .where((p) => !kChessPuzzles.any((c) => c.id == p.id))
          .toList(growable: false);
      expect(cc0Puzzles.length, greaterThanOrEqualTo(3000));

      final stride = (cc0Puzzles.length / 240).floor().clamp(1, cc0Puzzles.length);
      var checked = 0;
      for (var idx = 0; idx < cc0Puzzles.length && checked < 240; idx += stride) {
        final puzzle = cc0Puzzles[idx];
        expect(puzzle.titleAr.trim(), isNotEmpty);
        expect(puzzle.titleEn.trim(), isNotEmpty);
        expect(puzzle.hintAr.trim(), isNotEmpty);
        expect(puzzle.hintEn.trim(), isNotEmpty);

        Position pos = Chess.fromSetup(Setup.parseFen(puzzle.fen));
        expect(puzzle.movesUci.length, greaterThanOrEqualTo(2));
        for (var i = 0; i < puzzle.movesUci.length; i++) {
          final uci = puzzle.movesUci[i];
          final move = Move.parse(uci);
          expect(move, isNotNull, reason: '${puzzle.id} bad UCI $uci');
          expect(
            pos.isLegal(move!),
            isTrue,
            reason: '${puzzle.id} illegal move $uci at $i (fen=${pos.fen})',
          );
          pos = pos.playUnchecked(
            move is NormalMove ? pos.normalizeMove(move) : move,
          );
        }
        checked++;
      }
      expect(checked, greaterThanOrEqualTo(220));
    });
  });
}
