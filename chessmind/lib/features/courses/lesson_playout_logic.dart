import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import 'lesson_playout_goals.dart';

/// Pure (Flutter-free) rules for `playable_exercise` lesson steps: the learner
/// plays the snippet position out against the engine until a concrete goal
/// is reached.
///
/// The course data carries no explicit goal for these snippets, so the goal
/// is derived from the material on the board:
///  * [PlayoutGoalKind.mate]: the opponent has a bare king and the learner
///    has mating material → deliver checkmate.
///  * [PlayoutGoalKind.promote]: a pawn ending (at most a lone minor piece
///    besides pawns) where the learner is ahead → promote a pawn (or mate).
///  * [PlayoutGoalKind.advantage]: the learner is clearly ahead → keep the
///    material lead for [PlayoutGoal.moveLimit] moves, or mate / promote.
///  * [PlayoutGoalKind.hold]: equal or worse → hold the position (no net
///    material loss) for [PlayoutGoal.moveLimit] moves; any draw counts.
///    Also for a lone minor piece (no own pawns) against pawns: it cannot
///    win, so stopping the pawns — e.g. capturing the last one into a draw
///    by insufficient material — is the success.
///
/// Positions whose material-based goal contradicts the engine (Stockfish 19,
/// tool/content_audit) carry a verified goal in [kVerifiedPlayoutGoals].
enum PlayoutGoalKind { mate, promote, advantage, hold }

enum PlayoutStatus { ongoing, success, failure }

enum PlayoutReason {
  none,
  checkmate,
  promoted,
  keptAdvantage,
  heldPosition,
  drawHeld,
  gotMated,
  drawn,
  lostMaterial,
  pawnsLost,
  tooSlow,
}

class PlayoutVerdict {
  const PlayoutVerdict(this.status, this.reason);

  static const ongoing = PlayoutVerdict(PlayoutStatus.ongoing, PlayoutReason.none);

  final PlayoutStatus status;
  final PlayoutReason reason;

  bool get isOver => status != PlayoutStatus.ongoing;

  @override
  String toString() => 'PlayoutVerdict($status, $reason)';
}

int _roleValue(Role role) => switch (role) {
      Role.pawn => 1,
      Role.knight => 3,
      Role.bishop => 3,
      Role.rook => 5,
      Role.queen => 9,
      Role.king => 0,
    };

/// Material of [side] in pawn units (P=1, N=B=3, R=5, Q=9).
int materialOf(Board board, Side side) {
  var sum = 0;
  for (final sq in board.bySide(side).squares) {
    final p = board.pieceAt(sq);
    if (p != null) sum += _roleValue(p.role);
  }
  return sum;
}

/// Material lead of [side] over its opponent.
int materialLead(Board board, Side side) =>
    materialOf(board, side) - materialOf(board, side.opposite);

/// Whether [side]'s pieces (pawns excluded) can force mate against a bare
/// king: a queen or rook, or two minor pieces that are not just two knights.
bool hasPieceMatingMaterial(Board board, Side side) {
  final own = board.bySide(side);
  if (own.intersect(board.queens).isNotEmpty) return true;
  if (own.intersect(board.rooks).isNotEmpty) return true;
  final bishops = own.intersect(board.bishops).size;
  final knights = own.intersect(board.knights).size;
  return bishops >= 2 || (bishops >= 1 && knights >= 1);
}

class PlayoutGoal {
  const PlayoutGoal._({
    required this.kind,
    required this.learner,
    required this.startLead,
    required this.moveLimit,
  });

  /// Learner moves allowed to mate / promote before the attempt fails.
  static const int mateMoveLimit = 50;
  static const int promoteMoveLimit = 40;

  /// Learner moves after which keeping the lead / holding counts as success.
  static const int advantageMoves = 30;
  static const int holdMoves = 20;

  factory PlayoutGoal.forPosition(Position pos) {
    final me = pos.turn;
    final b = pos.board;
    final opp = b.bySide(me.opposite);
    final oppNonKing = opp.diff(b.kings);
    final oppPieces = oppNonKing.diff(b.pawns);
    final myPawns = b.bySide(me).intersect(b.pawns);
    final lead = materialLead(b, me);

    final verified = kVerifiedPlayoutGoals[playoutGoalKey(pos)];
    PlayoutGoalKind kind;
    if (verified != null) {
      kind = verified;
    } else if (oppNonKing.isEmpty && hasPieceMatingMaterial(b, me)) {
      kind = PlayoutGoalKind.mate;
    } else if (myPawns.isEmpty &&
        oppNonKing.isNotEmpty &&
        oppPieces.isEmpty &&
        !hasPieceMatingMaterial(b, me)) {
      // Lone minor piece vs pawns: no winning material, stop the pawns.
      kind = PlayoutGoalKind.hold;
    } else if (myPawns.isNotEmpty &&
        oppPieces.isEmpty &&
        lead >= 1 &&
        !hasPieceMatingMaterial(b, me)) {
      // Pawn ending (possibly with a lone minor piece): queen a pawn.
      kind = PlayoutGoalKind.promote;
    } else if (lead >= 2) {
      kind = PlayoutGoalKind.advantage;
    } else {
      kind = PlayoutGoalKind.hold;
    }
    final limit = switch (kind) {
      PlayoutGoalKind.mate => mateMoveLimit,
      PlayoutGoalKind.promote => promoteMoveLimit,
      PlayoutGoalKind.advantage => advantageMoves,
      PlayoutGoalKind.hold => holdMoves,
    };
    return PlayoutGoal._(
      kind: kind,
      learner: me,
      startLead: lead,
      moveLimit: limit,
    );
  }

  final PlayoutGoalKind kind;
  final Side learner;
  final int startLead;

  /// For [PlayoutGoalKind.mate] / [PlayoutGoalKind.promote] the attempt
  /// fails after this many learner moves; for the others reaching it is a
  /// success.
  final int moveLimit;

  /// Reaching [moveLimit] learner moves is a success (not a failure).
  bool get limitIsSuccess =>
      kind == PlayoutGoalKind.advantage || kind == PlayoutGoalKind.hold;

  /// Lowest material lead the learner may keep before the attempt fails.
  int get minLead => switch (kind) {
        PlayoutGoalKind.hold => startLead,
        PlayoutGoalKind.promote => startLead - 1,
        PlayoutGoalKind.mate => startLead - 2,
        // A big lead tolerates one inaccuracy, a small one none.
        PlayoutGoalKind.advantage =>
          math.max(1, startLead - math.max(1, startLead ~/ 3)),
      };

  /// Judges [pos] after a move.
  ///
  /// [afterLearnerMove]: the learner just moved (material and the move count
  /// are only checked then, so a capture can still be answered by a
  /// recapture). [learnerMoves]: learner moves played so far, including the
  /// last one. [ruleDraw]: threefold repetition or the 50-move rule.
  /// [learnerPromoted]: the learner's last move was a promotion.
  PlayoutVerdict judge(
    Position pos, {
    required bool afterLearnerMove,
    required int learnerMoves,
    bool ruleDraw = false,
    bool learnerPromoted = false,
  }) {
    if (pos.isCheckmate) {
      return pos.turn == learner
          ? const PlayoutVerdict(PlayoutStatus.failure, PlayoutReason.gotMated)
          : const PlayoutVerdict(PlayoutStatus.success, PlayoutReason.checkmate);
    }
    if (afterLearnerMove &&
        learnerPromoted &&
        kind != PlayoutGoalKind.mate) {
      return const PlayoutVerdict(PlayoutStatus.success, PlayoutReason.promoted);
    }
    if (pos.isStalemate || pos.isInsufficientMaterial || ruleDraw) {
      return kind == PlayoutGoalKind.hold
          ? const PlayoutVerdict(PlayoutStatus.success, PlayoutReason.drawHeld)
          : const PlayoutVerdict(PlayoutStatus.failure, PlayoutReason.drawn);
    }
    if (!afterLearnerMove) return PlayoutVerdict.ongoing;

    final b = pos.board;
    // Allow tactical checks that temporarily sacrifice material (the check
    // may force mate or material recovery on the very next move).
    if (!pos.isCheck && materialLead(b, learner) < minLead) {
      return const PlayoutVerdict(
        PlayoutStatus.failure,
        PlayoutReason.lostMaterial,
      );
    }
    if (kind == PlayoutGoalKind.promote &&
        b.bySide(learner).intersect(b.pawns).isEmpty) {
      return const PlayoutVerdict(PlayoutStatus.failure, PlayoutReason.pawnsLost);
    }
    if (learnerMoves >= moveLimit) {
      return switch (kind) {
        PlayoutGoalKind.advantage => const PlayoutVerdict(
            PlayoutStatus.success,
            PlayoutReason.keptAdvantage,
          ),
        PlayoutGoalKind.hold => const PlayoutVerdict(
            PlayoutStatus.success,
            PlayoutReason.heldPosition,
          ),
        _ => const PlayoutVerdict(PlayoutStatus.failure, PlayoutReason.tooSlow),
      };
    }
    return PlayoutVerdict.ongoing;
  }
}

/// Key of [kVerifiedPlayoutGoals]: board placement plus side to move.
String playoutGoalKey(Position pos) =>
    '${pos.board.fen} ${pos.turn == Side.white ? 'w' : 'b'}';

/// Threefold-repetition key (placement, side to move, castling, en passant).
String repetitionKey(Position pos) => pos.fen.split(' ').take(4).join(' ');

/// Repetition / 50-move draw given the keys of every position reached so far
/// (including [pos]).
bool isRuleDraw(Position pos, List<String> keys) {
  if (pos.halfmoves >= 100) return true;
  final key = repetitionKey(pos);
  return keys.where((k) => k == key).length >= 3;
}

/// Offline fallback reply when the engine is unavailable: mate if possible,
/// otherwise the most valuable safe-looking capture, otherwise a promotion,
/// otherwise the first legal move. Keeps the exercise playable without an
/// engine. Returns null when there is no legal move.
NormalMove? fallbackReply(Position pos) {
  NormalMove? best;
  var bestScore = -1 << 30;
  for (final e in pos.legalMoves.entries) {
    for (final to in e.value.squares) {
      final piece = pos.board.pieceAt(e.key);
      final isPromo = piece?.role == Role.pawn &&
          (to.rank == Rank.first || to.rank == Rank.eighth);
      final m = NormalMove(
        from: e.key,
        to: to,
        promotion: isPromo ? Role.queen : null,
      );
      if (!pos.isLegal(m)) continue;
      final after = pos.play(m);
      var score = 0;
      if (after.isCheckmate) score += 100000;
      final victim = pos.board.pieceAt(to);
      if (victim != null && victim.color != pos.turn) {
        score += 100 * _roleValue(victim.role);
      }
      if (isPromo) score += 800;
      // Avoid dropping the moved piece to an immediate capture.
      if (after.board.attacksTo(to, after.turn).isNotEmpty) {
        score -= 90 * _roleValue((isPromo ? Role.queen : piece?.role) ?? Role.pawn);
      }
      if (score > bestScore) {
        bestScore = score;
        best = m;
      }
    }
  }
  return best;
}
