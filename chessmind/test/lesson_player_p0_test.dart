import 'package:chessmind/data/lotus_courses_loader.dart';
import 'package:chessmind/features/courses/lesson_exercise_logic.dart';
import 'package:chessmind/features/courses/lesson_snippet_rules.dart';
import 'package:chessmind/features/train/placement_and_roadmap.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

/// The 22 `move_to_square` drills of the bundled course (fen, circles,
/// shortest route length). Every one needs 2–4 moves.
const _moveToSquareDrills = <(String, List<String>, int)>[
  ('8/8/8/8/8/8/1R6/8 w - - 0 0', ['b2', 'e5'], 2),
  ('8/8/8/R7/7p/8/8/8 w - - 0 0', ['a5', 'h4'], 2),
  ('8/8/2R5/2P5/8/8/8/8 w - - 0 0', ['c2', 'c6'], 3),
  ('8/4p3/1n2P1R1/8/8/8/8/8 w - - 0 0', ['b6', 'g6'], 3),
  ('8/8/8/8/8/8/1B6/8 w - - 0 0', ['b2', 'f4'], 2),
  ('8/8/6B1/8/8/8/8/8 w - - 0 0', ['e2', 'g6'], 2),
  ('8/8/4pB2/4P3/8/8/8/8 w - - 0 0', ['c3', 'f6'], 3),
  ('8/1r6/8/4p3/4P3/5B2/8/8 w - - 0 0', ['b7', 'f3'], 3),
  ('8/8/8/8/8/2Q5/8/8 w - - 0 0', ['c3', 'g6'], 2),
  ('8/8/8/8/8/5Q2/8/8 w - - 0 0', ['b2', 'f3'], 2),
  ('8/8/6p1/8/8/2Q5/8/8 w - - 0 0', ['c3', 'g6'], 2),
  ('8/8/8/8/8/5P2/5Q2/8 w - - 0 0', ['f2', 'f5'], 2),
  ('8/8/8/8/4p3/2n1P2Q/8/8 w - - 0 0', ['c3', 'h3'], 2),
  ('8/8/8/8/8/2N5/8/8 w - - 0 0', ['c3', 'f4'], 2),
  ('8/8/8/8/1p3N2/8/8/8 w - - 0 0', ['b4', 'f4'], 2),
  ('8/8/8/8/8/3N4/8/8 w - - 0 1', ['d3', 'd4'], 3),
  ('8/8/8/8/3N4/8/8/8 w - - 0 1', ['d4', 'f6'], 4),
  ('8/8/2rp4/8/8/8/3P4/8 w - - 0 0', ['c6', 'd2'], 3),
  ('8/8/2Pp4/8/8/8/8/8 w - - 0 0', ['c6', 'c8'], 2),
  ('8/8/4n3/3rN3/4P3/8/8/8 w - - 0 0', ['e4', 'e8'], 4),
  ('8/6b1/8/8/8/4K3/8/8 w - - 0 0', ['d5', 'e3'], 2),
  ('8/6b1/8/3K4/8/8/8/8 w - - 0 0', ['d5', 'g7'], 3),
];

Map<String, String> _green(List<String> squares) => {
      for (final s in squares) s: 'green',
    };

NormalMove _mv(String uci) => Move.parse(uci)! as NormalMove;

/// Exhaustive "mate in [n]" keys for the side to move.
List<String> _mateKeys(Position pos, int n) {
  final keys = <String>[];
  for (final m in _legal(pos)) {
    if (_forcesMate(pos.play(m), n - 1)) keys.add(m.uci);
  }
  return keys;
}

bool _forcesMate(Position afterMove, int movesLeft) {
  if (afterMove.isCheckmate) return true;
  if (movesLeft <= 0 || afterMove.isGameOver) return false;
  for (final reply in _legal(afterMove)) {
    final p = afterMove.play(reply);
    if (!_legal(p).any((m) => _forcesMate(p.play(m), movesLeft - 1))) {
      return false;
    }
  }
  return true;
}

Iterable<NormalMove> _legal(Position pos) sync* {
  for (final e in pos.legalMoves.entries) {
    for (final to in e.value.squares) {
      final piece = pos.board.pieceAt(e.key)!;
      final promo = piece.role == Role.pawn &&
          (to.rank == Rank.eighth || to.rank == Rank.first);
      yield NormalMove(
        from: e.key,
        to: to,
        promotion: promo ? Role.queen : null,
      );
    }
  }
}

void main() {
  group('move_to_square (route drills)', () {
    test('all 22 reference drills are solvable in the stated number of moves',
        () {
      for (final (fen, circles, expected) in _moveToSquareDrills) {
        final task = MoveToSquareTask.fromSnippet(fen, _green(circles));
        expect(task.pieceSquare, isNotNull, reason: fen);
        expect(task.targets, hasLength(1), reason: fen);
        expect(task.minMoves, expected, reason: fen);
        expect(task.budget, expected + MoveToSquareTask.slack);

        // Replay the route the way the player does: intermediate moves of the
        // designated piece, same side to move, until a target is reached.
        var board = ExerciseBoard.fromFen(fen);
        var piece = task.pieceSquare;
        final route =
            MoveToSquareTask.shortestRoute(board, piece, task.targets)!;
        for (var i = 0; i < route.length; i++) {
          final m = route[i];
          expect(
            MoveToSquareTask.pieceMoves(board, piece)[m.from],
            contains(m.to),
            reason: '$fen step $i',
          );
          expect(board.isLegal(m), isTrue, reason: '$fen step $i');
          final reached = task.targets.contains(m.to);
          expect(reached, i == route.length - 1, reason: fen);
          board = board.play(m, keepTurn: true);
          piece = m.to;
          expect(board.turn, Side.white, reason: 'same side keeps moving');
        }
        expect(snippetIsCompletable(
          SnippetSpec(
            kind: SnippetKind.moveToSquare,
            fen: fen,
            circles: _green(circles),
          ),
        ), isTrue);
      }
    });

    test('first move to the circle is no longer required (rook b2 -> e5)', () {
      const fen = '8/8/8/8/8/8/1R6/8 w - - 0 0';
      final task = MoveToSquareTask.fromSnippet(fen, _green(['b2', 'e5']));
      final start = ExerciseBoard.fromFen(fen);
      // b2-e2 is an intermediate step: still 1 move from the target.
      final after = start.play(_mv('b2e2'), keepTurn: true);
      final rest = MoveToSquareTask.shortestRoute(
        after,
        Square.parse('e2'),
        task.targets,
      );
      expect(rest, hasLength(1));
      expect(1 + rest!.length <= task.budget, isTrue);
    });

    test('wandering beyond the move budget is detected (reset needed)', () {
      const fen = '8/8/8/8/3N4/8/8/8 w - - 0 1'; // knight d4 -> f6 in 4
      final task = MoveToSquareTask.fromSnippet(fen, _green(['d4', 'f6']));
      expect(task.budget, 5);
      var board = ExerciseBoard.fromFen(fen);
      // Nb3, Na1: from a1 the target f6 is still 4 knight moves away.
      board = board.play(_mv('d4b3'), keepTurn: true);
      board = board.play(_mv('b3a1'), keepTurn: true);
      final rest = MoveToSquareTask.shortestRoute(
        board,
        Square.parse('a1'),
        task.targets,
      )!;
      expect(2 + rest.length > task.budget, isTrue);
    });

    test('only the designated (circled) piece may move', () {
      const fen = '8/8/4n3/3rN3/4P3/8/8/8 w - - 0 0';
      final task = MoveToSquareTask.fromSnippet(fen, _green(['e4', 'e8']));
      expect(task.pieceSquare, Square.parse('e4'));
      final moves = MoveToSquareTask.pieceMoves(
        ExerciseBoard.fromFen(fen),
        task.pieceSquare,
      );
      expect(moves.keys, [Square.parse('e4')]);
      expect(moves[Square.parse('e4')], {Square.parse('d5')});
    });
  });

  group('tutorial (kingless) move rules', () {
    test('king may not step onto an attacked square', () {
      final b = ExerciseBoard.fromFen('8/6b1/8/8/8/4K3/8/8 w - - 0 0');
      expect(b.isTutorial, isTrue);
      expect(b.moves[Square.parse('e3')], isNot(contains(Square.parse('d4'))));
      expect(b.moves[Square.parse('e3')], contains(Square.parse('e4')));
    });

    test('in check, only moves that resolve it are legal', () {
      final b = ExerciseBoard.fromFen('8/8/8/8/Kq6/8/8/8 w - - 0 0');
      expect(b.moves, {
        Square.parse('a4')!: {Square.parse('b4')!},
      });
      final block = ExerciseBoard.fromFen('8/8/6B1/8/8/8/r2K4/8 w - - 0 0');
      expect(block.isLegal(_mv('g6c2')), isTrue);
      expect(block.isLegal(_mv('g6h7')), isFalse); // ignores the check
    });

    test('pawns: double step from the start rank and diagonal captures', () {
      final b = ExerciseBoard.fromFen('8/8/2rp4/8/8/8/3P4/8 w - - 0 0');
      expect(
        b.moves[Square.parse('d2')],
        {Square.parse('d3'), Square.parse('d4')},
      );
    });
  });

  group('move_to_play (green arrow enforced)', () {
    test('accepts only the green-arrow move; yellow arrows are context', () {
      const spec = SnippetSpec(
        kind: SnippetKind.moveToPlay,
        fen: '8/8/8/8/Kq6/8/8/8 w - - 0 0',
        arrows: {'a4b4': 'green', 'b4a4': 'yellow'},
      );
      expect(legalAnswerMoves(spec).map((m) => m.uci), ['a4b4']);
      expect(snippetIsCompletable(spec), isTrue);
    });

    test('a different legal move does not match the arrow', () {
      const spec = SnippetSpec(
        kind: SnippetKind.moveToPlay,
        fen: '8/8/4R3/8/8/8/8/8 w - - 0 0',
        arrows: {'e6c6': 'green'},
      );
      final answers = legalAnswerMoves(spec);
      final board = ExerciseBoard.fromFen(spec.fen);
      final other = _mv('e6e2');
      expect(board.isLegal(other), isTrue);
      expect(answers.any((a) => sameFromTo(a, other)), isFalse);
      expect(answers.any((a) => sameFromTo(a, _mv('e6c6'))), isTrue);
    });
  });

  group('key_position (find the move)', () {
    test('is interactive and accepts every legal green arrow', () {
      const spec = SnippetSpec(
        kind: SnippetKind.keyPosition,
        fen: '8/8/8/8/8/3K4/6Q1/3k4 w - - 0 0',
        arrows: {
          'g2d2': 'green',
          'g2f1': 'green',
          'g2g1': 'green',
          'g2h1': 'green',
        },
      );
      expect(snippetIsInteractive(spec), isTrue);
      expect(legalAnswerMoves(spec), hasLength(4));
    });

    test('illegal arrows in the data are ignored, legal ones still count', () {
      const spec = SnippetSpec(
        kind: SnippetKind.keyPosition,
        fen: '8/8/8/8/8/1r4pk/8/3R2K1 w - - 0 0',
        arrows: {
          'd1a1': 'green',
          'd1c1': 'green',
          'd1e1': 'green',
          'e1f1': 'green', // no piece on e1
          'g1h1': 'green',
        },
      );
      expect(legalAnswerMoves(spec).map((m) => m.uci), isNot(contains('e1f1')));
      expect(legalAnswerMoves(spec), hasLength(4));
      expect(snippetIsCompletable(spec), isTrue);
    });

    test('without any legal answer it degrades to a passive slide', () {
      const spec = SnippetSpec(
        kind: SnippetKind.keyPosition,
        fen: '8/8/8/8/8/1r4pk/8/3R2K1 w - - 0 0',
        arrows: {'e1f1': 'green'},
      );
      expect(snippetIsInteractive(spec), isFalse);
      expect(snippetIsCompletable(spec), isTrue);
    });
  });

  group('lesson orientation', () {
    const whitePuzzle = SnippetSpec(
      kind: SnippetKind.puzzle,
      fen: '6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1',
      movesUci: ['a1a8'],
    );
    const blackPuzzle = SnippetSpec(
      kind: SnippetKind.puzzle,
      fen: 'r5k1/5ppp/8/8/8/8/5PPP/6K1 b - - 0 1',
      movesUci: ['a8a1'],
    );
    const blackSlide = SnippetSpec(
      kind: SnippetKind.lesson,
      fen: 'r5k1/5ppp/8/8/8/8/5PPP/6K1 b - - 0 1',
    );

    test('defaults to White and does not follow side to move', () {
      expect(lessonOrientation(const []), Side.white);
      expect(lessonOrientation(const [blackSlide]), Side.white);
      expect(
        lessonOrientation(const [blackSlide, whitePuzzle, blackPuzzle]),
        Side.white,
      );
    });

    test('Black only when every exercise of the lesson is played by Black',
        () {
      expect(
        lessonOrientation(const [blackSlide, blackPuzzle, blackPuzzle]),
        Side.black,
      );
    });
  });

  group('scripted lines (puzzles)', () {
    test('an illegal learner move makes the step uncompletable', () {
      final start = ExerciseBoard.fromFen(
        '6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1',
      );
      expect(scriptedLineIsPlayable(start, ['a1a8']), isTrue);
      expect(scriptedLineIsPlayable(start, ['a1a9x']), isFalse);
      expect(scriptedLineIsPlayable(start, ['b1b8']), isFalse);
      // A malformed opponent reply only ends the step early.
      expect(scriptedLineIsPlayable(start, ['a1a7', 'h1h2']), isTrue);
    });
  });

  group('placement questions', () {
    ProficiencyQuestion q(String id) =>
        kProficiencyQuestions.firstWhere((e) => e.id == id);

    test('Q8 is a genuine, unique back-rank mate in 2', () {
      final pos = Chess.fromSetup(
        Setup.parseFen(q('prof_8_endgame_deflection').fen),
      );
      expect(_mateKeys(pos, 1), isEmpty);
      expect(_mateKeys(pos, 2), ['e1e8']);
      expect(q('prof_8_endgame_deflection').acceptedBestUcis, ['e1e8']);

      final afterCheck = pos.play(_mv('e1e8'));
      expect(_legal(afterCheck).map((m) => m.uci).toList(), ['f2f8']);
      final mate = afterCheck.play(_mv('f2f8')).play(_mv('e8f8'));
      expect(mate.isCheckmate, isTrue);
    });

    test('Q1 accepted move is checkmate', () {
      final p = q('prof_1_backrank');
      final pos = Chess.fromSetup(Setup.parseFen(p.fen));
      expect(_mateKeys(pos, 1), p.acceptedBestUcis);
    });

    test('Q4 only accepts the move that actually wins the bishop', () {
      expect(q('prof_4_hanging_capture').acceptedBestUcis, ['d2d5']);
    });

    test('every accepted placement move is legal', () {
      for (final p in kProficiencyQuestions) {
        final pos = Chess.fromSetup(Setup.parseFen(p.fen));
        for (final uci in p.acceptedBestUcis) {
          expect(pos.isLegal(Move.parse(uci)!), isTrue, reason: p.id);
        }
      }
    });
  });

  // ---- loader-bound helpers (Flutter test environment) ----
  group('courses Continue target', () {
    LotusCourseLesson lesson(String id, List<LotusCourseSnippet> snippets) =>
        LotusCourseLesson(
          id: id,
          chapterId: 'c',
          sectionTitle: 's',
          name: id,
          titleEn: id,
          titleAr: id,
          xpReward: 15,
          snippets: snippets,
        );

    const ok = LotusCourseSnippet(
      type: LotusSnippetType.moveToSquare,
      fen: '8/8/8/8/8/8/1R6/8 w - - 0 0',
      commentEn: '',
      commentAr: '',
      movesUci: [],
      arrows: {},
      circles: {'b2': 'green', 'e5': 'green'},
    );
    const deadEnd = LotusCourseSnippet(
      type: LotusSnippetType.puzzle,
      fen: '6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1',
      commentEn: '',
      commentAr: '',
      movesUci: ['b1b8'],
      arrows: {},
      circles: {},
    );

    test('skips completed and uncompletable lessons', () {
      final lessons = [
        lesson('p0_done', const [ok]),
        lesson('p0_dead', const [deadEnd]),
        lesson('p0_next', const [ok]),
      ];
      expect(lessonIsCompletable(lessons[0]), isTrue);
      expect(lessonIsCompletable(lessons[1]), isFalse);
      expect(nextContinueLesson(lessons, {'p0_done'})?.id, 'p0_next');
      expect(nextContinueLesson(lessons, {'p0_done', 'p0_next'})?.id,
          'p0_dead');
      expect(
        nextContinueLesson(lessons, {'p0_done', 'p0_next', 'p0_dead'}),
        isNull,
      );
    });
  });
}
