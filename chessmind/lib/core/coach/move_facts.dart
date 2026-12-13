/// Verifiable facts about a single chess move, computed with dartchess only.
///
/// Everything the coach says about a hint or a refutation is built from these
/// facts, so it can never claim something that is not true on the board:
/// captures, checks, mates, promotions and attacked pieces are read straight
/// from the position — no heuristics, no guessing.
library;

import 'package:dartchess/dartchess.dart';

/// Conventional material value (king = 100 so it always sorts first).
int pieceValue(Role r) => switch (r) {
      Role.pawn => 1,
      Role.knight => 3,
      Role.bishop => 3,
      Role.rook => 5,
      Role.queen => 9,
      Role.king => 100,
    };

/// Facts about [move] played in [before].
class MoveFacts {
  const MoveFacts({
    required this.before,
    required this.after,
    required this.move,
    required this.san,
    required this.mover,
    required this.role,
    this.captured,
    this.capturedSquare,
    this.capturedWasUndefended = false,
    this.givesCheck = false,
    this.isMate = false,
    this.promotion,
    this.isCastling = false,
    this.attacked,
    this.attackedSquare,
    this.attackedUndefended = false,
  });

  final Position before;
  final Position after;
  final NormalMove move;

  /// Standard algebraic notation (e.g. `Bxf6+`).
  final String san;
  final Side mover;

  /// Role of the moving piece (before promotion).
  final Role role;

  /// Role of the captured piece (en passant included).
  final Role? captured;
  final Square? capturedSquare;

  /// Nothing of the captured piece's side attacked its square before the
  /// capture, i.e. it cannot be recaptured on that square.
  final bool capturedWasUndefended;
  final bool givesCheck;
  final bool isMate;
  final Role? promotion;
  final bool isCastling;

  /// Most valuable enemy piece (not the king) that the moved piece attacks
  /// from its new square and did not attack from its old square.
  final Role? attacked;
  final Square? attackedSquare;

  /// That newly attacked piece has no defender after the move.
  final bool attackedUndefended;

  bool get isCapture => captured != null;
}

/// Normalises [move] for [pos] (castling, missing promotion role) and returns
/// it only when it is legal there.
NormalMove? legalNormalMove(Position pos, Move? move) {
  if (move is! NormalMove) return null;
  var m = move;
  final piece = pos.board.pieceAt(m.from);
  if (piece == null) return null;
  if (piece.role == Role.pawn &&
      m.promotion == null &&
      SquareSet.backranks.has(m.to)) {
    m = NormalMove(from: m.from, to: m.to, promotion: Role.queen);
  }
  final norm = pos.normalizeMove(m);
  if (norm is! NormalMove || !pos.isLegal(norm)) return null;
  return norm;
}

/// Computes [MoveFacts] for [move] in [pos]; null when the move is illegal.
MoveFacts? moveFactsOf(Position pos, Move? move) {
  final m = legalNormalMove(pos, move);
  if (m == null) return null;
  final piece = pos.board.pieceAt(m.from)!;
  final mover = piece.color;
  final enemy = mover.opposite;

  final (after, san) = pos.makeSan(m);

  final target = pos.board.pieceAt(m.to);
  final isCastling =
      piece.role == Role.king && target != null && target.color == mover;

  Role? captured;
  Square? capturedSquare;
  if (target != null && target.color == enemy) {
    captured = target.role;
    capturedSquare = m.to;
  } else if (piece.role == Role.pawn &&
      target == null &&
      m.from.file != m.to.file) {
    // En passant: the captured pawn stands beside the destination.
    captured = Role.pawn;
    capturedSquare = Square.fromCoords(m.to.file, m.from.rank);
  }
  final capturedWasUndefended = capturedSquare != null &&
      pos.board.attacksTo(capturedSquare, enemy).isEmpty &&
      after.board.attacksTo(m.to, enemy).isEmpty;

  Role? attacked;
  Square? attackedSquare;
  var attackedUndefended = false;
  if (!isCastling) {
    final movedPiece = Piece(color: mover, role: m.promotion ?? piece.role);
    final fromAttacks = attacks(piece, m.from, pos.board.occupied);
    final toAttacks = attacks(movedPiece, m.to, after.board.occupied);
    final enemies = after.board.bySide(enemy);
    var bestValue = 0;
    for (final sq in toAttacks.intersect(enemies).squares) {
      if (fromAttacks.has(sq)) continue;
      final r = after.board.roleAt(sq);
      if (r == null || r == Role.king) continue;
      final v = pieceValue(r);
      if (v > bestValue) {
        bestValue = v;
        attacked = r;
        attackedSquare = sq;
      }
    }
    if (attackedSquare != null) {
      attackedUndefended =
          after.board.attacksTo(attackedSquare, enemy).isEmpty;
    }
  }

  return MoveFacts(
    before: pos,
    after: after,
    move: m,
    san: san,
    mover: mover,
    role: piece.role,
    captured: captured,
    capturedSquare: capturedSquare,
    capturedWasUndefended: capturedWasUndefended,
    givesCheck: after.isCheck,
    isMate: after.isCheckmate,
    promotion: m.promotion,
    isCastling: isCastling,
    attacked: attacked,
    attackedSquare: attackedSquare,
    attackedUndefended: attackedUndefended,
  );
}

/// All legal moves of [pos] (promotions expanded to every piece).
Iterable<NormalMove> allLegalMoves(Position pos) sync* {
  for (final entry in pos.legalMoves.entries) {
    final from = entry.key;
    final isPawn = pos.board.roleAt(from) == Role.pawn;
    for (final to in entry.value.squares) {
      if (isPawn && SquareSet.backranks.has(to)) {
        for (final r in const [Role.queen, Role.rook, Role.bishop, Role.knight]) {
          yield NormalMove(from: from, to: to, promotion: r);
        }
      } else {
        yield NormalMove(from: from, to: to);
      }
    }
  }
}

/// A move that checkmates immediately in [pos], if one exists (exhaustive,
/// so the answer is certain).
NormalMove? findMateInOne(Position pos) {
  for (final m in allLegalMoves(pos)) {
    if (pos.play(m).isCheckmate) return m;
  }
  return null;
}

/// The most valuable piece (at least a minor piece) that the side to move in
/// [pos] can capture for free: nothing of the victim's side defends it.
NormalMove? findFreeCapture(Position pos, {int minValue = 3}) {
  NormalMove? best;
  var bestValue = minValue - 1;
  final victimSide = pos.turn.opposite;
  for (final m in allLegalMoves(pos)) {
    final victim = pos.board.pieceAt(m.to);
    if (victim == null || victim.color != victimSide) continue;
    if (victim.role == Role.king) continue;
    final v = pieceValue(victim.role);
    if (v <= bestValue) continue;
    if (pos.board.attacksTo(m.to, victimSide).isNotEmpty) continue;
    best = m;
    bestValue = v;
  }
  return best;
}

/// Plays a UCI line from [pos]; returns the positions after each ply, or null
/// as soon as a move is illegal.
List<Position>? playUciLine(Position pos, List<String> uciLine) {
  final out = <Position>[];
  var cur = pos;
  for (final uci in uciLine) {
    final m = legalNormalMove(cur, Move.parse(uci));
    if (m == null) return null;
    cur = cur.play(m);
    out.add(cur);
  }
  return out;
}
