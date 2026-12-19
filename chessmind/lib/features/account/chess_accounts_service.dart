import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/services/daily_reminder_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/secure_secrets_store.dart';
import '../review/background_game_pre_analyzer.dart';
import '../review/online_import_service.dart';
import '../train/mistake_flashcards_service.dart';
import 'auto_blunder_service.dart';
import 'player_calibration_service.dart';

/// Native deep-link bridge capturing `chessmind://auth/lichess?code=...`
/// callbacks from Android `MainActivity` / iOS `AppDelegate` so Lichess OAuth completes automatically.
class OAuthDeepLinkBridge {
  OAuthDeepLinkBridge._() {
    if (!kIsWeb) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onCallback' && call.arguments is String) {
          final uri = (call.arguments as String).trim();
          if (uri.isNotEmpty) {
            if (isIosPlatform) {
              closeInAppWebView().ignore();
            }
            _controller.add(uri);
          }
        }
      });
    }
  }

  static final OAuthDeepLinkBridge instance = OAuthDeepLinkBridge._();
  static const MethodChannel _channel =
      MethodChannel('com.chessmind.chessmind/oauth');
  final StreamController<String> _controller =
      StreamController<String>.broadcast();

  Stream<String> get callbacks => _controller.stream;

  Future<String?> consumePendingCallback() async {
    if (kIsWeb) return null;
    try {
      final uri = await _channel.invokeMethod<String>('consumePendingCallback');
      if (uri != null && uri.trim().isNotEmpty) {
        if (isIosPlatform) {
          closeInAppWebView().ignore();
        }
        return uri.trim();
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}

class LichessPkceSession {
  const LichessPkceSession({
    required this.codeVerifier,
    required this.codeChallenge,
    required this.state,
    required this.redirectUri,
    required this.authorizeUri,
    this.createdAtMs = 0,
  });

  final String codeVerifier;
  final String codeChallenge;
  final String state;
  final String redirectUri;
  final Uri authorizeUri;
  final int createdAtMs;

  bool get isExpired {
    if (createdAtMs <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch - createdAtMs >
        const Duration(minutes: 15).inMilliseconds;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'code_verifier': codeVerifier,
        'code_challenge': codeChallenge,
        'state': state,
        'redirect_uri': redirectUri,
        'authorize_uri': authorizeUri.toString(),
        'created_at_ms': createdAtMs,
      };

  static LichessPkceSession? fromJson(Map<String, dynamic> json) {
    final verifier = (json['code_verifier'] as String? ?? '').trim();
    final challenge = (json['code_challenge'] as String? ?? '').trim();
    final state = (json['state'] as String? ?? '').trim();
    final redirect = (json['redirect_uri'] as String? ?? '').trim();
    final authUri = Uri.tryParse((json['authorize_uri'] as String? ?? '').trim());
    if (verifier.isEmpty ||
        challenge.isEmpty ||
        state.isEmpty ||
        redirect.isEmpty ||
        authUri == null) {
      return null;
    }
    return LichessPkceSession(
      codeVerifier: verifier,
      codeChallenge: challenge,
      state: state,
      redirectUri: redirect,
      authorizeUri: authUri,
      createdAtMs: (json['created_at_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class VerifiedChessProfile {
  const VerifiedChessProfile({
    required this.platform,
    required this.username,
    this.title,
    this.avatarUrl,
    this.rapidRating,
    this.blitzRating,
    this.bulletRating,
    this.gamesCount,
  });

  final String platform; // 'lichess' | 'chesscom'
  final String username;
  final String? title;
  final String? avatarUrl;
  final int? rapidRating;
  final int? blitzRating;
  final int? bulletRating;
  final int? gamesCount;

  int? get bestRating {
    final vals = [rapidRating, blitzRating, bulletRating].whereType<int>().toList();
    if (vals.isEmpty) return null;
    vals.sort((a, b) => b.compareTo(a));
    return vals.first;
  }
}

class AccountSyncState {
  const AccountSyncState({
    this.isSyncing = false,
    this.lastSyncedCount = 0,
    this.newlyAddedCount = 0,
    this.accumulatedNewGamesCount = 0,
    this.lastSyncedPlatform,
    this.lastSyncedAt,
    this.latestDigest,
    this.errorMessage,
  });

  final bool isSyncing;
  final int lastSyncedCount;
  final int newlyAddedCount;
  final int accumulatedNewGamesCount;
  final String? lastSyncedPlatform;
  final DateTime? lastSyncedAt;
  final CoachStudyDigest? latestDigest;
  final String? errorMessage;

  AccountSyncState copyWith({
    bool? isSyncing,
    int? lastSyncedCount,
    int? newlyAddedCount,
    int? accumulatedNewGamesCount,
    String? lastSyncedPlatform,
    DateTime? lastSyncedAt,
    CoachStudyDigest? latestDigest,
    String? errorMessage,
    bool clearError = false,
  }) => AccountSyncState(
    isSyncing: isSyncing ?? this.isSyncing,
    lastSyncedCount: lastSyncedCount ?? this.lastSyncedCount,
    newlyAddedCount: newlyAddedCount ?? this.newlyAddedCount,
    accumulatedNewGamesCount:
        accumulatedNewGamesCount ?? this.accumulatedNewGamesCount,
    lastSyncedPlatform: lastSyncedPlatform ?? this.lastSyncedPlatform,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    latestDigest: latestDigest ?? this.latestDigest,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

/// Real Lichess OAuth 2.0 PKCE + Chess.com Live API + Smart Sync:
/// - First-time sync fetches the player's last 50 games for complete calibration & analytics.
/// - Every subsequent app launch/resume automatically fetches the last 10 games.
/// - Accumulates new games (1, 2, or 3+ even across long time intervals) and once 3+
///   new games complete, analyzes blunders/missed tactics and triggers an actionable
///   study notification + Home Study Digest.
class ChessAccountsService {
  static const String lichessClientId = 'chessmind.digitbox.tech';
  static const String mobileRedirectUri = 'chessmind://auth/lichess';
  static const Duration _timeout = Duration(seconds: 12);
  static const String _ua = 'ChessMind/9.0 (+https://chess.digitbox.tech)';

  static final Uri chessComLoginUri = Uri.parse(
    'https://www.chess.com/login_and_go?returnUrl=https%3A%2F%2Fwww.chess.com%2Fhome',
  );

  /// Generates an RFC 7636 PKCE SHA-256 session for Lichess OAuth 2.0.
  static LichessPkceSession createLichessPkceSession({String? redirectUri}) {
    final rng = math.Random.secure();
    final verifierBytes = List<int>.generate(48, (_) => rng.nextInt(256));
    final verifier = base64UrlEncode(verifierBytes).replaceAll('=', '');
    final challengeBytes = sha256.convert(ascii.encode(verifier)).bytes;
    final challenge = base64UrlEncode(challengeBytes).replaceAll('=', '');

    final stateBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final state = base64UrlEncode(stateBytes).replaceAll('=', '');

    final effectiveRedirect = redirectUri ??
        (kIsWeb ? '${Uri.base.origin}/auth/lichess' : mobileRedirectUri);

    final authorizeUri = Uri.https('lichess.org', '/oauth', {
      'response_type': 'code',
      'client_id': lichessClientId,
      'redirect_uri': effectiveRedirect,
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'scope': 'preference:read',
      'state': state,
    });

    return LichessPkceSession(
      codeVerifier: verifier,
      codeChallenge: challenge,
      state: state,
      redirectUri: effectiveRedirect,
      authorizeUri: authorizeUri,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static void persistPkceSession(
    SecureSecretsStore store,
    LichessPkceSession session,
  ) {
    store.set(
      SecureSecretsStore.kLichessPkceSession,
      jsonEncode(session.toJson()),
    );
  }

  static LichessPkceSession? loadPkceSession(SecureSecretsStore store) {
    final raw = store.get(SecureSecretsStore.kLichessPkceSession);
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final session = LichessPkceSession.fromJson(decoded);
      if (session == null || session.isExpired) {
        store.remove(SecureSecretsStore.kLichessPkceSession);
        return null;
      }
      return session;
    } catch (_) {
      store.remove(SecureSecretsStore.kLichessPkceSession);
      return null;
    }
  }

  static void clearPkceSession(SecureSecretsStore store) {
    store.remove(SecureSecretsStore.kLichessPkceSession);
  }

  /// Launches the Lichess OAuth 2.0 consent page in an in-app browser / Custom Tab.
  Future<bool> launchLichessOAuth(LichessPkceSession session) async {
    return launchUrl(
      session.authorizeUri,
      mode: kIsWeb
          ? LaunchMode.externalApplication
          : LaunchMode.inAppBrowserView,
    );
  }

  /// Launches Chess.com sign-in in an in-app browser / Custom Tab.
  Future<bool> launchChessComLogin() async {
    return launchUrl(
      chessComLoginUri,
      mode: kIsWeb
          ? LaunchMode.externalApplication
          : LaunchMode.inAppBrowserView,
    );
  }

  static ({String code, String? state})? extractAuthParamsFromInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('chessmind://') || trimmed.startsWith('http')) {
      final uri = Uri.tryParse(trimmed);
      final code = uri?.queryParameters['code']?.trim();
      final state = uri?.queryParameters['state']?.trim();
      if (code != null && code.isNotEmpty) {
        return (code: code, state: state);
      }
    }
    return (code: trimmed, state: null);
  }

  /// Extracts an OAuth `code` from either a raw code string or a full redirect callback URL.
  static String? extractCodeFromInput(String raw) =>
      extractAuthParamsFromInput(raw)?.code;

  /// Exchanges a Lichess OAuth 2.0 PKCE authorization code for an access token,
  /// then fetches `/api/account` to retrieve the official username & ratings.
  Future<({String token, VerifiedChessProfile profile})?> exchangeLichessCode({
    required LichessPkceSession session,
    required String codeOrUrl,
  }) async {
    if (session.isExpired) return null;
    final trimmed = codeOrUrl.trim();
    final isCallbackUri =
        trimmed.startsWith('chessmind://') || trimmed.startsWith('http');
    final parsed = extractAuthParamsFromInput(trimmed);
    if (parsed == null || parsed.code.isEmpty) return null;
    if (isCallbackUri &&
        (parsed.state == null || parsed.state != session.state)) {
      return null;
    }
    if (parsed.state != null &&
        parsed.state!.isNotEmpty &&
        parsed.state != session.state) {
      return null;
    }
    final code = parsed.code;

    final tokenResp = await http
        .post(
          Uri.https('lichess.org', '/api/token'),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            'Accept': 'application/json',
            if (!kIsWeb) 'User-Agent': _ua,
          },
          body: {
            'grant_type': 'authorization_code',
            'code': code,
            'code_verifier': session.codeVerifier,
            'redirect_uri': session.redirectUri,
            'client_id': lichessClientId,
          },
        )
        .timeout(_timeout);

    if (tokenResp.statusCode < 200 || tokenResp.statusCode >= 300) {
      return null;
    }
    final tokenJson = jsonDecode(tokenResp.body);
    if (tokenJson is! Map<String, dynamic>) return null;
    final token = (tokenJson['access_token'] as String? ?? '').trim();
    if (token.isEmpty) return null;

    final profile = await fetchLichessAccountByToken(token);
    if (profile == null) return null;
    return (token: token, profile: profile);
  }

  /// Best-effort revocation of a Lichess OAuth token on disconnect.
  Future<void> revokeLichessToken(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) return;
    try {
      await http.delete(
        Uri.https('lichess.org', '/api/token'),
        headers: {
          'Authorization': 'Bearer $clean',
          if (!kIsWeb) 'User-Agent': _ua,
        },
      ).timeout(_timeout);
    } catch (_) {}
  }

  /// Fetches the authenticated Lichess user via OAuth Bearer token (`GET /api/account`).
  Future<VerifiedChessProfile?> fetchLichessAccountByToken(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) return null;
    final resp = await http
        .get(
          Uri.https('lichess.org', '/api/account'),
          headers: {
            'Authorization': 'Bearer $clean',
            'Accept': 'application/json',
            if (!kIsWeb) 'User-Agent': _ua,
          },
        )
        .timeout(_timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
    return parseLichessUserJson(resp.body);
  }

  /// Verifies a Lichess username live (`GET /api/user/<username>`).
  Future<VerifiedChessProfile?> verifyLichessProfile(String username) async {
    final clean = username.trim();
    if (clean.isEmpty) return null;
    final resp = await http
        .get(
          Uri.https('lichess.org', '/api/user/${Uri.encodeComponent(clean)}'),
          headers: kIsWeb
              ? const {'Accept': 'application/json'}
              : const {'Accept': 'application/json', 'User-Agent': _ua},
        )
        .timeout(_timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
    return parseLichessUserJson(resp.body);
  }

  /// Verifies a Chess.com username live (`GET /pub/player/<user>` + `/stats`).
  Future<VerifiedChessProfile?> verifyChessComProfile(String username) async {
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) return null;

    final webSafeHeaders = kIsWeb
        ? null
        : const {'Accept': 'application/json', 'User-Agent': _ua};

    final playerResp = await http
        .get(
          Uri.https('api.chess.com', '/pub/player/${Uri.encodeComponent(clean)}'),
          headers: webSafeHeaders,
        )
        .timeout(_timeout);
    if (playerResp.statusCode < 200 || playerResp.statusCode >= 300) {
      return null;
    }
    final playerJson = jsonDecode(playerResp.body);
    if (playerJson is! Map<String, dynamic>) return null;

    int? rapid;
    int? blitz;
    int? bullet;
    try {
      final statsResp = await http
          .get(
            Uri.https(
              'api.chess.com',
              '/pub/player/${Uri.encodeComponent(clean)}/stats',
            ),
            headers: webSafeHeaders,
          )
          .timeout(_timeout);
      if (statsResp.statusCode >= 200 && statsResp.statusCode < 300) {
        final statsJson = jsonDecode(statsResp.body);
        if (statsJson is Map<String, dynamic>) {
          rapid = ((statsJson['chess_rapid'] as Map?)?['last'] as Map?)?['rating']
              as int?;
          blitz = ((statsJson['chess_blitz'] as Map?)?['last'] as Map?)?['rating']
              as int?;
          bullet =
              ((statsJson['chess_bullet'] as Map?)?['last'] as Map?)?['rating']
                  as int?;
        }
      }
    } catch (_) {}

    return VerifiedChessProfile(
      platform: 'chesscom',
      username: (playerJson['username'] as String? ?? clean).trim(),
      title: (playerJson['title'] as String?)?.trim(),
      avatarUrl: (playerJson['avatar'] as String?)?.trim(),
      rapidRating: rapid,
      blitzRating: blitz,
      bulletRating: bullet,
    );
  }

  /// Parses a Lichess user/account JSON payload, ignoring provisional ratings
  /// (`prov == true` or fewer than 5 games) so new accounts do not get placed at
  /// Lichess's default 1500 rating.
  static VerifiedChessProfile? parseLichessUserJson(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final username = (decoded['username'] as String? ?? '').trim();
    if (username.isEmpty) return null;
    final perfs = decoded['perfs'] as Map<String, dynamic>? ?? const {};
    int? ratingOf(String k) {
      final m = perfs[k] as Map?;
      if (m == null) return null;
      final prov = m['prov'] == true;
      final games = (m['games'] as num?)?.toInt() ?? 0;
      if (prov || games < 5) return null;
      return (m['rating'] as num?)?.toInt();
    }
    final countMap = decoded['count'] as Map<String, dynamic>?;

    return VerifiedChessProfile(
      platform: 'lichess',
      username: username,
      title: (decoded['title'] as String?)?.trim(),
      rapidRating: ratingOf('rapid'),
      blitzRating: ratingOf('blitz'),
      bulletRating: ratingOf('bullet'),
      gamesCount: (countMap?['all'] as num?)?.toInt(),
    );
  }
}

class AccountSyncNotifier extends Notifier<AccountSyncState> {
  static const String _kPendingDigestIds = 'coach_pending_game_ids';
  static const String _kNotifiedIdsCsv = 'coach_notified_game_ids_csv';
  static const String _kLatestDigestJson = 'coach_latest_digest_json';

  static const int initialSyncGameLimit = 50;
  static const int incrementalSyncGameLimit = 10;
  static const int digestGameThreshold = 3;

  DateTime? _lastAttemptAt;
  bool _deepScanRunning = false;
  bool _disposed = false;

  Future<void> _persistNotifiedIds(
    SharedPreferences prefs,
    Iterable<String> ids,
  ) async {
    final list = ids.toList();
    final trimmed = list.length > 250 ? list.sublist(list.length - 250) : list;
    await prefs.setString(_kNotifiedIdsCsv, trimmed.join(','));
  }

  /// Silently runs a background Stockfish 19 deep blunder scan on the player's
  /// latest 3 games whenever Auto-Pilot Guided Coach mode is enabled (zero taps!).
  void _scheduleAutoDeepStockfishScan({
    required List<SavedGame> games,
    required Set<String> usernames,
  }) {
    if (_deepScanRunning || games.isEmpty) return;
    if (kIsWeb || isFlutterTestEnv || (!isAndroidPlatform && !isIosPlatform)) {
      return;
    }
    if (!ref.read(settingsProvider).autoCoachEnabled) return;
    _deepScanRunning = true;
    Future<void>(() async {
      try {
        final engine = ref.read(chessEngineProvider);
        final deepCards = await AutoBlunderExtractor.extractDeepWithStockfish(
          games,
          usernames: usernames,
          engine: engine,
          maxGames: 3,
          maxCards: 6,
        );
        if (_disposed) return;
        if (deepCards.isNotEmpty) {
          ref.read(userStatsProvider.notifier).upsertMistakeCardsBatch(
                deepCards,
              );
          final updatedDigest = AutoBlunderExtractor.buildStudyDigest(
            analyzedGames: games.take(math.min(games.length, 10)).toList(),
            extractedCards: deepCards,
            usernames: usernames,
          );
          await ref.read(sharedPreferencesProvider).setString(
                _kLatestDigestJson,
                jsonEncode(updatedDigest.toJson()),
              );
          if (!_disposed) {
            state = state.copyWith(latestDigest: updatedDigest);
          }
        }
      } catch (_) {
        // Silent best-effort background enrichment
      } finally {
        _deepScanRunning = false;
      }
    });
  }

  @override
  AccountSyncState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final prefs = ref.watch(sharedPreferencesProvider);
    final pendingIds = prefs.getStringList(_kPendingDigestIds) ?? const <String>[];
    final savedDigest = CoachStudyDigest.fromJsonString(
      prefs.getString(_kLatestDigestJson),
    );
    return AccountSyncState(
      accumulatedNewGamesCount: pendingIds.length,
      latestDigest: savedDigest,
    );
  }

  /// Automatically syncs connected Lichess / Chess.com accounts on app launch
  /// or resume:
  /// - First-time sync for an account pulls the last 50 games.
  /// - Subsequent launches/resumes pull the latest 10 games automatically.
  Future<int> syncIfStale({
    Duration minInterval = const Duration(minutes: 5),
    int? maxGames,
  }) async {
    final settings = ref.read(settingsProvider);
    final hasAny = settings.lichessUsername.trim().isNotEmpty ||
        settings.chessComUsername.trim().isNotEmpty;
    if (!hasAny || state.isSyncing) return 0;

    final now = DateTime.now();
    if (_lastAttemptAt != null &&
        now.difference(_lastAttemptAt!) < minInterval) {
      return 0;
    }
    _lastAttemptAt = now;
    return syncNow(maxGames: maxGames);
  }

  /// Smart sync:
  /// - If [maxGames] is omitted, fetches `50` games on the very first sync for a
  ///   platform, and `10` games on every subsequent incremental sync!
  /// - Tracks newly played games (`1`, `2`, `3+`) persistently across sessions;
  ///   once `>= 3` new games have accumulated, analyzes blunders/tactics, saves
  ///   a [CoachStudyDigest], and fires a local study notification!
  Future<int> syncNow({int? maxGames}) async {
    if (state.isSyncing) return 0;
    final settings = ref.read(settingsProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    final hasLichess = settings.lichessUsername.trim().isNotEmpty;
    final hasChessCom = settings.chessComUsername.trim().isNotEmpty;
    if (!hasLichess && !hasChessCom) return 0;
    _lastAttemptAt = DateTime.now();

    // Ensure periodic Android background game watcher is armed when accounts are linked
    ref
        .read(dailyReminderServiceProvider)
        .configureBackgroundGameWatcher(enabled: true)
        .ignore();

    final existingSaved = ref.read(userStatsProvider).savedGames;
    final existingIds = existingSaved.map((g) => g.id).toSet();
    final hasPriorLichess = existingSaved.any((g) => g.mode == 'lichess');
    final hasPriorChessCom = existingSaved.any(
      (g) => g.mode == 'chesscom' || g.mode == 'chess.com',
    );

    final lichessLimit = maxGames ??
        (hasPriorLichess ? incrementalSyncGameLimit : initialSyncGameLimit);
    final chessComLimit = maxGames ??
        (hasPriorChessCom ? incrementalSyncGameLimit : initialSyncGameLimit);
    final isInitialBaselineSync =
        (hasLichess && !hasPriorLichess) || (hasChessCom && !hasPriorChessCom);

    state = state.copyWith(isSyncing: true, clearError: true);
    final importSvc = ref.read(onlineImportServiceProvider);
    final statsCtrl = ref.read(userStatsProvider.notifier);

    var syncedTotal = 0;
    String? lastPlatform;
    String? errMsg;

    final importedBatch = <SavedGame>[];
    try {
      if (hasLichess) {
        try {
          final games = await importSvc.fetchLichessGames(
            settings.lichessUsername,
            maxGames: lichessLimit,
            oauthToken: settings.lichessApiToken.isNotEmpty
                ? settings.lichessApiToken
                : null,
          );
          importedBatch.addAll(games.map((g) => g.toSavedGame()));
          syncedTotal += games.length;
          lastPlatform = 'lichess';
        } catch (e) {
          errMsg = e.toString();
        }
      }

      if (hasChessCom) {
        try {
          final games = await importSvc.fetchChessComGames(
            settings.chessComUsername,
            maxGames: chessComLimit,
          );
          importedBatch.addAll(games.map((g) => g.toSavedGame()));
          syncedTotal += games.length;
          lastPlatform = lastPlatform == null ? 'chesscom' : 'both';
        } catch (e) {
          errMsg ??= e.toString();
        }
      }

      if (_disposed) return 0;

      var newlyAdded = 0;
      var pendingIds = List<String>.from(
        prefs.getStringList(_kPendingDigestIds) ?? const <String>[],
      );
      CoachStudyDigest? updatedDigest = state.latestDigest;

      if (importedBatch.isNotEmpty) {
        final newGames = importedBatch
            .where((g) => !existingIds.contains(g.id))
            .toList(growable: false);
        newlyAdded = newGames.length;
        statsCtrl.saveImportedGamesBatch(importedBatch);

        // Keep calibrated Elo fresh from the player's latest rated games.
        final curStats = ref.read(userStatsProvider);
        final userHandles = {
          settings.lichessUsername,
          settings.chessComUsername,
        };
        final summary = PlayerCalibrationService.analyzeSavedGames(
          curStats.savedGames,
          usernames: userHandles,
        );
        if (summary?.estimatedElo != null &&
            summary!.estimatedElo != curStats.placementEstimatedElo) {
          statsCtrl.saveOnlineCalibrationElo(summary.estimatedElo!);
        }

        // Record all known game IDs into coach_notified_game_ids_csv on initial baseline
        final notifiedSet = (prefs.getString(_kNotifiedIdsCsv) ?? '')
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet();

        if (isInitialBaselineSync) {
          notifiedSet.addAll(importedBatch.map((g) => g.id));
          await _persistNotifiedIds(prefs, notifiedSet);
        } else if (newGames.isNotEmpty) {
          for (final g in newGames) {
            if (!pendingIds.contains(g.id)) {
              pendingIds.add(g.id);
            }
          }
        }

        // Extract real missed tactics & blunders from new games (or initial batch)
        final scanTarget = newGames.isNotEmpty ? newGames : importedBatch;
        var extractedCards = const <PersonalMistakeCard>[];
        try {
          final engine = ref.read(chessEngineProvider);
          if (engine.isNativeStockfish) {
            _scheduleAutoDeepStockfishScan(
              games: scanTarget,
              usernames: userHandles,
            );
          } else {
            final cards = await AutoBlunderExtractor.extractAsync(
              scanTarget,
              usernames: userHandles,
              maxCards: 6,
              maxGamesToScan: math.min(scanTarget.length, 10),
            );
            if (_disposed) return 0;
            extractedCards = cards;
            statsCtrl.upsertMistakeCardsBatch(cards);
          }

          if (isInitialBaselineSync) {
            updatedDigest = AutoBlunderExtractor.buildStudyDigest(
              analyzedGames: importedBatch,
              extractedCards: extractedCards,
              usernames: userHandles,
            );
            await prefs.setString(
              _kLatestDigestJson,
              jsonEncode(updatedDigest.toJson()),
            );
            _scheduleAutoDeepStockfishScan(
              games: importedBatch,
              usernames: userHandles,
            );
          }
        } catch (_) {}

        if (_disposed) return 0;

        // When >= 3 new games have accumulated (whether played back-to-back or over days),
        // run full batch diagnosis across those accumulated games & fire local notification!
        if (!isInitialBaselineSync && pendingIds.length >= digestGameThreshold) {
          final pendingSet = pendingIds.toSet();
          final accumulatedGames = ref
              .read(userStatsProvider)
              .savedGames
              .where((g) => pendingSet.contains(g.id))
              .toList(growable: false);
          final targetForDigest =
              accumulatedGames.isNotEmpty ? accumulatedGames : newGames;
          final engine = ref.read(chessEngineProvider);
          final cardsForDigest = engine.isNativeStockfish
              ? await AutoBlunderExtractor.extractDeepWithStockfish(
                  targetForDigest,
                  usernames: userHandles,
                  engine: engine,
                  maxGames: math.min(targetForDigest.length, 3),
                  maxCards: 8,
                )
              : await AutoBlunderExtractor.extractAsync(
                  targetForDigest,
                  usernames: userHandles,
                  maxCards: 8,
                  maxGamesToScan: targetForDigest.length,
                );
          if (_disposed) return 0;
          statsCtrl.upsertMistakeCardsBatch(cardsForDigest);
          updatedDigest = AutoBlunderExtractor.buildStudyDigest(
            analyzedGames: targetForDigest,
            extractedCards: cardsForDigest,
            usernames: userHandles,
          );
          await prefs.setString(
            _kLatestDigestJson,
            jsonEncode(updatedDigest.toJson()),
          );

          notifiedSet.addAll(pendingIds);
          await _persistNotifiedIds(prefs, notifiedSet);
          pendingIds = <String>[];

          final isAr = settings.isArabic;
          ref
              .read(dailyReminderServiceProvider)
              .sendCoachAnalysisNotification(
                title: updatedDigest.notificationTitle(isAr),
                body: updatedDigest.notificationBody(isAr),
                route: '/coach-report',
              )
              .ignore();
          if (!engine.isNativeStockfish) {
            _scheduleAutoDeepStockfishScan(
              games: targetForDigest,
              usernames: userHandles,
            );
          }
        } else if (extractedCards.isEmpty && updatedDigest == null) {
          updatedDigest = AutoBlunderExtractor.buildStudyDigest(
            analyzedGames: importedBatch,
            extractedCards: const [],
            usernames: userHandles,
          );
        }

        await prefs.setStringList(_kPendingDigestIds, pendingIds);
        if (!isFlutterTestEnv && !kIsWeb) {
          ref
              .read(backgroundGamePreAnalyzerProvider)
              .preAnalyzeGames(
                importedBatch,
                maxGames: 3,
                usernames: userHandles,
              )
              .ignore();
        }
      }

      if (_disposed) return syncedTotal;
      state = state.copyWith(
        isSyncing: false,
        lastSyncedCount: syncedTotal,
        newlyAddedCount: newlyAdded,
        accumulatedNewGamesCount: pendingIds.length,
        lastSyncedPlatform: lastPlatform,
        lastSyncedAt: DateTime.now(),
        latestDigest: updatedDigest,
        errorMessage: syncedTotal == 0 ? errMsg : null,
        clearError: syncedTotal > 0,
      );
      return syncedTotal;
    } finally {
      if (!_disposed && state.isSyncing) {
        state = state.copyWith(isSyncing: false);
      }
    }
  }
}

final chessAccountsServiceProvider = Provider<ChessAccountsService>(
  (ref) => ChessAccountsService(),
);

final accountSyncProvider =
    NotifierProvider<AccountSyncNotifier, AccountSyncState>(
      AccountSyncNotifier.new,
    );
