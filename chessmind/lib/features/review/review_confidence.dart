import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/coach/coach_text.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import 'game_review_service.dart';

/// How sure the engine is about a review verdict.
///
/// The app never states a verdict the engine is not sure of: a move whose
/// verdict is not [confident] is shown and narrated with the neutral label
/// instead of "Inaccuracy / Mistake / Blunder / Brilliant".
enum VerdictConfidence {
  /// The verdict is backed by a deep-enough, consistent evaluation.
  confident,

  /// The played move and the engine's move are within
  /// [ReviewConfidence.kCloseCallMaxCpLoss] of each other.
  closeCall,

  /// The eval gap is real, but both moves keep the same game result (the
  /// win chance barely moves, e.g. +9 → +6).
  sameOutcome,

  /// The analysis was too shallow, or two measurements of the same move
  /// disagree, so no verdict is given.
  uncertain,
}

/// Thresholds + pure decision rules for [VerdictConfidence].
///
/// All numbers are from the mover's point of view and in centipawns
/// (100 = one pawn) unless stated otherwise.
class ReviewConfidence {
  const ReviewConfidence._();

  /// A loss of at most this much (≈ 0.7 pawn) is within engine noise at
  /// review depths (9–12): "Both moves are close".
  static const int kCloseCallMaxCpLoss = 70;

  /// If the mover's win chance drops by less than this many percentage
  /// points, the result does not change: "Both moves keep the same result".
  static const double kSameOutcomeMaxWinDropPct = 4.0;

  /// Searches shallower than this are not trusted for a verdict
  /// (the browser's built-in fallback engine searches 2–4 plies).
  static const int kMinReliableDepth = 8;

  /// Two measurements of the same move (multi-PV gap vs. sequential evals,
  /// or review eval vs. a fresh deeper re-check) that differ by more than
  /// this are "unstable": no verdict.
  static const int kUnstableDisagreementCp = 100;

  /// Classifications that carry a verdict which can be wrong.
  static bool isJudgement(MoveClassification cls) =>
      cls == MoveClassification.brilliant ||
      cls == MoveClassification.great ||
      cls == MoveClassification.inaccuracy ||
      cls == MoveClassification.mistake ||
      cls == MoveClassification.blunder;

  /// Mover-perspective score of [e] (mate folded into ±10000-ish).
  static int forMover(EngineEvaluation e, Side mover) {
    final v = e.effectiveCentipawns();
    return mover == Side.white ? v : -v;
  }

  /// Mover's win chance in percent (0..100).
  static double winPct(EngineEvaluation e, Side mover) {
    final w = e.whiteWinProbability() * 100.0;
    return mover == Side.white ? w : 100.0 - w;
  }

  /// True when a mate score was found inside the searched horizon, which is
  /// exact even for a shallow search ([mateIn] is the mate distance in
  /// moves of the mating side, [sideToMoveMates] whether the side to move in
  /// the evaluated position is the one delivering mate).
  static bool mateWithinHorizon(int? mateIn, int depth, {required bool sideToMoveMates}) {
    if (mateIn == null || mateIn == 0 || depth <= 0) return false;
    final n = mateIn.abs();
    final plies = sideToMoveMates ? 2 * n - 1 : 2 * n;
    return plies <= depth;
  }

  /// Decides the confidence of one judged move.
  ///
  /// * [cpLoss] — mover's loss between the best move and the played move.
  /// * [winDropPct] — mover's win-chance drop in percentage points.
  /// * [depth] — the shallower of the two searches (0 = unknown → treated as
  ///   shallow).
  /// * [playedIsSecondBest] + [secondBestGapCp] — from a multi-PV search of
  ///   the position before the move, when available.
  /// * [mateProven] — the verdict rests on a mate found inside the horizon.
  static VerdictConfidence assess({
    required MoveClassification classification,
    required int cpLoss,
    required double winDropPct,
    required int depth,
    bool playedIsSecondBest = false,
    int? secondBestGapCp,
    bool mateProven = false,
    int minReliableDepth = kMinReliableDepth,
  }) {
    if (!isJudgement(classification)) return VerdictConfidence.confident;
    if (depth < minReliableDepth && !mateProven) {
      return VerdictConfidence.uncertain;
    }
    if (classification == MoveClassification.brilliant ||
        classification == MoveClassification.great) {
      return VerdictConfidence.confident;
    }
    final loss = math.max(0, cpLoss);
    if (playedIsSecondBest &&
        secondBestGapCp != null &&
        secondBestGapCp <= kCloseCallMaxCpLoss) {
      return VerdictConfidence.closeCall;
    }
    if (loss <= kCloseCallMaxCpLoss) return VerdictConfidence.closeCall;
    if (winDropPct < kSameOutcomeMaxWinDropPct && !mateProven) {
      return VerdictConfidence.sameOutcome;
    }
    if (playedIsSecondBest &&
        secondBestGapCp != null &&
        (loss - secondBestGapCp).abs() > kUnstableDisagreementCp) {
      return VerdictConfidence.uncertain;
    }
    return VerdictConfidence.confident;
  }

  /// Re-checks a confident verdict against a fresh (deeper or equal) search
  /// of the positions before and after the move. Returns [current] unless the
  /// fresh loss disagrees with the review's loss by more than
  /// [kUnstableDisagreementCp] — then the evals are unstable: no verdict.
  static VerdictConfidence recheck({
    required VerdictConfidence current,
    required int reviewCpLoss,
    required Side mover,
    required EngineEvaluation? freshBefore,
    required EngineEvaluation? freshAfter,
  }) {
    if (current != VerdictConfidence.confident) return current;
    if (freshBefore == null || freshAfter == null) return current;
    if (freshBefore.depth < kMinReliableDepth ||
        freshAfter.depth < kMinReliableDepth) {
      return current;
    }
    if (freshBefore.centipawns == null && freshBefore.mateIn == null) {
      return current;
    }
    if (freshAfter.centipawns == null && freshAfter.mateIn == null) {
      return current;
    }
    final freshLoss = math.max(
      0,
      forMover(freshBefore, mover) - forMover(freshAfter, mover),
    );
    final cappedFresh = math.min(freshLoss, 1500);
    final cappedReview = math.min(math.max(0, reviewCpLoss), 1500);
    if ((cappedFresh - cappedReview).abs() > kUnstableDisagreementCp &&
        cappedFresh <= kCloseCallMaxCpLoss * 2) {
      return VerdictConfidence.uncertain;
    }
    return current;
  }

  /// Short neutral label shown instead of the verdict.
  static String label(VerdictConfidence c, CoachRegister r) => switch (c) {
        VerdictConfidence.confident => '',
        VerdictConfidence.closeCall => coachTextFor(
            r,
            fusha: 'النقلتان متقاربتان',
            egy: 'الحركتين قريبين',
            en: 'Both moves are close',
          ),
        VerdictConfidence.sameOutcome => coachTextFor(
            r,
            fusha: 'النقلتان تؤديان إلى النتيجة نفسها',
            egy: 'الحركتين نتيجتهم واحدة',
            en: 'Both moves keep the same result',
          ),
        VerdictConfidence.uncertain => coachTextFor(
            r,
            fusha: 'المحرك غير متأكد هنا',
            egy: 'المحرك مش متأكد هنا',
            en: 'The engine isn\'t sure here',
          ),
      };

  /// One or two plain sentences replacing the verdict explanation.
  ///
  /// [bestSan] is the engine's move (null when unknown), [cpLoss] the review
  /// loss, [depth] the search depth used.
  static String explanation(
    VerdictConfidence c,
    CoachRegister r, {
    required String playedSan,
    required String? bestSan,
    required int cpLoss,
    required int depth,
  }) {
    final ar = r != CoachRegister.english;
    String n(String s) => ar ? AppStrings.bidiLtr(s) : s;
    final played = n(playedSan);
    final best = bestSan == null ? null : n(bestSan);
    final pawns = n((math.max(0, cpLoss) / 100.0).toStringAsFixed(1));
    switch (c) {
      case VerdictConfidence.confident:
        return '';
      case VerdictConfidence.closeCall:
        if (best == null) {
          return coachTextFor(
            r,
            fusha: 'النقلة $played قريبة جدًا من اختيار المحرك، فلا نعدّها خطأ.',
            egy: 'الحركة $played قريبة جدًا من اختيار المحرك، فمش هنعتبرها غلطة.',
            en: '$playedSan is very close to the engine\'s choice, so we don\'t call it a mistake.',
          );
        }
        return coachTextFor(
          r,
          fusha:
              'النقلتان متقاربتان: المحرك يفضّل $best بفارق $pawns بيدق فقط، وهذا فرق صغير لا نعدّه خطأ.',
          egy:
              'الحركتين قريبين: المحرك بيفضّل $best بفرق $pawns عسكري بس، وده فرق صغير مش هنعتبره غلطة.',
          en:
              'Both moves are close: the engine prefers $bestSan by only $pawns pawns, too small to call a mistake.',
        );
      case VerdictConfidence.sameOutcome:
        return coachTextFor(
          r,
          fusha: best == null
              ? 'النقلة $played لا تغيّر نتيجة الموقف، فلا نعدّها خطأ.'
              : 'المحرك يفضّل $best، لكن النقلتين تؤديان إلى النتيجة نفسها، فلا نعدّها خطأ.',
          egy: best == null
              ? 'الحركة $played مش بتغيّر نتيجة الموقف، فمش هنعتبرها غلطة.'
              : 'المحرك بيفضّل $best، بس الحركتين نتيجتهم واحدة، فمش هنعتبرها غلطة.',
          en: bestSan == null
              ? '$playedSan doesn\'t change the result of the position, so we don\'t call it a mistake.'
              : 'The engine prefers $bestSan, but both moves keep the same result, so we don\'t call it a mistake.',
        );
      case VerdictConfidence.uncertain:
        final d = n('$depth');
        final shallow = depth > 0 && depth < kMinReliableDepth;
        if (shallow) {
          return coachTextFor(
            r,
            fusha: best == null
                ? 'التحليل هنا سطحي (عمق $d)، لذلك لن نحكم على هذه النقلة.'
                : 'التحليل هنا سطحي (عمق $d)، لذلك لن نحكم على هذه النقلة. اختيار المحرك كان $best.',
            egy: best == null
                ? 'التحليل هنا سطحي (عمق $d)، فمش هنحكم على الحركة دي.'
                : 'التحليل هنا سطحي (عمق $d)، فمش هنحكم على الحركة دي. اختيار المحرك كان $best.',
            en: bestSan == null
                ? 'The analysis here is shallow (depth $depth), so we won\'t judge this move.'
                : 'The analysis here is shallow (depth $depth), so we won\'t judge this move. The engine\'s choice was $bestSan.',
          );
        }
        return coachTextFor(
          r,
          fusha: best == null
              ? 'تقييمات المحرك لهذه النقلة غير مستقرة، لذلك لن نحكم عليها.'
              : 'تقييمات المحرك لهذه النقلة غير مستقرة، لذلك لن نحكم عليها. اختيار المحرك كان $best.',
          egy: best == null
              ? 'تقييمات المحرك للحركة دي مش ثابتة، فمش هنحكم عليها.'
              : 'تقييمات المحرك للحركة دي مش ثابتة، فمش هنحكم عليها. اختيار المحرك كان $best.',
          en: bestSan == null
              ? 'The engine\'s evaluations of this move are unstable, so we won\'t judge it.'
              : 'The engine\'s evaluations of this move are unstable, so we won\'t judge it. The engine\'s choice was $bestSan.',
        );
    }
  }
}
