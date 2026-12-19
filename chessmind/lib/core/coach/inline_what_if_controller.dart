import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

import '../engine/chess_engine_service.dart';
import '../theme/app_theme.dart';
import 'coach_text.dart';
import 'move_facts.dart';
import 'refutation.dart';

/// Immutable state for inline "What if?" exploration directly on the active
/// board in Review, Puzzles, Lessons, and Endgames.
class WhatIfState {
  const WhatIfState({
    required this.active,
    required this.anchorFen,
    required this.currentPosition,
    required this.branchMoves,
    this.lastMove,
    this.engineReplyMove,
    this.verdictAr,
    this.verdictEn,
    this.thinking = false,
  });

  factory WhatIfState.inactive(Position pos) => WhatIfState(
        active: false,
        anchorFen: pos.fen,
        currentPosition: pos,
        branchMoves: const [],
      );

  final bool active;
  final String anchorFen;
  final Position currentPosition;
  final List<Move> branchMoves;
  final Move? lastMove;
  final Move? engineReplyMove;
  final String? verdictAr;
  final String? verdictEn;
  final bool thinking;

  String? verdict(bool isArabic) => isArabic ? verdictAr : verdictEn;

  WhatIfState copyWith({
    bool? active,
    String? anchorFen,
    Position? currentPosition,
    List<Move>? branchMoves,
    Move? lastMove,
    bool clearLastMove = false,
    Move? engineReplyMove,
    bool clearEngineReply = false,
    String? verdictAr,
    String? verdictEn,
    bool? thinking,
  }) =>
      WhatIfState(
        active: active ?? this.active,
        anchorFen: anchorFen ?? this.anchorFen,
        currentPosition: currentPosition ?? this.currentPosition,
        branchMoves: branchMoves ?? this.branchMoves,
        lastMove: clearLastMove ? null : (lastMove ?? this.lastMove),
        engineReplyMove:
            clearEngineReply ? null : (engineReplyMove ?? this.engineReplyMove),
        verdictAr: verdictAr ?? this.verdictAr,
        verdictEn: verdictEn ?? this.verdictEn,
        thinking: thinking ?? this.thinking,
      );
}

/// Evaluates user-played hypothetical ("What if?") moves using the active
/// chess engine and produces a crisp 1-line causal verdict + reply arrow.
class InlineWhatIfService {
  const InlineWhatIfService._();

  static String _fmtEval(int? moverCp, int? mateInWhite, Side mover) {
    if (mateInWhite != null && mateInWhite != 0) {
      final moverMates =
          (mover == Side.white && mateInWhite > 0) ||
              (mover == Side.black && mateInWhite < 0);
      final n = mateInWhite.abs();
      return moverMates ? '+M$n' : '-M$n';
    }
    if (moverCp == null) return '0.0';
    final pawns = moverCp / 100.0;
    final abs = pawns.abs().toStringAsFixed(1);
    if (abs == '0.0') return '0.0';
    return pawns > 0 ? '+$abs' : '-$abs';
  }

  static Future<WhatIfState> evaluateUserBranch({
    required Position currentPos,
    required String anchorFen,
    required List<Move> previousBranch,
    required Move userMove,
    required ChessEngineService engine,
  }) async {
    if (!currentPos.isLegal(userMove)) {
      return WhatIfState(
        active: previousBranch.isNotEmpty,
        anchorFen: anchorFen,
        currentPosition: currentPos,
        branchMoves: previousBranch,
      );
    }

    final mover = currentPos.turn;
    final playedPair = currentPos.makeSan(userMove);
    final afterUser = playedPair.$1;
    final san = playedPair.$2;
    final nextBranch = <Move>[...previousBranch, userMove];

    if (afterUser.isGameOver) {
      final isMate = afterUser.isCheckmate;
      return WhatIfState(
        active: true,
        anchorFen: anchorFen,
        currentPosition: afterUser,
        branchMoves: nextBranch,
        lastMove: userMove,
        verdictAr: isMate
            ? 'كش مات فوري بعد \u2066$san\u2069.'
            : 'تنتهي هذه التجربة بالتعادل بعد \u2066$san\u2069.',
        verdictEn: isMate
            ? 'Immediate checkmate after $san.'
            : 'This branch ends in a draw after $san.',
        thinking: false,
      );
    }

    final eval = await engine.evaluate(
      afterUser.fen,
      depth: engine.isNativeStockfish ? 10 : 4,
      moveTimeMs: engine.isNativeStockfish ? 220 : 95,
    );

    final moverCp = moverScoreFromWhiteView(
      mover: mover,
      centipawns: eval.centipawns,
      mateIn: eval.mateIn,
    );

    final feedback = analyzeWrongMove(
      currentPos,
      userMove,
      engineReplyUci: eval.bestMoveUci,
      moverScoreCp: moverCp,
    );

    Move? replyMove;
    final candidateUci = eval.bestMoveUci;
    if (candidateUci != null && candidateUci.isNotEmpty) {
      final parsed = Move.parse(candidateUci);
      if (parsed != null && afterUser.isLegal(parsed)) {
        replyMove = parsed;
      }
    }
    if (replyMove == null && feedback.refutation != null) {
      final refMove = feedback.refutation!.reply.move;
      if (afterUser.isLegal(refMove)) {
        replyMove = refMove;
      }
    }

    final evalLabel = _fmtEval(moverCp, eval.mateIn, mover);
    String verdictAr;
    String verdictEn;

    if (feedback.verdict == WrongMoveVerdict.refuted &&
        feedback.refutation != null) {
      final r = feedback.refutation!;
      final line = refutationLine(r);
      final replySan = r.reply.san;
      if (moverCp != null && moverCp >= 120) {
        verdictAr = 'أفضلية (\u2066$evalLabel\u2069) بعد \u2066$san\u2069 · الرد الأقوى \u2066$replySan\u2069';
        verdictEn = 'Edge ($evalLabel) after $san · Best reply $replySan';
      } else if (moverCp != null && moverCp > -80) {
        verdictAr = 'متوازن (\u2066$evalLabel\u2069) بعد \u2066$san\u2069 · الرد \u2066$replySan\u2069';
        verdictEn = 'Balanced ($evalLabel) after $san · Reply $replySan';
      } else {
        verdictAr = line.inRegister(CoachRegister.fusha);
        verdictEn = line.inRegister(CoachRegister.english);
      }
    } else if (feedback.verdict == WrongMoveVerdict.stillGood) {
      verdictAr = 'تجربة قوية (\u2066$evalLabel\u2069) بعد \u2066$san\u2069.';
      verdictEn = 'Strong try ($evalLabel) after $san.';
    } else {
      final replySan =
          replyMove != null ? moveFactsOf(afterUser, replyMove)?.san : null;
      if (replySan != null) {
        verdictAr = 'تقييم \u2066$evalLabel\u2069 بعد \u2066$san\u2069 · رد الخصم \u2066$replySan\u2069';
        verdictEn = 'Eval $evalLabel after $san · Reply $replySan';
      } else {
        verdictAr = 'تقييم \u2066$evalLabel\u2069 بعد \u2066$san\u2069.';
        verdictEn = 'Eval $evalLabel after $san.';
      }
    }

    return WhatIfState(
      active: true,
      anchorFen: anchorFen,
      currentPosition: afterUser,
      branchMoves: nextBranch,
      lastMove: userMove,
      engineReplyMove: replyMove,
      verdictAr: verdictAr,
      verdictEn: verdictEn,
      thinking: false,
    );
  }
}

/// Calm matte 1-tap pill to exit inline "What if?" exploration and restore the
/// anchor board position.
class WhatIfReturnPill extends StatelessWidget {
  const WhatIfReturnPill({
    super.key = const ValueKey('what_if_return_btn'),
    required this.isArabic,
    required this.onPressed,
    this.compact = false,
  });

  final bool isArabic;
  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final fg = theme.colorScheme.onSurface;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: compact ? 5 : 8,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border, width: 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.undo_rounded,
                size: compact ? 14 : 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                isArabic ? 'العودة للمسار ↩' : 'Return to line ↩',
                style: TextStyle(
                  fontSize: compact ? 11.5 : 12.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
