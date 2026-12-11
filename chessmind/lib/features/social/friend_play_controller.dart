import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';

/// Boss stages a friend can be challenged on (wire ids, map order).
const List<String> kFriendBossStageIds = [
  'hex_king',
  'alien_pawn',
  'arcane_boss',
  'alien_ufo',
  'the_wall',
];

/// The viewer's local best record on [stageId] (stars + fewest moves in a win).
ApiBossRecord localBossRecord(UserStats stats, String stageId) {
  final p = stats.bossProgress[stageId];
  if (p == null) return const ApiBossRecord();
  return ApiBossRecord(
    stars: p.stars,
    bestTurns: p.stars > 0 ? p.bestTurns : 0,
  );
}

/// Deep link that opens the boss map on one stage.
String bossStageLink(String stageId) =>
    '/boss-battles?stage=${Uri.encodeQueryComponent(stageId)}';

/// Puzzles sent between friends (received + sent), loaded from the server.
class FriendPlayState {
  const FriendPlayState({
    this.inbox = const ApiPuzzleShareInbox(),
    this.loaded = false,
    this.error,
  });

  final ApiPuzzleShareInbox inbox;
  final bool loaded;
  final String? error;

  List<ApiPuzzleShare> get pendingReceived =>
      inbox.received.where((p) => p.isPending).toList(growable: false);

  /// Puzzles exchanged with one friend, newest first.
  List<ApiPuzzleShare> withFriend(String friendUserId) {
    final all = [
      ...inbox.received.where((p) => p.friendUserId == friendUserId),
      ...inbox.sent.where((p) => p.friendUserId == friendUserId),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return all;
  }
}

class FriendPlayController extends Notifier<FriendPlayState> {
  bool _disposed = false;

  @override
  FriendPlayState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return const FriendPlayState();
  }

  ChessMindApiClient get _api => ref.read(chessMindApiClientProvider);

  Future<void> refreshPuzzles() async {
    if (!_api.isConfigured) return;
    final res = await _api.getPuzzleShares();
    if (_disposed) return;
    if (res.success && res.data != null) {
      state = FriendPlayState(inbox: res.data!, loaded: true);
    } else {
      state = FriendPlayState(
        inbox: state.inbox,
        loaded: state.loaded,
        error: res.error?.message,
      );
    }
  }

  /// Sends [puzzle] to [friendUserId]. Returns null on success, otherwise the
  /// server's error message.
  Future<String?> sendPuzzle({
    required String friendUserId,
    required String puzzleId,
    required String fen,
    required List<String> movesUci,
    required int rating,
    required List<String> themes,
  }) async {
    final res = await _api.sendPuzzleToFriend(
      toUserId: friendUserId,
      puzzleId: safePuzzleId(puzzleId),
      fen: fen,
      movesUci: movesUci,
      rating: rating,
      themes: themes,
    );
    if (_disposed) return null;
    if (!res.success) return res.error?.message ?? 'Request failed.';
    await refreshPuzzles();
    return null;
  }

  /// Reports the result of a received puzzle (once).
  Future<ApiPuzzleShare?> finishPuzzle(
    String shareId, {
    required bool solved,
    required int wrongMoves,
    required bool revealed,
    required int timeMs,
  }) async {
    final res = await _api.finishPuzzleShare(
      shareId,
      solved: solved,
      wrongMoves: wrongMoves,
      revealed: revealed,
      timeMs: timeMs,
    );
    if (_disposed) return null;
    await refreshPuzzles();
    return res.data;
  }

  /// Boss challenges with [friendUserId]. First reports the viewer's local
  /// records for those stages, so the comparison uses the freshest data.
  Future<List<ApiBossChallenge>?> loadBossChallenges(String friendUserId) async {
    if (!_api.isConfigured) return null;
    final first = await _api.getBossChallenges(friendUserId: friendUserId);
    if (_disposed || !first.success || first.data == null) return null;
    final stats = ref.read(userStatsProvider);
    var reported = false;
    for (final stage in {for (final c in first.data!) c.stageId}) {
      final local = localBossRecord(stats, stage);
      final shown = first.data!.firstWhere((c) => c.stageId == stage).me;
      final better = local.stars > shown.stars ||
          (local.bestTurns > 0 &&
              (shown.bestTurns == 0 || local.bestTurns < shown.bestTurns));
      if (!better) continue;
      final r = await _api.reportBossRecord(
        stageId: stage,
        stars: local.stars,
        bestTurns: local.bestTurns,
      );
      reported = reported || r.success;
    }
    if (_disposed) return null;
    if (!reported) return first.data;
    final again = await _api.getBossChallenges(friendUserId: friendUserId);
    if (_disposed) return null;
    return again.data ?? first.data;
  }

  /// Challenges [friendUserId] on [stageId] with the viewer's local record.
  Future<String?> challengeBoss(String friendUserId, String stageId) async {
    final rec = localBossRecord(ref.read(userStatsProvider), stageId);
    final res = await _api.createBossChallenge(
      toUserId: friendUserId,
      stageId: stageId,
      stars: rec.stars,
      bestTurns: rec.bestTurns,
    );
    if (_disposed) return null;
    return res.success ? null : (res.error?.message ?? 'Request failed.');
  }

  Future<bool> removeBossChallenge(String challengeId) async {
    final res = await _api.deleteBossChallenge(challengeId);
    return res.success;
  }
}

/// Server-safe puzzle id (`[A-Za-z0-9_-:.]`, at most 64 chars).
String safePuzzleId(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9_\-:.]'), '_');
  if (cleaned.isEmpty) return 'puzzle';
  return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
}

final friendPlayProvider =
    NotifierProvider<FriendPlayController, FriendPlayState>(
  FriendPlayController.new,
);
