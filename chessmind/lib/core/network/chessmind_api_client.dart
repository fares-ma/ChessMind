import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

class ApiGameAnalysisResponse {
  const ApiGameAnalysisResponse({
    required this.whiteName,
    required this.blackName,
    required this.result,
    required this.initialFen,
    required this.plies,
    required this.accuracyWhite,
    required this.accuracyBlack,
    required this.elapsedMs,
  });

  final String whiteName;
  final String blackName;
  final String result;
  final String initialFen;
  final List<ApiAnalyzedPly> plies;
  final double accuracyWhite;
  final double accuracyBlack;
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
    this.serverUpdatedAt,
    this.mergedState,
  });

  final String userId;
  final String accountType; // 'guest' | 'registered' | 'legacy_key'
  final String? email;
  final String? displayName;
  final String sessionToken;
  final String? recoveryCode;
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
  bool lastServerReachable = false;
  DateTime? _offlineUntil;
  Future<bool>? _guestProvisionFuture;
  void Function(ApiAuthResponse auth)? onSessionAutoProvisioned;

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
  }) {
    _baseUrl = _sanitizeUrl(baseUrl);
    _apiKey = apiKey.trim();
    if (deviceId != null && deviceId.trim().isNotEmpty) {
      _deviceId = deviceId.trim();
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
        'locale': isArabic ? 'ar' : 'en',
      },
      requireAuth: true,
      timeout: const Duration(seconds: 18),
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
        model: r['model'] as String? ?? 'gpt-oss-20b',
        cached: r['cached'] as bool? ?? false,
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
    final res = await provisionGuest(deviceId: _deviceId);
    if (res.success && res.data != null) {
      _apiKey = res.data!.sessionToken;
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
        plies: plies,
        accuracyWhite: (r['accuracy_white'] as num?)?.toDouble() ?? 0.0,
        accuracyBlack: (r['accuracy_black'] as num?)?.toDouble() ?? 0.0,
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

    while (true) {
      attempt++;
      final client = HttpClient()..connectionTimeout = timeout;
      try {
        final HttpClientRequest req;
        if (method == 'POST') {
          req = await client.postUrl(uri).timeout(timeout);
        } else {
          req = await client.getUrl(uri).timeout(timeout);
        }
        req.headers.set(HttpHeaders.userAgentHeader, 'ChessMind-Flutter/7.1');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (requireAuth && _apiKey.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_apiKey');
          req.headers.set(authHeaderName, _apiKey);
        }
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }

        final resp = await req.close().timeout(timeout);
        final text = await utf8.decoder.bind(resp).join().timeout(timeout);
        final status = resp.statusCode;

        if (status >= 200 && status < 300) {
          lastServerReachable = true;
          _offlineUntil = null;
          return ChessMindApiResult.ok(text);
        }

        final parsedErr = _parseErrorEnvelope(status, text);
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
      } on SocketException catch (e) {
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
      } finally {
        client.close(force: true);
      }
    }
  }

  static ChessMindApiError _parseErrorEnvelope(int status, String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic> &&
          decoded['error'] is Map<String, dynamic>) {
        final err = decoded['error'] as Map<String, dynamic>;
        return ChessMindApiError(
          httpStatus: status,
          code: err['code'] as String? ?? 'HTTP_$status',
          message: err['message'] as String? ?? 'HTTP $status',
          retryAfterMs: (err['retry_after_ms'] as num?)?.toInt(),
        );
      }
    } catch (_) {}
    return ChessMindApiError(
      httpStatus: status,
      code: status == 401
          ? 'AUTH_MISSING'
          : (status == 403 ? 'AUTH_INVALID' : 'HTTP_$status'),
      message: 'HTTP $status',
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

  static String _currentPlatformName() {
    if (kIsWeb) return 'linux';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    return 'linux';
  }
}

final chessMindApiClientProvider = Provider<ChessMindApiClient>((ref) {
  return ChessMindApiClient();
});
