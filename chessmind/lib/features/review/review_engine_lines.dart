import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import 'game_review_service.dart';
import 'mistake_why_service.dart';
import 'review_confidence.dart';

/// Fresh engine searches of the positions before and after a reviewed move:
/// they supply full engine lines ("Show me why") when the review only kept
/// the first move, and re-check the verdict (unstable evals → no verdict).
class FreshLines {
  const FreshLines({this.before, this.after});

  /// Search of the position before the move (the player's best line).
  final EngineEvaluation? before;

  /// Search of the position after the move (the opponent's punishing line).
  final EngineEvaluation? after;
}

class ReviewEngineLines {
  const ReviewEngineLines._();

  /// Plies of an engine line shown by "Show me why".
  static const int kShowPlies = 4;

  /// Fetches [FreshLines] for [move] with the app's current engine (cloud
  /// server when enabled, else the local engine).
  static Future<FreshLines> fetch(Ref ref, AnalyzedMove move) =>
      _fetch(ref.read(chessEngineProvider), ref.read(settingsProvider), move);

  static Future<FreshLines> fetchWith(WidgetRef ref, AnalyzedMove move) =>
      _fetch(ref.read(chessEngineProvider), ref.read(settingsProvider), move);

  static Future<FreshLines> _fetch(
    ChessEngineService engine,
    AppSettings settings,
    AnalyzedMove move,
  ) async {
    final remote = settings.useCloudServer;
    final depth = remote ? 14 : (engine.isNativeStockfish ? 12 : 3);
    final ms = remote ? 700 : (engine.isNativeStockfish ? 400 : null);
    EngineEvaluation? after;
    EngineEvaluation? before;
    try {
      after = await engine.evaluate(move.fenAfter, depth: depth, moveTimeMs: ms);
    } catch (_) {}
    try {
      before = await engine.evaluate(move.fenBefore, depth: depth, moveTimeMs: ms);
    } catch (_) {}
    return FreshLines(before: before, after: after);
  }

  /// The opponent's line after [move]: the review's own when it has ≥ 2
  /// plies, else the fresh search's.
  static List<String> punishPv(AnalyzedMove move, FreshLines? fresh) {
    final own = move.evalAfter.pv;
    if (own.length >= 2) return own;
    final f = fresh?.after?.pv ?? const <String>[];
    if (f.isNotEmpty) return f;
    return own;
  }

  /// The player's best line from the position before [move] (always starts
  /// with the review's best move).
  static List<String> bestPv(AnalyzedMove move, FreshLines? fresh) {
    final best = move.bestMoveUci;
    if (best == null) return const [];
    final own = move.evalBefore.pv;
    if (own.length >= 2) return own;
    final f = fresh?.before?.pv ?? const <String>[];
    try {
      final pos = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      if (f.isNotEmpty && isSameMove(pos, f.first, best)) return f;
    } catch (_) {}
    return own.isNotEmpty ? own : [best];
  }

  /// Verdict confidence after the fresh re-check.
  static VerdictConfidence confidence(AnalyzedMove move, FreshLines? fresh) =>
      ReviewConfidence.recheck(
        current: move.confidence,
        reviewCpLoss: move.centipawnLoss,
        mover: move.moverSide,
        freshBefore: fresh?.before,
        freshAfter: fresh?.after,
      );

  /// Legal UCI plies (at most [kShowPlies]) of [pv] from [fen].
  static List<String> playable(String fen, List<String> pv, {int max = kShowPlies}) {
    try {
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      return MistakeWhyService.walkLine(pos, pv, maxPlies: max)
          .map((s) => s.uci)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Position after the first [count] plies of [line] from [fen], with the
  /// last move played (null when [count] is 0).
  static ({Position pos, Move? last, List<String> sans}) positionAt(
    String fen,
    List<String> line,
    int count,
  ) {
    Position cur = Chess.fromSetup(Setup.parseFen(fen));
    Position pos = cur;
    Move? last;
    final sans = <String>[];
    for (var i = 0; i < line.length; i++) {
      final mv = Move.parse(line[i]);
      if (mv == null) break;
      final norm = mv is NormalMove ? cur.normalizeMove(mv) : mv;
      if (!cur.isLegal(norm)) break;
      final (next, san) = cur.makeSan(norm);
      sans.add(san);
      cur = next;
      if (i < count) {
        pos = next;
        last = norm;
      }
    }
    return (pos: pos, last: last, sans: sans);
  }
}
