import 'package:dartchess/dartchess.dart';

import '../../core/coach/coach_text.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import 'game_review_service.dart';

/// What the engine's punishing reply does to the player who erred.
enum PunishMotif {
  /// Takes a piece that had no defender.
  freePiece,

  /// A cheaper piece takes a more valuable one.
  cheaperAttacker,

  /// One move attacks two of the player's pieces, and the engine line then
  /// takes one of them.
  fork,

  /// Starts a forced mate.
  mate,

  /// The reply is known, but no simple motif could be proven.
  none,
}

/// Recurring mistake patterns (also the keys of the pattern statistics).
enum MistakeTag {
  hangingPiece,
  fork,
  backRank,
  kingSafety,
  missedMate,
  endgame;

  /// Matching puzzle theme id in `puzzle_theme_catalog.dart`.
  String get puzzleTheme => switch (this) {
        MistakeTag.hangingPiece => 'hangingPiece',
        MistakeTag.fork => 'fork',
        MistakeTag.backRank => 'backRankMate',
        MistakeTag.kingSafety => 'exposedKing',
        MistakeTag.missedMate => 'mate',
        MistakeTag.endgame => 'endgame',
      };

  /// Priority when one mistake has several tags (lower = reported first).
  int get priority => switch (this) {
        MistakeTag.backRank => 0,
        MistakeTag.missedMate => 1,
        MistakeTag.kingSafety => 2,
        MistakeTag.fork => 3,
        MistakeTag.hangingPiece => 4,
        MistakeTag.endgame => 5,
      };

  static MistakeTag? fromName(String? raw) {
    for (final t in MistakeTag.values) {
      if (t.name == raw) return t;
    }
    return null;
  }
}

/// A piece on a square (target of a fork, a lost piece, ...).
class PieceOnSquare {
  const PieceOnSquare(this.role, this.square);
  final Role role;
  final Square square;
}

/// One legal ply of an engine line.
class LineStep {
  const LineStep({
    required this.move,
    required this.san,
    required this.uci,
    required this.after,
    required this.captured,
    required this.capturedOn,
    required this.moverRole,
  });

  final Move move;
  final String san;
  final String uci;
  final Position after;
  final Role? captured;
  final Square? capturedOn;
  final Role moverRole;
}

/// Facts about one judged move, every one derived from the board and the
/// engine lines (never from generic text).
class MistakeFacts {
  const MistakeFacts({
    required this.playedSan,
    required this.mover,
    required this.bestSan,
    required this.bestUci,
    required this.punishLine,
    required this.bestLine,
    required this.motif,
    required this.lostPiece,
    required this.capturerRole,
    required this.forkTargets,
    required this.mateAgainstIn,
    required this.lineMates,
    required this.backRankMate,
    required this.missedMateIn,
    required this.moverLost,
    required this.opponentLost,
    required this.materialNet,
    required this.settledPlies,
    required this.bestIsMate,
    required this.bestGivesCheck,
    required this.bestSavesByMoving,
    required this.bestProtects,
    required this.bestForkTargets,
    required this.bestWins,
    required this.bestMaterialNet,
    required this.staticHanging,
    required this.evalBestForMover,
    required this.evalPlayedForMover,
    required this.isEndgame,
  });

  final String playedSan;
  final Side mover;
  final String? bestSan;
  final String? bestUci;

  /// Legal plies of the opponent's best line after the played move.
  final List<LineStep> punishLine;

  /// Legal plies of the engine's best line from the position before.
  final List<LineStep> bestLine;
  final PunishMotif? motif;
  final PieceOnSquare? lostPiece;
  final Role? capturerRole;
  final List<PieceOnSquare> forkTargets;

  /// Opponent mates in this many moves after the played move.
  final int? mateAgainstIn;

  /// The punishing line itself ends in checkmate.
  final bool lineMates;
  final bool backRankMate;

  /// The player had a forced mate in this many moves and lost it.
  final int? missedMateIn;

  /// Material change after the settled part of the punishing line.
  final List<Role> moverLost;
  final List<Role> opponentLost;

  /// Player's material balance change vs. before the move (pawn units);
  /// null when the line never reaches a quiet point.
  final int? materialNet;
  final int settledPlies;
  final bool bestIsMate;
  final bool bestGivesCheck;
  final bool bestSavesByMoving;
  final bool bestProtects;
  final List<PieceOnSquare> bestForkTargets;
  final List<Role> bestWins;
  final int? bestMaterialNet;

  /// Board-only fact used when no engine line is known: a piece of the
  /// player that is attacked and insufficiently defended after the move.
  final PieceOnSquare? staticHanging;
  final int? evalBestForMover;
  final int? evalPlayedForMover;
  final bool isEndgame;

  bool get hasPunishLine => punishLine.isNotEmpty;

  /// Recurring-pattern tags of this mistake (empty = no clear pattern).
  List<MistakeTag> get tags {
    final out = <MistakeTag>{};
    if (backRankMate) out.add(MistakeTag.backRank);
    if (missedMateIn != null) out.add(MistakeTag.missedMate);
    if (mateAgainstIn != null && !backRankMate) out.add(MistakeTag.kingSafety);
    if (motif == PunishMotif.fork || bestForkTargets.isNotEmpty) {
      out.add(MistakeTag.fork);
    }
    if (motif == PunishMotif.freePiece || motif == PunishMotif.cheaperAttacker) {
      out.add(MistakeTag.hangingPiece);
    }
    if (out.isEmpty && isEndgame) out.add(MistakeTag.endgame);
    final list = out.toList()..sort((a, b) => a.priority.compareTo(b.priority));
    return list;
  }

  MistakeTag? get primaryTag {
    final t = tags;
    return t.isEmpty ? null : t.first;
  }
}

class MistakeWhyService {
  const MistakeWhyService._();

  /// Longest prefix of an engine line we accept as evidence of material.
  static const int kMaxSettledPlies = 6;

  /// Longest punishing line we walk to see the mate on the board.
  static const int kMaxMateLinePlies = 11;

  static int value(Role r) => switch (r) {
        Role.pawn => 1,
        Role.knight => 3,
        Role.bishop => 3,
        Role.rook => 5,
        Role.queen => 9,
        Role.king => 0,
      };

  static int material(Board b, Side side) {
    var sum = 0;
    for (final sq in b.bySide(side).squares) {
      final r = b.roleAt(sq);
      if (r != null) sum += value(r);
    }
    return sum;
  }

  static Map<Role, int> roleCounts(Board b, Side side) {
    final out = <Role, int>{};
    for (final sq in b.bySide(side).squares) {
      final r = b.roleAt(sq);
      if (r == null || r == Role.king) continue;
      out[r] = (out[r] ?? 0) + 1;
    }
    return out;
  }

  /// Endgame: at most 6 knights/bishops/rooks/queens left on the board.
  static bool isEndgamePosition(Position pos) {
    var pieces = 0;
    for (final sq in pos.board.occupied.squares) {
      final r = pos.board.roleAt(sq);
      if (r != null && r != Role.pawn && r != Role.king) pieces++;
    }
    return pieces <= 6;
  }

  /// Plays [uci] from [start] while every move is legal.
  static List<LineStep> walkLine(Position start, List<String> uci, {int maxPlies = 12}) {
    final out = <LineStep>[];
    var cur = start;
    for (final raw in uci.take(maxPlies)) {
      final parsed = Move.parse(raw);
      if (parsed == null) break;
      final norm = parsed is NormalMove ? cur.normalizeMove(parsed) : parsed;
      if (!cur.isLegal(norm)) break;
      Role? captured;
      Square? capturedOn;
      Role moverRole = Role.pawn;
      if (norm is NormalMove) {
        final piece = cur.board.pieceAt(norm.from);
        moverRole = piece?.role ?? Role.pawn;
        final target = cur.board.pieceAt(norm.to);
        if (target != null && target.color != cur.turn) {
          captured = target.role;
          capturedOn = norm.to;
        } else if (moverRole == Role.pawn && norm.from.file != norm.to.file && target == null) {
          captured = Role.pawn; // en passant
          capturedOn = norm.to;
        }
      }
      final (next, san) = cur.makeSan(norm);
      out.add(LineStep(
        move: norm,
        san: san,
        uci: norm.uci,
        after: next,
        captured: captured,
        capturedOn: capturedOn,
        moverRole: moverRole,
      ));
      cur = next;
    }
    return out;
  }

  /// Index (number of plies) of the furthest "quiet" point of [line] within
  /// [kMaxSettledPlies]: the next ply of the line exists and is not a capture
  /// (so no piece is still hanging in the middle of an exchange). Returns 0
  /// when there is none.
  static int settledPlies(List<LineStep> line) {
    var best = 0;
    final limit = line.length < kMaxSettledPlies ? line.length : kMaxSettledPlies;
    for (var k = 1; k <= limit; k++) {
      final hasNext = k < line.length;
      if (hasNext && line[k].captured == null && !line[k - 1].after.isCheck) {
        best = k;
      }
      if (!hasNext && line[k - 1].after.isCheckmate) best = k;
    }
    return best;
  }

  static ({List<Role> moverLost, List<Role> oppLost, int net})? _materialDiff(
    Position before,
    Position after,
    Side mover,
  ) {
    final enemy = mover.opposite;
    final mb = roleCounts(before.board, mover);
    final ma = roleCounts(after.board, mover);
    final eb = roleCounts(before.board, enemy);
    final ea = roleCounts(after.board, enemy);
    final moverLost = <Role>[];
    final oppLost = <Role>[];
    for (final r in const [Role.queen, Role.rook, Role.bishop, Role.knight, Role.pawn]) {
      final dm = (mb[r] ?? 0) - (ma[r] ?? 0);
      final de = (eb[r] ?? 0) - (ea[r] ?? 0);
      // A promotion makes a count grow: the role list would be wrong, so we
      // only report the net number in that case.
      if (dm < 0 || de < 0) {
        final net = (material(after.board, mover) - material(after.board, enemy)) -
            (material(before.board, mover) - material(before.board, enemy));
        return (moverLost: const <Role>[], oppLost: const <Role>[], net: net);
      }
      for (var i = 0; i < dm; i++) {
        moverLost.add(r);
      }
      for (var i = 0; i < de; i++) {
        oppLost.add(r);
      }
    }
    final net = (material(after.board, mover) - material(after.board, enemy)) -
        (material(before.board, mover) - material(before.board, enemy));
    return (moverLost: moverLost, oppLost: oppLost, net: net);
  }

  /// Pieces of [victim] (value ≥ 3, or the king when in check) attacked by
  /// the piece standing on [from].
  static List<PieceOnSquare> _attackedTargets(Board b, Square from, Side victim) {
    final piece = b.pieceAt(from);
    if (piece == null) return const [];
    final hits = attacks(piece, from, b.occupied) & b.bySide(victim);
    final out = <PieceOnSquare>[];
    for (final sq in hits.squares) {
      final r = b.roleAt(sq);
      if (r == null) continue;
      if (r == Role.king || value(r) >= 3) out.add(PieceOnSquare(r, sq));
    }
    out.sort((a, b) => _rank(b.role).compareTo(_rank(a.role)));
    return out;
  }

  static int _rank(Role r) => r == Role.king ? 100 : value(r);

  /// A fork is only claimed when the line itself later takes one of the
  /// attacked pieces with the forking side.
  static List<PieceOnSquare> _provenFork(List<LineStep> line, Side forker) {
    if (line.isEmpty) return const [];
    final first = line.first;
    if (first.move is! NormalMove) return const [];
    final dest = (first.move as NormalMove).to;
    final victim = forker.opposite;
    final targets = _attackedTargets(first.after.board, dest, victim);
    final nonKing = targets.where((t) => t.role != Role.king).toList();
    if (targets.length < 2 || nonKing.isEmpty) return const [];
    final targetSquares = nonKing.map((t) => t.square).toSet();
    // Plies 3 and 5 (indices 2, 4) are the forker's follow-up moves; the
    // attacked piece may also have moved away and been caught elsewhere, so
    // accept a capture of the same role too.
    for (final i in const [2, 4]) {
      if (i >= line.length) break;
      final step = line[i];
      if (step.captured == null || step.capturedOn == null) continue;
      if (targetSquares.contains(step.capturedOn) ||
          nonKing.any((t) => t.role == step.captured)) {
        return targets.take(2).toList();
      }
    }
    return const [];
  }

  static int? _forMover(EngineEvaluation e, Side mover) {
    if (e.centipawns == null && e.mateIn == null) return null;
    final v = e.effectiveCentipawns();
    return mover == Side.white ? v : -v;
  }

  /// Computes the facts of [move]. [punishPv] is the engine line from the
  /// position after the move (the opponent to play), [bestPv] the engine line
  /// from the position before (the player to play). Both default to the PVs
  /// stored in the review.
  static MistakeFacts? compute(
    AnalyzedMove move, {
    List<String>? punishPv,
    List<String>? bestPv,
  }) {
    try {
      final before = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      final after = Chess.fromSetup(Setup.parseFen(move.fenAfter));
      final mover = move.moverSide;
      final enemy = mover.opposite;

      // ---- best move + best line
      String? bestSan;
      String? bestUci;
      var bestLine = <LineStep>[];
      final rawBest = move.bestMoveUci;
      if (rawBest != null && !isSameMove(before, rawBest, move.uci)) {
        var pv = bestPv ?? move.evalBefore.pv;
        if (pv.isEmpty || !isSameMove(before, pv.first, rawBest)) pv = [rawBest];
        bestLine = walkLine(before, pv, maxPlies: kMaxMateLinePlies);
        if (bestLine.isNotEmpty) {
          bestSan = bestLine.first.san;
          bestUci = bestLine.first.uci;
        }
      }

      // ---- punishing line
      final pPv = punishPv ?? move.evalAfter.pv;
      final punishLine = pPv.isEmpty
          ? <LineStep>[]
          : walkLine(after, pPv, maxPlies: kMaxMateLinePlies);

      // ---- mate facts (mate distances are from White's point of view)
      bool forMoverMate(int? m) => m != null && m != 0 && (mover == Side.white ? m > 0 : m < 0);
      bool forEnemyMate(int? m) => m != null && m != 0 && (mover == Side.white ? m < 0 : m > 0);
      final mb = move.evalBefore.mateIn;
      final ma = move.evalAfter.mateIn;
      final mateAgainstIn = forEnemyMate(ma) && !forEnemyMate(mb) ? ma!.abs() : null;
      final missedMateIn = forMoverMate(mb) && !forMoverMate(ma) && !after.isCheckmate
          ? mb!.abs()
          : null;

      // ---- does the punishing line itself mate? back rank?
      var lineMates = false;
      var backRank = false;
      if (punishLine.isNotEmpty && punishLine.last.after.isCheckmate) {
        final last = punishLine.last;
        // The mated side must be the player (the opponent delivers mate).
        if (last.after.turn == mover) {
          lineMates = true;
          final k = last.after.board.kingOf(mover);
          final backRankIdx = mover == Side.white ? Rank.first : Rank.eighth;
          if (k != null && k.rank == backRankIdx) {
            final checkers = last.after.board.attacksTo(k, enemy);
            backRank = checkers.isNotEmpty &&
                checkers.squares.every((sq) {
                  final r = last.after.board.roleAt(sq);
                  return (r == Role.rook || r == Role.queen) && sq.rank == backRankIdx;
                });
          }
        }
      }

      // ---- motif of the first punishing move
      PunishMotif? motif;
      PieceOnSquare? lost;
      Role? capturerRole;
      var forkTargets = const <PieceOnSquare>[];
      if (punishLine.isNotEmpty) {
        final first = punishLine.first;
        if (mateAgainstIn != null || lineMates) {
          motif = PunishMotif.mate;
        } else if (first.captured != null && first.capturedOn != null && first.captured != Role.pawn) {
          final sq = first.capturedOn!;
          final defenders = after.board.attacksTo(sq, mover);
          if (defenders.isEmpty) {
            motif = PunishMotif.freePiece;
          } else if (value(first.captured!) > value(first.moverRole) &&
              first.moverRole != Role.king) {
            motif = PunishMotif.cheaperAttacker;
          }
          if (motif != null) {
            lost = PieceOnSquare(first.captured!, sq);
            capturerRole = first.moverRole;
          }
        }
        if (motif == null) {
          forkTargets = _provenFork(punishLine, enemy);
          if (forkTargets.isNotEmpty) motif = PunishMotif.fork;
        }
        motif ??= PunishMotif.none;
      }

      // ---- material after the settled punishing line
      List<Role> moverLost = const [];
      List<Role> oppLost = const [];
      int? net;
      final settled = settledPlies(punishLine);
      if (settled > 0) {
        final diff = _materialDiff(before, punishLine[settled - 1].after, mover);
        if (diff != null) {
          moverLost = diff.moverLost;
          oppLost = diff.oppLost;
          net = diff.net;
        }
      }

      // ---- better move ideas
      var bestIsMate = false;
      var bestGivesCheck = false;
      var savesByMoving = false;
      var protects = false;
      var bestFork = const <PieceOnSquare>[];
      var bestWins = const <Role>[];
      int? bestNet;
      if (bestLine.isNotEmpty) {
        final b0 = bestLine.first;
        bestIsMate = b0.after.isCheckmate;
        bestGivesCheck = !bestIsMate && b0.after.isCheck;
        final lostSq = lost?.square;
        final playedTo = move.move is NormalMove ? (move.move as NormalMove).to : null;
        if (lostSq != null && lostSq != playedTo) {
          final pieceBefore = before.board.pieceAt(lostSq);
          if (pieceBefore != null && pieceBefore.color == mover && pieceBefore.role == lost!.role) {
            final bm = b0.move;
            if (bm is NormalMove && bm.from == lostSq) {
              savesByMoving = true;
            } else {
              final ab = b0.after.board;
              final still = ab.pieceAt(lostSq);
              if (still != null && still.color == mover) {
                final attackers = ab.attacksTo(lostSq, enemy);
                final defenders = ab.attacksTo(lostSq, mover);
                if (attackers.isNotEmpty && defenders.isNotEmpty && before.board.attacksTo(lostSq, mover).isEmpty) {
                  protects = true;
                }
              }
            }
          }
        }
        bestFork = _provenFork(bestLine, mover);
        final bSettled = settledPlies(bestLine);
        if (bSettled > 0) {
          final diff = _materialDiff(before, bestLine[bSettled - 1].after, mover);
          if (diff != null) {
            bestNet = diff.net;
            if (diff.net >= 2) bestWins = diff.oppLost;
          }
        }
      }

      // ---- board-only fallback (no engine line known)
      PieceOnSquare? staticHanging;
      if (punishLine.isEmpty) {
        staticHanging = _staticHanging(before, after, move, mover);
      }

      return MistakeFacts(
        playedSan: move.san,
        mover: mover,
        bestSan: bestSan,
        bestUci: bestUci,
        punishLine: punishLine,
        bestLine: bestLine,
        motif: motif,
        lostPiece: lost,
        capturerRole: capturerRole,
        forkTargets: forkTargets,
        mateAgainstIn: mateAgainstIn,
        lineMates: lineMates,
        backRankMate: backRank,
        missedMateIn: missedMateIn,
        moverLost: moverLost,
        opponentLost: oppLost,
        materialNet: net,
        settledPlies: settled,
        bestIsMate: bestIsMate,
        bestGivesCheck: bestGivesCheck,
        bestSavesByMoving: savesByMoving,
        bestProtects: protects,
        bestForkTargets: bestFork,
        bestWins: bestWins,
        bestMaterialNet: bestNet,
        staticHanging: staticHanging,
        evalBestForMover: _forMover(move.evalBefore, mover),
        evalPlayedForMover: _forMover(move.evalAfter, mover),
        isEndgame: isEndgamePosition(before),
      );
    } catch (_) {
      return null;
    }
  }

  /// Most valuable piece of the player (value ≥ 3, or the moved piece) that is
  /// attacked and undefended, or attacked by a cheaper piece.
  static PieceOnSquare? _staticHanging(Position before, Position after, AnalyzedMove move, Side mover) {
    final b = after.board;
    final dest = move.move is NormalMove ? (move.move as NormalMove).to : null;
    PieceOnSquare? best;
    var bestScore = -1;
    for (final sq in b.bySide(mover).squares) {
      final r = b.roleAt(sq);
      if (r == null || r == Role.king) continue;
      if (value(r) < 3 && sq != dest) continue;
      final attackers = b.attacksTo(sq, mover.opposite);
      if (attackers.isEmpty) continue;
      final defenders = b.attacksTo(sq, mover);
      var minAtt = 100;
      for (final a in attackers.squares) {
        final ar = b.roleAt(a);
        if (ar != null) {
          final v = ar == Role.king ? 100 : value(ar);
          if (v < minAtt) minAtt = v;
        }
      }
      final hanging = defenders.isEmpty || minAtt < value(r);
      if (!hanging) continue;
      final score = value(r) * 10 + (sq == dest ? 5 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = PieceOnSquare(r, sq);
      }
    }
    return best;
  }
}

/// Turns [MistakeFacts] into short plain sentences (Fusha / Egyptian /
/// English). A sentence is only produced when its fact was established.
class MistakeWhyText {
  const MistakeWhyText._();

  static String _n(String s, CoachRegister r) =>
      r == CoachRegister.english ? s : AppStrings.bidiLtr(s);

  static String pieceName(Role role, CoachRegister r) => switch (r) {
        CoachRegister.english => switch (role) {
            Role.pawn => 'pawn',
            Role.knight => 'knight',
            Role.bishop => 'bishop',
            Role.rook => 'rook',
            Role.queen => 'queen',
            Role.king => 'king',
          },
        CoachRegister.fusha => switch (role) {
            Role.pawn => 'البيدق',
            Role.knight => 'الحصان',
            Role.bishop => 'الفيل',
            Role.rook => 'الرخ',
            Role.queen => 'الوزير',
            Role.king => 'الملك',
          },
        CoachRegister.egyptian => switch (role) {
            Role.pawn => 'العسكري',
            Role.knight => 'الحصان',
            Role.bishop => 'الفيل',
            Role.rook => 'الطابية',
            Role.queen => 'الوزير',
            Role.king => 'الملك',
          },
      };

  /// Indefinite name with a count ("a knight", "2 pawns", "حصان", "2 بيادق").
  static String _counted(Role role, int count, CoachRegister r) {
    switch (r) {
      case CoachRegister.english:
        final base = pieceName(role, r);
        return count == 1 ? 'a $base' : '$count ${base}s';
      case CoachRegister.fusha:
        final one = switch (role) {
          Role.pawn => 'بيدق',
          Role.knight => 'حصان',
          Role.bishop => 'فيل',
          Role.rook => 'رخ',
          Role.queen => 'وزير',
          Role.king => 'ملك',
        };
        final many = switch (role) {
          Role.pawn => 'بيادق',
          Role.knight => 'أحصنة',
          Role.bishop => 'أفيال',
          Role.rook => 'رخاخ',
          Role.queen => 'وزراء',
          Role.king => 'ملوك',
        };
        return count == 1 ? one : '$count $many';
      case CoachRegister.egyptian:
        final one = switch (role) {
          Role.pawn => 'عسكري',
          Role.knight => 'حصان',
          Role.bishop => 'فيل',
          Role.rook => 'طابية',
          Role.queen => 'وزير',
          Role.king => 'ملك',
        };
        final many = switch (role) {
          Role.pawn => 'عساكر',
          Role.knight => 'أحصنة',
          Role.bishop => 'أفيال',
          Role.rook => 'طوابي',
          Role.queen => 'وزراء',
          Role.king => 'ملوك',
        };
        return count == 1 ? one : '$count $many';
    }
  }

  static String roleList(List<Role> roles, CoachRegister r) {
    final counts = <Role, int>{};
    for (final x in roles) {
      counts[x] = (counts[x] ?? 0) + 1;
    }
    final parts = [
      for (final role in const [Role.queen, Role.rook, Role.bishop, Role.knight, Role.pawn])
        if ((counts[role] ?? 0) > 0) _counted(role, counts[role]!, r),
    ];
    if (parts.isEmpty) return '';
    if (r == CoachRegister.english) {
      if (parts.length == 1) return parts.first;
      return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
    }
    return parts.join(' و');
  }

  static String lineSan(List<LineStep> line, int plies) =>
      line.take(plies).map((s) => s.san).join(' ');

  /// Signed eval for the player (`+0.3`, `-2.1`) or a mate phrase.
  static String evalText(int? cp, int? mateForMover, CoachRegister r) {
    if (mateForMover != null && mateForMover != 0) {
      final n = mateForMover.abs();
      final nn = _n('$n', r);
      if (mateForMover > 0) {
        return coachTextFor(r, fusha: 'مات في $nn لصالحك', egy: 'مات في $nn لصالحك', en: 'mate in $n for you');
      }
      return coachTextFor(r, fusha: 'مات في $nn ضدك', egy: 'مات في $nn عليك', en: 'mate in $n against you');
    }
    if (cp == null) return '';
    final p = cp / 100.0;
    final s = '${p >= 0 ? '+' : '-'}${p.abs().toStringAsFixed(1)}';
    return _n(s, r);
  }

  static int? _mateForMover(int? whiteMate, Side mover) {
    if (whiteMate == null || whiteMate == 0) return null;
    return mover == Side.white ? whiteMate : -whiteMate;
  }

  /// The verdict lead ("Nxe5 is a mistake.").
  static String lead(AnalyzedMove move, CoachRegister r) {
    final s = _n(move.san, r);
    return switch (move.classification) {
      MoveClassification.blunder => coachTextFor(r,
          fusha: 'النقلة $s خطأ فادح.', egy: 'الحركة $s غلطة كبيرة.', en: '${move.san} is a blunder.'),
      MoveClassification.mistake => coachTextFor(r,
          fusha: 'النقلة $s خطأ.', egy: 'الحركة $s غلطة.', en: '${move.san} is a mistake.'),
      MoveClassification.inaccuracy => coachTextFor(r,
          fusha: 'النقلة $s غير دقيقة.', egy: 'الحركة $s مش دقيقة.', en: '${move.san} is an inaccuracy.'),
      _ => '',
    };
  }

  /// "Why" sentences for a confident inaccuracy / mistake / blunder.
  static List<String> sentences(AnalyzedMove move, MistakeFacts f, CoachRegister r) {
    final out = <String>[];
    final mover = f.mover;

    // 1. The punishing reply and what it does.
    if (f.hasPunishLine) {
      final p = f.punishLine.first.san;
      final pp = _n(p, r);
      switch (f.motif) {
        case PunishMotif.mate:
          final n = f.mateAgainstIn;
          if (n != null) {
            final nn = _n('$n', r);
            out.add(coachTextFor(r,
                fusha: 'رد الخصم $pp يبدأ كش مات إجباريًا: مات في $nn.',
                egy: 'رد الخصم $pp بيبدأ كش مات إجباري: مات في $nn.',
                en: 'The reply $p starts a forced mate in $n.'));
          } else {
            final line = _n(lineSan(f.punishLine, f.punishLine.length), r);
            out.add(coachTextFor(r,
                fusha: 'رد الخصم $pp ينتهي بكش مات: $line.',
                egy: 'رد الخصم $pp بيخلص بكش مات: $line.',
                en: 'The reply $p ends in checkmate: ${lineSan(f.punishLine, f.punishLine.length)}.'));
          }
          if (f.backRankMate) {
            out.add(coachTextFor(r,
                fusha: 'ملكك محبوس في الصف الأخير.',
                egy: 'ملكك محبوس في الصف الأخير.',
                en: 'Your king is trapped on the back rank.'));
          }
        case PunishMotif.freePiece:
          final piece = pieceName(f.lostPiece!.role, r);
          final sq = _n(f.lostPiece!.square.name, r);
          out.add(coachTextFor(r,
              fusha: 'رد الخصم $pp يأخذ $piece في $sq مجانًا، لأنه بلا حماية.',
              egy: 'رد الخصم $pp بياخد $piece اللي في $sq ببلاش، لأنه من غير حماية.',
              en: 'The reply $p takes your $piece on ${f.lostPiece!.square.name} for free: it had no defender.'));
        case PunishMotif.cheaperAttacker:
          final piece = pieceName(f.lostPiece!.role, r);
          final cap = pieceName(f.capturerRole!, r);
          final sq = _n(f.lostPiece!.square.name, r);
          out.add(coachTextFor(r,
              fusha: 'رد الخصم $pp: $cap يأخذ $piece في $sq، أي قطعة أرخص تأخذ قطعة أثمن.',
              egy: 'رد الخصم $pp: $cap بياخد $piece اللي في $sq، يعني قطعة أرخص بتاخد قطعة أغلى.',
              en: 'The reply $p: their $cap takes your $piece on ${f.lostPiece!.square.name}, a cheaper piece for a more valuable one.'));
        case PunishMotif.fork:
          final a = f.forkTargets[0];
          final b = f.forkTargets[1];
          final an = pieceName(a.role, r);
          final bn = pieceName(b.role, r);
          final asq = _n(a.square.name, r);
          final bsq = _n(b.square.name, r);
          out.add(coachTextFor(r,
              fusha: 'رد الخصم $pp يهاجم $an في $asq و$bn في $bsq في وقت واحد (شوكة).',
              egy: 'رد الخصم $pp بيهاجم $an اللي في $asq و$bn اللي في $bsq في نفس الوقت (شوكة).',
              en: 'The reply $p attacks your ${pieceName(a.role, r)} on ${a.square.name} and your ${pieceName(b.role, r)} on ${b.square.name} at once (a fork).'));
        case PunishMotif.none:
        case null:
          out.add(coachTextFor(r,
              fusha: 'أفضل رد للخصم هو $pp.',
              egy: 'أحسن رد للخصم هو $pp.',
              en: 'The opponent\'s best reply is $p.'));
      }

      // 2. Material after the settled part of the line.
      final net = f.materialNet;
      if (net != null && net <= -1 && f.motif != PunishMotif.mate && f.moverLost.isNotEmpty) {
        final line = lineSan(f.punishLine, f.settledPlies);
        final ln = _n(line, r);
        final lostTxt = roleList(f.moverLost, r);
        final gotTxt = roleList(f.opponentLost, r);
        if (gotTxt.isEmpty) {
          out.add(coachTextFor(r,
              fusha: 'بعد السطر $ln تكون خسارتك: $lostTxt.',
              egy: 'بعد السطر $ln هتخسر $lostTxt.',
              en: 'After $line, you lose $lostTxt.'));
        } else {
          out.add(coachTextFor(r,
              fusha: 'بعد السطر $ln تكون خسارتك: $lostTxt، ومكسبك: $gotTxt.',
              egy: 'بعد السطر $ln هتخسر $lostTxt وتاخد قصادهم $gotTxt بس.',
              en: 'After $line, you lose $lostTxt and only get $gotTxt back.'));
        }
      }
    } else if (f.staticHanging != null) {
      // No engine line known: state only the board fact.
      final h = f.staticHanging!;
      final piece = pieceName(h.role, r);
      final sq = _n(h.square.name, r);
      out.add(coachTextFor(r,
          fusha: 'بعد هذه النقلة يصبح $piece في $sq مهاجَمًا دون حماية كافية.',
          egy: 'بعد الحركة دي $piece اللي في $sq بقى متهاجم ومن غير حماية كفاية.',
          en: 'After this move your ${pieceName(h.role, r)} on ${h.square.name} is attacked and not defended enough.'));
    }

    // 3. A forced mate the player had.
    if (f.missedMateIn != null && f.bestSan != null) {
      final nn = _n('${f.missedMateIn}', r);
      final bs = _n(f.bestSan!, r);
      out.add(coachTextFor(r,
          fusha: 'كان لديك كش مات إجباري في $nn يبدأ بالنقلة $bs.',
          egy: 'كان عندك كش مات إجباري في $nn يبدأ بحركة $bs.',
          en: 'You had a forced checkmate in ${f.missedMateIn} starting with ${f.bestSan}.'));
    }

    // 4. The better move and its idea.
    if (f.bestSan != null && f.missedMateIn == null) {
      final b = f.bestSan!;
      final bs = _n(b, r);
      if (f.bestIsMate) {
        out.add(coachTextFor(r,
            fusha: 'الأفضل كان $bs: كش مات مباشر.',
            egy: 'الأحسن كان $bs: كش مات على طول.',
            en: 'Better was $b: it is checkmate.'));
      } else if (f.bestSavesByMoving && f.lostPiece != null) {
        final piece = pieceName(f.lostPiece!.role, r);
        out.add(coachTextFor(r,
            fusha: 'الأفضل كان $bs: ينقل $piece بعيدًا عن الخطر.',
            egy: 'الأحسن كان $bs: بيبعد $piece عن الخطر.',
            en: 'Better was $b: it moves your $piece out of danger.'));
      } else if (f.bestProtects && f.lostPiece != null) {
        final piece = pieceName(f.lostPiece!.role, r);
        final sq = _n(f.lostPiece!.square.name, r);
        out.add(coachTextFor(r,
            fusha: 'الأفضل كان $bs: يحمي $piece في $sq.',
            egy: 'الأحسن كان $bs: بيحمي $piece اللي في $sq.',
            en: 'Better was $b: it protects your $piece on ${f.lostPiece!.square.name}.'));
      } else if (f.bestForkTargets.length >= 2) {
        final a = f.bestForkTargets[0];
        final c = f.bestForkTargets[1];
        out.add(coachTextFor(r,
            fusha: 'الأفضل كان $bs: يهاجم ${pieceName(a.role, r)} و${pieceName(c.role, r)} في وقت واحد (شوكة).',
            egy: 'الأحسن كان $bs: بيهاجم ${pieceName(a.role, r)} و${pieceName(c.role, r)} في نفس الوقت (شوكة).',
            en: 'Better was $b: it attacks the ${pieceName(a.role, r)} and the ${pieceName(c.role, r)} at once (a fork).'));
      } else if (f.bestWins.isNotEmpty) {
        final w = roleList(f.bestWins, r);
        out.add(coachTextFor(r,
            fusha: 'الأفضل كان $bs: في سطر المحرك تكسب $w.',
            egy: 'الأحسن كان $bs: في سطر المحرك هتكسب $w.',
            en: 'Better was $b: in the engine line you win $w.'));
      } else {
        out.add(coachTextFor(r,
            fusha: 'الأفضل كان $bs.',
            egy: 'الأحسن كان $bs.',
            en: 'Better was $b.'));
      }
    }

    // 5. The evidence in numbers.
    final eb = evalText(f.evalBestForMover, _mateForMover(move.evalBefore.mateIn, mover), r);
    final ea = evalText(f.evalPlayedForMover, _mateForMover(move.evalAfter.mateIn, mover), r);
    if (eb.isNotEmpty && ea.isNotEmpty && f.bestSan != null) {
      final bs = _n(f.bestSan!, r);
      final ps = _n(move.san, r);
      out.add(coachTextFor(r,
          fusha: 'تقييم المحرك من جهتك: مع $bs $eb، وبعد $ps $ea.',
          egy: 'تقييم المحرك من ناحيتك: مع $bs $eb، وبعد $ps $ea.',
          en: 'Engine evaluation for you: $eb with ${f.bestSan}, $ea after ${move.san}.'));
    }
    return out;
  }
}
