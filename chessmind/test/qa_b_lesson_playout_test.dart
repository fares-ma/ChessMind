import 'dart:convert';
import 'dart:io';

import 'package:chessmind/features/courses/lesson_playout_logic.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';

Position _pos(String fen) => Chess.fromSetup(Setup.parseFen(fen));

NormalMove _mv(String uci) => Move.parse(uci)! as NormalMove;

/// Every `playable_exercise` snippet of the bundled course.
List<String> _bundledPlayableFens() {
  final bytes = File('assets/data/courses_14ch.json.gz').readAsBytesSync();
  final data = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
  final fens = <String>[];
  for (final ch in data['chapters'] as List) {
    for (final sec in (ch as Map)['sections'] as List) {
      for (final el in (sec as Map)['elements'] as List) {
        final snippets = ((el as Map)['data'] as Map)['snippets'] as List? ?? [];
        for (final sn in snippets) {
          if ((sn as Map)['type'] == 'playable_exercise') {
            fens.add(sn['fen'] as String);
          }
        }
      }
    }
  }
  return fens;
}

void main() {
  group('playable_exercise goal classification', () {
    test('lone king vs queen / rooks is a mate goal', () {
      expect(
        PlayoutGoal.forPosition(_pos('6K1/8/8/8/8/8/1Q6/6k1 w - - 0 1')).kind,
        PlayoutGoalKind.mate,
      );
      expect(
        PlayoutGoal.forPosition(_pos('5K2/8/8/8/8/R6R/5k2/8 w - - 0 1')).kind,
        PlayoutGoalKind.mate,
      );
    });

    test('pawn ending with an extra pawn is a promotion goal', () {
      final g = PlayoutGoal.forPosition(_pos('5k2/5P2/6P1/6K1/8/8/8/8 w - - 0 1'));
      expect(g.kind, PlayoutGoalKind.promote);
      expect(g.limitIsSuccess, isFalse);
    });

    test('full army vs king and pawns is an advantage goal', () {
      final g = PlayoutGoal.forPosition(
        _pos('4k3/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQ - 0 1'),
      );
      expect(g.kind, PlayoutGoalKind.advantage);
      expect(g.startLead, 31);
      expect(g.minLead, lessThan(31));
      expect(g.limitIsSuccess, isTrue);
    });

    test('defending side (K vs K+P, K+P vs Q) holds', () {
      expect(
        PlayoutGoal.forPosition(_pos('8/8/4kp2/8/5K2/8/8/8 w - - 0 1')).kind,
        PlayoutGoalKind.hold,
      );
      expect(
        PlayoutGoal.forPosition(_pos('3K4/2P5/1q5k/8/8/8/8/8 w - - 0 1')).kind,
        PlayoutGoalKind.hold,
      );
    });

    test('every bundled playable exercise gets a sane, playable goal', () {
      final fens = _bundledPlayableFens();
      expect(fens.length, greaterThanOrEqualTo(200));
      final kinds = <PlayoutGoalKind>{};
      for (final fen in fens) {
        final pos = _pos(fen);
        expect(pos.isGameOver, isFalse, reason: fen);
        final g = PlayoutGoal.forPosition(pos);
        kinds.add(g.kind);
        expect(g.learner, pos.turn, reason: fen);
        expect(g.minLead, lessThanOrEqualTo(g.startLead), reason: fen);
        expect(g.moveLimit, greaterThan(0), reason: fen);
        // The start position itself is never already judged as over.
        expect(
          g.judge(pos, afterLearnerMove: true, learnerMoves: 0).isOver,
          isFalse,
          reason: fen,
        );
      }
      expect(kinds, containsAll(PlayoutGoalKind.values));
    });
  });

  group('playable_exercise verdicts', () {
    test('delivering mate succeeds, being mated fails', () {
      final goal = PlayoutGoal.forPosition(_pos('6k1/8/6K1/8/8/8/8/R7 w - - 0 1'));
      final mated = _pos('6k1/8/6K1/8/8/8/8/R7 w - - 0 1').play(_mv('a1a8'));
      expect(
        goal.judge(mated, afterLearnerMove: true, learnerMoves: 1).status,
        PlayoutStatus.success,
      );

      final weMated = _pos('7k/8/8/8/8/8/5PPP/6K1 w - - 0 1');
      // Position where the side to move (learner, White) is mated.
      final backRank = _pos('7k/8/8/8/8/8/5PPP/r5K1 w - - 0 1');
      expect(weMated.isCheckmate, isFalse);
      expect(backRank.isCheckmate, isTrue);
      final asWhite = PlayoutGoal.forPosition(_pos('7k/8/8/8/8/8/5PPP/6K1 w - - 0 1'));
      expect(
        asWhite.judge(backRank, afterLearnerMove: false, learnerMoves: 3).reason,
        PlayoutReason.gotMated,
      );
    });

    test('promotion completes a promote goal', () {
      final start = _pos('5k2/5P2/6P1/6K1/8/8/8/8 w - - 0 1');
      final goal = PlayoutGoal.forPosition(start);
      final afterPromo = _pos('5k2/8/6P1/6K1/8/8/8/8 b - - 0 1');
      expect(
        goal
            .judge(
              afterPromo,
              afterLearnerMove: true,
              learnerMoves: 4,
              learnerPromoted: true,
            )
            .reason,
        PlayoutReason.promoted,
      );
    });

    test('a draw is a success when holding, a failure when mating', () {
      final stalemate = _pos('k7/2Q5/1K6/8/8/8/8/8 b - - 0 1');
      expect(stalemate.isStalemate, isTrue);
      final mateGoal = PlayoutGoal.forPosition(_pos('k7/8/1K6/8/8/8/2Q5/8 w - - 0 1'));
      expect(
        mateGoal.judge(stalemate, afterLearnerMove: true, learnerMoves: 2).reason,
        PlayoutReason.drawn,
      );
      final holdGoal = PlayoutGoal.forPosition(_pos('8/8/4kp2/8/5K2/8/8/8 w - - 0 1'));
      final bare = _pos('8/8/4k3/8/5K2/8/8/8 b - - 0 1');
      expect(
        holdGoal.judge(bare, afterLearnerMove: true, learnerMoves: 5).reason,
        PlayoutReason.drawHeld,
      );
    });

    test('holding N moves without losing material succeeds; losing it fails',
        () {
      final goal = PlayoutGoal.forPosition(_pos('8/8/4kp2/8/5K2/8/8/8 w - - 0 1'));
      final same = _pos('8/8/4kp2/8/4K3/8/8/8 b - - 0 1');
      expect(
        goal.judge(same, afterLearnerMove: true, learnerMoves: 3).isOver,
        isFalse,
      );
      expect(
        goal
            .judge(same, afterLearnerMove: true, learnerMoves: goal.moveLimit)
            .reason,
        PlayoutReason.heldPosition,
      );
      // The opponent promoted and the learner could not take the queen.
      final promoted = _pos('8/8/4k3/8/8/1K6/8/5q2 b - - 0 1');
      expect(
        goal.judge(promoted, afterLearnerMove: true, learnerMoves: 6).reason,
        PlayoutReason.lostMaterial,
      );
      // Material is only judged after the learner's own move.
      expect(
        goal.judge(promoted, afterLearnerMove: false, learnerMoves: 6).isOver,
        isFalse,
      );
    });

    test('mate goal fails when it takes too long', () {
      final goal = PlayoutGoal.forPosition(_pos('6K1/8/8/8/8/8/1Q6/6k1 w - - 0 1'));
      final quiet = _pos('6K1/8/8/8/8/8/2Q5/6k1 b - - 0 1');
      expect(
        goal
            .judge(quiet, afterLearnerMove: true, learnerMoves: goal.moveLimit)
            .reason,
        PlayoutReason.tooSlow,
      );
    });

    test('promote goal fails when the last pawn is gone', () {
      final goal = PlayoutGoal.forPosition(_pos('8/8/2k5/8/8/2PK4/8/8 w - - 0 1'));
      final noPawn = _pos('8/8/8/8/8/2k5/8/3K4 w - - 0 1');
      // (Insufficient material is reported as a draw first.)
      expect(
        goal.judge(noPawn, afterLearnerMove: true, learnerMoves: 4).status,
        PlayoutStatus.failure,
      );
    });

    test('threefold repetition is detected as a rule draw', () {
      final keys = <String>[];
      var pos = _pos('6K1/8/8/8/8/8/1Q6/6k1 w - - 0 1');
      keys.add(repetitionKey(pos));
      for (final uci in ['b2b3', 'g1h2', 'b3b2', 'h2g1', 'b2b3', 'g1h2', 'b3b2', 'h2g1']) {
        pos = pos.play(_mv(uci));
        keys.add(repetitionKey(pos));
      }
      expect(isRuleDraw(pos, keys), isTrue);
    });
  });

  group('offline fallback reply', () {
    test('takes a mate in one and grabs a hanging queen', () {
      final mateIn1 = _pos('6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1');
      final m = fallbackReply(mateIn1)!;
      expect(mateIn1.play(m).isCheckmate, isTrue);

      final hanging = _pos('4k3/8/8/3q4/8/8/8/3RK3 w - - 0 1');
      expect(fallbackReply(hanging)!.uci, 'd1d5');
    });

    test('always returns a legal move while one exists', () {
      for (final fen in _bundledPlayableFens().take(60)) {
        final pos = _pos(fen);
        final m = fallbackReply(pos);
        expect(m, isNotNull, reason: fen);
        expect(pos.isLegal(m!), isTrue, reason: fen);
      }
    });
  });
}
