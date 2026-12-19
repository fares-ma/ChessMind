import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/play/play_controller.dart';
import '../engine/chess_engine_service.dart';
import '../storage/app_storage.dart';

/// Smooth exponential moving average (EMA) rating & difficulty calibration
/// after puzzle batches and completed games — zero noisy popups.
class ContinuousCalibrationService {
  ContinuousCalibrationService(this._ref);

  final Ref _ref;

  static int computeEmaElo({
    required int currentElo,
    required int observedPerformanceElo,
    double alpha = 0.22,
  }) {
    final clampedAlpha = alpha.clamp(0.05, 0.6);
    final next =
        currentElo * (1.0 - clampedAlpha) + observedPerformanceElo * clampedAlpha;
    return next.round().clamp(200, 2600);
  }

  /// Gently calibrates target puzzle Elo after a batch of >= 5 puzzles.
  int onPuzzleBatchCompleted({
    required int batchSize,
    required double accuracy,
  }) {
    final stats = _ref.read(userStatsProvider);
    final current = stats.puzzleElo;
    if (batchSize < 5) return current;
    final clampedAcc = accuracy.clamp(0.0, 1.0);
    // Map accuracy 0..1 to an offset of -220..+220 relative to current Elo.
    final observed = (current + ((clampedAcc - 0.5) * 440)).round();
    final next = computeEmaElo(
      currentElo: current,
      observedPerformanceElo: observed,
      alpha: 0.2,
    );
    if ((next - current).abs() >= 5) {
      _ref.read(userStatsProvider.notifier).applyCalibratedPuzzleElo(next);
    }
    return next;
  }

  /// Gently calibrates target Elo after a completed game vs bot.
  int onGameCompleted({
    required int opponentElo,
    required double score, // 1.0 win, 0.5 draw, 0.0 loss
    double? gameAccuracy,
  }) {
    final stats = _ref.read(userStatsProvider);
    final current = stats.effectiveElo;
    final resultPerf = opponentElo + ((score.clamp(0.0, 1.0) - 0.5) * 320);
    final observed = gameAccuracy != null
        ? (resultPerf * 0.6 + (400 + gameAccuracy.clamp(0, 100) * 18) * 0.4)
            .round()
        : resultPerf.round();
    final next = computeEmaElo(
      currentElo: current,
      observedPerformanceElo: observed,
      alpha: 0.18,
    );
    if ((next - stats.puzzleElo).abs() >= 5) {
      _ref.read(userStatsProvider.notifier).applyCalibratedPuzzleElo(next);
    }
    return next;
  }

  /// Target puzzle Elo derived from current calibrated stats.
  int targetPuzzleElo([UserStats? statsOverride]) {
    final UserStats stats = statsOverride ?? _ref.read(userStatsProvider);
    return stats.effectiveElo.clamp(300, 2400);
  }

  /// Recommended calm bot opponent for the user's current calibrated rating.
  BotLevel recommendedBotForStats(UserStats stats) =>
      PlayController.defaultBotForStats(stats);
}

final continuousCalibrationServiceProvider =
    Provider<ContinuousCalibrationService>(
  (ref) => ContinuousCalibrationService(ref),
);
