import '../characters/boss_character.dart';
import '../engine/boss_engine_dart.dart';
import '../engine/boss_models.dart';

/// Board facts the boss is allowed to talk about. Every function here reads
/// the authoritative rules engine; nothing is guessed.
class BossFacts {
  const BossFacts._();

  /// Standard material (P1 N3 B3 R5 Q9; a Cow counts as 1) of Black's
  /// non-king pieces. 39 at the start of every stage.
  static int blackMaterial(BossState s) {
    var total = 0;
    for (final slot in s.board) {
      if (slot == null || slot.side != BossSide.black) continue;
      total += switch (slot.kind) {
        BossPieceKind.pawn || BossPieceKind.cow => 1,
        BossPieceKind.knight || BossPieceKind.bishop => 3,
        BossPieceKind.rook => 5,
        BossPieceKind.queen => 9,
        _ => 0,
      };
    }
    return total;
  }

  static const startMaterial = 39;

  /// Boss phase from Black's remaining material: 1 (above 2/3), 2 (2/3 or
  /// less), 3 (1/3 or less).
  static int phaseOf(BossState s) {
    final m = blackMaterial(s);
    if (m <= 13) return 3;
    if (m <= 26) return 2;
    return 1;
  }

  /// Bot tier for a phase. Each phase above 1 lifts the bot one tier; Easy
  /// never goes above Medium and Hard is already the top tier. [eased]
  /// (adaptive difficulty after repeated losses) disables the lift.
  static BossDifficulty botTierFor(
    BossDifficulty base,
    int phase, {
    bool eased = false,
  }) {
    if (eased) return base;
    final lift = (phase - 1).clamp(0, 2);
    final cap = base == BossDifficulty.easy ? 1 : 2;
    final idx = (base.index + lift).clamp(0, cap);
    return BossDifficulty.values[idx < base.index ? base.index : idx];
  }

  static bool _isMinorOrBetter(BossPieceKind k) =>
      k == BossPieceKind.knight ||
      k == BossPieceKind.bishop ||
      k == BossPieceKind.rook ||
      k == BossPieceKind.queen ||
      k == BossPieceKind.king;

  static int _value(BossPieceKind k) =>
      k == BossPieceKind.king ? 100000 : k.valueCp;

  /// Black pieces (king, queen, rook, bishop, knight) attacked by the White
  /// piece on [from]. Ignored when that piece is frozen.
  static List<int> forkTargets(BossState s, int from) {
    final slot = s.board[from];
    if (slot == null || slot.side != BossSide.white || slot.isFrozen) {
      return const [];
    }
    if (slot.kind == BossPieceKind.wallSegment) return const [];
    final out = <int>[];
    for (var sq = 0; sq < 64; sq++) {
      final t = s.board[sq];
      if (t == null || t.side != BossSide.black) continue;
      if (!_isMinorOrBetter(t.kind)) continue;
      if (BossEngineDart.pieceAttacksSquare(s.board, from, sq)) out.add(sq);
    }
    return out;
  }

  static const _rays = [
    (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1),
  ];

  static bool _isLineSlider(BossPieceKind k) =>
      k == BossPieceKind.queen ||
      k == BossPieceKind.rook ||
      k == BossPieceKind.bishop ||
      k == BossPieceKind.arcaneBoss ||
      k == BossPieceKind.alienUfo ||
      k == BossPieceKind.alienBeast;

  static bool _slidesAlong(BossPieceKind k, int df, int dr) {
    final diagonal = df != 0 && dr != 0;
    return switch (k) {
      BossPieceKind.rook => !diagonal,
      BossPieceKind.bishop => diagonal,
      _ => true,
    };
  }

  /// Line tactics by every White slider: for each ray, the first two pieces
  /// met (nothing in between). Returns (slider, front, back) triples where
  /// both are Black and the first is attacked by the slider.
  static List<(int, int, int)> _lineTriples(BossState s) {
    final out = <(int, int, int)>[];
    for (var from = 0; from < 64; from++) {
      final slot = s.board[from];
      if (slot == null ||
          slot.side != BossSide.white ||
          slot.isFrozen ||
          !_isLineSlider(slot.kind)) {
        continue;
      }
      for (final (df, dr) in _rays) {
        if (!_slidesAlong(slot.kind, df, dr)) continue;
        var f = from % 8 + df;
        var r = from ~/ 8 + dr;
        int? front;
        int? back;
        while (f >= 0 && f < 8 && r >= 0 && r < 8) {
          final sq = r * 8 + f;
          if (s.board[sq] != null) {
            if (front == null) {
              front = sq;
            } else {
              back = sq;
              break;
            }
          }
          f += df;
          r += dr;
        }
        if (front == null || back == null) continue;
        final a = s.board[front]!;
        final b = s.board[back]!;
        if (a.side != BossSide.black || b.side != BossSide.black) continue;
        if (!BossEngineDart.pieceAttacksSquare(s.board, from, front)) continue;
        out.add((from, front, back));
      }
    }
    return out;
  }

  /// Pins: the front piece (not the king, not a Cow) is worth less than the
  /// piece behind it, which is the king, a queen or a rook.
  static List<(int, int, int)> pins(BossState s) => [
        for (final t in _lineTriples(s))
          if (_isPin(s.board[t.$2]!.kind, s.board[t.$3]!.kind)) t,
      ];

  static bool _isPin(BossPieceKind front, BossPieceKind back) {
    if (front == BossPieceKind.king || front == BossPieceKind.cow) {
      return false;
    }
    if (back != BossPieceKind.king &&
        back != BossPieceKind.queen &&
        back != BossPieceKind.rook) {
      return false;
    }
    return _value(back) > _value(front);
  }

  /// Skewers: the front piece is the king, a queen or a rook, and the piece
  /// behind it is a cheaper knight, bishop, rook or queen.
  static List<(int, int, int)> skewers(BossState s) => [
        for (final t in _lineTriples(s))
          if (_isSkewer(s.board[t.$2]!.kind, s.board[t.$3]!.kind)) t,
      ];

  static bool _isSkewer(BossPieceKind front, BossPieceKind back) {
    if (front != BossPieceKind.king &&
        front != BossPieceKind.queen &&
        front != BossPieceKind.rook) {
      return false;
    }
    if (back != BossPieceKind.knight &&
        back != BossPieceKind.bishop &&
        back != BossPieceKind.rook &&
        back != BossPieceKind.queen) {
      return false;
    }
    return _value(front) > _value(back);
  }

  /// Back-rank check: the Black king stands on rank 8, is in check, and each
  /// square in front of it on rank 7 is occupied or attacked by White.
  static bool isBackRankCheck(BossState s) {
    final k = s.findKing(BossSide.black);
    if (k == null || k ~/ 8 != 7) return false;
    if (!BossEngineDart.isInCheck(s, BossSide.black)) return false;
    final f = k % 8;
    for (var df = -1; df <= 1; df++) {
      final nf = f + df;
      if (nf < 0 || nf > 7) continue;
      final sq = 6 * 8 + nf;
      if (s.board[sq] != null) continue;
      if (BossEngineDart.isSquareAttacked(s, sq, BossSide.white)) continue;
      return false;
    }
    return true;
  }

  static int _beasts(BossState s) => s.board
      .where((x) =>
          x != null &&
          x.side == BossSide.white &&
          x.kind == BossPieceKind.alienBeast)
      .length;

  /// Detects the stage tactic played by White's [action] that turned
  /// [before] into [after]. Returns the squares to highlight (attacker
  /// first) or null.
  static List<int>? detectTactic(
    BossTactic tactic,
    BossState before,
    BossAction action,
    BossState after,
  ) {
    switch (tactic) {
      case BossTactic.fork:
        if (action.kind != BossActionKind.move || action.to < 0) return null;
        final moved = after.board[action.to];
        if (moved == null || moved.side != BossSide.white) return null;
        final targets = forkTargets(after, action.to);
        if (targets.length < 2) return null;
        // The two most valuable targets first.
        targets.sort((a, b) => _value(after.board[b]!.kind)
            .compareTo(_value(after.board[a]!.kind)));
        return [action.to, ...targets];
      case BossTactic.promotion:
        if (action.kind == BossActionKind.instantMutate) return null;
        if (_beasts(after) <= _beasts(before)) return null;
        for (var sq = 56; sq < 64; sq++) {
          final x = after.board[sq];
          final was = before.board[sq];
          if (x != null &&
              x.side == BossSide.white &&
              x.kind == BossPieceKind.alienBeast &&
              (was == null ||
                  was.side != BossSide.white ||
                  was.kind != BossPieceKind.alienBeast)) {
            return [sq];
          }
        }
        return null;
      case BossTactic.pin:
        return _newTriple(pins(before), pins(after));
      case BossTactic.skewer:
        return _newTriple(skewers(before), skewers(after));
      case BossTactic.backRank:
        if (!isBackRankCheck(after)) return null;
        return [after.findKing(BossSide.black)!];
    }
  }

  static List<int>? _newTriple(
    List<(int, int, int)> before,
    List<(int, int, int)> after,
  ) {
    for (final t in after) {
      final existed = before.any((b) => b.$2 == t.$2 && b.$3 == t.$3);
      if (!existed) return [t.$1, t.$2, t.$3];
    }
    return null;
  }

  /// White pieces Black could capture (or hit) if it were Black's move.
  /// Wall segments are excluded (the Wall's HP is shown separately).
  static Set<int> threatenedWhite(BossState s) {
    if (s.outcome != BossOutcome.ongoing) return const {};
    final probe = s.turn == BossSide.black ? s : s.copyWith(turn: BossSide.black);
    final out = <int>{};
    for (final a in BossEngineDart.legalActionsFast(probe)) {
      if (a.kind != BossActionKind.move || a.to < 0) continue;
      final t = s.board[a.to];
      if (t == null ||
          t.side != BossSide.white ||
          t.kind == BossPieceKind.wallSegment ||
          t.kind == BossPieceKind.king) {
        continue;
      }
      out.add(a.to);
    }
    return out;
  }

  /// Pieces of [side] that were on the board in [before] and are gone in
  /// [after], most valuable first.
  static List<BossPieceKind> lostPieces(
    BossState before,
    BossState after,
    BossSide side,
  ) {
    final count = <BossPieceKind, int>{};
    for (final x in before.board) {
      if (x != null && x.side == side) count[x.kind] = (count[x.kind] ?? 0) + 1;
    }
    for (final x in after.board) {
      if (x != null && x.side == side && count.containsKey(x.kind)) {
        count[x.kind] = count[x.kind]! - 1;
      }
    }
    final lost = <BossPieceKind>[
      for (final e in count.entries)
        for (var i = 0; i < e.value; i++) e.key,
    ]..sort((a, b) => _value(b).compareTo(_value(a)));
    return lost;
  }

  static String squareName(int sq) =>
      '${String.fromCharCode(97 + sq % 8)}${sq ~/ 8 + 1}';
}
