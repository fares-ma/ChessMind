import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../account/closed_loop_trainer_service.dart';
import 'game_review_service.dart';
import 'review_cache_store.dart';

/// Silently pre-analyzes recently synced games at [EnginePriority.low], caches
/// complete reports inside [ReviewCacheStore], and feeds deviations/endgames
/// directly into [ClosedLoopTrainerService].
class BackgroundGamePreAnalyzer {
  BackgroundGamePreAnalyzer(this._ref) {
    _ref.onDispose(() => _disposed = true);
  }

  final Ref _ref;
  bool _running = false;
  bool _disposed = false;

  bool get isRunning => _running;

  Future<int> preAnalyzeGames(
    List<SavedGame> games, {
    int maxGames = 3,
    Set<String> usernames = const {},
  }) async {
    if (_running || _disposed || games.isEmpty || maxGames <= 0) return 0;
    _running = true;
    var analyzed = 0;
    try {
      final cache = _ref.read(reviewCacheStoreProvider);
      final engine = _ref.read(chessEngineProvider);
      final closedLoop = _ref.read(closedLoopTrainerServiceProvider);
      final lowerNames = usernames
          .map((u) => u.trim().toLowerCase())
          .where((u) => u.isNotEmpty)
          .toSet();

      for (final game in games) {
        if (_disposed || analyzed >= maxGames) break;
        if (game.pgn.trim().isEmpty || cache.contains(game.pgn)) continue;
        try {
          final report = await GameReviewService.analyzePgn(
            pgn: game.pgn,
            engine: engine,
            depth: engine.isNativeStockfish ? 10 : 5,
            moveTimeMs: engine.isNativeStockfish ? 140 : 45,
            priority: EnginePriority.background,
            enableDeepSecondPass: false,
            isCancelled: () => _disposed,
            onProgress: (_, _) {},
          );
          if (_disposed) break;
          await Future<void>.delayed(Duration.zero);
          if (_disposed) break;
          cache.put(game.pgn, report);
          final userSide = _inferUserSide(game, lowerNames);
          closedLoop.processReviewedGame(report: report, userSide: userSide);
          analyzed++;
        } catch (_) {
          // Skip unparseable/cancelled games cleanly.
        }
      }
      return analyzed;
    } finally {
      _running = false;
    }
  }

  static Side _inferUserSide(SavedGame game, Set<String> lowerNames) {
    final whiteLower = game.white.trim().toLowerCase();
    final blackLower = game.black.trim().toLowerCase();
    if (blackLower == 'you' || blackLower == 'أنت') return Side.black;
    if (whiteLower == 'you' || whiteLower == 'أنت') return Side.white;
    if (lowerNames.contains(blackLower) && !lowerNames.contains(whiteLower)) {
      return Side.black;
    }
    return Side.white;
  }
}

final backgroundGamePreAnalyzerProvider = Provider<BackgroundGamePreAnalyzer>(
  (ref) => BackgroundGamePreAnalyzer(ref),
);
