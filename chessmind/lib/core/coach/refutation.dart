/// Wrong-move feedback (improvement plan, Phase 1 item 6): show WHY a move
/// fails by playing the opponent's refutation on the board, with one short
/// sentence generated only from verified facts.
///
/// Sources, strongest evidence first:
/// 1. an immediate checkmate found by exhaustive search (certain);
/// 2. the engine's best reply (attributed to the engine when the reply has no
///    concrete fact such as a capture, check or attack);
/// 3. a free capture of an undefended piece (certain, no engine needed).
///
/// When the engine says the mover is still clearly better after the "wrong"
/// move, the coach does not invent a punishment: it only says the move is not
/// the exercise's solution.
library;

import 'package:dartchess/dartchess.dart';

import 'coach_phrases.dart';
import 'move_facts.dart';

enum RefutationSource { mateSearch, engine, freeCapture }

enum WrongMoveVerdict {
  /// The opponent has a concrete punishing reply (shown on the board).
  refuted,

  /// The engine still rates the move clearly good for the mover.
  stillGood,

  /// Nothing verifiable to say beyond "not the solution".
  unknown,
}

class Refutation {
  const Refutation({
    required this.wrong,
    required this.reply,
    required this.source,
  });

  /// Facts of the learner's move.
  final MoveFacts wrong;

  /// Facts of the opponent's reply (played in `wrong.after`).
  final MoveFacts reply;
  final RefutationSource source;
}

class WrongMoveFeedback {
  const WrongMoveFeedback({
    required this.verdict,
    required this.wrongSan,
    this.refutation,
  });

  final WrongMoveVerdict verdict;
  final String wrongSan;
  final Refutation? refutation;

  /// The coach sentence for this feedback.
  CoachLine get line {
    final r = refutation;
    if (verdict == WrongMoveVerdict.refuted && r != null) {
      return refutationLine(r);
    }
    if (verdict == WrongMoveVerdict.stillGood && wrongSan.isNotEmpty) {
      return CoachPhrases.wrongButStillGood(wrongSan);
    }
    return CoachPhrases.notTheSolution;
  }
}

/// Engine scores at or above this (centipawns, mover's view) mean the move is
/// still clearly good — no punishment is claimed.
const int kStillGoodThresholdCp = 200;

/// Builds the feedback for [wrongMove] played in [before].
///
/// [engineReplyUci] is the engine's best reply in the position after the
/// wrong move (null when no engine answered). [moverScoreCp] is the engine
/// evaluation of that position from the **mover's** point of view (mate =
/// ±10000-ish), null when unknown.
WrongMoveFeedback analyzeWrongMove(
  Position before,
  Move wrongMove, {
  String? engineReplyUci,
  int? moverScoreCp,
}) {
  final wf = moveFactsOf(before, wrongMove);
  if (wf == null) {
    return const WrongMoveFeedback(
      verdict: WrongMoveVerdict.unknown,
      wrongSan: '',
    );
  }
  final after = wf.after;
  if (after.isGameOver) {
    return WrongMoveFeedback(
      verdict: WrongMoveVerdict.unknown,
      wrongSan: wf.san,
    );
  }

  Refutation? build(Move? m, RefutationSource src) {
    final rf = moveFactsOf(after, m);
    if (rf == null) return null;
    return Refutation(wrong: wf, reply: rf, source: src);
  }

  final mate = build(findMateInOne(after), RefutationSource.mateSearch);
  if (mate != null) {
    return WrongMoveFeedback(
      verdict: WrongMoveVerdict.refuted,
      wrongSan: wf.san,
      refutation: mate,
    );
  }
  if (moverScoreCp != null && moverScoreCp >= kStillGoodThresholdCp) {
    return WrongMoveFeedback(
      verdict: WrongMoveVerdict.stillGood,
      wrongSan: wf.san,
    );
  }
  final engine = engineReplyUci == null
      ? null
      : build(Move.parse(engineReplyUci), RefutationSource.engine);
  if (engine != null) {
    return WrongMoveFeedback(
      verdict: WrongMoveVerdict.refuted,
      wrongSan: wf.san,
      refutation: engine,
    );
  }
  final free = build(findFreeCapture(after), RefutationSource.freeCapture);
  if (free != null) {
    return WrongMoveFeedback(
      verdict: WrongMoveVerdict.refuted,
      wrongSan: wf.san,
      refutation: free,
    );
  }
  return WrongMoveFeedback(verdict: WrongMoveVerdict.unknown, wrongSan: wf.san);
}

/// The sentence for a refutation — every clause is a fact of [r.reply].
CoachLine refutationLine(Refutation r) {
  final w = r.wrong.san;
  final f = r.reply;
  final rs = f.san;
  if (f.isMate) return CoachPhrases.refuteMate(w, rs);
  final captured = f.captured;
  if (captured != null) {
    if (f.capturedWasUndefended && pieceValue(captured) >= 3) {
      return CoachPhrases.refuteFreeCapture(w, rs, captured);
    }
    return CoachPhrases.refuteCapture(w, rs, captured);
  }
  final attacked = f.attacked;
  final bigAttack = attacked != null && pieceValue(attacked) >= 3;
  if (f.givesCheck) {
    return bigAttack
        ? CoachPhrases.refuteCheckAttack(w, rs, attacked)
        : CoachPhrases.refuteCheck(w, rs);
  }
  if (f.promotion != null) return CoachPhrases.refutePromotion(w, rs);
  if (bigAttack) return CoachPhrases.refuteAttack(w, rs, attacked);
  return CoachPhrases.refuteEngineBest(w, rs);
}

/// Converts an engine score of the position after the wrong move (White's
/// view, centipawns or mate distance) to the mover's view.
int? moverScoreFromWhiteView({
  required Side mover,
  int? centipawns,
  int? mateIn,
}) {
  int? white;
  if (mateIn != null && mateIn != 0) {
    white = mateIn > 0 ? 10000 - mateIn.abs() * 10 : -10000 + mateIn.abs() * 10;
  } else if (centipawns != null) {
    white = centipawns;
  }
  if (white == null) return null;
  return mover == Side.white ? white : -white;
}
