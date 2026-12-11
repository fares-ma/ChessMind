part of 'chessmind_api_client.dart';

// ===========================================================================
// Friends play: "beat my boss result" challenges and puzzles sent to a friend
// (`/v1/social/boss-challenges`, `/v1/social/boss-records`,
// `/v1/social/puzzle-shares`).
// ===========================================================================

/// A player's best record on one boss stage: stars won (easy / medium /
/// hard victories) and the fewest moves in a win (0 = no win yet).
class ApiBossRecord {
  const ApiBossRecord({this.stars = 0, this.bestTurns = 0});

  final int stars;
  final int bestTurns;

  factory ApiBossRecord.fromJson(Object? raw) {
    if (raw is! Map) return const ApiBossRecord();
    final stars = (raw['stars'] as num?)?.toInt() ?? 0;
    final turns = (raw['best_turns'] as num?)?.toInt() ?? 0;
    return ApiBossRecord(
      stars: stars.clamp(0, 3),
      bestTurns: turns < 0 ? 0 : turns,
    );
  }
}

/// "Beat my result" on a boss stage, seen from the viewer's side.
class ApiBossChallenge {
  const ApiBossChallenge({
    required this.challengeId,
    required this.stageId,
    required this.direction,
    required this.friendUserId,
    required this.friendName,
    required this.createdAt,
    required this.answered,
    required this.me,
    required this.friend,
    required this.leader,
  });

  final String challengeId;

  /// Boss stage wire id (`hex_king`, `alien_pawn`, …).
  final String stageId;

  /// `sent` (viewer challenged the friend) or `received`.
  final String direction;
  final String friendUserId;
  final String friendName;
  final String createdAt;

  /// The challenged friend has a win on the stage.
  final bool answered;
  final ApiBossRecord me;
  final ApiBossRecord friend;

  /// `me` | `friend` | `tied` | `none` (nobody has won the stage yet).
  final String leader;

  bool get isReceived => direction == 'received';

  factory ApiBossChallenge.fromJson(Map<String, dynamic> j) => ApiBossChallenge(
        challengeId: j['challenge_id'] as String? ?? '',
        stageId: j['stage_id'] as String? ?? '',
        direction: j['direction'] as String? ?? 'sent',
        friendUserId: j['friend_user_id'] as String? ?? '',
        friendName: j['friend_name'] as String? ?? 'Player',
        createdAt: j['created_at'] as String? ?? '',
        answered: j['answered'] as bool? ?? false,
        me: ApiBossRecord.fromJson(j['me']),
        friend: ApiBossRecord.fromJson(j['friend']),
        leader: j['leader'] as String? ?? 'none',
      );
}

/// Result of a puzzle a friend sent.
class ApiPuzzleShareResult {
  const ApiPuzzleShareResult({
    required this.solved,
    required this.wrongMoves,
    required this.revealed,
    required this.timeMs,
  });

  final bool solved;
  final int wrongMoves;
  final bool revealed;
  final int timeMs;

  factory ApiPuzzleShareResult.fromJson(Map<String, dynamic> j) =>
      ApiPuzzleShareResult(
        solved: j['solved'] as bool? ?? false,
        wrongMoves: (j['wrong_moves'] as num?)?.toInt() ?? 0,
        revealed: j['revealed'] as bool? ?? false,
        timeMs: (j['time_ms'] as num?)?.toInt() ?? 0,
      );
}

/// A puzzle sent between friends (Lichess layout: `movesUci[0]` is the
/// opponent's setup move, the solver plays `movesUci[1]`, `[3]`, …).
class ApiPuzzleShare {
  const ApiPuzzleShare({
    required this.shareId,
    required this.direction,
    required this.friendUserId,
    required this.friendName,
    required this.puzzleId,
    required this.fen,
    required this.movesUci,
    required this.rating,
    required this.themes,
    required this.createdAt,
    required this.status,
    this.result,
  });

  final String shareId;
  final String direction;
  final String friendUserId;
  final String friendName;
  final String puzzleId;
  final String fen;
  final List<String> movesUci;
  final int rating;
  final List<String> themes;
  final String createdAt;

  /// `pending` | `solved` | `failed`.
  final String status;
  final ApiPuzzleShareResult? result;

  bool get isReceived => direction == 'received';
  bool get isPending => status == 'pending';

  factory ApiPuzzleShare.fromJson(Map<String, dynamic> j) => ApiPuzzleShare(
        shareId: j['share_id'] as String? ?? '',
        direction: j['direction'] as String? ?? 'sent',
        friendUserId: j['friend_user_id'] as String? ?? '',
        friendName: j['friend_name'] as String? ?? 'Player',
        puzzleId: j['puzzle_id'] as String? ?? '',
        fen: j['fen'] as String? ?? '',
        movesUci: ChessMindApiClient._stringList(j['moves_uci']),
        rating: (j['rating'] as num?)?.toInt() ?? 0,
        themes: ChessMindApiClient._stringList(j['themes']),
        createdAt: j['created_at'] as String? ?? '',
        status: j['status'] as String? ?? 'pending',
        result: j['result'] is Map
            ? ApiPuzzleShareResult.fromJson(
                Map<String, dynamic>.from(j['result'] as Map),
              )
            : null,
      );
}

/// Received + sent puzzles.
class ApiPuzzleShareInbox {
  const ApiPuzzleShareInbox({this.received = const [], this.sent = const []});

  final List<ApiPuzzleShare> received;
  final List<ApiPuzzleShare> sent;

  factory ApiPuzzleShareInbox.fromJson(Map<String, dynamic> j) {
    List<ApiPuzzleShare> list(Object? raw) => (raw is List ? raw : const [])
        .whereType<Map<String, dynamic>>()
        .map(ApiPuzzleShare.fromJson)
        .toList(growable: false);
    return ApiPuzzleShareInbox(
      received: list(j['received']),
      sent: list(j['sent']),
    );
  }
}

extension FriendPlayApi on ChessMindApiClient {
  static const _timeout = Duration(seconds: 8);

  ChessMindApiResult<T> _parseFail<T>(String what) => ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from $what',
        ),
      );

  /// Boss challenges with one friend (or with all friends when null).
  Future<ChessMindApiResult<List<ApiBossChallenge>>> getBossChallenges({
    String? friendUserId,
  }) async {
    final q = friendUserId == null
        ? ''
        : '?friend_user_id=${Uri.encodeQueryComponent(friendUserId)}';
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/boss-challenges$q',
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = ChessMindApiClient._decodeObject(res.data!);
    if (r == null) return _parseFail('/v1/social/boss-challenges');
    final items = (r['items'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ApiBossChallenge.fromJson)
        .toList(growable: false);
    return ChessMindApiResult.ok(items);
  }

  /// Challenges [toUserId] to beat the viewer's record on [stageId].
  Future<ChessMindApiResult<ApiBossChallenge>> createBossChallenge({
    required String toUserId,
    required String stageId,
    required int stars,
    required int bestTurns,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/boss-challenges',
      body: {
        'to_user_id': toUserId,
        'stage_id': stageId,
        'stars': stars.clamp(0, 3),
        'best_turns': stars > 0 ? bestTurns.clamp(0, 999) : 0,
      },
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = ChessMindApiClient._decodeObject(res.data!);
    if (r == null) return _parseFail('/v1/social/boss-challenges');
    return ChessMindApiResult.ok(ApiBossChallenge.fromJson(r));
  }

  /// Reports the viewer's best record on [stageId] (records only improve).
  Future<ChessMindApiResult<bool>> reportBossRecord({
    required String stageId,
    required int stars,
    required int bestTurns,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/boss-records',
      body: {
        'stage_id': stageId,
        'stars': stars.clamp(0, 3),
        'best_turns': stars > 0 ? bestTurns.clamp(0, 999) : 0,
      },
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  Future<ChessMindApiResult<bool>> deleteBossChallenge(String challengeId) async {
    final res = await _send(
      method: 'DELETE',
      pathAndQuery:
          '/v1/social/boss-challenges/${Uri.encodeComponent(challengeId)}',
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  Future<ChessMindApiResult<ApiPuzzleShareInbox>> getPuzzleShares() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/puzzle-shares',
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = ChessMindApiClient._decodeObject(res.data!);
    if (r == null) return _parseFail('/v1/social/puzzle-shares');
    return ChessMindApiResult.ok(ApiPuzzleShareInbox.fromJson(r));
  }

  /// Sends a puzzle to [toUserId]; the server checks the whole line is legal.
  Future<ChessMindApiResult<ApiPuzzleShare>> sendPuzzleToFriend({
    required String toUserId,
    required String puzzleId,
    required String fen,
    required List<String> movesUci,
    int rating = 0,
    List<String> themes = const [],
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/puzzle-shares',
      body: {
        'to_user_id': toUserId,
        'puzzle_id': puzzleId,
        'fen': fen.trim(),
        'moves_uci': movesUci,
        'rating': rating.clamp(0, 4000),
        'themes': themes.take(12).toList(),
      },
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = ChessMindApiClient._decodeObject(res.data!);
    if (r == null) return _parseFail('/v1/social/puzzle-shares');
    return ChessMindApiResult.ok(ApiPuzzleShare.fromJson(r));
  }

  /// Reports the single result of a received puzzle.
  Future<ChessMindApiResult<ApiPuzzleShare>> finishPuzzleShare(
    String shareId, {
    required bool solved,
    required int wrongMoves,
    required bool revealed,
    required int timeMs,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery:
          '/v1/social/puzzle-shares/${Uri.encodeComponent(shareId)}/result',
      body: {
        'solved': solved,
        'wrong_moves': wrongMoves.clamp(0, 50),
        'revealed': revealed,
        'time_ms': timeMs.clamp(0, 3600000),
      },
      requireAuth: true,
      timeout: _timeout,
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = ChessMindApiClient._decodeObject(res.data!);
    if (r == null) return _parseFail('puzzle result');
    return ChessMindApiResult.ok(ApiPuzzleShare.fromJson(r));
  }
}
