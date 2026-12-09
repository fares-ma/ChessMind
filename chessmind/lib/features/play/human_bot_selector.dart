import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/engine/chess_engine_service.dart';

/// Selects a human-realistic candidate move from Stockfish MultiPV lines,
/// scaling temperature, blunder tolerance, and time-pressure jitter by Elo.
class HumanBotMoveSelector {
  const HumanBotMoveSelector._();

  static double _temperatureForElo(int botElo, bool isTimeTrouble) {
    final clamped = botElo.clamp(500, 2400).toDouble();
    // 600 -> ~145cp, 1200 -> ~68cp, 1800 -> ~24cp, 2200 -> ~8cp.
    final baseTemp = 260.0 * math.exp(-0.00145 * clamped);
    return isTimeTrouble ? baseTemp * 1.35 : baseTemp;
  }

  static int _maxLossCap(int botElo, bool isTimeTrouble) {
    final baseCap = botElo < 750
        ? 700
        : (botElo < 1050
            ? 380
            : (botElo < 1350 ? 220 : (botElo < 1750 ? 120 : 65)));
    return isTimeTrouble ? (baseCap * 1.35).round() : baseCap;
  }

  /// Picks a UCI move string from [lines] (expected from [sideToMove]'s turn).
  static String? pickMove({
    required List<EnginePvLine> lines,
    required Side sideToMove,
    required int botElo,
    bool isTimeTrouble = false,
    math.Random? random,
  }) {
    final validLines =
        lines.where((l) => l.pv.isNotEmpty).toList(growable: false);
    if (validLines.isEmpty) return null;
    if (validLines.length == 1 || (botElo >= 2100 && !isTimeTrouble)) {
      return validLines.first.pv.first;
    }

    final sign = sideToMove == Side.white ? 1 : -1;
    final top = validLines.first;
    final topMate = top.mateIn != null ? top.mateIn! * sign : null;
    if (botElo >= 900 && topMate != null && topMate > 0 && topMate <= 2) {
      return top.pv.first;
    }

    final topScore = top.effectiveCentipawns() * sign;
    final tempCp = _temperatureForElo(botElo, isTimeTrouble);
    final lossCap = _maxLossCap(botElo, isTimeTrouble);

    final weighted = <({String uci, double weight})>[];
    var totalWeight = 0.0;

    for (final line in validLines) {
      final score = line.effectiveCentipawns() * sign;
      final loss = math.max(0, topScore - score);
      if (weighted.isNotEmpty && loss > lossCap) {
        continue;
      }
      final w = math.exp(-loss / math.max(8.0, tempCp));
      if (w > 0.0001) {
        totalWeight += w;
        weighted.add((uci: line.pv.first, weight: w));
      }
    }

    if (weighted.isEmpty || totalWeight <= 0) {
      return top.pv.first;
    }

    var r = (random ?? math.Random()).nextDouble() * totalWeight;
    for (final item in weighted) {
      r -= item.weight;
      if (r <= 0) return item.uci;
    }
    return weighted.last.uci;
  }
}
