import 'dart:math' as math;

import 'boss_models.dart';

/// Pure Dart Boss Battles rules validator & Alpha-Beta AI fallback
/// (1:1 parity with `chessmind/native/chessmind_rs/src/boss_engine.rs` for Web & tests).
class BossEngineDart {
  const BossEngineDart._();

  static const _kingDeltas = [
    (-1, -1),
    (0, -1),
    (1, -1),
    (-1, 0),
    (1, 0),
    (-1, 1),
    (0, 1),
    (1, 1),
  ];
  static const _rookDirs = [(-1, 0), (1, 0), (0, -1), (0, 1)];
  static const _bishopDirs = [(-1, -1), (1, -1), (-1, 1), (1, 1)];
  static const _knightDeltas = [
    (-2, -1),
    (-2, 1),
    (-1, -2),
    (-1, 2),
    (1, -2),
    (1, 2),
    (2, -1),
    (2, 1),
  ];

  static BossStepResult initStage(
    BossStageId stage,
    BossDifficulty difficulty,
  ) {
    final state = initialState(stage, difficulty);
    return BossStepResult(
      state: state,
      legalActions: legalActionsDetailed(state),
    );
  }

  static BossState initialState(
    BossStageId stage,
    BossDifficulty difficulty,
  ) {
    final board = List<BossSlot?>.filled(64, null);
    const backRank = [
      BossPieceKind.rook,
      BossPieceKind.knight,
      BossPieceKind.bishop,
      BossPieceKind.queen,
      BossPieceKind.king,
      BossPieceKind.bishop,
      BossPieceKind.knight,
      BossPieceKind.rook,
    ];
    for (var f = 0; f < 8; f++) {
      board[7 * 8 + f] = BossSlot(side: BossSide.black, kind: backRank[f]);
      board[6 * 8 + f] =
          const BossSlot(side: BossSide.black, kind: BossPieceKind.pawn);
    }

    var arcaneEnergy = 0;
    var shieldHp = 0;
    var wallRank = -1;
    var wallHp = 0;
    switch (stage) {
      case BossStageId.hexKing:
        board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
        board[12] = const BossSlot(
          side: BossSide.white,
          kind: BossPieceKind.hexKing,
          shieldHp: 2,
        );
      case BossStageId.alienPawn:
        board[4] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
        board[11] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.alienPawn);
        board[12] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.alienPawn);
      case BossStageId.arcaneBoss:
        board[4] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
        board[12] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.arcaneBoss);
        arcaneEnergy = 5;
        shieldHp = 1;
      case BossStageId.alienUfo:
        board[4] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
        board[12] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.alienUfo);
      case BossStageId.theWall:
        board[4] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
        wallRank = 1;
        wallHp = 6;
        for (var f = 0; f < 8; f++) {
          board[8 + f] = const BossSlot(
            side: BossSide.white,
            kind: BossPieceKind.wallSegment,
          );
        }
    }

    final base = BossState(
      stage: stage,
      difficulty: difficulty,
      turn: BossSide.white,
      turnNumber: 1,
      whiteKills: 0,
      queenLeapCd: 0,
      hiveMarchCd: 0,
      arcaneEnergy: arcaneEnergy,
      arcaneShieldHp: shieldHp,
      mothershipUsed: false,
      wallRank: wallRank,
      wallHp: wallHp,
      wallT5Applied: false,
      blackCastling: 3,
      outcome: BossOutcome.ongoing,
      outcomeReason: '',
      board: board,
      historyHashes: const [],
    );
    final h = stateHash(base);
    return base.copyWith(historyHashes: [h]);
  }

  static String stateHash(BossState s) {
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (var sq = 0; sq < 64; sq++) {
      final slot = s.board[sq];
      if (slot != null) {
        final code = ((slot.side.index + 1) << 15) |
            ((slot.kind.index + 1) << 10) |
            (slot.frozenTurns << 6) |
            (slot.cowTurns << 3) |
            (slot.shieldHp << 1) |
            (slot.diagAttack ? 1 : 0);
        h1 = ((h1 ^ ((sq + 1) * 31 + code)) * 0x01000193) & 0xFFFFFFFF;
        h2 = ((h2 ^ (code * 131 + sq)) * 0x01000193) & 0xFFFFFFFF;
      }
    }
    final meta = (s.turn.index << 26) |
        (s.blackCastling << 22) |
        (s.queenLeapCd << 17) |
        (s.hiveMarchCd << 12) |
        (s.arcaneEnergy << 6) |
        (s.arcaneShieldHp << 4) |
        ((s.wallRank + 2) << 1) ^
        (s.wallHp << 8) ^
        ((s.wallT5Applied ? 1 : 0) << 9) ^
        (s.specialCd << 10) ^
        (s.mutateCharges << 14) ^
        (s.mothershipUsed ? 1 : 0);
    h1 = ((h1 ^ meta) * 0x01000193) & 0xFFFFFFFF;
    h2 = ((h2 ^ (meta * 17)) * 0x01000193) & 0xFFFFFFFF;
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  static bool isSquareAttacked(BossState s, int sq, BossSide by) {
    for (var i = 0; i < 64; i++) {
      final slot = s.board[i];
      if (slot == null || slot.side != by || slot.isFrozen) continue;
      if (pieceAttacksSquare(s.board, i, sq)) return true;
    }
    return false;
  }

  /// True when the piece on [from] attacks [sq] by its movement pattern
  /// (frozen status is not checked here). Shared by [isSquareAttacked] and
  /// the presentation layer (fork / pin / threat facts).
  static bool pieceAttacksSquare(List<BossSlot?> board, int from, int sq) {
    final slot = board[from];
    if (slot == null) return false;
    final by = slot.side;
    final tf = sq % 8;
    final tr = sq ~/ 8;
    final i = from;
    final f = i % 8;
    final r = i ~/ 8;
    final df = tf - f;
    final dr = tr - r;
    if (df == 0 && dr == 0) return false;
    final adf = df.abs();
    final adr = dr.abs();

    switch (slot.kind) {
      case BossPieceKind.pawn:
        final dir = by == BossSide.white ? 1 : -1;
        if (dr == dir && adf == 1) return true;
      case BossPieceKind.alienPawn:
        if (dr == 1 && adf == 1) return true;
      case BossPieceKind.knight:
        if ((adf == 1 && adr == 2) || (adf == 2 && adr == 1)) return true;
      case BossPieceKind.hexKnight:
        if ((adf == 1 && adr == 2) ||
            (adf == 2 && adr == 1) ||
            (adf <= 1 && adr <= 1)) {
          return true;
        }
      case BossPieceKind.king:
      case BossPieceKind.cow:
        if (adf <= 1 && adr <= 1) return true;
      case BossPieceKind.hexKing:
        if ((df == 0 || dr == 0 || adf == adr) && adf <= 2 && adr <= 2) {
          return true;
        }
      case BossPieceKind.bishop:
        if (adf == adr &&
            _rayClear(board, f, r, df.sign, dr.sign, tf, tr)) {
          return true;
        }
      case BossPieceKind.hexBishop:
        if (adf == adr) return true;
      case BossPieceKind.rook:
        if ((df == 0 || dr == 0) &&
            _rayClear(board, f, r, df.sign, dr.sign, tf, tr)) {
          return true;
        }
      case BossPieceKind.hexRook:
        if (df == 0 || dr == 0) return true;
      case BossPieceKind.queen:
      case BossPieceKind.alienBeast:
        if ((df == 0 || dr == 0 || adf == adr) &&
            _rayClear(board, f, r, df.sign, dr.sign, tf, tr)) {
          return true;
        }
      case BossPieceKind.hexQueen:
        if (df == 0 || dr == 0 || adf == adr) return true;
      case BossPieceKind.arcaneBoss:
        if (((df == 0 || dr == 0 || adf == adr) &&
                _rayClear(board, f, r, df.sign, dr.sign, tf, tr)) ||
            ((adf == 1 && adr == 2) || (adf == 2 && adr == 1))) {
          return true;
        }
      case BossPieceKind.alienUfo:
        if (_ufoReachesSquare(board, i, sq)) return true;
      case BossPieceKind.wallSegment:
        break;
      case BossPieceKind.spearKnight:
        if (df == 0 && (dr == 1 || dr == 3)) return true;
        if (slot.diagAttack && dr == 1 && adf == 1) return true;
      case BossPieceKind.royalLancer:
        if ((df == 0 && (adr == 1 || adr == 3)) ||
            (dr == 0 && (adf == 1 || adf == 3))) {
          return true;
        }
    }
    return false;
  }

  static bool _ufoReachesSquare(List<BossSlot?> board, int from, int target) {
    final f = from % 8;
    final r = from ~/ 8;
    final tf = target % 8;
    final tr = target ~/ 8;
    final df = tf - f;
    final dr = tr - r;
    final adf = df.abs();
    final adr = dr.abs();

    if ((df == 0 || dr == 0 || adf == adr) &&
        _rayClear(board, f, r, df.sign, dr.sign, tf, tr)) {
      return true;
    }
    if (df == 0 || dr == 0 || adf == adr) {
      final sf = df.sign;
      final sr = dr.sign;
      var cf = f + sf;
      var cr = r + sr;
      var jumped = false;
      while (cf >= 0 && cf < 8 && cr >= 0 && cr < 8) {
        final csq = cr * 8 + cf;
        if (!jumped) {
          if (board[csq] != null) jumped = true;
        } else {
          if (csq == target) return true;
          break;
        }
        cf += sf;
        cr += sr;
      }
    }
    for (final (kf, kr) in _knightDeltas) {
      var cf = f + kf;
      var cr = r + kr;
      while (cf >= 0 && cf < 8 && cr >= 0 && cr < 8) {
        final csq = cr * 8 + cf;
        if (csq == target) return true;
        if (board[csq] != null) break;
        cf += kf;
        cr += kr;
      }
    }
    return false;
  }

  static bool _rayClear(
    List<BossSlot?> board,
    int f,
    int r,
    int sf,
    int sr,
    int tf,
    int tr,
  ) {
    var cf = f + sf;
    var cr = r + sr;
    while (cf != tf || cr != tr) {
      if (cf < 0 || cf >= 8 || cr < 0 || cr >= 8) return false;
      if (board[cr * 8 + cf] != null) return false;
      cf += sf;
      cr += sr;
    }
    return true;
  }

  static bool isInCheck(BossState s, BossSide side) {
    final ksq = s.findKing(side);
    if (ksq == null) return false;
    return isSquareAttacked(s, ksq, side.opp);
  }

  static List<int> arcaneReachSquares(List<BossSlot?> board, int sq) {
    final dests = <int>[];
    final seen = List<bool>.filled(64, false);
    final f = sq % 8;
    final r = sq ~/ 8;
    for (final (df, dr) in _kingDeltas) {
      var nf = f + df;
      var nr = r + dr;
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        final t = board[nsq];
        if (t == null) {
          if (!seen[nsq]) {
            seen[nsq] = true;
            dests.add(nsq);
          }
        } else {
          if (t.side == BossSide.black && !seen[nsq]) {
            seen[nsq] = true;
            dests.add(nsq);
          }
          break;
        }
        nf += df;
        nr += dr;
      }
    }
    for (final (df, dr) in _knightDeltas) {
      final nf = f + df;
      final nr = r + dr;
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        if (board[nsq]?.side != BossSide.white && !seen[nsq]) {
          seen[nsq] = true;
          dests.add(nsq);
        }
      }
    }
    return dests;
  }

  static List<int> ufoReachSquares(List<BossSlot?> board, int sq) {
    final dests = <int>[];
    final seen = List<bool>.filled(64, false);
    final f = sq % 8;
    final r = sq ~/ 8;
    for (final (df, dr) in _kingDeltas) {
      var nf = f + df;
      var nr = r + dr;
      var hitHurdle = false;
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        if (!hitHurdle) {
          final t = board[nsq];
          if (t == null) {
            if (!seen[nsq]) {
              seen[nsq] = true;
              dests.add(nsq);
            }
          } else {
            if (t.side == BossSide.black && !seen[nsq]) {
              seen[nsq] = true;
              dests.add(nsq);
            }
            hitHurdle = true;
          }
        } else {
          if (board[nsq]?.side != BossSide.white && !seen[nsq]) {
            seen[nsq] = true;
            dests.add(nsq);
          }
          break;
        }
        nf += df;
        nr += dr;
      }
    }
    for (final (df, dr) in _knightDeltas) {
      var nf = f + df;
      var nr = r + dr;
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        final t = board[nsq];
        if (t == null) {
          if (!seen[nsq]) {
            seen[nsq] = true;
            dests.add(nsq);
          }
        } else {
          if (t.side == BossSide.black && !seen[nsq]) {
            seen[nsq] = true;
            dests.add(nsq);
          }
          break;
        }
        nf += df;
        nr += dr;
      }
    }
    return dests;
  }

  static bool _hasBlastTarget(List<BossSlot?> board, int center) {
    final cf = center % 8;
    final cr = center ~/ 8;
    for (var dr = -1; dr <= 1; dr++) {
      for (var df = -1; df <= 1; df++) {
        final nf = cf + df;
        final nr = cr + dr;
        if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
          final t = board[nr * 8 + nf];
          if (t != null &&
              t.side == BossSide.black &&
              t.kind != BossPieceKind.king) {
            return true;
          }
        }
      }
    }
    return false;
  }

  static List<BossAction> _generatePseudo(BossState s) {
    final out = <BossAction>[];
    if (s.outcome != BossOutcome.ongoing) return out;
    final side = s.turn;

    if (side == BossSide.white &&
        s.stage == BossStageId.hexKing &&
        s.specialCd == 0) {
      final jokerSq = s.findKind(BossSide.white, BossPieceKind.hexKing);
      if (jokerSq != null) {
        final jf = jokerSq % 8;
        final jr = jokerSq ~/ 8;
        final added = <int>{};
        for (var sq = 0; sq < 64; sq++) {
          final t = s.board[sq];
          if (t != null &&
              t.side == BossSide.black &&
              t.kind != BossPieceKind.king) {
            final dist = math.max((sq % 8 - jf).abs(), (sq ~/ 8 - jr).abs());
            if (dist <= 4) {
              out.add(BossAction.gravityPull(jokerSq, sq));
              added.add(sq);
            }
          }
        }
        final wkSq = s.findKing(BossSide.white);
        if (wkSq != null) {
          final kf = wkSq % 8;
          final kr = wkSq ~/ 8;
          for (final (df, dr) in _kingDeltas) {
            final nf = kf + df;
            final nr = kr + dr;
            if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
              final nsq = nr * 8 + nf;
              if (s.board[nsq] == null && !added.contains(nsq)) {
                out.add(BossAction.gravityPull(jokerSq, nsq));
              }
            }
          }
        }
      }
    }

    if (side == BossSide.white &&
        s.stage == BossStageId.alienPawn &&
        s.mutateCharges > 0) {
      for (var sq = 0; sq < 64; sq++) {
        final slot = s.board[sq];
        if (slot != null &&
            slot.side == BossSide.white &&
            slot.kind == BossPieceKind.alienPawn) {
          out.add(BossAction.instantMutate(sq));
        }
      }
    }

    if (side == BossSide.white &&
        s.stage == BossStageId.alienPawn &&
        s.hiveMarchCd == 0) {
      for (var sq = 0; sq < 56; sq++) {
        final slot = s.board[sq];
        if (slot != null &&
            slot.side == BossSide.white &&
            slot.kind == BossPieceKind.alienPawn &&
            s.board[sq + 8] == null) {
          out.add(const BossAction.hiveMarch());
          break;
        }
      }
    }

    if (side == BossSide.white && s.stage == BossStageId.arcaneBoss) {
      if (s.arcaneEnergy >= 5) {
        for (var sq = 0; sq < 64; sq++) {
          final t = s.board[sq];
          if (t != null &&
              t.side == BossSide.black &&
              t.kind != BossPieceKind.king &&
              !t.isFrozen) {
            out.add(BossAction.frostLock(sq));
          }
        }
      }
      if (s.arcaneEnergy >= 10) {
        final abSq = s.findKind(BossSide.white, BossPieceKind.arcaneBoss);
        if (abSq != null) {
          for (final center in arcaneReachSquares(s.board, abSq)) {
            if (_hasBlastTarget(s.board, center)) {
              out.add(BossAction.arcaneBlast(abSq, center));
            }
          }
        }
      }
      if (s.arcaneEnergy >= 12 && s.arcaneShieldHp == 0) {
        out.add(const BossAction.arcaneShield());
      }
    }

    if (side == BossSide.white &&
        s.stage == BossStageId.alienUfo &&
        s.specialCd == 0) {
      final ufoSq = s.findKind(BossSide.white, BossPieceKind.alienUfo);
      if (ufoSq != null) {
        final added = <int>{};
        for (var sq = 0; sq < 64; sq++) {
          final t = s.board[sq];
          if (t != null &&
              t.side == BossSide.black &&
              t.kind == BossPieceKind.cow) {
            out.add(BossAction.warpSwap(ufoSq, sq));
            added.add(sq);
          }
        }
        final wkSq = s.findKing(BossSide.white);
        if (wkSq != null) {
          final kf = wkSq % 8;
          final kr = wkSq ~/ 8;
          for (final (df, dr) in _kingDeltas) {
            final nf = kf + df;
            final nr = kr + dr;
            if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
              final nsq = nr * 8 + nf;
              if (s.board[nsq] == null && !added.contains(nsq)) {
                out.add(BossAction.warpSwap(ufoSq, nsq));
              }
            }
          }
        }
      }
    }

    if (side == BossSide.white &&
        s.stage == BossStageId.theWall &&
        s.wallHp > 0 &&
        s.wallRank >= 0) {
      if (s.wallRank < 6) {
        out.add(const BossAction.wallAdvance());
      }
      if (s.wallRank > 0) {
        out.add(const BossAction.wallRetreat());
      }
      // Spear Knights only move forward, so a summon onto rank 8 would be a
      // dead piece: summoning needs a front rank of 7 or lower.
      final frontRank = s.wallRank + 1;
      if (frontRank <= 6) {
        for (var f = 0; f < 8; f++) {
          final sq = frontRank * 8 + f;
          if (s.board[sq] == null) {
            out.add(BossAction.summonSpear(sq));
          }
        }
      }
    }

    for (var sq = 0; sq < 64; sq++) {
      final slot = s.board[sq];
      if (slot == null || slot.side != side || slot.isFrozen) continue;
      final f = sq % 8;
      final r = sq ~/ 8;

      switch (slot.kind) {
        case BossPieceKind.pawn:
          if (r > 0) {
            final fwd = (r - 1) * 8 + f;
            if (s.board[fwd] == null) {
              if (r - 1 == 0) {
                out.add(BossAction(
                  from: sq,
                  to: fwd,
                  promotion: BossPieceKind.queen,
                ));
              } else {
                out.add(BossAction(from: sq, to: fwd));
                if (r == 6) {
                  final fwd2 = (r - 2) * 8 + f;
                  if (s.board[fwd2] == null) {
                    out.add(BossAction(from: sq, to: fwd2));
                  }
                }
              }
            }
            for (final df in const [-1, 1]) {
              final nf = f + df;
              if (nf >= 0 && nf < 8) {
                final cap = (r - 1) * 8 + nf;
                final target = s.board[cap];
                if (target != null && target.side == BossSide.white) {
                  out.add(BossAction(
                    from: sq,
                    to: cap,
                    promotion: r - 1 == 0 ? BossPieceKind.queen : null,
                  ));
                }
              }
            }
          }
        case BossPieceKind.alienPawn:
          if (r < 7) {
            final fwd = (r + 1) * 8 + f;
            if (s.board[fwd] == null) {
              out.add(BossAction(
                from: sq,
                to: fwd,
                promotion: r + 1 == 7 ? BossPieceKind.alienBeast : null,
              ));
              if (r == 1) {
                final fwd2 = (r + 2) * 8 + f;
                if (s.board[fwd2] == null) {
                  out.add(BossAction(from: sq, to: fwd2));
                }
              }
            }
            for (final df in const [-1, 1]) {
              final nf = f + df;
              if (nf >= 0 && nf < 8) {
                final cap = (r + 1) * 8 + nf;
                final target = s.board[cap];
                if (target != null && target.side == BossSide.black) {
                  out.add(BossAction(
                    from: sq,
                    to: cap,
                    promotion: r + 1 == 7 ? BossPieceKind.alienBeast : null,
                  ));
                }
              }
            }
          }
        case BossPieceKind.knight:
          _pushJumps(s, sq, side, _knightDeltas, out);
        case BossPieceKind.hexKnight:
          _pushJumps(s, sq, side, _knightDeltas, out);
          _pushJumps(s, sq, side, _kingDeltas, out);
        case BossPieceKind.cow:
          _pushJumps(s, sq, side, _kingDeltas, out);
        case BossPieceKind.king:
          _pushJumps(s, sq, side, _kingDeltas, out);
          if (side == BossSide.black &&
              sq == 60 &&
              !isInCheck(s, BossSide.black)) {
            if ((s.blackCastling & 1) != 0 &&
                s.board[61] == null &&
                s.board[62] == null &&
                s.board[63]?.side == BossSide.black &&
                s.board[63]?.kind == BossPieceKind.rook &&
                !(s.board[63]?.isFrozen ?? false) &&
                !isSquareAttacked(s, 61, BossSide.white) &&
                !isSquareAttacked(s, 62, BossSide.white)) {
              out.add(const BossAction(from: 60, to: 62));
            }
            if ((s.blackCastling & 2) != 0 &&
                s.board[59] == null &&
                s.board[58] == null &&
                s.board[57] == null &&
                s.board[56]?.side == BossSide.black &&
                s.board[56]?.kind == BossPieceKind.rook &&
                !(s.board[56]?.isFrozen ?? false) &&
                !isSquareAttacked(s, 59, BossSide.white) &&
                !isSquareAttacked(s, 58, BossSide.white)) {
              out.add(const BossAction(from: 60, to: 58));
            }
          }
        case BossPieceKind.hexKing:
          for (final (df, dr) in _kingDeltas) {
            for (final dist in const [1, 2]) {
              final nf = f + df * dist;
              final nr = r + dr * dist;
              if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
                final nsq = nr * 8 + nf;
                if (s.board[nsq]?.side != side) {
                  out.add(BossAction(from: sq, to: nsq));
                }
              }
            }
          }
          if (s.queenLeapCd == 0) {
            for (final (df, dr) in _kingDeltas) {
              for (var dist = 3; dist <= 7; dist++) {
                final nf = f + df * dist;
                final nr = r + dr * dist;
                if (nf < 0 || nf >= 8 || nr < 0 || nr >= 8) break;
                final nsq = nr * 8 + nf;
                if (s.board[nsq]?.side != side) {
                  out.add(BossAction(from: sq, to: nsq, isQueenLeap: true));
                }
              }
            }
          }
        case BossPieceKind.bishop:
          _pushSlides(s, sq, side, _bishopDirs, false, out);
        case BossPieceKind.hexBishop:
          _pushSlides(s, sq, side, _bishopDirs, true, out);
        case BossPieceKind.rook:
          _pushSlides(s, sq, side, _rookDirs, false, out);
        case BossPieceKind.hexRook:
          _pushSlides(s, sq, side, _rookDirs, true, out);
        case BossPieceKind.queen:
        case BossPieceKind.alienBeast:
          _pushSlides(s, sq, side, _kingDeltas, false, out);
        case BossPieceKind.hexQueen:
          _pushSlides(s, sq, side, _kingDeltas, true, out);
        case BossPieceKind.arcaneBoss:
          for (final dest in arcaneReachSquares(s.board, sq)) {
            out.add(BossAction(from: sq, to: dest));
          }
        case BossPieceKind.alienUfo:
          for (final dest in ufoReachSquares(s.board, sq)) {
            final target = s.board[dest];
            if (target != null &&
                target.side == BossSide.black &&
                target.kind.isTractorConvertible) {
              out.add(BossAction.tractorBeam(sq, dest));
            } else {
              out.add(BossAction(from: sq, to: dest));
            }
          }
        case BossPieceKind.wallSegment:
          break;
        case BossPieceKind.spearKnight:
          for (final step in const [1, 3]) {
            final nr = r + step;
            if (nr < 8) {
              final nsq = nr * 8 + f;
              if (s.board[nsq]?.side != side) {
                out.add(BossAction(
                  from: sq,
                  to: nsq,
                  promotion: nr == 7 ? BossPieceKind.royalLancer : null,
                ));
              }
            }
          }
          if (slot.diagAttack && r + 1 < 8) {
            for (final df in const [-1, 1]) {
              final nf = f + df;
              if (nf >= 0 && nf < 8) {
                final nsq = (r + 1) * 8 + nf;
                if (s.board[nsq]?.side == BossSide.black) {
                  out.add(BossAction(
                    from: sq,
                    to: nsq,
                    promotion: (r + 1) == 7 ? BossPieceKind.royalLancer : null,
                  ));
                }
              }
            }
          }
        case BossPieceKind.royalLancer:
          for (final (df, dr) in _rookDirs) {
            for (final dist in const [1, 3]) {
              final nf = f + df * dist;
              final nr = r + dr * dist;
              if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
                final nsq = nr * 8 + nf;
                if (s.board[nsq]?.side != side) {
                  out.add(BossAction(from: sq, to: nsq));
                }
              }
            }
          }
      }
    }
    return out;
  }

  static void _pushJumps(
    BossState s,
    int sq,
    BossSide side,
    List<(int, int)> deltas,
    List<BossAction> out,
  ) {
    final f = sq % 8;
    final r = sq ~/ 8;
    for (final (df, dr) in deltas) {
      final nf = f + df;
      final nr = r + dr;
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        if (s.board[nsq]?.side != side) {
          out.add(BossAction(from: sq, to: nsq));
        }
      }
    }
  }

  static void _pushSlides(
    BossState s,
    int sq,
    BossSide side,
    List<(int, int)> dirs,
    bool jumpObstacles,
    List<BossAction> out,
  ) {
    final f = sq % 8;
    final r = sq ~/ 8;
    for (final (df, dr) in dirs) {
      var nf = f + df;
      var nr = r + dr;
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        final target = s.board[nsq];
        if (target == null) {
          out.add(BossAction(from: sq, to: nsq));
        } else {
          if (target.side != side) {
            out.add(BossAction(from: sq, to: nsq));
          }
          if (!jumpObstacles) break;
        }
        nf += df;
        nr += dr;
      }
    }
  }

  static (BossState, List<BossVisualEvent>)? _applyUnchecked(
    BossState s,
    BossAction action,
  ) {
    final board = List<BossSlot?>.from(s.board);
    final events = <BossVisualEvent>[];
    final side = s.turn;
    var whiteKills = s.whiteKills;
    var queenLeapCd = s.queenLeapCd;
    var hiveMarchCd = s.hiveMarchCd;
    var arcaneEnergy = s.arcaneEnergy;
    var arcaneShieldHp = s.arcaneShieldHp;
    var wallRank = s.wallRank;
    var wallHp = s.wallHp;
    var wallT5Applied = s.wallT5Applied;
    var specialCd = s.specialCd;
    var mutateCharges = s.mutateCharges;
    var blackCastling = s.blackCastling;
    var usedQueenLeap = false;
    var usedHiveMarch = false;
    var usedSpecial = false;

    switch (action.kind) {
      case BossActionKind.gravityPull:
        if (side != BossSide.white ||
            s.stage != BossStageId.hexKing ||
            s.specialCd != 0) {
          return null;
        }
        final fromSq = action.from;
        final targetSq = action.to;
        if (fromSq < 0 || fromSq >= 64 || targetSq < 0 || targetSq >= 64) {
          return null;
        }
        final joker = board[fromSq];
        if (joker == null ||
            joker.side != BossSide.white ||
            joker.kind != BossPieceKind.hexKing) {
          return null;
        }
        final target = board[targetSq];
        if (target == null) {
          final wkSq = _findKingInBoard(board, BossSide.white);
          if (wkSq == null) return null;
          final adjKing = math.max(
                (targetSq % 8 - wkSq % 8).abs(),
                (targetSq ~/ 8 - wkSq ~/ 8).abs(),
              ) ==
              1;
          if (!adjKing) return null;
          board[targetSq] = joker;
          board[fromSq] = null;
          events.add(BossVisualEvent(
            type: 'gravity_pull',
            squares: [fromSq, targetSq],
            kind: BossPieceKind.hexKing,
          ));
        } else if (target.side == BossSide.black &&
            target.kind != BossPieceKind.king) {
          final jf = fromSq % 8;
          final jr = fromSq ~/ 8;
          final tf = targetSq % 8;
          final tr = targetSq ~/ 8;
          if (math.max((tf - jf).abs(), (tr - jr).abs()) > 4) return null;
          final df = (jf - tf).sign;
          final dr = (jr - tr).sign;
          var dstSq = targetSq;
          for (var step = 1; step <= 2; step++) {
            final nf = tf + df * step;
            final nr = tr + dr * step;
            if (nf < 0 || nf >= 8 || nr < 0 || nr >= 8) break;
            final cand = nr * 8 + nf;
            if (cand == fromSq || board[cand] != null) break;
            dstSq = cand;
          }
          final pulledSlot = target.copyWith(
            frozenTurns: math.max(1, target.frozenTurns),
          );
          if (dstSq != targetSq) {
            board[targetSq] = null;
            if (targetSq == 63) blackCastling &= ~1;
            if (targetSq == 56) blackCastling &= ~2;
          }
          board[dstSq] = pulledSlot;
          events.add(BossVisualEvent(
            type: 'gravity_pull',
            squares: [fromSq, dstSq],
            kind: target.kind,
          ));
        } else {
          return null;
        }
        specialCd = 3;
        usedSpecial = true;

      case BossActionKind.instantMutate:
        if (side != BossSide.white ||
            s.stage != BossStageId.alienPawn ||
            s.mutateCharges <= 0) {
          return null;
        }
        final sq = action.to;
        if (sq < 0 || sq >= 64) return null;
        final pawn = board[sq];
        if (pawn == null ||
            pawn.side != BossSide.white ||
            pawn.kind != BossPieceKind.alienPawn) {
          return null;
        }
        board[sq] = pawn.copyWith(kind: BossPieceKind.alienBeast);
        mutateCharges--;
        events.add(BossVisualEvent(
          type: 'alien_evolve',
          squares: [sq],
          kind: BossPieceKind.alienBeast,
        ));

      case BossActionKind.warpSwap:
        if (side != BossSide.white ||
            s.stage != BossStageId.alienUfo ||
            s.specialCd != 0) {
          return null;
        }
        final fromSq = action.from;
        final targetSq = action.to;
        if (fromSq < 0 || fromSq >= 64 || targetSq < 0 || targetSq >= 64) {
          return null;
        }
        final ufo = board[fromSq];
        if (ufo == null ||
            ufo.side != BossSide.white ||
            ufo.kind != BossPieceKind.alienUfo) {
          return null;
        }
        final target = board[targetSq];
        if (target == null) {
          final wkSq = _findKingInBoard(board, BossSide.white);
          if (wkSq == null) return null;
          final adjKing = math.max(
                (targetSq % 8 - wkSq % 8).abs(),
                (targetSq ~/ 8 - wkSq ~/ 8).abs(),
              ) ==
              1;
          if (!adjKing) return null;
          board[targetSq] = ufo;
          board[fromSq] = null;
        } else if (target.side == BossSide.black &&
            target.kind == BossPieceKind.cow) {
          board[targetSq] = ufo;
          board[fromSq] = target;
        } else {
          return null;
        }
        specialCd = 3;
        usedSpecial = true;
        events.add(BossVisualEvent(
          type: 'warp_swap',
          squares: [fromSq, targetSq],
          kind: BossPieceKind.alienUfo,
        ));

      case BossActionKind.hiveMarch:
        if (side != BossSide.white ||
            s.stage != BossStageId.alienPawn ||
            s.hiveMarchCd != 0) {
          return null;
        }
        hiveMarchCd = 3;
        usedHiveMarch = true;
        final movedSquares = <int>[];
        final evolvedSquares = <int>[];
        for (var rank = 6; rank >= 1; rank--) {
          for (var file = 0; file < 8; file++) {
            final sq = rank * 8 + file;
            final slot = board[sq];
            if (slot == null ||
                slot.side != BossSide.white ||
                slot.kind != BossPieceKind.alienPawn) {
              continue;
            }
            final dst = sq + 8;
            if (board[dst] != null) continue;
            final testBoard = List<BossSlot?>.from(board);
            testBoard[sq] = null;
            final promoted = (dst ~/ 8) == 7;
            testBoard[dst] = BossSlot(
              side: BossSide.white,
              kind: promoted
                  ? BossPieceKind.alienBeast
                  : BossPieceKind.alienPawn,
            );
            final testState = s.copyWith(board: testBoard);
            if (isInCheck(testState, BossSide.white)) continue;
            board[sq] = null;
            board[dst] = testBoard[dst];
            movedSquares.add(dst);
            if (promoted) evolvedSquares.add(dst);
          }
        }
        if (movedSquares.isEmpty) return null;
        events.add(BossVisualEvent(type: 'hive_march', squares: movedSquares));
        for (final esq in evolvedSquares) {
          events.add(BossVisualEvent(
            type: 'alien_evolve',
            squares: [esq],
            kind: BossPieceKind.alienBeast,
          ));
        }

      case BossActionKind.frostLock:
        if (side != BossSide.white ||
            s.stage != BossStageId.arcaneBoss ||
            s.arcaneEnergy < 5) {
          return null;
        }
        final targetSq = action.to;
        if (targetSq < 0 || targetSq >= 64) return null;
        final target = board[targetSq];
        if (target == null ||
            target.side != BossSide.black ||
            target.kind == BossPieceKind.king ||
            target.isFrozen) {
          return null;
        }
        arcaneEnergy -= 5;
        board[targetSq] = target.copyWith(frozenTurns: 2);
        final frozenSquares = <int>[targetSq];
        if (whiteKills >= 3) {
          final tf = targetSq % 8;
          final tr = targetSq ~/ 8;
          for (final (df, dr) in _kingDeltas) {
            final nf = tf + df;
            final nr = tr + dr;
            if (nf < 0 || nf >= 8 || nr < 0 || nr >= 8) continue;
            final nsq = nr * 8 + nf;
            final adj = board[nsq];
            if (adj != null &&
                adj.side == BossSide.black &&
                adj.kind != BossPieceKind.king &&
                !adj.isFrozen) {
              board[nsq] = adj.copyWith(frozenTurns: 2);
              frozenSquares.add(nsq);
              break;
            }
          }
        }
        events.add(BossVisualEvent(
          type: 'frost_lock',
          squares: frozenSquares,
          kind: target.kind,
        ));

      case BossActionKind.arcaneBlast:
        if (side != BossSide.white ||
            s.stage != BossStageId.arcaneBoss ||
            s.arcaneEnergy < 10) {
          return null;
        }
        final center = action.to;
        if (center < 0 || center >= 64) return null;
        final abSq = s.findKind(BossSide.white, BossPieceKind.arcaneBoss);
        if (abSq == null ||
            !arcaneReachSquares(s.board, abSq).contains(center)) {
          return null;
        }
        arcaneEnergy -= 10;
        final cf = center % 8;
        final cr = center ~/ 8;
        final blasted = <int>[center];
        var gained = 0;
        var destroyed = 0;
        for (var dr = -1; dr <= 1; dr++) {
          for (var df = -1; df <= 1; df++) {
            final nf = cf + df;
            final nr = cr + dr;
            if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
              final nsq = nr * 8 + nf;
              final t = board[nsq];
              if (t != null &&
                  t.side == BossSide.black &&
                  t.kind != BossPieceKind.king) {
                gained += t.kind.arcaneEnergyValue;
                board[nsq] = null;
                if (nsq == 63) blackCastling &= ~1;
                if (nsq == 56) blackCastling &= ~2;
                blasted.add(nsq);
                destroyed++;
              }
            }
          }
        }
        if (destroyed == 0) return null;
        whiteKills += destroyed;
        arcaneEnergy = math.min(20, arcaneEnergy + gained);
        events.add(BossVisualEvent(
          type: 'arcane_blast',
          squares: blasted,
          kind: BossPieceKind.arcaneBoss,
        ));

      case BossActionKind.arcaneShield:
        if (side != BossSide.white ||
            s.stage != BossStageId.arcaneBoss ||
            s.arcaneEnergy < 12 ||
            s.arcaneShieldHp > 0) {
          return null;
        }
        final abSq = s.findKind(BossSide.white, BossPieceKind.arcaneBoss);
        if (abSq == null) return null;
        arcaneEnergy -= 12;
        arcaneShieldHp = 1;
        events.add(BossVisualEvent(
          type: 'arcane_shield',
          squares: [abSq],
          kind: BossPieceKind.arcaneBoss,
        ));

      case BossActionKind.tractorBeam:
        if (side != BossSide.white || s.stage != BossStageId.alienUfo) {
          return null;
        }
        final from = action.from;
        final to = action.to;
        if (from < 0 || from >= 64 || to < 0 || to >= 64) return null;
        final ufo = board[from];
        final target = board[to];
        if (ufo == null ||
            ufo.side != BossSide.white ||
            ufo.kind != BossPieceKind.alienUfo ||
            target == null ||
            target.side != BossSide.black ||
            !target.kind.isTractorConvertible) {
          return null;
        }
        board[to] = BossSlot(
          side: BossSide.black,
          kind: BossPieceKind.cow,
          frozenTurns: target.frozenTurns,
          cowTurns: 2,
        );
        if (to == 63) blackCastling &= ~1;
        if (to == 56) blackCastling &= ~2;
        events.add(BossVisualEvent(
          type: 'tractor_beam',
          squares: [from, to],
          kind: BossPieceKind.cow,
        ));

      case BossActionKind.wallAdvance:
        if (side != BossSide.white ||
            s.stage != BossStageId.theWall ||
            wallHp <= 0 ||
            wallRank < 0 ||
            wallRank >= 6) {
          return null;
        }
        final nextRank = wallRank + 1;
        final crushed = <int>[];
        final promoted = <int>[];
        for (var f = 0; f < 8; f++) {
          final startSq = nextRank * 8 + f;
          if (board[startSq] != null) {
            var topR = nextRank;
            while (topR + 1 <= 7 && board[(topR + 1) * 8 + f] != null) {
              topR++;
            }
            if (topR == 7) {
              final edgeSlot = board[7 * 8 + f]!;
              if (edgeSlot.side == BossSide.white ||
                  edgeSlot.kind == BossPieceKind.king) {
                return null;
              }
              crushed.add(7 * 8 + f);
              board[7 * 8 + f] = null;
              if (f == 7) blackCastling &= ~1;
              if (f == 0) blackCastling &= ~2;
              topR = 6;
            }
            for (var r = topR; r >= nextRank; r--) {
              final cur = board[r * 8 + f];
              if (cur == null) continue;
              final dstRank = r + 1;
              var moved = cur;
              if (moved.side == BossSide.white &&
                  moved.kind == BossPieceKind.spearKnight &&
                  dstRank == 7) {
                moved = moved.copyWith(kind: BossPieceKind.royalLancer);
                promoted.add(dstRank * 8 + f);
              }
              board[dstRank * 8 + f] = moved;
              board[r * 8 + f] = null;
            }
          }
          if (board[63]?.side != BossSide.black ||
              board[63]?.kind != BossPieceKind.rook) {
            blackCastling &= ~1;
          }
          if (board[56]?.side != BossSide.black ||
              board[56]?.kind != BossPieceKind.rook) {
            blackCastling &= ~2;
          }
        }
        for (var f = 0; f < 8; f++) {
          board[wallRank * 8 + f] = null;
          board[nextRank * 8 + f] = const BossSlot(
            side: BossSide.white,
            kind: BossPieceKind.wallSegment,
          );
        }
        wallRank = nextRank;
        events.add(BossVisualEvent(
          type: 'wall_push',
          squares: [for (var f = 0; f < 8; f++) nextRank * 8 + f],
          kind: BossPieceKind.wallSegment,
        ));
        if (crushed.isNotEmpty) {
          events.add(BossVisualEvent(type: 'wall_crush', squares: crushed));
        }
        if (promoted.isNotEmpty) {
          events.add(BossVisualEvent(
            type: 'lancer_promote',
            squares: promoted,
            kind: BossPieceKind.royalLancer,
          ));
        }

      case BossActionKind.wallRetreat:
        if (side != BossSide.white ||
            s.stage != BossStageId.theWall ||
            wallHp <= 0 ||
            wallRank <= 0) {
          return null;
        }
        final prevRank = wallRank - 1;
        final crushed = <int>[];
        for (var f = 0; f < 8; f++) {
          final startSq = prevRank * 8 + f;
          if (board[startSq] != null) {
            var botR = prevRank;
            while (botR - 1 >= 0 && board[(botR - 1) * 8 + f] != null) {
              botR--;
            }
            if (botR == 0) {
              final edgeSlot = board[f]!;
              if (edgeSlot.side == BossSide.white ||
                  edgeSlot.kind == BossPieceKind.king) {
                return null;
              }
              crushed.add(f);
              board[f] = null;
              botR = 1;
            }
            for (var r = botR; r <= prevRank; r++) {
              final cur = board[r * 8 + f];
              if (cur == null) continue;
              if (cur.kind.isRoyal) return null;
              final placed = (r == 1 &&
                      cur.side == BossSide.black &&
                      cur.kind == BossPieceKind.pawn)
                  ? cur.copyWith(kind: BossPieceKind.queen)
                  : cur;
              board[(r - 1) * 8 + f] = placed;
              board[r * 8 + f] = null;
            }
          }
        }
        for (var f = 0; f < 8; f++) {
          board[wallRank * 8 + f] = null;
          board[prevRank * 8 + f] = const BossSlot(
            side: BossSide.white,
            kind: BossPieceKind.wallSegment,
          );
        }
        wallRank = prevRank;
        events.add(BossVisualEvent(
          type: 'wall_push',
          squares: [for (var f = 0; f < 8; f++) prevRank * 8 + f],
          kind: BossPieceKind.wallSegment,
        ));
        if (crushed.isNotEmpty) {
          events.add(BossVisualEvent(type: 'wall_crush', squares: crushed));
        }

      case BossActionKind.summonSpear:
        if (side != BossSide.white ||
            s.stage != BossStageId.theWall ||
            wallHp <= 0 ||
            wallRank < 0 ||
            wallRank >= 6) {
          return null;
        }
        final targetSq = action.to;
        final frontRank = wallRank + 1;
        if (targetSq < 0 ||
            targetSq >= 64 ||
            (targetSq ~/ 8) != frontRank ||
            board[targetSq] != null) {
          return null;
        }
        final t15 = s.turnNumber >= 12;
        final spear = BossSlot(
          side: BossSide.white,
          kind: BossPieceKind.spearKnight,
          shieldHp: t15 ? 1 : 0,
          diagAttack: t15,
        );
        board[targetSq] = spear;
        final spawned = <int>[targetSq];
        if (s.turnNumber >= 8) {
          final tf = targetSq % 8;
          for (var offset = 1; offset < 8; offset++) {
            final right = tf + offset;
            if (right < 8 && board[frontRank * 8 + right] == null) {
              board[frontRank * 8 + right] = spear;
              spawned.add(frontRank * 8 + right);
              break;
            }
            final left = tf - offset;
            if (left >= 0 && board[frontRank * 8 + left] == null) {
              board[frontRank * 8 + left] = spear;
              spawned.add(frontRank * 8 + left);
              break;
            }
          }
        }
        events.add(BossVisualEvent(
          type: 'spear_summon',
          squares: spawned,
          kind: BossPieceKind.spearKnight,
        ));

      case BossActionKind.move:
        final from = action.from;
        final to = action.to;
        if (from < 0 || from >= 64 || to < 0 || to >= 64 || from == to) {
          return null;
        }
        final moving = board[from];
        if (moving == null ||
            moving.side != side ||
            moving.isFrozen ||
            moving.kind == BossPieceKind.wallSegment) {
          return null;
        }
        final target = board[to];
        if (target != null && (target.side == side || target.kind.isRoyal)) {
          return null;
        }

        // Stage 3/5: Shield or Wall bounce-back
        if (side == BossSide.black &&
            target != null &&
            target.side == BossSide.white &&
            target.kind == BossPieceKind.wallSegment &&
            wallHp > 0) {
          wallHp--;
          if (wallHp > 0) {
            events.add(BossVisualEvent(
              type: 'wall_hit',
              squares: [to, from],
              kind: BossPieceKind.wallSegment,
            ));
          } else {
            // Wall collapses at 0 HP
            final cleared = <int>[];
            for (var f = 0; f < 8; f++) {
              final wsq = wallRank * 8 + f;
              if (board[wsq]?.kind == BossPieceKind.wallSegment) {
                board[wsq] = null;
                cleared.add(wsq);
              }
            }
            wallRank = -1;
            if (moving.kind == BossPieceKind.king) blackCastling = 0;
            if (from == 63) blackCastling &= ~1;
            if (from == 56) blackCastling &= ~2;
            board[from] = null;
            var placedKind = action.promotion ?? moving.kind;
            if (moving.kind == BossPieceKind.pawn && (to ~/ 8) == 0) {
              placedKind = BossPieceKind.queen;
            }
            board[to] = BossSlot(side: side, kind: placedKind);
            events.add(BossVisualEvent(
              type: 'wall_collapse',
              squares: cleared,
              kind: BossPieceKind.wallSegment,
            ));
          }
        } else if (side == BossSide.black &&
            target != null &&
            target.side == BossSide.white &&
            (target.shieldHp > 0 ||
                (target.kind == BossPieceKind.arcaneBoss && arcaneShieldHp > 0))) {
          if (moving.kind == BossPieceKind.king &&
              isSquareAttacked(s, to, BossSide.white)) {
            return null;
          }
          if (target.shieldHp > 0) {
            board[to] = target.copyWith(shieldHp: target.shieldHp - 1);
          } else {
            arcaneShieldHp = 0;
          }
          events.add(BossVisualEvent(
            type: 'shield_break',
            squares: [to, from],
            kind: target.kind,
          ));
          final probe = s.copyWith(board: board, arcaneShieldHp: arcaneShieldHp);
          if (isInCheck(probe, BossSide.black)) {
            final recoilSq = _findShieldRecoilSquare(probe, board, to);
            if (recoilSq != null) {
              board[recoilSq] = board[to];
              board[to] = null;
            } else {
              if (moving.kind == BossPieceKind.king) blackCastling = 0;
              if (from == 63 || to == 63) blackCastling &= ~1;
              if (from == 56 || to == 56) blackCastling &= ~2;
              board[from] = null;
              var placedKind = action.promotion ?? moving.kind;
              if (moving.kind == BossPieceKind.pawn && (to ~/ 8) == 0) {
                placedKind = BossPieceKind.queen;
              }
              board[to] = BossSlot(
                side: side,
                kind: placedKind,
                frozenTurns: 0,
                cowTurns: placedKind == BossPieceKind.cow ? moving.cowTurns : 0,
                shieldHp: moving.shieldHp,
                diagAttack: moving.diagAttack,
              );
            }
          }
        } else {
          final wasCapture = target != null;

          if (side == BossSide.black && moving.kind == BossPieceKind.king) {
            blackCastling = 0;
            if (from == 60 && to == 62) {
              board[61] = board[63];
              board[63] = null;
            } else if (from == 60 && to == 58) {
              board[59] = board[56];
              board[56] = null;
            }
          }
          if (from == 63 || to == 63) blackCastling &= ~1;
          if (from == 56 || to == 56) blackCastling &= ~2;

          board[from] = null;
          var placedKind = action.promotion ?? moving.kind;
          if (side == BossSide.white &&
              moving.kind == BossPieceKind.alienPawn &&
              (to ~/ 8) == 7) {
            placedKind = BossPieceKind.alienBeast;
          } else if (side == BossSide.white &&
              moving.kind == BossPieceKind.spearKnight &&
              (to ~/ 8) == 7) {
            placedKind = BossPieceKind.royalLancer;
            events.add(BossVisualEvent(
              type: 'lancer_promote',
              squares: [to],
              kind: BossPieceKind.royalLancer,
            ));
          } else if (side == BossSide.black &&
              moving.kind == BossPieceKind.pawn &&
              (to ~/ 8) == 0) {
            placedKind = BossPieceKind.queen;
          }
          board[to] = BossSlot(
            side: side,
            kind: placedKind,
            frozenTurns: 0,
            cowTurns: placedKind == BossPieceKind.cow ? moving.cowTurns : 0,
            shieldHp: moving.shieldHp,
            diagAttack: moving.diagAttack,
          );

          if (wasCapture) {
            events.add(BossVisualEvent(
              type: 'capture',
              squares: [to],
              kind: placedKind,
            ));
          }

          if (side == BossSide.white) {
            if (action.isQueenLeap) {
              usedQueenLeap = true;
              events.add(BossVisualEvent(
                type: 'queen_leap',
                squares: [from, to],
                kind: BossPieceKind.hexKing,
              ));
            }

            if (s.stage == BossStageId.arcaneBoss && wasCapture) {
              whiteKills++;
              arcaneEnergy =
                  math.min(20, arcaneEnergy + target.kind.arcaneEnergyValue);
            }

            if (s.stage == BossStageId.hexKing && wasCapture) {
              whiteKills++;
              if (whiteKills % 2 == 0) {
                final cycle = ((whiteKills ~/ 2) - 1) % 4;
                final allyKind = switch (cycle) {
                  0 => BossPieceKind.hexKnight,
                  1 => BossPieceKind.hexBishop,
                  2 => BossPieceKind.hexRook,
                  _ => BossPieceKind.hexQueen,
                };
                // Summons are guards: they appear next to the White king, not
                // at the capture square in Black's camp (that fed a forced
                // mate in 2-3 from the start position).
                final origin = _findKingInBoard(board, BossSide.white);
                if (origin != null) {
                  final spawnSq = _findNearestEmpty(board, origin);
                  if (spawnSq != null) {
                    board[spawnSq] =
                        BossSlot(side: BossSide.white, kind: allyKind);
                    events.add(BossVisualEvent(
                      type: 'hex_summon',
                      squares: [spawnSq],
                      kind: allyKind,
                    ));
                  }
                }
              }
            }

            if (s.stage == BossStageId.hexKing &&
                moving.kind == BossPieceKind.hexKing &&
                whiteKills >= 5) {
              final novaFrozen = <int>[];
              final jf = to % 8;
              final jr = to ~/ 8;
              for (final (df, dr) in _kingDeltas) {
                final nf = jf + df;
                final nr = jr + dr;
                if (nf < 0 || nf >= 8 || nr < 0 || nr >= 8) continue;
                final nsq = nr * 8 + nf;
                final adj = board[nsq];
                if (adj != null &&
                    adj.side == BossSide.black &&
                    adj.kind != BossPieceKind.king) {
                  board[nsq] = adj.copyWith(
                    frozenTurns: math.max(1, adj.frozenTurns),
                  );
                  novaFrozen.add(nsq);
                }
              }
              if (novaFrozen.isNotEmpty) {
                events.add(BossVisualEvent(
                  type: 'frost_lock',
                  squares: novaFrozen,
                  kind: BossPieceKind.hexKing,
                ));
              }
            }

            if (s.stage == BossStageId.alienPawn) {
              if (wasCapture) {
                whiteKills++;
                if (whiteKills % 3 == 0) {
                  mutateCharges++;
                }
              }
              if (moving.kind == BossPieceKind.alienPawn) {
                if (placedKind == BossPieceKind.alienBeast) {
                  events.add(BossVisualEvent(
                    type: 'alien_evolve',
                    squares: [to],
                    kind: BossPieceKind.alienBeast,
                  ));
                }
                if (wasCapture) {
                  final spawned = _spawnAlienCaptureClones(board, to);
                  if (spawned.isNotEmpty) {
                    events.add(BossVisualEvent(
                      type: 'alien_double_spawn',
                      squares: spawned,
                      kind: BossPieceKind.alienPawn,
                    ));
                  }
                } else {
                  final csq = _spawnAlienMoveClone(board, to);
                  if (csq != null) {
                    events.add(BossVisualEvent(
                      type: 'alien_clone',
                      squares: [csq],
                      kind: BossPieceKind.alienPawn,
                    ));
                  }
                }
              } else if (moving.kind == BossPieceKind.alienBeast &&
                  _countAliens(board) < 14 &&
                  board[from] == null) {
                board[from] = const BossSlot(
                  side: BossSide.white,
                  kind: BossPieceKind.alienPawn,
                );
                events.add(BossVisualEvent(
                  type: 'alien_clone',
                  squares: [from],
                  kind: BossPieceKind.alienPawn,
                ));
              }
            }
          }
        }
    }

    if (side == BossSide.white) {
      if (usedQueenLeap) {
        queenLeapCd = whiteKills >= 4 ? 1 : 2;
      } else if (queenLeapCd > 0) {
        queenLeapCd--;
      }
      if (!usedHiveMarch && hiveMarchCd > 0) {
        hiveMarchCd--;
      }
      if (!usedSpecial && specialCd > 0) {
        specialCd--;
      }
    }

    var next = s.copyWith(
      board: board,
      whiteKills: whiteKills,
      queenLeapCd: queenLeapCd,
      hiveMarchCd: hiveMarchCd,
      arcaneEnergy: arcaneEnergy,
      arcaneShieldHp: arcaneShieldHp,
      wallRank: wallRank,
      wallHp: wallHp,
      wallT5Applied: wallT5Applied,
      specialCd: specialCd,
      mutateCharges: mutateCharges,
      blackCastling: blackCastling,
    );
    if (isInCheck(next, side)) return null;

    // End-of-Black-turn ticks: Frozen & Cow Abduction (only while UFO is alive)
    if (side == BossSide.black) {
      final abducted = <int>[];
      final ufoAlive = next.stage == BossStageId.alienUfo && next.isUfoAlive;
      for (var sq = 0; sq < 64; sq++) {
        final slot = board[sq];
        if (slot != null && slot.side == BossSide.black) {
          var nextFrozen = slot.frozenTurns > 0 ? slot.frozenTurns - 1 : 0;
          var nextCow = slot.cowTurns;
          if (ufoAlive && slot.kind == BossPieceKind.cow && nextCow > 0) {
            nextCow--;
            if (nextCow == 0) {
              board[sq] = null;
              abducted.add(sq);
              continue;
            }
          }
          if (nextFrozen != slot.frozenTurns || nextCow != slot.cowTurns) {
            board[sq] = slot.copyWith(frozenTurns: nextFrozen, cowTurns: nextCow);
          }
        }
      }
      if (abducted.isNotEmpty) {
        next = next.copyWith(board: board);
        if (isInCheck(next, side)) return null;
        events.add(BossVisualEvent(
          type: 'cow_abduct',
          squares: abducted,
          kind: BossPieceKind.cow,
        ));
      }
    }

    final nextTurn = side.opp;
    final nextTurnNum =
        side == BossSide.black ? s.turnNumber + 1 : s.turnNumber;
    if (next.stage == BossStageId.theWall &&
        side == BossSide.black &&
        nextTurnNum >= 4 &&
        !wallT5Applied &&
        wallHp > 0 &&
        wallRank >= 0) {
      wallT5Applied = true;
      wallHp += 2;
      events.add(BossVisualEvent(
        type: 'wall_upgrade',
        squares: [for (var f = 0; f < 8; f++) wallRank * 8 + f],
        kind: BossPieceKind.wallSegment,
      ));
    }
    next = next.copyWith(
      turn: nextTurn,
      turnNumber: nextTurnNum,
      wallHp: wallHp,
      wallT5Applied: wallT5Applied,
    );

    if (isInCheck(next, nextTurn)) {
      final ksq = next.findKing(nextTurn);
      if (ksq != null) {
        events.add(BossVisualEvent(type: 'check', squares: [ksq]));
      }
    }

    final hashes = List<String>.from(s.historyHashes)..add(stateHash(next));
    next = next.copyWith(historyHashes: hashes);
    return (next, events);
  }

  static BossState _maybeTriggerMothershipSacrifice(
    BossState state,
    List<BossVisualEvent> events,
  ) {
    if (state.stage != BossStageId.alienUfo ||
        state.mothershipUsed ||
        state.turn != BossSide.white ||
        !isInCheck(state, BossSide.white) ||
        _hasAnyLegalReply(state)) {
      return state;
    }
    final ufoSq = state.findKind(BossSide.white, BossPieceKind.alienUfo);
    final oldWk = state.findKing(BossSide.white);
    if (ufoSq == null || oldWk == null) return state;

    final board = List<BossSlot?>.from(state.board);
    board[ufoSq] = null;
    board[oldWk] = null;

    var probe = state.copyWith(board: board, mothershipUsed: true);
    int kingDst;
    if (board[12] == null && !isSquareAttacked(probe, 12, BossSide.black)) {
      kingDst = 12;
    } else {
      kingDst = _findNearestSafeEmptyForKing(probe, 12) ?? oldWk;
    }
    board[kingDst] =
        const BossSlot(side: BossSide.white, kind: BossPieceKind.king);

    final sacSquares = <int>[kingDst];
    var spawned = 0;
    for (final rsq in _emptySortedByDist(board, kingDst)) {
      if (spawned >= 3) break;
      board[rsq] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.rook);
      final blackCheck = probe.copyWith(board: board, turn: BossSide.black);
      if (!isInCheck(blackCheck, BossSide.black) &&
          _hasAnyLegalReply(blackCheck)) {
        sacSquares.add(rsq);
        spawned++;
      } else {
        board[rsq] = null;
      }
    }

    events.removeWhere((e) => e.type == 'check' && e.squares.contains(oldWk));
    events.add(BossVisualEvent(
      type: 'mothership_sacrifice',
      squares: sacSquares,
      kind: BossPieceKind.rook,
    ));
    var out = probe.copyWith(board: board);
    final postH = stateHash(out);
    final updatedHashes = List<String>.from(out.historyHashes);
    if (updatedHashes.isNotEmpty) {
      updatedHashes[updatedHashes.length - 1] = postH;
    } else {
      updatedHashes.add(postH);
    }
    return out.copyWith(historyHashes: updatedHashes);
  }

  static int? _findNearestSafeEmptyForKing(BossState s, int origin) {
    for (final sq in _emptySortedByDist(s.board, origin)) {
      if (!isSquareAttacked(s, sq, BossSide.black)) return sq;
    }
    return null;
  }

  static int? _findShieldRecoilSquare(
    BossState base,
    List<BossSlot?> board,
    int fromSq,
  ) {
    final piece = board[fromSq];
    if (piece == null) return null;
    final of = fromSq % 8;
    final or = fromSq ~/ 8;
    final candidates = <(int, int, int, int)>[];
    for (var sq = 0; sq < 64; sq++) {
      if (board[sq] != null) continue;
      final f = sq % 8;
      final r = sq ~/ 8;
      final cheb = math.max((f - of).abs(), (r - or).abs());
      candidates.add((cheb, r, f, sq));
    }
    candidates.sort((a, b) {
      final c1 = a.$1.compareTo(b.$1);
      if (c1 != 0) return c1;
      final c2 = a.$2.compareTo(b.$2);
      if (c2 != 0) return c2;
      return a.$3.compareTo(b.$3);
    });
    for (final (_, _, _, sq) in candidates) {
      final testBoard = List<BossSlot?>.from(board);
      testBoard[sq] = piece;
      testBoard[fromSq] = null;
      if (!isInCheck(base.copyWith(board: testBoard), BossSide.black)) {
        return sq;
      }
    }
    return null;
  }

  static List<int> _emptySortedByDist(List<BossSlot?> board, int origin) {
    final of = origin % 8;
    final or = origin ~/ 8;
    final list = <(int, int, int)>[];
    for (var sq = 0; sq < 64; sq++) {
      if (board[sq] != null) continue;
      final df = ((sq % 8) - of).abs();
      final dr = ((sq ~/ 8) - or).abs();
      list.add((math.max(df, dr), df * df + dr * dr, sq));
    }
    list.sort((a, b) {
      final c1 = a.$1.compareTo(b.$1);
      if (c1 != 0) return c1;
      final c2 = a.$2.compareTo(b.$2);
      return c2 != 0 ? c2 : a.$3.compareTo(b.$3);
    });
    return list.map((e) => e.$3).toList(growable: false);
  }

  static int? _findKingInBoard(List<BossSlot?> board, BossSide side) {
    for (var i = 0; i < 64; i++) {
      final s = board[i];
      if (s != null && s.side == side && s.kind.isRoyal) return i;
    }
    return null;
  }

  static int? _findNearestEmpty(List<BossSlot?> board, int origin) {
    final sorted = _emptySortedByDist(board, origin);
    return sorted.isEmpty ? null : sorted.first;
  }

  static int _countAliens(List<BossSlot?> board) => board
      .where((s) => s != null && s.side == BossSide.white && s.kind.isAlien)
      .length;

  static int? _spawnAlienMoveClone(List<BossSlot?> board, int to) {
    if (_countAliens(board) >= 14) return null;
    final tf = to % 8;
    final tr = to ~/ 8;
    final candidates = tr >= 7
        ? [(tf + 1, 6), (tf - 1, 6), (tf, 6)]
        : [(tf + 1, tr), (tf - 1, tr)];
    for (final (nf, nr) in candidates) {
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        if (board[nsq] == null) {
          board[nsq] = const BossSlot(
            side: BossSide.white,
            kind: BossPieceKind.alienPawn,
          );
          return nsq;
        }
      }
    }
    return null;
  }

  static List<int> _spawnAlienCaptureClones(List<BossSlot?> board, int to) {
    final spawned = <int>[];
    final tf = to % 8;
    final tr = to ~/ 8;
    final candidates = tr >= 7
        ? [(tf, 6), (tf + 1, 6), (tf - 1, 6)]
        : [
            (tf + 1, tr),
            (tf - 1, tr),
            (tf, tr - 1),
            (tf + 1, tr - 1),
            (tf - 1, tr - 1),
          ];
    for (final (nf, nr) in candidates) {
      if (spawned.length >= 2 || _countAliens(board) >= 14) break;
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final nsq = nr * 8 + nf;
        if (board[nsq] == null) {
          board[nsq] = const BossSlot(
            side: BossSide.white,
            kind: BossPieceKind.alienPawn,
          );
          spawned.add(nsq);
        }
      }
    }
    return spawned;
  }

  static bool _hasAnyLegalReply(BossState s) {
    for (final act in _generatePseudo(s)) {
      if (_applyUnchecked(s, act) != null) return true;
    }
    return false;
  }

  static List<BossAction> legalActionsFast(BossState s) {
    if (s.outcome != BossOutcome.ongoing) return const [];
    final legal = <BossAction>[];
    for (final act in _generatePseudo(s)) {
      final applied = _applyUnchecked(s, act);
      if (applied == null) continue;
      final next = applied.$1;
      if (s.turn == BossSide.white &&
          s.turnNumber == 1 &&
          isInCheck(next, BossSide.black) &&
          !_hasAnyLegalReply(next)) {
        continue;
      }
      legal.add(act);
    }
    return legal;
  }

  static List<BossLegalAction> legalActionsDetailed(BossState s) {
    final actions = legalActionsFast(s);
    final out = <BossLegalAction>[];
    for (final act in actions) {
      final isCapture = act.kind == BossActionKind.move &&
          act.to >= 0 &&
          s.board[act.to] != null;
      var causesStalemate = false;
      if (s.turn == BossSide.white) {
        final applied = _applyUnchecked(s, act);
        if (applied != null) {
          final next = applied.$1;
          if (!isInCheck(next, BossSide.black) && !_hasAnyLegalReply(next)) {
            causesStalemate = true;
          }
        }
      }
      out.add(BossLegalAction(
        action: act,
        isCapture: isCapture,
        causesStalemate: causesStalemate,
      ));
    }
    return out;
  }

  static BossStepResult? applyAction(BossState s, BossAction action) {
    final legal = legalActionsFast(s);
    if (!legal.contains(action)) return null;
    final applied = _applyUnchecked(s, action);
    if (applied == null) return null;
    var next = applied.$1;
    final events = List<BossVisualEvent>.from(applied.$2);

    next = _maybeTriggerMothershipSacrifice(next, events);

    if (next.historyHashes.isNotEmpty) {
      final lastH = next.historyHashes.last;
      final reps = next.historyHashes.where((h) => h == lastH).length;
      if (reps >= 3) {
        next = next.copyWith(
          outcome: BossOutcome.draw,
          outcomeReason: 'repetition',
        );
        return BossStepResult(
          state: next,
          legalActions: const [],
          events: events,
          chosenAction: action,
        );
      }
    }

    final hasNonRoyal =
        next.board.any((slot) => slot != null && !slot.kind.isRoyal);
    if (!hasNonRoyal) {
      next = next.copyWith(
        outcome: BossOutcome.draw,
        outcomeReason: 'insufficient_material',
      );
      return BossStepResult(
        state: next,
        legalActions: const [],
        events: events,
        chosenAction: action,
      );
    }

    if (!_hasAnyLegalReply(next)) {
      if (isInCheck(next, next.turn)) {
        next = next.copyWith(
          outcome: next.turn == BossSide.black
              ? BossOutcome.whiteWin
              : BossOutcome.blackWin,
          outcomeReason: 'checkmate',
        );
      } else {
        next = next.copyWith(
          outcome: BossOutcome.draw,
          outcomeReason: 'stalemate',
        );
      }
    }

    return BossStepResult(
      state: next,
      legalActions: next.outcome == BossOutcome.ongoing
          ? legalActionsDetailed(next)
          : const [],
      events: events,
      chosenAction: action,
    );
  }

  // ---- Dart Alpha-Beta Search (for Web fallback & test parity) ----

  static BossStepResult? pickBestMove(
    BossState state,
    BossDifficulty difficulty, {
    int budgetMs = 180,
  }) {
    final sw = Stopwatch()..start();
    final legal = legalActionsFast(state);
    if (legal.isEmpty) return null;

    legal.sort(
      (a, b) => _scoreOrder(state, b).compareTo(_scoreOrder(state, a)),
    );

    final maxDepth = switch (difficulty) {
      BossDifficulty.easy => 2,
      BossDifficulty.medium => 3,
      BossDifficulty.hard => 4,
    };
    final capMs = budgetMs.clamp(25, 450);

    var bestAct = legal.first;
    var bestEval = 0;
    var reachedDepth = 1;
    var aborted = false;

    for (var d = 1; d <= maxDepth; d++) {
      var iterBest = bestAct;
      var iterScore = -1000000;
      var rootAlpha = -1000000;
      final scored = <(BossAction, int)>[];

      for (final act in legal) {
        final applied = _applyUnchecked(state, act);
        if (applied == null) continue;
        final childBeta = (difficulty == BossDifficulty.easy || rootAlpha <= -999000)
            ? 1000000
            : math.min(1000000, -rootAlpha + 1);
        final res = _negamax(
          applied.$1,
          d - 1,
          -1000000,
          childBeta,
          1,
          difficulty,
          sw,
          capMs,
          () => aborted = true,
        );
        if (aborted) break;
        scored.add((act, -res));
        if (-res > iterScore) {
          iterScore = -res;
          iterBest = act;
          rootAlpha = -res;
        }
      }
      if (aborted) break;
      final picked = seededRootChoice(
        scored,
        difficulty,
        botRng(state.seed, state.turnNumber),
      );
      if (picked != null) {
        iterBest = picked.$1;
        iterScore = picked.$2;
      }
      bestAct = iterBest;
      bestEval = iterScore;
      reachedDepth = d;
      if (difficulty != BossDifficulty.easy) {
        final bestIdx = legal.indexOf(bestAct);
        if (bestIdx > 0) {
          legal.removeAt(bestIdx);
          legal.insert(0, bestAct);
        }
      }
      if (sw.elapsedMilliseconds >= (capMs * 7) ~/ 10) break;
    }

    final applied = applyAction(state, bestAct);
    if (applied == null) return null;
    final whiteCp = state.turn == BossSide.white ? bestEval : -bestEval;
    return BossStepResult(
      state: applied.state,
      legalActions: applied.legalActions,
      events: applied.events,
      chosenAction: bestAct,
      evalCp: whiteCp,
      depth: reachedDepth,
      elapsedMs: sw.elapsedMilliseconds,
    );
  }

  // ---- Move judgement (presentation only; never used by the bot) ----

  /// Fixed search depth for [analyzeBest] / [analyzeAction]. A fixed depth
  /// (no clock) keeps the hint, the move judgement and the after-battle
  /// review identical on every device.
  static const analysisDepth = 3;

  /// Best action for the side to move at [depth] with full threat & stage
  /// evaluation (plus quiescence), returning its centipawn score.
  static (BossAction, int)? analyzeBest(
    BossState s, {
    int depth = analysisDepth,
  }) {
    final legal = legalActionsFast(s);
    if (legal.isEmpty) return null;
    legal.sort((a, b) => _scoreOrder(s, b).compareTo(_scoreOrder(s, a)));
    final sw = Stopwatch()..start();
    const noCap = 1 << 30;
    BossAction? best;
    var alpha = -1000000;
    for (final act in legal) {
      final applied = _applyUnchecked(s, act);
      if (applied == null) continue;
      final score = -_negamax(
        applied.$1,
        depth - 1,
        -1000000,
        -alpha + 1,
        1,
        BossDifficulty.hard,
        sw,
        noCap,
        () {},
      );
      if (best == null || score > alpha) {
        alpha = score;
        best = act;
      }
    }
    if (best == null) return null;
    return (best, alpha);
  }

  /// Exact score (side to move, centipawns) of playing [action] in [s],
  /// searched like [analyzeBest]. Null when [action] is not legal.
  static int? analyzeAction(
    BossState s,
    BossAction action, {
    int depth = analysisDepth,
  }) {
    if (!legalActionsFast(s).contains(action)) return null;
    final applied = _applyUnchecked(s, action);
    if (applied == null) return null;
    final sw = Stopwatch()..start();
    return -_negamax(
      applied.$1,
      depth - 1,
      -1000000,
      1000000,
      1,
      BossDifficulty.hard,
      sw,
      1 << 30,
      () {},
    );
  }

  /// Deterministic per-match random word for the bot: a 32-bit shift-add
  /// mixer (no multiplication, every intermediate stays below 2^34), so the
  /// VM, Web/JS, Wasm and the Rust twin give identical values.
  static int botRng(int seed, int turnNumber) {
    const m = 0xFFFFFFFF;
    var x = (seed ^ ((turnNumber & 0xFFFF) << 16) ^ 0x9E3779B9) & m;
    for (var i = 0; i < 2; i++) {
      x = (x + ((x << 10) & m)) & m;
      x ^= x >> 6;
      x = (x + ((x << 3) & m)) & m;
      x ^= x >> 11;
      x = (x + ((x << 15) & m)) & m;
    }
    return x;
  }

  /// Seeded root choice shared with the Rust twin (`seeded_root_choice`):
  /// - Easy: when the best move is unique, not a mate, and the runner-up is
  ///   within 90 cp, a coin flip from [rng] plays the runner-up.
  /// - Every tier: exact ties are broken by [rng] instead of move order.
  static (BossAction, int)? seededRootChoice(
    List<(BossAction, int)> scored,
    BossDifficulty difficulty,
    int rng,
  ) {
    if (scored.isEmpty) return null;
    var best = scored.first.$2;
    for (final e in scored) {
      if (e.$2 > best) best = e.$2;
    }
    var target = best;
    final tieCount = scored.where((e) => e.$2 == best).length;
    if (difficulty == BossDifficulty.easy &&
        best < 50000 &&
        tieCount == 1 &&
        (rng & 1) == 0) {
      int? second;
      for (final e in scored) {
        if (e.$2 < best && (second == null || e.$2 > second)) second = e.$2;
      }
      if (second != null && best - second <= 90) target = second;
    }
    final cands = [
      for (final e in scored)
        if (e.$2 == target) e,
    ];
    return cands[(rng >> 1) % cands.length];
  }

  static int _quiescence(
    BossState s,
    int alpha,
    int beta,
    int qDepth,
    int ply,
    BossDifficulty diff,
    Stopwatch sw,
    int capMs,
    void Function() onAbort,
  ) {
    if (sw.elapsedMilliseconds >= capMs) {
      onAbort();
      return 0;
    }
    final legal = legalActionsFast(s);
    if (legal.isEmpty) {
      if (s.stage == BossStageId.alienUfo &&
          !s.mothershipUsed &&
          s.turn == BossSide.white &&
          isInCheck(s, BossSide.white) &&
          s.findKind(BossSide.white, BossPieceKind.alienUfo) != null) {
        final rescued = _maybeTriggerMothershipSacrifice(s, <BossVisualEvent>[]);
        if (rescued.mothershipUsed) {
          return _evaluate(rescued, diff);
        }
      }
      return isInCheck(s, s.turn) ? -90000 + ply : 0;
    }
    final stand = _evaluate(s, diff);
    if (stand >= beta) return beta;
    var a = alpha < stand ? stand : alpha;
    if (qDepth <= 0) return a;

    final caps = <BossAction>[
      for (final act in legal)
        if ((act.kind == BossActionKind.move &&
                act.to >= 0 &&
                s.board[act.to] != null) ||
            act.kind == BossActionKind.arcaneBlast ||
            act.kind == BossActionKind.tractorBeam ||
            act.kind == BossActionKind.wallAdvance ||
            act.kind == BossActionKind.gravityPull)
          act,
    ];
    caps.sort((x, y) => _scoreOrder(s, y).compareTo(_scoreOrder(s, x)));

    for (final act in caps) {
      final applied = _applyUnchecked(s, act);
      if (applied == null) continue;
      final score = -_quiescence(
        applied.$1,
        -beta,
        -a,
        qDepth - 1,
        ply + 1,
        diff,
        sw,
        capMs,
        onAbort,
      );
      if (sw.elapsedMilliseconds >= capMs) {
        onAbort();
        return 0;
      }
      if (score >= beta) return beta;
      if (score > a) a = score;
    }
    return a;
  }

  static int _negamax(
    BossState s,
    int depth,
    int alpha,
    int beta,
    int ply,
    BossDifficulty diff,
    Stopwatch sw,
    int capMs,
    void Function() onAbort,
  ) {
    if (sw.elapsedMilliseconds >= capMs) {
      onAbort();
      return 0;
    }
    if (depth == 0) {
      return switch (diff) {
        BossDifficulty.hard =>
          _quiescence(s, alpha, beta, 3, ply, diff, sw, capMs, onAbort),
        BossDifficulty.medium =>
          _quiescence(s, alpha, beta, 2, ply, diff, sw, capMs, onAbort),
        BossDifficulty.easy => _evaluate(s, diff),
      };
    }
    final actions = legalActionsFast(s);
    if (actions.isEmpty) {
      if (s.stage == BossStageId.alienUfo &&
          !s.mothershipUsed &&
          s.turn == BossSide.white &&
          isInCheck(s, BossSide.white) &&
          s.findKind(BossSide.white, BossPieceKind.alienUfo) != null) {
        final rescued = _maybeTriggerMothershipSacrifice(s, <BossVisualEvent>[]);
        if (rescued.mothershipUsed) {
          return _negamax(rescued, depth, alpha, beta, ply + 1, diff, sw, capMs, onAbort);
        }
      }
      return isInCheck(s, s.turn) ? -90000 + ply : 0;
    }
    actions.sort((a, b) => _scoreOrder(s, b).compareTo(_scoreOrder(s, a)));
    var best = -1000000;
    var a = alpha;
    for (final act in actions) {
      final applied = _applyUnchecked(s, act);
      if (applied == null) continue;
      final score = -_negamax(
        applied.$1,
        depth - 1,
        -beta,
        -a,
        ply + 1,
        diff,
        sw,
        capMs,
        onAbort,
      );
      if (sw.elapsedMilliseconds >= capMs) {
        onAbort();
        return 0;
      }
      if (score > best) best = score;
      if (score > a) a = score;
      if (a >= beta) break;
    }
    return best;
  }

  static int _scoreOrder(BossState s, BossAction act) {
    switch (act.kind) {
      case BossActionKind.hiveMarch:
        return 600;
      case BossActionKind.arcaneBlast:
        return 9500;
      case BossActionKind.tractorBeam:
        return 8500;
      case BossActionKind.frostLock:
        return 5200;
      case BossActionKind.arcaneShield:
        return 4200;
      case BossActionKind.wallAdvance:
        return 5400;
      case BossActionKind.summonSpear:
        return 5000;
      case BossActionKind.wallRetreat:
        return 800;
      case BossActionKind.gravityPull:
        return 6200;
      case BossActionKind.instantMutate:
        return 7500;
      case BossActionKind.warpSwap:
        return 6000;
      case BossActionKind.move:
        var score = 0;
        final victim = s.board[act.to];
        if (victim != null) {
          final attVal = s.board[act.from]?.kind.valueCp ?? 100;
          score += 10000 + victim.kind.valueCp * 10 - attVal;
        }
        if (act.promotion != null) score += 5000;
        if (act.isQueenLeap) score += 400;
        return score;
    }
  }

  static int _evaluate(BossState s, BossDifficulty diff) {
    var score = 0;
    var alienPawns = 0;
    int? whiteKingSq;
    int? blackKingSq;
    final blackPositions = <(int, BossSlot)>[];

    for (var sq = 0; sq < 64; sq++) {
      final slot = s.board[sq];
      if (slot == null) continue;
      final val = diff == BossDifficulty.easy
          ? switch (slot.kind) {
              BossPieceKind.alienPawn => 100,
              BossPieceKind.hexKnight => 320,
              BossPieceKind.hexBishop => 330,
              BossPieceKind.hexRook => 500,
              BossPieceKind.hexQueen ||
              BossPieceKind.alienBeast ||
              BossPieceKind.arcaneBoss ||
              BossPieceKind.alienUfo =>
                900,
              BossPieceKind.wallSegment => 0,
              BossPieceKind.spearKnight => 320,
              BossPieceKind.royalLancer => 600,
              _ => slot.kind.valueCp,
            }
          : slot.kind.valueCp;
      final shieldVal = diff == BossDifficulty.easy ? 0 : slot.shieldHp * 180;
      final r = sq ~/ 8;
      final f = sq % 8;
      final center = (3 - math.min<int>((f - 3).abs(), (f - 4).abs())) * 6 +
          (3 - math.min<int>((r - 3).abs(), (r - 4).abs())) * 6;
      if (slot.side == BossSide.black) {
        final frozenPenalty = slot.isFrozen ? val ~/ 3 : 0;
        score += (val +
                shieldVal -
                frozenPenalty +
                (slot.kind != BossPieceKind.king ? center : 0))
            .toInt();
        if (slot.kind == BossPieceKind.king) {
          blackKingSq = sq;
        } else {
          blackPositions.add((sq, slot));
        }
        if (slot.kind == BossPieceKind.cow && diff != BossDifficulty.easy) {
          score -= (4 - slot.cowTurns) * 35;
        }
      } else {
        score -= val + shieldVal;
        if (slot.kind.isRoyal) whiteKingSq = sq;
        if (slot.kind == BossPieceKind.alienPawn) {
          alienPawns++;
          if (diff != BossDifficulty.easy) score -= r * r * 14;
        }
      }
    }

    final stageScale = switch (diff) {
      BossDifficulty.easy => 35,
      BossDifficulty.medium => 70,
      BossDifficulty.hard => 100,
    };
    if (diff != BossDifficulty.easy && s.stage == BossStageId.alienPawn) {
      if (alienPawns <= 2) score += ((3 - alienPawns) * 140 * stageScale) ~/ 100;
      score -= (s.alienCount * 55 * stageScale) ~/ 100;
    }
    if (diff != BossDifficulty.easy &&
        s.stage == BossStageId.hexKing &&
        s.queenLeapCd > 0) {
      score += (s.queenLeapCd * 35 * stageScale) ~/ 100;
    }
    if (diff != BossDifficulty.easy && s.stage == BossStageId.arcaneBoss) {
      score -= (s.arcaneEnergy * 28 * stageScale) ~/ 100;
      if (s.arcaneShieldHp > 0) score -= (220 * stageScale) ~/ 100;
      if (s.arcaneEnergy >= 10) {
        for (var i = 0; i < blackPositions.length; i++) {
          final sq1 = blackPositions[i].$1;
          for (var j = i + 1; j < blackPositions.length; j++) {
            final sq2 = blackPositions[j].$1;
            if (((sq1 % 8) - (sq2 % 8)).abs() <= 2 &&
                ((sq1 ~/ 8) - (sq2 ~/ 8)).abs() <= 2) {
              score -= (35 * stageScale) ~/ 100;
            }
          }
        }
      }
    }
    if (diff != BossDifficulty.easy && s.stage == BossStageId.alienUfo) {
      final ufoSq = s.findKind(BossSide.white, BossPieceKind.alienUfo);
      if (ufoSq != null) {
        for (final (bsq, bslot) in blackPositions) {
          if (bslot.kind.isTractorConvertible &&
              _ufoReachesSquare(s.board, ufoSq, bsq)) {
            score -= (bslot.kind.valueCp * stageScale) ~/ 300;
          }
        }
      } else {
        score += (400 * stageScale) ~/ 100;
      }
    }
    if (s.stage == BossStageId.theWall) {
      if (s.wallHp > 0 && s.wallRank >= 0) {
        score -= (s.wallHp * 110 * stageScale) ~/ 100;
        score -= (s.wallRank * 65 * stageScale) ~/ 100;
        if (diff != BossDifficulty.easy) {
          for (final (bsq, bslot) in blackPositions) {
            final br = bsq ~/ 8;
            if (bslot.kind == BossPieceKind.knight && br < s.wallRank) {
              score += (240 * stageScale) ~/ 100;
            }
            if (br == 7 && bslot.kind != BossPieceKind.king) {
              score -= (35 * stageScale) ~/ 100;
            }
          }
        }
      } else {
        score += (450 * stageScale) ~/ 100;
      }
    }
    if (diff != BossDifficulty.easy) {
      if (whiteKingSq != null) {
        final wf = whiteKingSq % 8;
        final wr = whiteKingSq ~/ 8;
        final edge = math.min(math.min(wf, 7 - wf), math.min(wr, 7 - wr));
        score += ((3 - edge) * 20 * stageScale) ~/ 100;
      }
      if (blackKingSq != null) {
        final bf = blackKingSq % 8;
        final br = blackKingSq ~/ 8;
        score += br * 10;
        if (br < 6) score -= (7 - br) * 22;
        for (var df = -1; df <= 1; df++) {
          final nf = bf + df;
          if (nf >= 0 && nf < 8 && br > 0) {
            final front = s.board[(br - 1) * 8 + nf];
            if (front != null &&
                front.side == BossSide.black &&
                front.kind == BossPieceKind.pawn) {
              score += 18;
            }
          }
        }
        for (final (df, dr) in _kingDeltas) {
          final nf = bf + df;
          final nr = br + dr;
          if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
            if (isSquareAttacked(s, nr * 8 + nf, BossSide.white)) {
              score -= 22;
            }
          }
        }
      }
      final hangDiv = diff == BossDifficulty.hard ? 3 : 4;
      for (final (sq, slot) in blackPositions) {
        if (isSquareAttacked(s, sq, BossSide.white)) {
          final defended = isSquareAttacked(s, sq, BossSide.black);
          score -= defended
              ? slot.kind.valueCp ~/ (hangDiv * 2)
              : slot.kind.valueCp ~/ hangDiv;
        }
      }
    }
    return s.turn == BossSide.black ? score : -score;
  }
}
