import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../platform/platform_compat.dart';

part 'friend_play_api.dart';

class ChessMindApiError {
  const ChessMindApiError({
    required this.httpStatus,
    required this.code,
    required this.message,
    this.retryAfterMs,
    this.isNetworkError = false,
  });

  final int httpStatus;
  final String code;
  final String message;
  final int? retryAfterMs;
  final bool isNetworkError;
}

class ChessMindApiResult<T> {
  const ChessMindApiResult._({
    required this.success,
    this.data,
    this.error,
  });

  const ChessMindApiResult.ok(T data)
      : this._(success: true, data: data, error: null);

  const ChessMindApiResult.fail(ChessMindApiError error)
      : this._(success: false, data: null, error: error);

  final bool success;
  final T? data;
  final ChessMindApiError? error;
}

class ApiHealthStatus {
  const ApiHealthStatus({
    required this.status,
    required this.version,
    required this.stockfishReady,
    required this.stockfishVersion,
    required this.puzzlesCount,
    required this.openingsCount,
    required this.syzygyCachedCount,
    required this.activeAnalyses,
    required this.maxConcurrentAnalyses,
  });

  final String status;
  final String version;
  final bool stockfishReady;
  final String stockfishVersion;
  final int puzzlesCount;
  final int openingsCount;
  final int syzygyCachedCount;
  final int activeAnalyses;
  final int maxConcurrentAnalyses;
}

class ApiAnalyzeLine {
  const ApiAnalyzeLine({
    required this.rank,
    this.evalCp,
    this.mateIn,
    required this.pv,
    required this.depth,
  });

  final int rank;
  final int? evalCp;
  final int? mateIn;
  final List<String> pv;
  final int depth;
}

class ApiAnalyzeResponse {
  const ApiAnalyzeResponse({
    required this.fen,
    required this.depth,
    this.evalCp,
    this.mateIn,
    this.bestMoveUci,
    required this.pv,
    required this.lines,
    required this.cached,
    required this.elapsedMs,
  });

  final String fen;
  final int depth;
  final int? evalCp;
  final int? mateIn;
  final String? bestMoveUci;
  final List<String> pv;
  final List<ApiAnalyzeLine> lines;
  final bool cached;
  final int elapsedMs;
}

class ApiPlayoutResponse {
  const ApiPlayoutResponse({
    required this.moveUci,
    required this.moveSan,
    this.evalCp,
    this.mateIn,
    required this.pv,
    required this.elapsedMs,
    this.explanationKey,
  });

  final String moveUci;
  final String moveSan;
  final int? evalCp;
  final int? mateIn;
  final List<String> pv;
  final int elapsedMs;
  final String? explanationKey;
}

class ApiBotResponse {
  const ApiBotResponse({
    required this.moveUci,
    required this.moveSan,
    this.evalCp,
    this.mateIn,
    required this.appliedElo,
    required this.elapsedMs,
  });

  final String moveUci;
  final String moveSan;
  final int? evalCp;
  final int? mateIn;
  final int appliedElo;
  final int elapsedMs;
}

class ApiAnalyzedPly {
  const ApiAnalyzedPly({
    required this.ply,
    required this.san,
    required this.uci,
    required this.fenBefore,
    required this.fenAfter,
    required this.moverSide,
    this.evalBeforeCp,
    this.mateBefore,
    this.evalAfterCp,
    this.mateAfter,
    this.bestMoveUci,
    required this.centipawnLoss,
    required this.classification,
    required this.sampled,
  });

  final int ply;
  final String san;
  final String uci;
  final String fenBefore;
  final String fenAfter;
  final String moverSide;
  final int? evalBeforeCp;
  final int? mateBefore;
  final int? evalAfterCp;
  final int? mateAfter;
  final String? bestMoveUci;
  final int centipawnLoss;
  final String classification;
  final bool sampled;
}

class ApiInitialEval {
  const ApiInitialEval({
    this.evalCp,
    this.mateIn,
    this.bestMoveUci,
    this.depth = 0,
  });

  final int? evalCp;
  final int? mateIn;
  final String? bestMoveUci;
  final int depth;

  factory ApiInitialEval.fromJson(Map<String, dynamic> j) => ApiInitialEval(
        evalCp: (j['eval_cp'] as num?)?.toInt(),
        mateIn: (j['mate_in'] as num?)?.toInt(),
        bestMoveUci: j['best_move_uci'] as String?,
        depth: (j['depth'] as num?)?.toInt() ?? 0,
      );
}

class ApiTheoryDeviation {
  const ApiTheoryDeviation({
    required this.ply,
    required this.expectedUci,
    required this.playedUci,
    required this.lineName,
  });

  final int ply;
  final String expectedUci;
  final String playedUci;
  final String lineName;

  factory ApiTheoryDeviation.fromJson(Map<String, dynamic> j) =>
      ApiTheoryDeviation(
        ply: (j['ply'] as num?)?.toInt() ?? 0,
        expectedUci: j['expected_uci'] as String? ?? '',
        playedUci: j['played_uci'] as String? ?? '',
        lineName: j['line_name'] as String? ?? '',
      );
}

class ApiGameAnalysisResponse {
  const ApiGameAnalysisResponse({
    required this.whiteName,
    required this.blackName,
    required this.result,
    required this.initialFen,
    this.initialEval,
    required this.plies,
    required this.accuracyWhite,
    required this.accuracyBlack,
    this.whiteOpeningAccuracy,
    this.whiteMiddlegameAccuracy,
    this.whiteEndgameAccuracy,
    this.blackOpeningAccuracy,
    this.blackMiddlegameAccuracy,
    this.blackEndgameAccuracy,
    this.firstTheoryDeviation,
    required this.elapsedMs,
  });

  final String whiteName;
  final String blackName;
  final String result;
  final String initialFen;
  final ApiInitialEval? initialEval;
  final List<ApiAnalyzedPly> plies;
  final double accuracyWhite;
  final double accuracyBlack;
  final double? whiteOpeningAccuracy;
  final double? whiteMiddlegameAccuracy;
  final double? whiteEndgameAccuracy;
  final double? blackOpeningAccuracy;
  final double? blackMiddlegameAccuracy;
  final double? blackEndgameAccuracy;
  final ApiTheoryDeviation? firstTheoryDeviation;
  final int elapsedMs;
}

class ApiPuzzleItem {
  const ApiPuzzleItem({
    required this.id,
    required this.fen,
    required this.rating,
    required this.movesUci,
    required this.themes,
    required this.source,
  });

  final String id;
  final String fen;
  final int rating;
  final List<String> movesUci;
  final List<String> themes;
  final String source;
}

class ApiPuzzleQueryResponse {
  const ApiPuzzleQueryResponse({
    required this.total,
    required this.limit,
    required this.offset,
    required this.items,
  });

  final int total;
  final int limit;
  final int offset;
  final List<ApiPuzzleItem> items;
}

class ApiOpeningTopMove {
  const ApiOpeningTopMove({
    required this.uci,
    required this.san,
    required this.whiteWins,
    required this.draws,
    required this.blackWins,
    required this.totalGames,
    required this.avgElo,
  });

  final String uci;
  final String san;
  final int whiteWins;
  final int draws;
  final int blackWins;
  final int totalGames;
  final int avgElo;
}

class ApiOpeningItem {
  const ApiOpeningItem({
    required this.fen,
    required this.eco,
    required this.nameEn,
    required this.nameAr,
    required this.eloBand,
    required this.whiteWins,
    required this.draws,
    required this.blackWins,
    required this.totalGames,
    required this.avgElo,
    required this.movesUci,
    required this.topMoves,
  });

  final String fen;
  final String eco;
  final String nameEn;
  final String nameAr;
  final String eloBand;
  final int whiteWins;
  final int draws;
  final int blackWins;
  final int totalGames;
  final int avgElo;
  final List<String> movesUci;
  final List<ApiOpeningTopMove> topMoves;
}

class ApiOpeningSearchResponse {
  const ApiOpeningSearchResponse({
    required this.total,
    required this.items,
  });

  final int total;
  final List<ApiOpeningItem> items;
}

class ApiSyzygyMove {
  const ApiSyzygyMove({
    required this.uci,
    required this.san,
    required this.category,
    this.dtz,
    this.dtm,
  });

  final String uci;
  final String san;
  final String category;
  final int? dtz;
  final int? dtm;
}

class ApiSyzygyProbeResponse {
  const ApiSyzygyProbeResponse({
    required this.fen,
    required this.category,
    this.dtz,
    this.dtm,
    this.bestMoveUci,
    required this.moves,
    required this.cached,
  });

  final String fen;
  final String category;
  final int? dtz;
  final int? dtm;
  final String? bestMoveUci;
  final List<ApiSyzygyMove> moves;
  final bool cached;
}

class ApiMpGameState {
  const ApiMpGameState({
    required this.gameId,
    this.roomCode,
    required this.status,
    this.whiteUserId,
    this.blackUserId,
    required this.whiteName,
    required this.blackName,
    required this.whiteElo,
    required this.blackElo,
    this.eloDeltaWhite,
    this.eloDeltaBlack,
    required this.timeControlMs,
    required this.incrementMs,
    required this.whiteMs,
    required this.blackMs,
    required this.fen,
    this.initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    this.variant = 'standard',
    this.chess960Pos,
    required this.turn,
    required this.movesUci,
    required this.movesSan,
    required this.pgn,
    required this.result,
    this.termination,
    this.drawOfferBy,
    this.rematchOfferBy,
    this.rematchGameId,
    this.mySide,
    this.serverTimeMs,
  });

  final String gameId;
  final String? roomCode;
  final String status; // 'waiting' | 'playing' | 'finished' | 'aborted'
  final String? whiteUserId;
  final String? blackUserId;
  final String whiteName;
  final String blackName;
  final int whiteElo;
  final int blackElo;
  final int? eloDeltaWhite;
  final int? eloDeltaBlack;
  final int timeControlMs;
  final int incrementMs;
  final int whiteMs;
  final int blackMs;
  final String fen;
  final String initialFen;
  final String variant; // 'standard' | 'chess960'
  final int? chess960Pos;
  final String turn;
  final List<String> movesUci;
  final List<String> movesSan;
  final String pgn;
  final String result;
  final String? termination;
  final String? drawOfferBy;
  final String? rematchOfferBy;

  /// Id of the follow-up game once a rematch was accepted (REST pollers use
  /// it to follow both players into the new game).
  final String? rematchGameId;
  final String? mySide;
  final int? serverTimeMs;

  bool get isChess960 => variant == 'chess960';

  factory ApiMpGameState.fromJson(Map<String, dynamic> j) => ApiMpGameState(
        gameId: j['game_id'] as String? ?? '',
        roomCode: j['room_code'] as String?,
        status: j['status'] as String? ?? 'waiting',
        whiteUserId: j['white_user_id'] as String?,
        blackUserId: j['black_user_id'] as String?,
        whiteName: j['white_name'] as String? ?? 'White',
        blackName: j['black_name'] as String? ?? 'Black',
        whiteElo: (j['white_elo'] as num?)?.toInt() ?? 1200,
        blackElo: (j['black_elo'] as num?)?.toInt() ?? 1200,
        eloDeltaWhite: (j['elo_delta_white'] as num?)?.toInt(),
        eloDeltaBlack: (j['elo_delta_black'] as num?)?.toInt(),
        timeControlMs: (j['time_control_ms'] as num?)?.toInt() ?? 300000,
        incrementMs: (j['increment_ms'] as num?)?.toInt() ?? 0,
        whiteMs: (j['white_ms'] as num?)?.toInt() ?? 300000,
        blackMs: (j['black_ms'] as num?)?.toInt() ?? 300000,
        fen: j['fen'] as String? ??
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        initialFen: j['initial_fen'] as String? ??
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        variant: j['variant'] as String? ?? 'standard',
        chess960Pos: (j['chess960_pos'] as num?)?.toInt(),
        turn: j['turn'] as String? ?? 'w',
        movesUci: (j['moves_uci'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(growable: false),
        movesSan: (j['moves_san'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(growable: false),
        pgn: j['pgn'] as String? ?? '',
        result: j['result'] as String? ?? '*',
        termination: j['termination'] as String?,
        drawOfferBy: j['draw_offer_by'] as String?,
        rematchOfferBy: j['rematch_offer_by'] as String?,
        rematchGameId: j['rematch_game_id'] as String?,
        mySide: j['my_side'] as String?,
        serverTimeMs: (j['server_time_ms'] as num?)?.toInt(),
      );
}

class ApiOnlinePlayer {
  const ApiOnlinePlayer({
    required this.userId,
    required this.displayName,
    required this.elo,
    required this.status,
  });

  final String userId;
  final String displayName;
  final int elo;
  final String status; // 'online' | 'queueing' | 'playing'

  factory ApiOnlinePlayer.fromJson(Map<String, dynamic> j) => ApiOnlinePlayer(
        userId: j['user_id'] as String? ?? '',
        displayName: j['display_name'] as String? ?? 'Player',
        elo: (j['elo'] as num?)?.toInt() ?? 1200,
        status: j['status'] as String? ?? 'online',
      );
}

class ApiMpChallenge {
  const ApiMpChallenge({
    required this.challengeId,
    required this.fromUserId,
    required this.fromName,
    required this.fromElo,
    required this.toUserId,
    required this.toName,
    required this.timeControlMs,
    required this.incrementMs,
    this.preferredSide = 'random',
    this.variant = 'standard',
    this.chess960Pos,
  });

  final String challengeId;
  final String fromUserId;
  final String fromName;
  final int fromElo;
  final String toUserId;
  final String toName;
  final int timeControlMs;
  final int incrementMs;
  final String preferredSide;
  final String variant;
  final int? chess960Pos;

  String get timeControlLabel {
    final mins = (timeControlMs / 60000).round();
    final inc = (incrementMs / 1000).round();
    return '$mins+$inc';
  }

  factory ApiMpChallenge.fromJson(Map<String, dynamic> j) => ApiMpChallenge(
        challengeId: j['challenge_id'] as String? ?? '',
        fromUserId: j['from_user_id'] as String? ?? '',
        fromName: j['from_name'] as String? ?? 'Player',
        fromElo: (j['from_elo'] as num?)?.toInt() ?? 1200,
        toUserId: j['to_user_id'] as String? ?? '',
        toName: j['to_name'] as String? ?? 'Player',
        timeControlMs: (j['time_control_ms'] as num?)?.toInt() ?? 300000,
        incrementMs: (j['increment_ms'] as num?)?.toInt() ?? 0,
        preferredSide: j['preferred_side'] as String? ?? 'random',
        variant: j['variant'] as String? ?? 'standard',
        chess960Pos: (j['chess960_pos'] as num?)?.toInt(),
      );
}

class ApiAuthProviders {
  const ApiAuthProviders({
    required this.googleEnabled,
    required this.appleEnabled,
    required this.emailResetEnabled,
  });

  final bool googleEnabled;
  final bool appleEnabled;
  final bool emailResetEnabled;

  factory ApiAuthProviders.fromJson(Map<String, dynamic> j) => ApiAuthProviders(
        googleEnabled: j['google_enabled'] as bool? ?? false,
        appleEnabled: j['apple_enabled'] as bool? ?? false,
        emailResetEnabled: j['email_reset_enabled'] as bool? ?? false,
      );
}

class ApiPasswordForgotResult {
  const ApiPasswordForgotResult({
    required this.emailSent,
    required this.smtpConfigured,
    this.devCode,
  });

  final bool emailSent;
  final bool smtpConfigured;
  final String? devCode;
}

class ApiSocialPlayer {
  const ApiSocialPlayer({
    required this.userId,
    required this.displayName,
    required this.onlineElo,
    required this.gamesPlayed,
    this.presence = 'offline',
    this.relation = 'none',
    this.h2hWins = 0,
    this.h2hDraws = 0,
    this.h2hLosses = 0,
  });

  final String userId;
  final String displayName;
  final int onlineElo;
  final int gamesPlayed;

  /// Head-to-head record of the viewer against this friend (friends list only).
  final int h2hWins;
  final int h2hDraws;
  final int h2hLosses;
  int get h2hGames => h2hWins + h2hDraws + h2hLosses;
  final String presence; // 'online' | 'queueing' | 'playing' | 'offline'
  final String relation; // 'none' | 'friend' | 'incoming_pending' | 'outgoing_pending'

  bool get isOnline => presence != 'offline';

  factory ApiSocialPlayer.fromJson(Map<String, dynamic> j) => ApiSocialPlayer(
        userId: j['user_id'] as String? ?? '',
        displayName: j['display_name'] as String? ?? 'Player',
        onlineElo: (j['online_elo'] as num?)?.toInt() ?? 1200,
        gamesPlayed: (j['games_played'] as num?)?.toInt() ?? 0,
        presence: j['presence'] as String? ?? 'offline',
        relation: j['relation'] as String? ?? 'none',
        h2hWins: ((j['h2h'] as Map<String, dynamic>?)?['wins'] as num?)?.toInt() ?? 0,
        h2hDraws: ((j['h2h'] as Map<String, dynamic>?)?['draws'] as num?)?.toInt() ?? 0,
        h2hLosses: ((j['h2h'] as Map<String, dynamic>?)?['losses'] as num?)?.toInt() ?? 0,
      );
}

/// One game in a Friends Rivalry ("last games" list), from the viewer's side.
class ApiRivalryGame {
  const ApiRivalryGame({
    required this.gameId,
    required this.playedAt,
    required this.mySide,
    required this.result,
    required this.outcome,
    this.termination,
    this.plies = 0,
    this.timeControlMs = 0,
    this.incrementMs = 0,
  });

  final String gameId;
  final String playedAt;
  final String mySide;
  final String result;
  final String outcome; // 'win' | 'draw' | 'loss'
  final String? termination;
  final int plies;
  final int timeControlMs;
  final int incrementMs;

  factory ApiRivalryGame.fromJson(Map<String, dynamic> j) => ApiRivalryGame(
        gameId: j['game_id'] as String? ?? '',
        playedAt: j['played_at'] as String? ?? '',
        mySide: j['my_side'] as String? ?? 'white',
        result: j['result'] as String? ?? '*',
        outcome: j['outcome'] as String? ?? 'draw',
        termination: j['termination'] as String?,
        plies: (j['plies'] as num?)?.toInt() ?? 0,
        timeControlMs: (j['time_control_ms'] as num?)?.toInt() ?? 0,
        incrementMs: (j['increment_ms'] as num?)?.toInt() ?? 0,
      );
}

/// One category of the weekly friendly challenge.
class ApiRivalryMetric {
  const ApiRivalryMetric({
    required this.key,
    required this.me,
    required this.friend,
    required this.leader,
  });

  final String key; // 'puzzles_solved' | 'daily_puzzles' | 'h2h_wins' | 'xp_gained'
  final int me;
  final int friend;
  final String leader; // 'me' | 'friend' | 'tied'

  factory ApiRivalryMetric.fromJson(Map<String, dynamic> j) => ApiRivalryMetric(
        key: j['key'] as String? ?? '',
        me: (j['me'] as num?)?.toInt() ?? 0,
        friend: (j['friend'] as num?)?.toInt() ?? 0,
        leader: j['leader'] as String? ?? 'tied',
      );
}

/// Friends Rivalry: head-to-head record + this week's friendly challenge.
class ApiRivalry {
  const ApiRivalry({
    required this.myName,
    required this.friendUserId,
    required this.friendName,
    required this.myElo,
    required this.friendElo,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.leader,
    this.streakHolder,
    this.streakCount = 0,
    this.lastGames = const [],
    this.weekKey = '',
    this.weekEndsAt = '',
    this.weeklyMetrics = const [],
    this.weeklyMyPoints = 0,
    this.weeklyFriendPoints = 0,
    this.weeklyLeader = 'tied',
  });

  final String myName;
  final String friendUserId;
  final String friendName;
  final int myElo;
  final int friendElo;
  final int games;
  final int wins;
  final int draws;
  final int losses;
  final String leader; // overall rivalry leader: 'me' | 'friend' | 'tied'
  final String? streakHolder; // 'me' | 'friend' | null
  final int streakCount;
  final List<ApiRivalryGame> lastGames;
  final String weekKey;
  final String weekEndsAt;
  final List<ApiRivalryMetric> weeklyMetrics;
  final int weeklyMyPoints;
  final int weeklyFriendPoints;
  final String weeklyLeader;

  factory ApiRivalry.fromJson(Map<String, dynamic> j) {
    final me = j['me'] as Map<String, dynamic>? ?? const {};
    final fr = j['friend'] as Map<String, dynamic>? ?? const {};
    final h2h = j['head_to_head'] as Map<String, dynamic>? ?? const {};
    final streak = j['streak'] as Map<String, dynamic>? ?? const {};
    final weekly = j['weekly'] as Map<String, dynamic>? ?? const {};
    return ApiRivalry(
      myName: me['display_name'] as String? ?? 'You',
      friendUserId: fr['user_id'] as String? ?? '',
      friendName: fr['display_name'] as String? ?? 'Friend',
      myElo: (me['online_elo'] as num?)?.toInt() ?? 1200,
      friendElo: (fr['online_elo'] as num?)?.toInt() ?? 1200,
      games: (h2h['games'] as num?)?.toInt() ?? 0,
      wins: (h2h['wins'] as num?)?.toInt() ?? 0,
      draws: (h2h['draws'] as num?)?.toInt() ?? 0,
      losses: (h2h['losses'] as num?)?.toInt() ?? 0,
      leader: j['leader'] as String? ?? 'tied',
      streakHolder: streak['holder'] as String?,
      streakCount: (streak['count'] as num?)?.toInt() ?? 0,
      lastGames: (j['last_games'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ApiRivalryGame.fromJson)
          .toList(growable: false),
      weekKey: weekly['week_key'] as String? ?? '',
      weekEndsAt: weekly['ends_at'] as String? ?? '',
      weeklyMetrics: (weekly['metrics'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ApiRivalryMetric.fromJson)
          .toList(growable: false),
      weeklyMyPoints: (weekly['my_points'] as num?)?.toInt() ?? 0,
      weeklyFriendPoints: (weekly['friend_points'] as num?)?.toInt() ?? 0,
      weeklyLeader: weekly['leader'] as String? ?? 'tied',
    );
  }
}

class ApiFriendsBundle {
  const ApiFriendsBundle({
    required this.friends,
    required this.incomingRequests,
    required this.outgoingRequests,
  });

  final List<ApiSocialPlayer> friends;
  final List<ApiSocialPlayer> incomingRequests;
  final List<ApiSocialPlayer> outgoingRequests;

  factory ApiFriendsBundle.fromJson(Map<String, dynamic> j) => ApiFriendsBundle(
        friends: (j['friends'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiSocialPlayer.fromJson)
            .toList(growable: false),
        incomingRequests: (j['incoming_requests'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiSocialPlayer.fromJson)
            .toList(growable: false),
        outgoingRequests: (j['outgoing_requests'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiSocialPlayer.fromJson)
            .toList(growable: false),
      );
}

class ApiLeaderboardEntry {
  const ApiLeaderboardEntry({
    required this.rank,
    required this.userId,
    required this.displayName,
    required this.score,
    required this.gamesPlayed,
    required this.wins,
    required this.isMe,
  });

  final int rank;
  final String userId;
  final String displayName;
  final int score;
  final int gamesPlayed;
  final int wins;
  final bool isMe;

  factory ApiLeaderboardEntry.fromJson(Map<String, dynamic> j) =>
      ApiLeaderboardEntry(
        rank: (j['rank'] as num?)?.toInt() ?? 1,
        userId: j['user_id'] as String? ?? '',
        displayName: j['display_name'] as String? ?? 'Player',
        score: (j['score'] as num?)?.toInt() ?? 0,
        gamesPlayed: (j['games_played'] as num?)?.toInt() ?? 0,
        wins: (j['wins'] as num?)?.toInt() ?? 0,
        isMe: j['is_me'] as bool? ?? false,
      );
}

class ApiLeaderboardResponse {
  const ApiLeaderboardResponse({
    required this.board,
    required this.total,
    required this.entries,
    this.myEntry,
  });

  final String board;
  final int total;
  final List<ApiLeaderboardEntry> entries;
  final ApiLeaderboardEntry? myEntry;

  factory ApiLeaderboardResponse.fromJson(Map<String, dynamic> j) =>
      ApiLeaderboardResponse(
        board: j['board'] as String? ?? 'online_elo',
        total: (j['total'] as num?)?.toInt() ?? 0,
        entries: (j['entries'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiLeaderboardEntry.fromJson)
            .toList(growable: false),
        myEntry: j['my_entry'] is Map<String, dynamic>
            ? ApiLeaderboardEntry.fromJson(
                j['my_entry'] as Map<String, dynamic>,
              )
            : null,
      );
}

class ApiClubSummary {
  const ApiClubSummary({
    required this.clubId,
    required this.name,
    required this.slug,
    required this.description,
    required this.ownerUserId,
    required this.badgeColor,
    required this.isPublic,
    required this.memberCount,
    required this.isMember,
    required this.createdAt,
  });

  final String clubId;
  final String name;
  final String slug;
  final String description;
  final String ownerUserId;
  final String badgeColor;
  final bool isPublic;
  final int memberCount;
  final bool isMember;
  final String createdAt;

  factory ApiClubSummary.fromJson(Map<String, dynamic> j) => ApiClubSummary(
        clubId: j['club_id'] as String? ?? '',
        name: j['name'] as String? ?? 'Club',
        slug: j['slug'] as String? ?? '',
        description: j['description'] as String? ?? '',
        ownerUserId: j['owner_user_id'] as String? ?? '',
        badgeColor: j['badge_color'] as String? ?? 'blue',
        isPublic: j['is_public'] as bool? ?? true,
        memberCount: (j['member_count'] as num?)?.toInt() ?? 1,
        isMember: j['is_member'] as bool? ?? false,
        createdAt: j['created_at'] as String? ?? '',
      );
}

class ApiClubMember {
  const ApiClubMember({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.onlineElo,
  });

  final String userId;
  final String displayName;
  final String role;
  final int onlineElo;

  factory ApiClubMember.fromJson(Map<String, dynamic> j) => ApiClubMember(
        userId: j['user_id'] as String? ?? '',
        displayName: j['display_name'] as String? ?? 'Player',
        role: j['role'] as String? ?? 'member',
        onlineElo: (j['online_elo'] as num?)?.toInt() ?? 1200,
      );
}

class ApiClubMessage {
  const ApiClubMessage({
    required this.msgId,
    required this.userId,
    required this.displayName,
    required this.body,
    required this.createdAt,
  });

  final int msgId;
  final String userId;
  final String displayName;
  final String body;
  final String createdAt;

  factory ApiClubMessage.fromJson(Map<String, dynamic> j) => ApiClubMessage(
        msgId: (j['msg_id'] as num?)?.toInt() ?? 0,
        userId: j['user_id'] as String? ?? '',
        displayName: j['display_name'] as String? ?? 'Player',
        body: j['body'] as String? ?? '',
        createdAt: j['created_at'] as String? ?? '',
      );
}

class ApiClubDetail {
  const ApiClubDetail({
    required this.summary,
    this.myRole,
    required this.members,
    required this.messages,
  });

  final ApiClubSummary summary;
  final String? myRole;
  final List<ApiClubMember> members;
  final List<ApiClubMessage> messages;

  factory ApiClubDetail.fromJson(Map<String, dynamic> j) => ApiClubDetail(
        summary: ApiClubSummary.fromJson(j),
        myRole: j['my_role'] as String?,
        members: (j['members'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiClubMember.fromJson)
            .toList(growable: false),
        messages: (j['messages'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiClubMessage.fromJson)
            .toList(growable: false),
      );
}

class ApiMpQueueResponse {
  const ApiMpQueueResponse({
    required this.status,
    this.gameId,
    this.mySide,
    required this.queueSize,
    this.game,
  });

  final String status; // 'queued' | 'matched' | 'idle'
  final String? gameId;
  final String? mySide;
  final int queueSize;
  final ApiMpGameState? game;

  factory ApiMpQueueResponse.fromJson(Map<String, dynamic> j) =>
      ApiMpQueueResponse(
        status: j['status'] as String? ?? 'idle',
        gameId: j['game_id'] as String?,
        mySide: j['my_side'] as String?,
        queueSize: (j['queue_size'] as num?)?.toInt() ?? 0,
        game: j['game'] is Map<String, dynamic>
            ? ApiMpGameState.fromJson(j['game'] as Map<String, dynamic>)
            : null,
      );
}

class ApiMpHistoryResponse {
  const ApiMpHistoryResponse({
    required this.rating,
    required this.gamesPlayed,
    required this.wins,
    required this.losses,
    required this.draws,
    required this.games,
  });

  final int rating;
  final int gamesPlayed;
  final int wins;
  final int losses;
  final int draws;
  final List<ApiMpGameState> games;

  factory ApiMpHistoryResponse.fromJson(Map<String, dynamic> j) {
    final rat = j['rating'] as Map<String, dynamic>? ?? const {};
    final rawGames = j['games'] as List<dynamic>? ?? const [];
    return ApiMpHistoryResponse(
      rating: (rat['rating'] as num?)?.toInt() ?? 1200,
      gamesPlayed: (rat['games_played'] as num?)?.toInt() ?? 0,
      wins: (rat['wins'] as num?)?.toInt() ?? 0,
      losses: (rat['losses'] as num?)?.toInt() ?? 0,
      draws: (rat['draws'] as num?)?.toInt() ?? 0,
      games: rawGames
          .whereType<Map<String, dynamic>>()
          .map(ApiMpGameState.fromJson)
          .toList(growable: false),
    );
  }
}

class ApiDailyStats {
  const ApiDailyStats({
    required this.dayUtc,
    required this.totalPlayers,
    required this.solvedCount,
    required this.solveRatePercent,
    this.fasterThanPercent,
    this.userRank,
    this.medianTimeMs,
    this.myTimeMs,
  });

  final String dayUtc;
  final int totalPlayers;
  final int solvedCount;
  final double solveRatePercent;
  final int? fasterThanPercent;
  final int? userRank;
  final int? medianTimeMs;
  final int? myTimeMs;

  factory ApiDailyStats.fromJson(Map<String, dynamic> j) => ApiDailyStats(
        dayUtc: j['day_utc'] as String? ?? '',
        totalPlayers: (j['total_players'] as num?)?.toInt() ?? 0,
        solvedCount: (j['solved_count'] as num?)?.toInt() ?? 0,
        solveRatePercent: (j['solve_rate_percent'] as num?)?.toDouble() ?? 0.0,
        fasterThanPercent: (j['faster_than_percent'] as num?)?.toInt(),
        userRank: (j['user_rank'] as num?)?.toInt(),
        medianTimeMs: (j['median_time_ms'] as num?)?.toInt(),
        myTimeMs: (j['my_time_ms'] as num?)?.toInt(),
      );
}

class ApiSharedGameLink {
  const ApiSharedGameLink({
    required this.shareId,
    required this.path,
    required this.url,
  });

  final String shareId;
  final String path;
  final String url;

  factory ApiSharedGameLink.fromJson(Map<String, dynamic> j) =>
      ApiSharedGameLink(
        shareId: j['share_id'] as String? ?? '',
        path: j['path'] as String? ?? '',
        url: j['url'] as String? ?? '',
      );
}

class ApiSyncResponse {
  const ApiSyncResponse({
    required this.schemaVersion,
    required this.initialized,
    this.serverUpdatedAt,
    required this.state,
    required this.conflictResolutions,
  });

  final int schemaVersion;
  final bool initialized;
  final String? serverUpdatedAt;
  final Map<String, dynamic> state;
  final List<Map<String, dynamic>> conflictResolutions;
}

class ApiAuthResponse {
  const ApiAuthResponse({
    required this.userId,
    required this.accountType,
    this.email,
    this.displayName,
    required this.sessionToken,
    this.recoveryCode,
    this.deviceSecret,
    this.serverUpdatedAt,
    this.mergedState,
  });

  final String userId;
  final String accountType; // 'guest' | 'registered' | 'legacy_key'
  final String? email;
  final String? displayName;
  final String sessionToken;
  final String? recoveryCode;
  final String? deviceSecret;
  final String? serverUpdatedAt;
  final Map<String, dynamic>? mergedState;

  bool get isRegistered => accountType == 'registered';
  bool get isGuest => accountType == 'guest';
}

class ApiAuthMe {
  const ApiAuthMe({
    required this.userId,
    required this.accountType,
    this.email,
    this.displayName,
    this.createdAt,
  });

  final String userId;
  final String accountType;
  final String? email;
  final String? displayName;
  final String? createdAt;
}

class ApiAiCoachResponse {
  const ApiAiCoachResponse({
    required this.answer,
    required this.provider,
    required this.model,
    this.cached = false,
  });

  final String answer;
  final String provider;
  final String model;
  final bool cached;
}

class ApiNnueManifest {
  const ApiNnueManifest({
    required this.available,
    required this.filename,
    required this.sizeBytes,
    required this.sha256,
    required this.downloadPath,
  });

  final bool available;
  final String filename;
  final int sizeBytes;
  final String sha256;
  final String downloadPath;
}

/// Unified client for the ChessMind v1 FastAPI + Stockfish 17 + SQLite/FTS5 server.
/// Uses `dart:io` [HttpClient] with strict timeouts, LRU caching, and safe JSON parsing.
class ChessMindApiClient {
  ChessMindApiClient({
    String baseUrl = defaultBaseUrl,
    String apiKey = '',
  })  : _baseUrl = _sanitizeUrl(baseUrl),
        _apiKey = apiKey.trim();

  static const String defaultBaseUrl = 'https://chess.digitbox.tech';
  static const String authHeaderName = 'X-ChessMind-Key';

  String _baseUrl;
  String _apiKey;
  String _deviceId = '';
  String _deviceSecret = '';
  bool lastServerReachable = false;
  DateTime? _offlineUntil;
  Future<bool>? _guestProvisionFuture;
  void Function(ApiAuthResponse auth)? onSessionAutoProvisioned;
  void Function(String newDeviceId)? onDeviceIdRotated;
  void Function()? onUnauthorized;

  static const Duration offlineCooldownDuration = Duration(seconds: 30);

  /// True while the 30-second Offline Circuit Breaker is open so offline moves
  /// fall back to local Stockfish Light + Rust Cache in 0ms without socket waits.
  bool get isInOfflineCooldown =>
      _offlineUntil != null && DateTime.now().isBefore(_offlineUntil!);

  void clearOfflineCooldown() {
    _offlineUntil = null;
  }

  void _tripOfflineCircuit() {
    lastServerReachable = false;
    _offlineUntil = DateTime.now().add(offlineCooldownDuration);
  }

  final LinkedHashMap<String, ApiAnalyzeResponse> _analyzeCache =
      LinkedHashMap<String, ApiAnalyzeResponse>();
  final LinkedHashMap<String, ApiSyzygyProbeResponse> _syzygyCache =
      LinkedHashMap<String, ApiSyzygyProbeResponse>();

  String get baseUrl => _baseUrl;
  String get apiKey => _apiKey;
  bool get hasApiKey => _apiKey.isNotEmpty;
  /// Server is always ready to connect directly (auto-provisions a Guest Session
  /// behind the scenes when no token is saved yet — zero manual API key needed).
  bool get isConfigured => _baseUrl.isNotEmpty;

  static String _sanitizeUrl(String? raw) {
    var clean = (raw ?? '').trim();
    if (clean.isEmpty) return defaultBaseUrl;
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      clean = 'https://$clean';
    }
    return clean;
  }

  void configure({
    required String baseUrl,
    required String apiKey,
    String? deviceId,
    String? deviceSecret,
  }) {
    _baseUrl = _sanitizeUrl(baseUrl);
    _apiKey = apiKey.trim();
    if (deviceId != null && deviceId.trim().isNotEmpty) {
      _deviceId = deviceId.trim();
    }
    if (deviceSecret != null && deviceSecret.trim().isNotEmpty) {
      _deviceSecret = deviceSecret.trim();
    }
    _offlineUntil = null;
  }

  /// Calls the managed SovereignEG (`gpt-oss-20b`) proxy on `chess.digitbox.tech/v1/ai/coach`.
  /// Never exposes API keys inside the APK; returns `AI_SERVICE_UNAVAILABLE` if out of service.
  Future<ChessMindApiResult<ApiAiCoachResponse>> askAiCoach({
    required String fen,
    required String question,
    String? lastMove,
    String? bestMove,
    String? evalText,
    String? fenAfter,
    String? pvLine,
    String? refutationLine,
    String? userColor,
    String dialect = 'fusha',
    int? playerElo,
    String? boardFacts,
    required bool isArabic,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/ai/coach',
      body: {
        'fen': fen,
        'question': question,
        if (lastMove != null && lastMove.isNotEmpty) 'last_move': lastMove,
        if (bestMove != null && bestMove.isNotEmpty) 'best_move': bestMove,
        if (evalText != null && evalText.isNotEmpty) 'eval_text': evalText,
        if (fenAfter != null && fenAfter.isNotEmpty) 'fen_after': fenAfter,
        if (pvLine != null && pvLine.isNotEmpty) 'pv_line': pvLine,
        if (refutationLine != null && refutationLine.isNotEmpty)
          'refutation_line': refutationLine,
        if (userColor != null && userColor.isNotEmpty) 'user_color': userColor,
        'dialect': dialect == 'egyptian' ? 'egyptian' : 'fusha',
        'player_elo': ?playerElo,
        if (boardFacts != null && boardFacts.isNotEmpty)
          'board_facts': boardFacts,
        'locale': isArabic ? 'ar' : 'en',
      },
      requireAuth: true,
      timeout: const Duration(seconds: 35),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null || (r['answer'] as String? ?? '').isEmpty) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 503,
          code: 'AI_SERVICE_UNAVAILABLE',
          message: 'Empty AI Coach response.',
        ),
      );
    }
    return ChessMindApiResult.ok(
      ApiAiCoachResponse(
        answer: r['answer'] as String,
        provider: r['provider'] as String? ?? 'sovereigneg',
        model: r['model'] as String? ?? 'SovereignEG/Qwen3.8-27B-FP8',
        cached: r['cached'] as bool? ?? false,
      ),
    );
  }

  /// Streams real-time SSE chunks from `/v1/ai/coach/stream` so responses
  /// begin rendering in <1s when online.
  Stream<({String delta, String? model, bool done, bool cached, String? errorCode})>
      askAiCoachStream({
    required String fen,
    required String question,
    String? lastMove,
    String? bestMove,
    String? evalText,
    String? fenAfter,
    String? pvLine,
    String? refutationLine,
    String? userColor,
    String dialect = 'fusha',
    int? playerElo,
    String? boardFacts,
    required bool isArabic,
  }) async* {
    if (!hasApiKey) {
      final ok = await ensureSession();
      if (!ok || !hasApiKey) return;
    }

    final uri = Uri.parse('$_baseUrl/v1/ai/coach/stream');
    final client = http.Client();
    try {
      final req = http.Request('POST', uri)
        ..headers['Accept'] = 'text/event-stream'
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..headers['Authorization'] = 'Bearer $_apiKey';
      if (!kIsWeb) {
        req.headers['User-Agent'] = 'ChessMind-Flutter/9.1';
      }
      req.body = jsonEncode({
          'fen': fen,
          'question': question,
          if (lastMove != null && lastMove.isNotEmpty) 'last_move': lastMove,
          if (bestMove != null && bestMove.isNotEmpty) 'best_move': bestMove,
          if (evalText != null && evalText.isNotEmpty) 'eval_text': evalText,
          if (fenAfter != null && fenAfter.isNotEmpty) 'fen_after': fenAfter,
          if (pvLine != null && pvLine.isNotEmpty) 'pv_line': pvLine,
          if (refutationLine != null && refutationLine.isNotEmpty)
            'refutation_line': refutationLine,
          if (userColor != null && userColor.isNotEmpty) 'user_color': userColor,
          'dialect': dialect == 'egyptian' ? 'egyptian' : 'fusha',
          'player_elo': ?playerElo,
          if (boardFacts != null && boardFacts.isNotEmpty)
            'board_facts': boardFacts,
          'locale': isArabic ? 'ar' : 'en',
        });

      final streamed = await client.send(req).timeout(const Duration(seconds: 35));
      if (streamed.statusCode == 401 || streamed.statusCode == 403) {
        if (streamed.statusCode == 401) {
          _apiKey = '';
          onUnauthorized?.call();
        } else {
          final bodyStr = await streamed.stream.bytesToString().catchError((_) => '');
          final err = _parseErrorEnvelope(streamed.statusCode, bodyStr);
          if (err.code == 'AUTH_INVALID' || err.code == 'AUTH_MISSING') {
            _apiKey = '';
            onUnauthorized?.call();
          }
        }
        return;
      }
      if (streamed.statusCode == 429) {
        yield (
          delta: '',
          model: null,
          done: true,
          cached: false,
          errorCode: 'AI_QUOTA_EXCEEDED',
        );
        return;
      }
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        return;
      }

      lastServerReachable = true;
      _offlineUntil = null;
      await for (final line in streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('data:')) continue;
        final payloadRaw = trimmed.substring(5).trim();
        if (payloadRaw.isEmpty) continue;
        final obj = _decodeObject(payloadRaw);
        if (obj == null) continue;
        final errStr = obj['error'] as String?;
        if (errStr != null && errStr.isNotEmpty) {
          yield (
            delta: '',
            model: obj['model'] as String?,
            done: true,
            cached: false,
            errorCode: errStr,
          );
          return;
        }
        final delta = obj['delta'] as String? ?? '';
        final done = obj['done'] as bool? ?? false;
        final cached = obj['cached'] as bool? ?? false;
        final model = obj['model'] as String?;
        if (delta.isNotEmpty || done) {
          yield (
            delta: delta,
            model: model,
            done: done,
            cached: cached,
            errorCode: null,
          );
        }
        if (done) return;
      }
    } catch (_) {
      // Caller falls back cleanly to unary askAiCoach or local offline coach.
    } finally {
      client.close();
    }
  }

  Future<ChessMindApiResult<ApiNnueManifest>> getNnueManifest() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/nnue/manifest',
      requireAuth: false,
      timeout: const Duration(seconds: 6),
      maxRetries: 1,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/nnue/manifest',
        ),
      );
    }
    return ChessMindApiResult.ok(
      ApiNnueManifest(
        available: r['available'] as bool? ?? false,
        filename: r['filename'] as String? ?? 'nn-1a298aa575a0.nnue',
        sizeBytes: (r['size_bytes'] as num?)?.toInt() ?? 0,
        sha256: r['sha256'] as String? ?? '',
        downloadPath:
            r['download_path'] as String? ?? '/download/nnue/nn-1a298aa575a0.nnue',
      ),
    );
  }

  /// Ensures a valid Bearer session token exists by transparently provisioning
  /// a zero-config Guest Session on `https://chess.digitbox.tech` if needed.
  Future<bool> ensureSession({String? deviceId}) async {
    if (_apiKey.isNotEmpty) return true;
    if (deviceId != null && deviceId.trim().isNotEmpty) {
      _deviceId = deviceId.trim();
    }
    if (_deviceId.isEmpty) {
      _deviceId = 'fl_${DateTime.now().millisecondsSinceEpoch}';
    }
    return _guestProvisionFuture ??= _provisionGuestOnce().whenComplete(() {
      _guestProvisionFuture = null;
    });
  }

  Future<bool> _provisionGuestOnce() async {
    var res = await provisionGuest(deviceId: _deviceId);
    if (!res.success && res.error?.code == 'DEVICE_SECRET_MISMATCH') {
      _deviceId = 'fl_${DateTime.now().microsecondsSinceEpoch}';
      _deviceSecret = '';
      onDeviceIdRotated?.call(_deviceId);
      res = await provisionGuest(deviceId: _deviceId);
    }
    if (res.success && res.data != null) {
      _apiKey = res.data!.sessionToken;
      if (res.data!.deviceSecret != null && res.data!.deviceSecret!.isNotEmpty) {
        _deviceSecret = res.data!.deviceSecret!;
      }
      onSessionAutoProvisioned?.call(res.data!);
      return true;
    }
    return false;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> provisionGuest({
    required String deviceId,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/guest',
      body: {
        'device_id': deviceId,
        if (_deviceSecret.isNotEmpty) 'device_secret': _deviceSecret,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
      },
      requireAuth: false,
      timeout: const Duration(seconds: 6),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return _parseAuthResponse(res.data!);
  }

  Future<ChessMindApiResult<ApiAuthResponse>> registerAccount({
    required String email,
    required String password,
    String? displayName,
    String? deviceId,
    String? guestToken,
    Map<String, dynamic>? clientState,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/register',
      body: {
        'email': email.trim(),
        'password': password,
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
        if (guestToken != null && guestToken.isNotEmpty)
          'guest_token': guestToken,
        if (clientState != null) ...{
          'client_updated_at': DateTime.now().toUtc().toIso8601String(),
          'client_state': clientState,
        },
      },
      requireAuth: false,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final parsed = _parseAuthResponse(res.data!);
    if (parsed.success && parsed.data != null) {
      _apiKey = parsed.data!.sessionToken;
    }
    return parsed;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> loginAccount({
    required String email,
    required String password,
    String? deviceId,
    String? guestToken,
    Map<String, dynamic>? clientState,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/login',
      body: {
        'email': email.trim(),
        'password': password,
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
        if (guestToken != null && guestToken.isNotEmpty)
          'guest_token': guestToken,
        if (clientState != null) ...{
          'client_updated_at': DateTime.now().toUtc().toIso8601String(),
          'client_state': clientState,
        },
      },
      requireAuth: false,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final parsed = _parseAuthResponse(res.data!);
    if (parsed.success && parsed.data != null) {
      _apiKey = parsed.data!.sessionToken;
    }
    return parsed;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> recoverPassword({
    required String email,
    required String recoveryCode,
    required String newPassword,
    String? deviceId,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/recover',
      body: {
        'email': email.trim(),
        'recovery_code': recoveryCode.trim(),
        'new_password': newPassword,
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
      },
      requireAuth: false,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final parsed = _parseAuthResponse(res.data!);
    if (parsed.success && parsed.data != null) {
      _apiKey = parsed.data!.sessionToken;
    }
    return parsed;
  }

  Future<ChessMindApiResult<bool>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/change-password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  Future<ChessMindApiResult<bool>> logout() async {
    if (!hasApiKey) return const ChessMindApiResult.ok(true);
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/logout',
      body: const {},
      requireAuth: true,
      timeout: const Duration(seconds: 6),
      maxRetries: 0,
    );
    _apiKey = '';
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  /// Permanently deletes the signed-in account and all server-side data
  /// (`DELETE /v1/account`). The session token is invalid afterwards.
  Future<ChessMindApiResult<bool>> deleteAccount() async {
    final res = await _send(
      method: 'DELETE',
      pathAndQuery: '/v1/account',
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    _apiKey = '';
    return const ChessMindApiResult.ok(true);
  }

  Future<ChessMindApiResult<ApiAuthProviders>> getAuthProviders() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/auth/providers',
      requireAuth: false,
      timeout: const Duration(seconds: 6),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.ok(
        ApiAuthProviders(
          googleEnabled: false,
          appleEnabled: false,
          emailResetEnabled: false,
        ),
      );
    }
    return ChessMindApiResult.ok(ApiAuthProviders.fromJson(r));
  }

  Future<ChessMindApiResult<ApiAuthResponse>> loginWithGoogleIdToken({
    required String idToken,
    String? deviceId,
    String? guestToken,
    Map<String, dynamic>? clientState,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/oauth/google',
      body: {
        'id_token': idToken.trim(),
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
        if (guestToken != null && guestToken.isNotEmpty)
          'guest_token': guestToken,
        if (clientState != null) ...{
          'client_updated_at': DateTime.now().toUtc().toIso8601String(),
          'client_state': clientState,
        },
      },
      requireAuth: false,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final parsed = _parseAuthResponse(res.data!);
    if (parsed.success && parsed.data != null) {
      _apiKey = parsed.data!.sessionToken;
    }
    return parsed;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> loginWithAppleToken({
    required String identityToken,
    String? displayName,
    String? deviceId,
    String? guestToken,
    Map<String, dynamic>? clientState,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/oauth/apple',
      body: {
        'identity_token': identityToken.trim(),
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
        if (guestToken != null && guestToken.isNotEmpty)
          'guest_token': guestToken,
        if (clientState != null) ...{
          'client_updated_at': DateTime.now().toUtc().toIso8601String(),
          'client_state': clientState,
        },
      },
      requireAuth: false,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final parsed = _parseAuthResponse(res.data!);
    if (parsed.success && parsed.data != null) {
      _apiKey = parsed.data!.sessionToken;
    }
    return parsed;
  }

  Future<ChessMindApiResult<ApiPasswordForgotResult>> requestPasswordReset({
    required String email,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/password/forgot',
      body: {'email': email.trim()},
      requireAuth: false,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!) ?? const <String, dynamic>{};
    return ChessMindApiResult.ok(
      ApiPasswordForgotResult(
        emailSent: r['email_sent'] as bool? ?? false,
        smtpConfigured: r['smtp_configured'] as bool? ?? false,
        devCode: r['dev_code'] as String?,
      ),
    );
  }

  Future<ChessMindApiResult<ApiAuthResponse>> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
    String? deviceId,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/auth/password/reset',
      body: {
        'email': email.trim(),
        'code': code.trim(),
        'new_password': newPassword,
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'client_app': 'flutter',
        'platform': _currentPlatformName(),
      },
      requireAuth: false,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final parsed = _parseAuthResponse(res.data!);
    if (parsed.success && parsed.data != null) {
      _apiKey = parsed.data!.sessionToken;
    }
    return parsed;
  }

  Future<ChessMindApiResult<ApiAuthMe>> getMe() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/auth/me',
      requireAuth: true,
      timeout: const Duration(seconds: 6),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/auth/me',
        ),
      );
    }
    return ChessMindApiResult.ok(
      ApiAuthMe(
        userId: r['user_id'] as String? ?? '',
        accountType: r['account_type'] as String? ?? 'guest',
        email: r['email'] as String?,
        displayName: r['display_name'] as String?,
        createdAt: r['created_at'] as String?,
      ),
    );
  }

  ChessMindApiResult<ApiAuthResponse> _parseAuthResponse(String rawJson) {
    final r = _decodeObject(rawJson);
    if (r == null || (r['session_token'] as String? ?? '').isEmpty) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/auth/*',
        ),
      );
    }
    return ChessMindApiResult.ok(
      ApiAuthResponse(
        userId: r['user_id'] as String? ?? '',
        accountType: r['account_type'] as String? ?? 'guest',
        email: r['email'] as String?,
        displayName: r['display_name'] as String?,
        sessionToken: r['session_token'] as String,
        recoveryCode: r['recovery_code'] as String?,
        deviceSecret: r['device_secret'] as String?,
        serverUpdatedAt: r['server_updated_at'] as String?,
        mergedState: r['merged_state'] is Map<String, dynamic>
            ? r['merged_state'] as Map<String, dynamic>
            : null,
      ),
    );
  }

  /// Canonical mistake card key: `"{4field_fen}|{best_move_uci.lower()}"`.
  static String normalizeMistakeKey(String fen, String bestMoveUci) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    final fourField = parts.length >= 4
        ? '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}'
        : fen.trim();
    return '$fourField|${bestMoveUci.trim().toLowerCase()}';
  }

  static String toCanonicalSnakeTheme(String theme) {
    final t = theme.trim();
    if (t.isEmpty) return '';
    if (t == 'mateIn1' || t == 'mate_in_1') return 'mate_in1';
    if (t == 'mateIn2' || t == 'mate_in_2') return 'mate_in2';
    if (t == 'mateIn3' || t == 'mate_in_3') return 'mate_in3';
    final buf = StringBuffer();
    for (var i = 0; i < t.length; i++) {
      final code = t.codeUnitAt(i);
      final isUpper = code >= 65 && code <= 90;
      if (isUpper && i > 0) {
        final prev = t.codeUnitAt(i - 1);
        final prevUpper = prev >= 65 && prev <= 90;
        if (!prevUpper && prev != 95) {
          buf.write('_');
        }
      }
      buf.write(t[i].toLowerCase());
    }
    return buf.toString();
  }

  Future<ChessMindApiResult<ApiHealthStatus>> getHealth() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/health',
      requireAuth: false,
      timeout: const Duration(seconds: 3),
      maxRetries: 1,
    );
    if (!res.success) {
      lastServerReachable = false;
      return ChessMindApiResult.fail(res.error!);
    }
    try {
      final r = _decodeObject(res.data!);
      if (r == null) {
        lastServerReachable = false;
        return const ChessMindApiResult.fail(
          ChessMindApiError(
            httpStatus: 500,
            code: 'PARSE_ERROR',
            message: 'Malformed JSON from /v1/health',
          ),
        );
      }
      lastServerReachable = true;
      return ChessMindApiResult.ok(
        ApiHealthStatus(
          status: r['status'] as String? ?? 'ok',
          version: r['version'] as String? ?? '1.0.0',
          stockfishReady: r['stockfish_ready'] as bool? ?? false,
          stockfishVersion:
              r['stockfish_version'] as String? ?? 'Stockfish 17',
          puzzlesCount: (r['puzzles_count'] as num?)?.toInt() ?? 0,
          openingsCount: (r['openings_count'] as num?)?.toInt() ?? 0,
          syzygyCachedCount: (r['syzygy_cached_count'] as num?)?.toInt() ?? 0,
          activeAnalyses: (r['active_analyses'] as num?)?.toInt() ?? 0,
          maxConcurrentAnalyses:
              (r['max_concurrent_analyses'] as num?)?.toInt() ?? 2,
        ),
      );
    } catch (e) {
      lastServerReachable = false;
      return ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: e.toString(),
        ),
      );
    }
  }

  Future<ChessMindApiResult<ApiAnalyzeResponse>> analyzePosition(
    String fen, {
    int depth = 12,
    int movetimeMs = 1200,
    int multiPv = 1,
  }) async {
    final key = '$fen|$depth|$multiPv';
    final cached = _analyzeCache.remove(key);
    if (cached != null) {
      _analyzeCache[key] = cached;
      return ChessMindApiResult.ok(cached);
    }

    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/engine/analyze',
      body: {
        'fen': fen,
        'depth': depth.clamp(1, 18),
        'movetime_ms': movetimeMs.clamp(50, 5000),
        'multipv': multiPv.clamp(1, 5),
      },
      requireAuth: true,
      timeout: const Duration(seconds: 12),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/engine/analyze',
        ),
      );
    }

    final lines = <ApiAnalyzeLine>[];
    final rawLines = r['lines'];
    if (rawLines is List) {
      for (final l in rawLines) {
        if (l is Map<String, dynamic>) {
          lines.add(
            ApiAnalyzeLine(
              rank: (l['rank'] as num?)?.toInt() ?? (lines.length + 1),
              evalCp: (l['eval_cp'] as num?)?.toInt(),
              mateIn: (l['mate_in'] as num?)?.toInt(),
              pv: _stringList(l['pv']),
              depth: (l['depth'] as num?)?.toInt() ?? depth,
            ),
          );
        }
      }
    }

    final parsed = ApiAnalyzeResponse(
      fen: r['fen'] as String? ?? fen,
      depth: (r['depth'] as num?)?.toInt() ?? depth,
      evalCp: (r['eval_cp'] as num?)?.toInt(),
      mateIn: (r['mate_in'] as num?)?.toInt(),
      bestMoveUci: r['best_move_uci'] as String?,
      pv: _stringList(r['pv']),
      lines: lines,
      cached: r['cached'] as bool? ?? false,
      elapsedMs: (r['elapsed_ms'] as num?)?.toInt() ?? 0,
    );

    _analyzeCache[key] = parsed;
    if (_analyzeCache.length > 256) {
      _analyzeCache.remove(_analyzeCache.keys.first);
    }
    return ChessMindApiResult.ok(parsed);
  }

  Future<ChessMindApiResult<ApiGameAnalysisResponse>> analyzeGame({
    String? pgn,
    List<String>? movesUci,
    String? initialFen,
    int depth = 10,
    int movetimeMs = 120,
    int sampleRate = 1,
  }) async {
    final hasPgn = pgn != null && pgn.trim().isNotEmpty;
    final hasMoves = movesUci != null && movesUci.isNotEmpty;
    if (hasPgn == hasMoves) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 422,
          code: 'VALIDATION_ERROR',
          message: 'Provide either pgn or moves_uci.',
        ),
      );
    }

    final payload = <String, dynamic>{
      if (hasPgn) 'pgn': pgn,
      if (hasMoves) 'moves_uci': movesUci,
      if (initialFen != null && initialFen.trim().isNotEmpty)
        'initial_fen': initialFen,
      'depth': depth.clamp(1, 14),
      'movetime_ms': movetimeMs.clamp(50, 500),
      'sample_rate': sampleRate.clamp(1, 5),
    };

    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/engine/game',
      body: payload,
      requireAuth: true,
      timeout: const Duration(seconds: 40),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/engine/game',
        ),
      );
    }

    final plies = <ApiAnalyzedPly>[];
    final rawPlies = r['plies'];
    if (rawPlies is List) {
      for (final p in rawPlies) {
        if (p is Map<String, dynamic>) {
          plies.add(
            ApiAnalyzedPly(
              ply: (p['ply'] as num?)?.toInt() ?? (plies.length + 1),
              san: p['san'] as String? ?? '',
              uci: p['uci'] as String? ?? '',
              fenBefore: p['fen_before'] as String? ?? '',
              fenAfter: p['fen_after'] as String? ?? '',
              moverSide: p['mover_side'] as String? ?? 'w',
              evalBeforeCp: (p['eval_before_cp'] as num?)?.toInt(),
              mateBefore: (p['mate_before'] as num?)?.toInt(),
              evalAfterCp: (p['eval_after_cp'] as num?)?.toInt(),
              mateAfter: (p['mate_after'] as num?)?.toInt(),
              bestMoveUci: p['best_move_uci'] as String?,
              centipawnLoss: (p['centipawn_loss'] as num?)?.toInt() ?? 0,
              classification: p['classification'] as String? ?? 'good',
              sampled: p['sampled'] as bool? ?? true,
            ),
          );
        }
      }
    }

    return ChessMindApiResult.ok(
      ApiGameAnalysisResponse(
        whiteName: r['white_name'] as String? ?? 'White',
        blackName: r['black_name'] as String? ?? 'Black',
        result: r['result'] as String? ?? '*',
        initialFen: r['initial_fen'] as String? ??
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        initialEval: r['initial_eval'] is Map<String, dynamic>
            ? ApiInitialEval.fromJson(r['initial_eval'] as Map<String, dynamic>)
            : null,
        plies: plies,
        accuracyWhite: (r['accuracy_white'] as num?)?.toDouble() ?? 0.0,
        accuracyBlack: (r['accuracy_black'] as num?)?.toDouble() ?? 0.0,
        whiteOpeningAccuracy:
            (r['white_opening_accuracy'] as num?)?.toDouble(),
        whiteMiddlegameAccuracy:
            (r['white_middlegame_accuracy'] as num?)?.toDouble(),
        whiteEndgameAccuracy:
            (r['white_endgame_accuracy'] as num?)?.toDouble(),
        blackOpeningAccuracy:
            (r['black_opening_accuracy'] as num?)?.toDouble(),
        blackMiddlegameAccuracy:
            (r['black_middlegame_accuracy'] as num?)?.toDouble(),
        blackEndgameAccuracy:
            (r['black_endgame_accuracy'] as num?)?.toDouble(),
        firstTheoryDeviation: r['first_theory_deviation'] is Map<String, dynamic>
            ? ApiTheoryDeviation.fromJson(
                r['first_theory_deviation'] as Map<String, dynamic>,
              )
            : null,
        elapsedMs: (r['elapsed_ms'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  Future<ChessMindApiResult<ApiPlayoutResponse>> getPlayoutMove(
    String fen, {
    int skillLevel = 20,
    int movetimeMs = 400,
    bool explain = true,
    String mode = 'free',
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/engine/playout',
      body: {
        'fen': fen,
        'skill_level': skillLevel.clamp(0, 20),
        'movetime_ms': movetimeMs.clamp(50, 3000),
        'explain': explain,
        'mode': mode,
      },
      requireAuth: true,
      timeout: const Duration(seconds: 12),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/engine/playout',
        ),
      );
    }

    return ChessMindApiResult.ok(
      ApiPlayoutResponse(
        moveUci: r['move_uci'] as String? ?? '',
        moveSan: r['move_san'] as String? ?? '',
        evalCp: (r['eval_cp'] as num?)?.toInt(),
        mateIn: (r['mate_in'] as num?)?.toInt(),
        pv: _stringList(r['pv']),
        elapsedMs: (r['elapsed_ms'] as num?)?.toInt() ?? 0,
        explanationKey: r['explanation_key'] as String?,
      ),
    );
  }

  Future<ChessMindApiResult<ApiBotResponse>> chooseBotMove(
    String fen, {
    required int elo,
    int? movetimeMs,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/engine/bot',
      body: {
        'fen': fen,
        'elo': elo.clamp(400, 2850),
        if (movetimeMs != null) 'movetime_ms': movetimeMs.clamp(50, 3000),
      },
      requireAuth: true,
      timeout: const Duration(seconds: 12),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/engine/bot',
        ),
      );
    }
    return ChessMindApiResult.ok(
      ApiBotResponse(
        moveUci: r['move_uci'] as String? ?? '',
        moveSan: r['move_san'] as String? ?? '',
        evalCp: (r['eval_cp'] as num?)?.toInt(),
        mateIn: (r['mate_in'] as num?)?.toInt(),
        appliedElo: (r['applied_elo'] as num?)?.toInt() ?? elo,
        elapsedMs: (r['elapsed_ms'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  Future<ChessMindApiResult<ApiPuzzleQueryResponse>> queryPuzzles({
    String? theme,
    int minElo = 200,
    int maxElo = 3200,
    String? q,
    int limit = 20,
    int offset = 0,
    int? seed,
  }) async {
    final clampedMin = minElo.clamp(200, 3200);
    final clampedMax = maxElo.clamp(clampedMin, 3200);
    final params = <String, String>{
      'min_elo': '$clampedMin',
      'max_elo': '$clampedMax',
      'limit': '${limit.clamp(1, 100)}',
      'offset': '${offset.clamp(0, 250000)}',
      if (theme != null && theme.trim().isNotEmpty && theme != 'all')
        'theme': toCanonicalSnakeTheme(theme),
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (seed != null) 'seed': '$seed',
    };
    final queryStr = Uri(queryParameters: params).query;
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/puzzles/query?$queryStr',
      requireAuth: true,
      timeout: const Duration(seconds: 6),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/puzzles/query',
        ),
      );
    }
    final items = <ApiPuzzleItem>[];
    final rawItems = r['items'];
    if (rawItems is List) {
      for (final it in rawItems) {
        if (it is Map<String, dynamic>) {
          items.add(_parsePuzzleItem(it));
        }
      }
    }
    return ChessMindApiResult.ok(
      ApiPuzzleQueryResponse(
        total: (r['total'] as num?)?.toInt() ?? items.length,
        limit: (r['limit'] as num?)?.toInt() ?? limit,
        offset: (r['offset'] as num?)?.toInt() ?? offset,
        items: items,
      ),
    );
  }

  Future<ChessMindApiResult<ApiPuzzleItem>> getDailyPuzzle() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/puzzles/daily',
      requireAuth: true,
      timeout: const Duration(seconds: 6),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    final puz = r?['puzzle'];
    if (puz is! Map<String, dynamic>) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/puzzles/daily',
        ),
      );
    }
    return ChessMindApiResult.ok(_parsePuzzleItem(puz));
  }

  Future<ChessMindApiResult<ApiOpeningSearchResponse>> searchOpenings({
    String? q,
    String? fen,
    String? movesUci,
    String eloBand = 'all',
    int limit = 25,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'elo_band': eloBand,
      'limit': '${limit.clamp(1, 100)}',
      'offset': '${offset.clamp(0, 1000000)}',
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (fen != null && fen.trim().isNotEmpty) 'fen': fen.trim(),
      if (movesUci != null && movesUci.trim().isNotEmpty)
        'moves_uci': movesUci.trim(),
    };
    final queryStr = Uri(queryParameters: params).query;
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/openings/search?$queryStr',
      requireAuth: true,
      timeout: const Duration(seconds: 6),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/openings/search',
        ),
      );
    }

    final items = <ApiOpeningItem>[];
    final rawItems = r['items'];
    if (rawItems is List) {
      for (final it in rawItems) {
        if (it is Map<String, dynamic>) {
          final topMoves = <ApiOpeningTopMove>[];
          final rawTop = it['top_moves'];
          if (rawTop is List) {
            for (final tm in rawTop) {
              if (tm is Map<String, dynamic>) {
                topMoves.add(
                  ApiOpeningTopMove(
                    uci: tm['uci'] as String? ?? '',
                    san: tm['san'] as String? ?? '',
                    whiteWins: (tm['white_wins'] as num?)?.toInt() ?? 0,
                    draws: (tm['draws'] as num?)?.toInt() ?? 0,
                    blackWins: (tm['black_wins'] as num?)?.toInt() ?? 0,
                    totalGames: (tm['total_games'] as num?)?.toInt() ?? 0,
                    avgElo: (tm['avg_elo'] as num?)?.toInt() ?? 0,
                  ),
                );
              }
            }
          }
          items.add(
            ApiOpeningItem(
              fen: it['fen'] as String? ?? '',
              eco: it['eco'] as String? ?? 'A00',
              nameEn: it['name_en'] as String? ?? '',
              nameAr: it['name_ar'] as String? ?? '',
              eloBand: it['elo_band'] as String? ?? 'all',
              whiteWins: (it['white_wins'] as num?)?.toInt() ?? 0,
              draws: (it['draws'] as num?)?.toInt() ?? 0,
              blackWins: (it['black_wins'] as num?)?.toInt() ?? 0,
              totalGames: (it['total_games'] as num?)?.toInt() ?? 0,
              avgElo: (it['avg_elo'] as num?)?.toInt() ?? 0,
              movesUci: _stringList(it['moves_uci']),
              topMoves: topMoves,
            ),
          );
        }
      }
    }

    return ChessMindApiResult.ok(
      ApiOpeningSearchResponse(
        total: (r['total'] as num?)?.toInt() ?? items.length,
        items: items,
      ),
    );
  }

  Future<ChessMindApiResult<ApiSyzygyProbeResponse>> probeSyzygy(
    String fen,
  ) async {
    final cleanFen = fen.trim();
    final cached = _syzygyCache.remove(cleanFen);
    if (cached != null) {
      _syzygyCache[cleanFen] = cached;
      return ChessMindApiResult.ok(cached);
    }

    final query = Uri(queryParameters: {'fen': cleanFen}).query;
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/syzygy/probe?$query',
      requireAuth: true,
      timeout: const Duration(seconds: 7),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);

    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/syzygy/probe',
        ),
      );
    }

    final moves = <ApiSyzygyMove>[];
    final rawMoves = r['moves'];
    if (rawMoves is List) {
      for (final m in rawMoves) {
        if (m is Map<String, dynamic>) {
          moves.add(
            ApiSyzygyMove(
              uci: m['uci'] as String? ?? '',
              san: m['san'] as String? ?? '',
              category: m['category'] as String? ?? 'unknown',
              dtz: (m['dtz'] as num?)?.toInt(),
              dtm: (m['dtm'] as num?)?.toInt(),
            ),
          );
        }
      }
    }

    final parsed = ApiSyzygyProbeResponse(
      fen: r['fen'] as String? ?? cleanFen,
      category: r['category'] as String? ?? 'unknown',
      dtz: (r['dtz'] as num?)?.toInt(),
      dtm: (r['dtm'] as num?)?.toInt(),
      bestMoveUci: r['best_move_uci'] as String?,
      moves: moves,
      cached: r['cached'] as bool? ?? false,
    );
    _syzygyCache[cleanFen] = parsed;
    if (_syzygyCache.length > 256) {
      _syzygyCache.remove(_syzygyCache.keys.first);
    }
    return ChessMindApiResult.ok(parsed);
  }

  // --- Wave 2: Live Multiplayer, Daily Percentiles & Shareable Web Links ---

  Uri buildMpWebSocketUri(String gameId) {
    final parsed = Uri.parse(_baseUrl);
    final scheme = parsed.scheme == 'https' ? 'wss' : 'ws';
    return parsed.replace(
      scheme: scheme,
      path: '${parsed.path}/v1/mp/ws/$gameId',
      queryParameters: null,
    );
  }

  Uri buildMpLobbyWebSocketUri({String? displayName}) {
    final parsed = Uri.parse(_baseUrl);
    final scheme = parsed.scheme == 'https' ? 'wss' : 'ws';
    final qp = <String, String>{};
    if (displayName != null && displayName.trim().isNotEmpty) {
      qp['name'] = displayName.trim();
    }
    return parsed.replace(
      scheme: scheme,
      path: '${parsed.path}/v1/mp/lobby/ws',
      queryParameters: qp.isEmpty ? null : qp,
    );
  }

  Future<ChessMindApiResult<List<ApiOnlinePlayer>>> getMpOnlinePlayers() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/mp/online',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/online'),
      );
    }
    final list = (r['players'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ApiOnlinePlayer.fromJson)
        .toList(growable: false);
    return ChessMindApiResult.ok(list);
  }

  Future<ChessMindApiResult<ApiMpGameState>> createMpRoom({
    int timeControlMs = 300000,
    int incrementMs = 0,
    String preferredSide = 'random',
    String? displayName,
    String variant = 'standard',
    int? chess960Pos,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/mp/rooms',
      body: {
        'time_control_ms': timeControlMs,
        'increment_ms': incrementMs,
        'preferred_side': preferredSide,
        'variant': variant,
        'chess960_pos': ?chess960Pos,
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
      },
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/rooms'),
      );
    }
    return ChessMindApiResult.ok(ApiMpGameState.fromJson(r));
  }

  Future<ChessMindApiResult<ApiMpGameState>> joinMpRoom(
    String roomCode, {
    String? displayName,
  }) async {
    final cleanCode = Uri.encodeComponent(roomCode.trim().toUpperCase());
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/mp/rooms/$cleanCode/join',
      body: {
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
      },
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/rooms/join'),
      );
    }
    return ChessMindApiResult.ok(ApiMpGameState.fromJson(r));
  }

  Future<ChessMindApiResult<ApiMpQueueResponse>> joinMpQueue({
    int timeControlMs = 300000,
    int incrementMs = 0,
    String? displayName,
    String variant = 'standard',
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/mp/queue',
      body: {
        'time_control_ms': timeControlMs,
        'increment_ms': incrementMs,
        'variant': variant,
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
      },
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/queue'),
      );
    }
    return ChessMindApiResult.ok(ApiMpQueueResponse.fromJson(r));
  }

  Future<ChessMindApiResult<ApiMpQueueResponse>> getMpQueueStatus() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/mp/queue/status',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/queue/status'),
      );
    }
    return ChessMindApiResult.ok(ApiMpQueueResponse.fromJson(r));
  }

  Future<void> leaveMpQueue() async {
    await _send(
      method: 'DELETE',
      pathAndQuery: '/v1/mp/queue',
      requireAuth: true,
      timeout: const Duration(seconds: 6),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
  }

  Future<ChessMindApiResult<ApiMpGameState>> getMpGame(String gameId) async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/mp/games/${Uri.encodeComponent(gameId)}',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/games'),
      );
    }
    return ChessMindApiResult.ok(ApiMpGameState.fromJson(r));
  }

  /// REST fallback for in-game actions (move / resign / draw / abort /
  /// claim_timeout / offer_rematch / accept_rematch) used when the game
  /// WebSocket cannot be opened.
  Future<ChessMindApiResult<ApiMpGameState>> sendMpGameAction(
    String gameId,
    String type, {
    String? uci,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/mp/games/${Uri.encodeComponent(gameId)}/action',
      body: {'type': type, 'uci': ?uci},
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/games/action'),
      );
    }
    return ChessMindApiResult.ok(ApiMpGameState.fromJson(r));
  }

  /// The caller's live game (or open waiting room) so the app can resume it
  /// after a refresh/restart. `data` is null when there is none.
  Future<ChessMindApiResult<ApiMpGameState?>> getMpActiveGame() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/mp/active',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/active'),
      );
    }
    final g = r['game'];
    return ChessMindApiResult.ok(g is Map<String, dynamic> ? ApiMpGameState.fromJson(g) : null);
  }

  Future<ChessMindApiResult<ApiMpHistoryResponse>> getMpHistory({int limit = 20}) async {
    final safeLimit = limit.clamp(1, 50);
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/mp/history?limit=$safeLimit',
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/mp/history'),
      );
    }
    return ChessMindApiResult.ok(ApiMpHistoryResponse.fromJson(r));
  }

  Future<ChessMindApiResult<ApiDailyStats>> submitDailyAttempt({
    String? dayUtc,
    required bool solved,
    required int timeMs,
    int mistakes = 0,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/daily/attempt',
      body: {
        if (dayUtc != null && dayUtc.isNotEmpty) 'day_utc': dayUtc,
        'solved': solved,
        'time_ms': timeMs.clamp(100, 3600000),
        'mistakes': mistakes,
      },
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/daily/attempt'),
      );
    }
    return ChessMindApiResult.ok(ApiDailyStats.fromJson(r));
  }

  Future<ChessMindApiResult<ApiDailyStats>> getDailyStats({String? dayUtc}) async {
    final q = (dayUtc != null && dayUtc.isNotEmpty) ? '?day_utc=${Uri.encodeQueryComponent(dayUtc)}' : '';
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/daily/stats$q',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/daily/stats'),
      );
    }
    return ChessMindApiResult.ok(ApiDailyStats.fromJson(r));
  }

  Future<ChessMindApiResult<ApiSharedGameLink>> shareGame({
    required String title,
    required String white,
    required String black,
    required String result,
    required String pgn,
    double? whiteAccuracy,
    double? blackAccuracy,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/games/share',
      body: {
        'title': title,
        'white': white,
        'black': black,
        'result': const {'1-0', '0-1', '1/2-1/2', '*'}.contains(result) ? result : '*',
        'pgn': pgn,
        'white_accuracy': ?whiteAccuracy,
        'black_accuracy': ?blackAccuracy,
      },
      requireAuth: true,
      timeout: const Duration(seconds: 12),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/games/share'),
      );
    }
    return ChessMindApiResult.ok(ApiSharedGameLink.fromJson(r));
  }

  Future<ChessMindApiResult<ApiSyncResponse>> pullSync() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/sync',
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return _parseSyncResponse(res.data!);
  }

  Future<ChessMindApiResult<ApiSyncResponse>> pushSync({
    required String deviceId,
    required Map<String, dynamic> statePayload,
    String? platform,
  }) async {
    final resolvedPlatform = platform ?? _currentPlatformName();
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/sync',
      body: {
        'schema_version': 1,
        'client_app': 'flutter',
        'device_id': deviceId,
        'platform': resolvedPlatform,
        'client_updated_at': DateTime.now().toUtc().toIso8601String(),
        'state': statePayload,
      },
      requireAuth: true,
      timeout: const Duration(seconds: 10),
      maxRetries: 1,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return _parseSyncResponse(res.data!);
  }

  ChessMindApiResult<ApiSyncResponse> _parseSyncResponse(String rawJson) {
    final r = _decodeObject(rawJson);
    if (r == null || r['state'] is! Map<String, dynamic>) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 500,
          code: 'PARSE_ERROR',
          message: 'Invalid JSON from /v1/sync',
        ),
      );
    }
    final resolutions = <Map<String, dynamic>>[];
    final rawRes = r['conflict_resolutions'];
    if (rawRes is List) {
      for (final item in rawRes) {
        if (item is Map<String, dynamic>) {
          resolutions.add(item);
        }
      }
    }
    return ChessMindApiResult.ok(
      ApiSyncResponse(
        schemaVersion: (r['schema_version'] as num?)?.toInt() ?? 1,
        initialized: r['initialized'] as bool? ?? true,
        serverUpdatedAt: r['server_updated_at'] as String?,
        state: r['state'] as Map<String, dynamic>,
        conflictResolutions: resolutions,
      ),
    );
  }

  Future<ChessMindApiResult<String>> _send({
    required String method,
    required String pathAndQuery,
    Map<String, dynamic>? body,
    required bool requireAuth,
    required Duration timeout,
    required int maxRetries,
    bool bypassOfflineCooldown = false,
  }) async {
    final isExplicitAction = bypassOfflineCooldown ||
        pathAndQuery.startsWith('/v1/health') ||
        pathAndQuery.startsWith('/v1/auth/') ||
        pathAndQuery.startsWith('/v1/sync');
    if (!isExplicitAction && isInOfflineCooldown) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(
          httpStatus: 503,
          code: 'OFFLINE_COOLDOWN',
          message: 'Offline mode active; using local engine.',
          isNetworkError: true,
        ),
      );
    }

    if (requireAuth && !hasApiKey) {
      final ok = await ensureSession();
      if (!ok || !hasApiKey) {
        _tripOfflineCircuit();
        return const ChessMindApiResult.fail(
          ChessMindApiError(
            httpStatus: 503,
            code: 'NETWORK_UNREACHABLE',
            message: 'Offline mode active; will sync when connected.',
            isNetworkError: true,
          ),
        );
      }
    }

    final uri = Uri.parse('$_baseUrl$pathAndQuery');
    var attempt = 0;
    var usedApiKeyForAttempt = '';

    while (true) {
      attempt++;
      try {
        final headers = <String, String>{
          if (!kIsWeb) 'User-Agent': 'ChessMind-Flutter/9.0',
          'Accept': 'application/json',
        };
        final usedApiKey = _apiKey;
        if (requireAuth && usedApiKey.isNotEmpty) {
          headers['Authorization'] = 'Bearer $usedApiKey';
        }
        usedApiKeyForAttempt = usedApiKey;
        if (body != null) {
          headers['Content-Type'] = 'application/json; charset=utf-8';
        }

        final http.Response resp;
        if (method == 'POST') {
          resp = await http
              .post(
                uri,
                headers: headers,
                body: body != null ? jsonEncode(body) : null,
              )
              .timeout(timeout);
        } else if (method == 'DELETE') {
          resp = await http.delete(uri, headers: headers).timeout(timeout);
        } else {
          resp = await http.get(uri, headers: headers).timeout(timeout);
        }
        final text = resp.body;
        final status = resp.statusCode;

        if (status >= 200 && status < 300) {
          lastServerReachable = true;
          _offlineUntil = null;
          return ChessMindApiResult.ok(text);
        }

        final headerRetrySec = int.tryParse(resp.headers['retry-after'] ?? '');
        final parsedErr = _parseErrorEnvelope(
          status,
          text,
          headerRetryAfterMs: headerRetrySec != null ? headerRetrySec * 1000 : null,
        );
        // Only a lost/invalid *session* ends the login. The server also uses
        // 401 INVALID_CREDENTIALS for business errors on authenticated calls
        // (e.g. a wrong current password on change-password), which must not
        // log the user out. And only clear the key this request was sent with:
        // a stale in-flight call with an old guest token must not wipe a token
        // obtained by a login that completed meanwhile.
        final isAuthFailure = (status == 401 || status == 403) &&
            (parsedErr.code == 'AUTH_INVALID' || parsedErr.code == 'AUTH_MISSING');
        if (isAuthFailure &&
            requireAuth &&
            usedApiKeyForAttempt.isNotEmpty &&
            _apiKey == usedApiKeyForAttempt) {
          _apiKey = '';
          onUnauthorized?.call();
        }
        final retryable = status == 429 || status == 503 || status == 504;
        if (retryable && attempt <= maxRetries) {
          final delayMs = (parsedErr.retryAfterMs ?? 500).clamp(150, 2000);
          await Future<void>.delayed(Duration(milliseconds: delayMs));
          continue;
        }
        return ChessMindApiResult.fail(parsedErr);
      } on TimeoutException {
        _tripOfflineCircuit();
        if (attempt <= maxRetries) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
        return const ChessMindApiResult.fail(
          ChessMindApiError(
            httpStatus: 504,
            code: 'ENGINE_TIMEOUT',
            message: 'Request timed out.',
            isNetworkError: true,
          ),
        );
      } on http.ClientException catch (e) {
        _tripOfflineCircuit();
        if (attempt <= maxRetries) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
        return ChessMindApiResult.fail(
          ChessMindApiError(
            httpStatus: 503,
            code: 'NETWORK_UNREACHABLE',
            message: e.message,
            isNetworkError: true,
          ),
        );
      } catch (e) {
        _tripOfflineCircuit();
        return ChessMindApiResult.fail(
          ChessMindApiError(
            httpStatus: 500,
            code: 'CLIENT_ERROR',
            message: e.toString(),
            isNetworkError: true,
          ),
        );
      }
    }
  }

  static ChessMindApiError _parseErrorEnvelope(
    int status,
    String text, {
    int? headerRetryAfterMs,
  }) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic> &&
          decoded['error'] is Map<String, dynamic>) {
        final err = decoded['error'] as Map<String, dynamic>;
        return ChessMindApiError(
          httpStatus: status,
          code: err['code'] as String? ?? 'HTTP_$status',
          message: err['message'] as String? ?? 'HTTP $status',
          retryAfterMs:
              (err['retry_after_ms'] as num?)?.toInt() ?? headerRetryAfterMs,
        );
      }
    } catch (_) {}
    return ChessMindApiError(
      httpStatus: status,
      code: status == 401
          ? 'AUTH_MISSING'
          : (status == 403 ? 'AUTH_INVALID' : 'HTTP_$status'),
      message: 'HTTP $status',
      retryAfterMs: headerRetryAfterMs,
    );
  }

  static Map<String, dynamic>? _decodeObject(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.whereType<String>().toList(growable: false);
  }

  static ApiPuzzleItem _parsePuzzleItem(Map<String, dynamic> it) =>
      ApiPuzzleItem(
        id: it['id'] as String? ?? '',
        fen: it['fen'] as String? ?? '',
        rating: (it['rating'] as num?)?.toInt() ?? 1000,
        movesUci: _stringList(it['moves_uci']),
        themes: _stringList(it['themes']),
        source: it['source'] as String? ?? 'lotus',
      );

  Future<ChessMindApiResult<List<ApiSocialPlayer>>> searchSocialUsers(
    String query,
  ) async {
    final q = Uri.encodeQueryComponent(query.trim());
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/users/search?q=$q',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    final items = (r?['items'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ApiSocialPlayer.fromJson)
        .toList(growable: false);
    return ChessMindApiResult.ok(items);
  }

  Future<ChessMindApiResult<ApiFriendsBundle>> getSocialFriends() async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/friends',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/social/friends'),
      );
    }
    return ChessMindApiResult.ok(ApiFriendsBundle.fromJson(r));
  }

  Future<ChessMindApiResult<String>> sendFriendRequest(String toUserId) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/friends/request',
      body: {'to_user_id': toUserId},
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    return ChessMindApiResult.ok(r?['status'] as String? ?? 'pending');
  }

  Future<ChessMindApiResult<bool>> respondFriendRequest(
    String requesterUserId, {
    required bool accept,
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/friends/respond',
      body: {'requester_user_id': requesterUserId, 'accept': accept},
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  Future<ChessMindApiResult<bool>> removeFriend(String friendUserId) async {
    final res = await _send(
      method: 'DELETE',
      pathAndQuery: '/v1/social/friends/${Uri.encodeComponent(friendUserId)}',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  /// Friends Rivalry: head-to-head + weekly challenge against one friend.
  Future<ChessMindApiResult<ApiRivalry>> getRivalry(String friendUserId) async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/rivalry/${Uri.encodeComponent(friendUserId)}',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/social/rivalry'),
      );
    }
    return ChessMindApiResult.ok(ApiRivalry.fromJson(r));
  }

  Future<ChessMindApiResult<ApiLeaderboardResponse>> getLeaderboard(
    String board, {
    int limit = 50,
  }) async {
    final safeLimit = limit.clamp(1, 100);
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/leaderboard?board=${Uri.encodeQueryComponent(board)}&limit=$safeLimit',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/social/leaderboard'),
      );
    }
    return ChessMindApiResult.ok(ApiLeaderboardResponse.fromJson(r));
  }

  Future<ChessMindApiResult<List<ApiClubSummary>>> listClubs({String? query}) async {
    final q = (query != null && query.trim().isNotEmpty)
        ? '?q=${Uri.encodeQueryComponent(query.trim())}'
        : '';
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/clubs$q',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    final items = (r?['items'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ApiClubSummary.fromJson)
        .toList(growable: false);
    return ChessMindApiResult.ok(items);
  }

  Future<ChessMindApiResult<ApiClubDetail>> createClub({
    required String name,
    String description = '',
    String badgeColor = 'blue',
  }) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/clubs',
      body: {
        'name': name.trim(),
        'description': description.trim(),
        'badge_color': badgeColor,
        'is_public': true,
      },
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/social/clubs'),
      );
    }
    return ChessMindApiResult.ok(ApiClubDetail.fromJson(r));
  }

  Future<ChessMindApiResult<ApiClubDetail>> getClubDetail(String clubId) async {
    final res = await _send(
      method: 'GET',
      pathAndQuery: '/v1/social/clubs/${Uri.encodeComponent(clubId)}',
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from /v1/social/clubs/detail'),
      );
    }
    return ChessMindApiResult.ok(ApiClubDetail.fromJson(r));
  }

  Future<ChessMindApiResult<ApiClubDetail>> joinClub(String clubId) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/clubs/${Uri.encodeComponent(clubId)}/join',
      body: const {},
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from joinClub'),
      );
    }
    return ChessMindApiResult.ok(ApiClubDetail.fromJson(r));
  }

  Future<ChessMindApiResult<bool>> leaveClub(String clubId) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/clubs/${Uri.encodeComponent(clubId)}/leave',
      body: const {},
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    return const ChessMindApiResult.ok(true);
  }

  Future<ChessMindApiResult<ApiClubMessage>> postClubMessage(
    String clubId,
    String body,
  ) async {
    final res = await _send(
      method: 'POST',
      pathAndQuery: '/v1/social/clubs/${Uri.encodeComponent(clubId)}/messages',
      body: {'body': body.trim()},
      requireAuth: true,
      timeout: const Duration(seconds: 8),
      maxRetries: 0,
      bypassOfflineCooldown: true,
    );
    if (!res.success) return ChessMindApiResult.fail(res.error!);
    final r = _decodeObject(res.data!);
    if (r == null) {
      return const ChessMindApiResult.fail(
        ChessMindApiError(httpStatus: 500, code: 'PARSE_ERROR', message: 'Invalid JSON from postClubMessage'),
      );
    }
    return ChessMindApiResult.ok(ApiClubMessage.fromJson(r));
  }

  static String _currentPlatformName() => currentPlatformName;
}

final chessMindApiClientProvider = Provider<ChessMindApiClient>((ref) {
  return ChessMindApiClient();
});
