import 'package:chessmind/features/openings/training/crushing_lines.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Crushing lines catalogue', () {
    test('has lines for both sides with unique ids', () {
      expect(kCrushingLines.length, greaterThanOrEqualTo(12));
      expect(kCrushingLines.where((l) => l.side == Side.white), isNotEmpty);
      expect(kCrushingLines.where((l) => l.side == Side.black), isNotEmpty);
      final ids = kCrushingLines.map((l) => l.id).toSet();
      expect(ids.length, kCrushingLines.length);
    });

    for (final line in kCrushingLines) {
      test('${line.id}: legal, <=15 moves, wins material or mates', () {
        final end = playCrushingLine(line);
        expect(end, isNotNull, reason: '${line.id} has an illegal move');
        expect(line.san.length, lessThanOrEqualTo(30));
        expect(
          verifyCrushingLine(line),
          isTrue,
          reason:
              '${line.id} ends with balance ${materialBalance(end!, line.side)} '
              'mate=${end.isCheckmate}',
        );
        // The blunder is played by the opponent of the trapping side.
        final blunderMover = line.blunderPly.isEven ? Side.white : Side.black;
        expect(blunderMover, isNot(line.side), reason: line.id);
        expect(line.introEn.trim(), isNotEmpty);
        expect(line.introAr.trim(), isNotEmpty);
        expect(RegExp(r'[؀-ۿ]').hasMatch(line.introAr), isTrue);
        expect(RegExp(r'[؀-ۿ]').hasMatch(line.nameAr), isTrue);
        final asLine = line.toOpeningLine();
        expect(asLine, isNotNull);
        expect(asLine!.movesUci.length, line.san.length);
        expect(isCrushingLine(asLine), isTrue);
      });
    }
  });
}
