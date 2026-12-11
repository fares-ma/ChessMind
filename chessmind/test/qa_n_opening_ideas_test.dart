import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/coach/coach_text.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
import 'package:chessmind/features/openings/training/move_ideas.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSoundService extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}
}

/// SAN line → UCI list.
List<String> _uci(String sans) {
  Position p = Chess.initial;
  final out = <String>[];
  for (final s in sans.split(' ')) {
    final m = p.parseSan(s);
    expect(m, isNotNull, reason: 'illegal SAN "$s" in "$sans"');
    out.add((m! as NormalMove).uci);
    p = p.play(m);
  }
  return out;
}

Position _after(String sans) {
  Position p = Chess.initial;
  for (final s in sans.split(' ')) {
    p = p.play(p.parseSan(s)!);
  }
  return p;
}

Square _s(String n) => Square.fromName(n);

String _en(List<OpeningMoveIdea?> ideas, int ply) =>
    ideas[ply]!.textFor(CoachRegister.english);

OpeningLine _line(String sans, Side side) {
  final uci = _uci(sans);
  return OpeningLine(
    id: 'qa_n_${sans.hashCode}',
    eco: 'C60',
    nameAr: 'خط اختبار',
    nameEn: 'Test line',
    side: side,
    category: 'custom',
    movesUci: uci,
    movesSan: sans.split(' '),
    ideaAr: 'فكرة',
    ideaEn: 'Idea',
    keyTrapAr: 'فخ',
    keyTrapEn: 'Trap',
    isCustom: true,
  );
}

void main() {
  group('board facts', () {
    test('Ruy Lopez: development, attack + "which defends", escape', () {
      final ideas = openingLineIdeas(_uci('e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7'));
      expect(ideas, hasLength(10));
      expect(_en(ideas, 0), contains('takes space in the centre'));
      expect(_en(ideas, 2), contains('develops the knight'));
      expect(_en(ideas, 2), contains('attacks the pawn on e5'));
      expect(_en(ideas, 3), contains('defends the pawn on e5'));
      expect(_en(ideas, 4), contains('attacks the knight on c6, which defends the pawn on e5'));
      expect(_en(ideas, 5), contains('attacks the bishop on b5'));
      expect(_en(ideas, 6), contains('moves the bishop out of attack'));
      expect(_en(ideas, 6), contains('keeps the pressure on the knight on c6'));
      expect(_en(ideas, 8), contains('castles'));
      expect(_en(ideas, 9), contains('clears the way to castle kingside'));
      // Labels carry the move number.
      expect(ideas[4]!.moveLabel, contains('3.Bb5'));
      expect(ideas[5]!.moveLabel, contains('3…a6'));
    });

    test('QGD Bg5 pins the f6 knight to the queen (verified on the board)', () {
      final ideas = openingLineIdeas(_uci('d4 d5 c4 e6 Nc3 Nf6 Bg5'));
      expect(_en(ideas, 6), contains('pins the knight on f6 to the queen'));
      final p = _after('d4 d5 c4 e6 Nc3 Nf6 Bg5');
      expect(between(_s('g5'), _s('d8')).intersect(p.board.occupied).squares.toList(), [_s('f6')]);
      expect(_en(ideas, 3), contains('defends the pawn on d5'));
    });

    test('pawn moves: prepares a supported central advance; recaptures', () {
      final ideas = openingLineIdeas(_uci('e4 e5 Nf3 Nc6 Bc4 Bc5 c3 Nf6 d4 exd4 cxd4'));
      expect(_en(ideas, 6), contains('prepares the pawn advance to d4 with support'));
      expect(_en(ideas, 9), contains('takes the pawn on d4'));
      expect(_en(ideas, 10), contains('recaptures on d4'));
    });

    test('a defended piece attacked by an equal piece is not "threatened"', () {
      // London: Bf4 hits b8, but the knight is defended and only a bishop
      // attacks it — moving it is not "escaping".
      final ideas = openingLineIdeas(_uci('d4 d5 Bf4 Nf6 e3 c5 c3 Nc6'));
      expect(_en(ideas, 7), isNot(contains('out of attack')));
      expect(_en(ideas, 7), contains('develops the knight'));
    });

    test('Arabic Fusha / Egyptian registers and LTR isolates', () {
      final ideas = openingLineIdeas(_uci('e4 e5 Nf3'));
      final fusha = ideas[2]!.textFor(CoachRegister.fusha);
      final egy = ideas[2]!.textFor(CoachRegister.egyptian);
      expect(fusha, contains('تطوّر الحصان'));
      expect(fusha, contains('\u2066e5\u2069'));
      expect(egy, contains('بتطلّع الحصان'));
      expect(fusha, isNot(contains('develops')));
    });

    test('illegal lines give no ideas; every idea of a sample is non-empty', () {
      expect(openingLineIdeas(const ['e2e4', 'e2e4']), isEmpty);
      for (final l in [
        'e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 a6',
        'd4 Nf6 c4 g6 Nc3 Bg7 e4 d6 Nf3 O-O',
        'c4 e5 Nc3 Nf6 g3 d5 cxd5 Nxd5 Bg2',
      ]) {
        for (final i in openingLineIdeas(_uci(l))) {
          if (i == null) continue;
          expect(i.en.trim(), isNotEmpty);
          expect(i.fusha.trim(), isNotEmpty);
          expect(i.egy.trim(), isNotEmpty);
        }
      }
    });
  });

  group('curated ideas are true on the board', () {
    test('every curated key is a legal SAN sequence and used by the line', () {
      for (final key in kCuratedOpeningIdeas.keys) {
        final ideas = openingLineIdeas(_uci(key));
        expect(ideas.last?.curated, isTrue, reason: key);
      }
    });

    test('Italian: Bc4 hits f7, which only the king defends', () {
      final p = _after('e4 e5 Nf3 Nc6 Bc4');
      expect(p.board.attacksTo(_s('f7'), Side.white).has(_s('c4')), isTrue);
      final defenders = p.board.attacksTo(_s('f7'), Side.black).squares.toList();
      expect(defenders, [_s('e8')]);
    });

    test('Scotch / Petrov / King\'s Gambit / Queen\'s Gambit targets', () {
      expect(_after('e4 e5 Nf3 Nc6 d4').board.attacksTo(_s('e5'), Side.white).has(_s('d4')), isTrue);
      final petrov = _after('e4 e5 Nf3 Nf6');
      expect(petrov.board.attacksTo(_s('e4'), Side.black).has(_s('f6')), isTrue);
      expect(petrov.board.attacksTo(_s('e5'), Side.black).isEmpty, isTrue, reason: 'e5 left undefended');
      final kg = _after('e4 e5 f4');
      expect(kg.board.attacksTo(_s('f4'), Side.black).has(_s('e5')), isTrue, reason: 'f4 can be taken');
      final qg = _after('d4 d5 c4');
      expect(qg.board.attacksTo(_s('c4'), Side.black).has(_s('d5')), isTrue);
      expect(qg.board.attacksTo(_s('c4'), Side.white).isEmpty, isTrue, reason: 'the pawn is offered');
    });

    test('Sicilian / French / Caro-Kann / KID claims', () {
      expect(_after('e4 c5').board.attacksTo(_s('d4'), Side.black).has(_s('c5')), isTrue);
      for (final l in ['e4 c5 Nf3 d6 d4', 'e4 c5 Nf3 Nc6 d4', 'e4 c5 Nf3 e6 d4']) {
        final p = _after('$l cxd4');
        expect(p.parseSan('Nxd4'), isNotNull, reason: '$l: the knight recaptures');
      }
      // French: ...d5 is playable and then hits e4.
      final fr = _after('e4 e6 d4');
      final frD5 = fr.play(fr.parseSan('d5')!);
      expect(frD5.board.attacksTo(_s('e4'), Side.black).has(_s('d5')), isTrue);
      // Caro-Kann: c6 covers d5.
      expect(_after('e4 c6').board.attacksTo(_s('d5'), Side.black).has(_s('c6')), isTrue);
      // KID: g7 is free for the f8 bishop.
      final kid = _after('d4 Nf6 c4 g6 Nc3');
      expect(kid.parseSan('Bg7'), isNotNull);
    });

    test('Nimzo pins c3 to the king; London bishop would be shut in by e3', () {
      final nimzo = _after('d4 Nf6 c4 e6 Nc3 Bb4');
      expect(between(_s('b4'), _s('e1')).intersect(nimzo.board.occupied).squares.toList(), [_s('c3')]);
      expect(nimzo.board.attacksTo(_s('e4'), Side.white).has(_s('c3')), isTrue);
      final shut = _after('d4 d5 e3');
      expect(
        bishopAttacks(_s('c1'), shut.board.occupied).has(_s('f4')),
        isFalse,
        reason: 'after e3 the c1 bishop cannot reach f4',
      );
    });
  });

  group('trainingMoveIdea', () {
    test('guided explains the next move; otherwise the last one', () {
      final uci = _uci('e4 e5 Nf3');
      expect(trainingMoveIdea(lineMovesUci: uci, cursor: 0, explainNextMove: false), isNull);
      expect(trainingMoveIdea(lineMovesUci: uci, cursor: 0, explainNextMove: true)!.san, 'e4');
      expect(trainingMoveIdea(lineMovesUci: uci, cursor: 2, explainNextMove: false)!.san, 'e5');
      expect(trainingMoveIdea(lineMovesUci: uci, cursor: 2, explainNextMove: true)!.san, 'Nf3');
      expect(trainingMoveIdea(lineMovesUci: uci, cursor: 3, explainNextMove: true), isNull);
    });
  });

  testWidgets('learn phase shows one quiet idea line under the board', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSoundService()),
          openingEngineEvalProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(home: OpeningsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(OpeningsScreen)));
    final line = _line('e4 e5 Nf3 Nc6 Bb5', Side.white);
    container.read(openingsControllerProvider.notifier).startLearnLine(line);
    await tester.pumpAndSettle();

    final idea = find.byKey(const ValueKey('openings_move_idea'));
    expect(idea, findsOneWidget);
    // Guided step: explains the arrow move before it is played.
    expect((tester.widget<Text>(idea)).data, contains('1.e4'));
    expect((tester.widget<Text>(idea)).data, contains('takes space in the centre'));

    // Not awaited: the opponent's reply waits 280 ms of (fake) time.
    final moved = container
        .read(openingsControllerProvider.notifier)
        .onFlashUserMove(NormalMove.fromUci('e2e4'));
    await tester.pump(const Duration(milliseconds: 400));
    await moved;
    await tester.pumpAndSettle();
    expect((tester.widget<Text>(find.byKey(const ValueKey('openings_move_idea')))).data,
        allOf(contains('2.Nf3'), contains('attacks the pawn on e5')));
  });
}
