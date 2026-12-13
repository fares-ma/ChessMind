import '../../../core/coach/coach_text.dart';
import '../engine/boss_engine_dart.dart';
import '../engine/boss_models.dart';
import '../talk/boss_facts.dart';
import '../talk/boss_lines.dart';

/// One player turn: the position before it, what was played and the
/// counters needed to restart from there ("retry from your mistake").
class BossMoveRecord {
  const BossMoveRecord({
    required this.ply,
    required this.before,
    required this.legalBefore,
    required this.action,
    required this.playerMovesCount,
    required this.capturesCount,
    required this.abilitiesUsedCount,
    required this.focus,
    required this.tacticUses,
    this.lastMoveFrom,
    this.lastMoveTo,
    this.capturedKind,
    this.judged = false,
    this.bestAction,
    this.bestScore = 0,
    this.playedScore = 0,
  });

  /// 1-based index of the player's move in this battle.
  final int ply;
  final BossState before;
  final List<BossLegalAction> legalBefore;
  final BossAction action;
  final int playerMovesCount;
  final int capturesCount;
  final int abilitiesUsedCount;
  final int focus;
  final int tacticUses;
  final int? lastMoveFrom;
  final int? lastMoveTo;

  /// Black piece taken by this move (plain captures only).
  final BossPieceKind? capturedKind;

  /// Engine judgement (fixed depth, see [BossEngineDart.analyzeBest]).
  final bool judged;
  final BossAction? bestAction;
  final int bestScore;
  final int playedScore;

  /// Centipawns lost against the engine's best move (never negative).
  int get loss => judged ? (bestScore - playedScore).clamp(0, 1 << 30) : 0;

  BossMoveRecord judge() {
    if (judged) return this;
    final best = BossEngineDart.analyzeBest(before);
    final played = BossEngineDart.analyzeAction(before, action);
    if (best == null || played == null) return this;
    return BossMoveRecord(
      ply: ply,
      before: before,
      legalBefore: legalBefore,
      action: action,
      playerMovesCount: playerMovesCount,
      capturesCount: capturesCount,
      abilitiesUsedCount: abilitiesUsedCount,
      focus: focus,
      tacticUses: tacticUses,
      lastMoveFrom: lastMoveFrom,
      lastMoveTo: lastMoveTo,
      capturedKind: capturedKind,
      judged: true,
      bestAction: best.$1,
      bestScore: best.$2,
      playedScore: played,
    );
  }
}

/// After-battle review built from judged [BossMoveRecord]s.
class BossBattleReview {
  const BossBattleReview({
    this.best,
    this.worst,
    required this.tacticUses,
    required this.judgedMoves,
  });

  /// A move that matched the engine's choice and improved the position the
  /// most since the previous move. Null when none qualifies.
  final BossMoveRecord? best;

  /// The move that lost the most against the engine's choice, when that
  /// loss is at least [mistakeThreshold]. Null means "no clear mistake".
  final BossMoveRecord? worst;

  final int tacticUses;
  final int judgedMoves;

  /// 1.5 pawns.
  static const mistakeThreshold = 150;

  /// Within this many centipawns a move counts as the engine's choice.
  static const matchTolerance = 30;

  static const mateScore = 80000;

  static BossBattleReview build(List<BossMoveRecord> records, int tacticUses) {
    final judged = [for (final r in records) if (r.judged) r];
    BossMoveRecord? worst;
    for (final r in judged) {
      if (r.loss >= mistakeThreshold && (worst == null || r.loss > worst.loss)) {
        worst = r;
      }
    }
    BossMoveRecord? best;
    var bestGain = 0;
    for (var i = 0; i < judged.length; i++) {
      final r = judged[i];
      if (r.loss > matchTolerance) continue;
      final prev = i == 0 ? 0 : judged[i - 1].playedScore;
      final gain = r.playedScore >= mateScore ? 1 << 20 : r.playedScore - prev;
      if (gain > bestGain) {
        bestGain = gain;
        best = r;
      }
    }
    return BossBattleReview(
      best: best,
      worst: worst,
      tacticUses: tacticUses,
      judgedMoves: judged.length,
    );
  }
}

/// Short, register-aware description of a player action, e.g.
/// "الدّاهية e2→d7" or "Hive March".
String describeBossAction(
  BossState before,
  BossAction a,
  CoachRegister r,
) {
  String t(String fusha, String egy, String en) =>
      coachTextFor(r, fusha: fusha, egy: egy, en: en);
  const lri = '\u2066';
  const pdi = '\u2069';
  String sq(int s) => s >= 0 ? BossFacts.squareName(s) : '';
  final piece = a.from >= 0 ? before.board[a.from] : null;
  final pieceName = piece != null ? bossPieceNoun(piece.kind, r) : '';
  final path = '$lri${sq(a.from)}→${sq(a.to)}$pdi';
  final target = '$lri${sq(a.to)}$pdi';
  switch (a.kind) {
    case BossActionKind.move:
      final leap = a.isQueenLeap
          ? t(' (قفزة الوزير)', ' (قفزة الوزير)', ' (Queen Leap)')
          : '';
      return '$pieceName $path$leap';
    case BossActionKind.tractorBeam:
      return '${t('شعاع التقييد', 'شعاع التقييد', 'Restraint Beam')} $target';
    case BossActionKind.hiveMarch:
      return t('زحف السرب', 'زحف السرب', 'Hive March');
    case BossActionKind.frostLock:
      return '${t('تجميد', 'تجميد', 'Frost Lock')} $target';
    case BossActionKind.arcaneBlast:
      return '${t('انفجار', 'انفجار', 'Arcane Blast')} $target';
    case BossActionKind.arcaneShield:
      return t('درع الرون', 'درع الرون', 'Rune Shield');
    case BossActionKind.wallAdvance:
      return t('تقدّم الجدار', 'تقدّم الجدار', 'Wall Advance');
    case BossActionKind.wallRetreat:
      return t('تراجع الجدار', 'تراجع الجدار', 'Wall Retreat');
    case BossActionKind.summonSpear:
      return '${t('استدعاء فارس رمح', 'استدعاء فارس رمح', 'Summon Spear Knight')} $target';
    case BossActionKind.gravityPull:
      return '${t('سحب', 'سحب', 'Gravity Pull')} $target';
    case BossActionKind.instantMutate:
      return '${t('طفرة', 'طفرة', 'Mutate')} $target';
    case BossActionKind.warpSwap:
      return '${t('تبديل', 'تبديل', 'Warp Swap')} $target';
  }
}
