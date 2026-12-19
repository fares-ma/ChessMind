import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/storage/app_storage.dart';

class OnlineImportedGame {
  const OnlineImportedGame({
    required this.id,
    required this.source,
    required this.white,
    required this.black,
    required this.whiteRating,
    required this.blackRating,
    required this.result,
    required this.timeClass,
    required this.openingName,
    required this.playedAtIso,
    required this.pgn,
    required this.moveCount,
  });

  final String id;
  final String source;
  final String white;
  final String black;
  final int? whiteRating;
  final int? blackRating;
  final String result;
  final String timeClass;
  final String? openingName;
  final String playedAtIso;
  final String pgn;
  final int moveCount;

  SavedGame toSavedGame() => SavedGame(
        id: '${source}_$id',
        title: '$white vs $black',
        white: white,
        black: black,
        result: result,
        pgn: pgn,
        playedAtIso: playedAtIso,
        mode: source,
        moveCount: moveCount,
      );
}

class OnlineImportService {
  static const Duration _timeout = Duration(seconds: 30);
  static const Duration _archiveTimeout = Duration(seconds: 90);
  static const String _userAgent = 'ChessMind/2.0';

  static List<OnlineImportedGame> parseLichessNdjson(String ndjson) {
    final games = <OnlineImportedGame>[];
    final lines = const LineSplitter().convert(ndjson);

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is! Map<String, dynamic>) continue;

        final variant = (decoded['variant'] as String? ?? 'standard').toLowerCase();
        if (variant != 'standard') continue;

        final pgn = (decoded['pgn'] as String? ?? '').trim();
        if (pgn.isEmpty) continue;

        final id = (decoded['id'] as String? ?? '').trim();
        final players = decoded['players'] as Map<String, dynamic>? ?? const {};
        final whiteMap = players['white'] as Map<String, dynamic>? ?? const {};
        final blackMap = players['black'] as Map<String, dynamic>? ?? const {};

        final whiteName = _extractLichessPlayerName(whiteMap, 'White');
        final blackName = _extractLichessPlayerName(blackMap, 'Black');
        final whiteRating = (whiteMap['rating'] as num?)?.toInt();
        final blackRating = (blackMap['rating'] as num?)?.toInt();

        final winner = decoded['winner'] as String?;
        final status = decoded['status'] as String?;
        final result = _resolveLichessResult(winner, status, pgn);

        final speed = (decoded['speed'] as String? ?? 'rapid').trim();
        final openingMap = decoded['opening'] as Map<String, dynamic>?;
        final openingName = (openingMap?['name'] as String?)?.trim() ??
            _extractPgnHeader(pgn, 'Opening');

        final createdAtMs = (decoded['createdAt'] as num?)?.toInt();
        final playedAtIso = createdAtMs != null
            ? DateTime.fromMillisecondsSinceEpoch(createdAtMs, isUtc: true)
                .toIso8601String()
            : DateTime.now().toUtc().toIso8601String();

        final movesRaw = (decoded['moves'] as String? ?? '').trim();
        final moveCount = movesRaw.isNotEmpty
            ? (movesRaw.split(RegExp(r'\s+')).length + 1) ~/ 2
            : _estimateMoveCountFromPgn(pgn);

        games.add(
          OnlineImportedGame(
            id: id.isNotEmpty ? id : 'lichess_${games.length + 1}',
            source: 'lichess',
            white: whiteName,
            black: blackName,
            whiteRating: whiteRating,
            blackRating: blackRating,
            result: result,
            timeClass: speed.isNotEmpty ? speed : 'rapid',
            openingName: (openingName != null && openingName.isNotEmpty)
                ? openingName
                : null,
            playedAtIso: playedAtIso,
            pgn: pgn,
            moveCount: moveCount,
          ),
        );
      } catch (_) {
        // Skip malformed NDJSON lines gracefully.
      }
    }

    return games;
  }

  static List<OnlineImportedGame> parseChessComArchiveJson(
    String jsonBody, {
    int maxGames = 20,
  }) {
    if (maxGames <= 0) return const [];
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, dynamic>) return const [];

    final rawList = decoded['games'] as List<dynamic>? ?? const [];
    final games = <OnlineImportedGame>[];

    // Chess.com monthly archives are ordered oldest -> newest; iterate newest first.
    for (var i = rawList.length - 1; i >= 0 && games.length < maxGames; i--) {
      final item = rawList[i];
      if (item is! Map<String, dynamic>) continue;

      final rules = (item['rules'] as String? ?? 'chess').toLowerCase();
      if (rules != 'chess') continue;

      final pgn = (item['pgn'] as String? ?? '').trim();
      if (pgn.isEmpty) continue;

      final url = (item['url'] as String? ?? '').trim();
      final id = _extractChessComId(url, fallbackIndex: i);

      final whiteMap = item['white'] as Map<String, dynamic>? ?? const {};
      final blackMap = item['black'] as Map<String, dynamic>? ?? const {};

      final whiteName = (whiteMap['username'] as String? ?? 'White').trim();
      final blackName = (blackMap['username'] as String? ?? 'Black').trim();
      final whiteRating = (whiteMap['rating'] as num?)?.toInt();
      final blackRating = (blackMap['rating'] as num?)?.toInt();

      final result = _resolveChessComResult(
        whiteMap['result'] as String?,
        blackMap['result'] as String?,
        pgn,
      );

      final timeClass = (item['time_class'] as String? ?? 'rapid').trim();
      final endTimeSec = (item['end_time'] as num?)?.toInt();
      final playedAtIso = endTimeSec != null
          ? DateTime.fromMillisecondsSinceEpoch(endTimeSec * 1000, isUtc: true)
              .toIso8601String()
          : DateTime.now().toUtc().toIso8601String();

      final openingName = _extractPgnHeader(pgn, 'Opening') ??
          _openingFromEcoUrl(_extractPgnHeader(pgn, 'ECOUrl'));

      games.add(
        OnlineImportedGame(
          id: id,
          source: 'chess.com',
          white: whiteName.isNotEmpty ? whiteName : 'White',
          black: blackName.isNotEmpty ? blackName : 'Black',
          whiteRating: whiteRating,
          blackRating: blackRating,
          result: result,
          timeClass: timeClass.isNotEmpty ? timeClass : 'rapid',
          openingName: openingName,
          playedAtIso: playedAtIso,
          pgn: pgn,
          moveCount: _estimateMoveCountFromPgn(pgn),
        ),
      );
    }

    return games;
  }

  Future<List<OnlineImportedGame>> fetchLichessGames(
    String username, {
    int maxGames = 20,
    String? oauthToken,
  }) async {
    final trimmed = username.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Username is empty');
    }

    final uri = Uri.https(
      'lichess.org',
      '/api/games/user/${Uri.encodeComponent(trimmed)}',
      <String, String>{
        'max': '$maxGames',
        'pgnInJson': 'true',
        'opening': 'true',
      },
    );

    final headers = <String, String>{'Accept': 'application/x-ndjson'};
    if (oauthToken != null && oauthToken.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${oauthToken.trim()}';
    }

    final body = await _getText(uri, headers: headers);
    return parseLichessNdjson(body);
  }

  /// Ensures Chess.com monthly archive URLs stay on `https://api.chess.com`
  /// so a tampered or redirected archive list cannot steer requests elsewhere.
  static bool isTrustedChessComArchiveUri(Uri? uri) {
    if (uri == null) return false;
    return uri.scheme == 'https' && uri.host.toLowerCase() == 'api.chess.com';
  }

  Future<List<OnlineImportedGame>> fetchChessComGames(
    String username, {
    int maxGames = 20,
  }) async {
    final trimmed = username.trim().toLowerCase();
    if (trimmed.isEmpty) {
      throw const FormatException('Username is empty');
    }

    final archivesUri = Uri.https(
      'api.chess.com',
      '/pub/player/${Uri.encodeComponent(trimmed)}/games/archives',
    );
    final archivesBody = await _getText(archivesUri);
    final decoded = jsonDecode(archivesBody);
    if (decoded is! Map<String, dynamic>) return const [];

    final archiveUrls = (decoded['archives'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList();
    if (archiveUrls.isEmpty) return const [];

    final collected = <OnlineImportedGame>[];
    final minArchiveIdx = (archiveUrls.length - 12).clamp(0, archiveUrls.length);
    for (var i = archiveUrls.length - 1;
        i >= minArchiveIdx && collected.length < maxGames;
        i--) {
      final archiveUri = Uri.tryParse(archiveUrls[i]);
      if (!isTrustedChessComArchiveUri(archiveUri)) continue;
      final trustedUri = archiveUri!;
      try {
        String archiveBody;
        try {
          archiveBody = await _getText(trustedUri, timeout: _archiveTimeout);
        } on TimeoutException {
          // Retry once for large monthly Chess.com archives (e.g. active GMs).
          archiveBody = await _getText(trustedUri, timeout: _archiveTimeout);
        }
        final remaining = maxGames - collected.length;
        collected.addAll(
          parseChessComArchiveJson(archiveBody, maxGames: remaining),
        );
      } catch (e) {
        if (e.toString().contains('HTTP 429')) {
          break;
        }
        rethrow;
      }
    }
    return collected;
  }

  Future<String> _getText(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    // On Flutter Web, sending a custom User-Agent header triggers CORS preflight
    // failures on api.chess.com; browsers attach their own User-Agent safely.
    final merged = <String, String>{
      if (!kIsWeb) 'User-Agent': _userAgent,
      if (!kIsWeb) 'Accept': 'application/json',
      if (!kIsWeb) 'Accept-Encoding': 'gzip',
      ...headers,
    };
    final res = await http
        .get(uri, headers: merged.isEmpty ? null : merged)
        .timeout(timeout ?? _timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode} for $uri');
    }
    return res.body;
  }

  static String _extractLichessPlayerName(
    Map<String, dynamic> playerMap,
    String fallback,
  ) {
    final user = playerMap['user'] as Map<String, dynamic>?;
    final userName = (user?['name'] as String?)?.trim();
    if (userName != null && userName.isNotEmpty) return userName;
    final directName = (playerMap['name'] as String?)?.trim();
    if (directName != null && directName.isNotEmpty) return directName;
    final aiLevel = playerMap['aiLevel'];
    if (aiLevel != null) return 'Stockfish $aiLevel';
    return fallback;
  }

  static String _resolveLichessResult(
    String? winner,
    String? status,
    String pgn,
  ) {
    if (winner == 'white') return '1-0';
    if (winner == 'black') return '0-1';
    if (status == 'draw' || status == 'stalemate') return '1/2-1/2';
    return _extractPgnHeader(pgn, 'Result') ?? '*';
  }

  static String _resolveChessComResult(
    String? whiteResult,
    String? blackResult,
    String pgn,
  ) {
    if (whiteResult == 'win') return '1-0';
    if (blackResult == 'win') return '0-1';
    const drawResults = {
      'agreed',
      'stalemate',
      'repetition',
      'insufficient',
      '50move',
      'timevsinsufficient',
    };
    if (drawResults.contains(whiteResult) || drawResults.contains(blackResult)) {
      return '1/2-1/2';
    }
    return _extractPgnHeader(pgn, 'Result') ?? '*';
  }

  static String _extractChessComId(String url, {required int fallbackIndex}) {
    if (url.isNotEmpty) {
      final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
      final nonEmpty = segments.where((s) => s.isNotEmpty).toList();
      if (nonEmpty.isNotEmpty) return nonEmpty.last;
    }
    return 'chesscom_$fallbackIndex';
  }

  static String? _extractPgnHeader(String pgn, String key) {
    final match = RegExp('\\[$key\\s+"([^"]*)"\\]').firstMatch(pgn);
    final val = match?.group(1)?.trim();
    if (val == null || val.isEmpty || val == '?') return null;
    return val;
  }

  /// Normalizes a Chess.com `ECOUrl` slug or raw opening header by stripping
  /// trailing move notation (`...7.c3 O O 8.Bd3 cxd4`, `with-1.e4-...`, etc.).
  static String cleanOpeningName(String raw) {
    var cleaned = raw.replaceAll('-', ' ').replaceAll('_', ' ');
    cleaned = cleaned.replaceAll(RegExp(r'\.\.\..*$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'(?:with\s+)?\d+\..*$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    cleaned = cleaned.replaceAll(RegExp(r'[\s.,:;]+$'), '').trim();
    return cleaned;
  }

  static String? _openingFromEcoUrl(String? ecoUrl) {
    if (ecoUrl == null || ecoUrl.isEmpty) return null;
    final uri = Uri.tryParse(ecoUrl);
    final last = uri?.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
    if (last == null || last.isEmpty) return null;
    final cleaned = cleanOpeningName(last);
    return cleaned.isEmpty ? null : cleaned;
  }

  static int _estimateMoveCountFromPgn(String pgn) {
    final body = pgn
        .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\{[^}]*\}'), ' ')
        .trim();
    if (body.isEmpty) return 0;
    final numbers = RegExp(r'(?:^|\s)(\d+)\.(?!\.)').allMatches(body);
    var maxMove = 0;
    for (final m in numbers) {
      final n = int.tryParse(m.group(1) ?? '');
      if (n != null && n > maxMove) maxMove = n;
    }
    return maxMove;
  }
}

class OpeningStatSummary {
  const OpeningStatSummary({
    required this.name,
    required this.eco,
    required this.isWhite,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.winRate,
    required this.eloImpactScore,
  });

  final String name;
  final String eco;
  final bool isWhite;
  final int games;
  final int wins;
  final int draws;
  final int losses;
  final double winRate;
  final double eloImpactScore;
}

class RivalRecord {
  const RivalRecord({
    required this.opponentName,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
    this.avgOpponentElo,
  });

  final String opponentName;
  final int games;
  final int wins;
  final int draws;
  final int losses;
  final int? avgOpponentElo;
}

class BestWinRecord {
  const BestWinRecord({
    required this.opponentName,
    required this.opponentRating,
    required this.openingName,
    required this.pgn,
  });

  final String opponentName;
  final int opponentRating;
  final String openingName;
  final String pgn;
}

class OnlineAnalyticsResult {
  const OnlineAnalyticsResult({
    required this.openingStats,
    required this.recentWins,
    required this.recentDraws,
    required this.recentLosses,
    required this.longestWinStreak,
    required this.rivals,
    this.strongestOpening,
    this.weakestOpening,
    required this.expectedEloGain90Days,
    required this.bestWins,
  });

  final List<OpeningStatSummary> openingStats;
  final int recentWins;
  final int recentDraws;
  final int recentLosses;
  final int longestWinStreak;
  final List<RivalRecord> rivals;
  final OpeningStatSummary? strongestOpening;
  final OpeningStatSummary? weakestOpening;
  final int expectedEloGain90Days;
  final List<BestWinRecord> bestWins;
}

extension OnlineAnalyticsExtension on OnlineImportService {
  static OnlineAnalyticsResult analyzeGames(
    List<OnlineImportedGame> games, {
    required String username,
  }) {
    if (games.isEmpty) {
      return const OnlineAnalyticsResult(
        openingStats: [],
        recentWins: 0,
        recentDraws: 0,
        recentLosses: 0,
        longestWinStreak: 0,
        rivals: [],
        expectedEloGain90Days: 45,
        bestWins: [],
      );
    }

    final normUser = username.trim().toLowerCase();
    var totalWins = 0;
    var totalDraws = 0;
    var totalLosses = 0;
    var curStreak = 0;
    var longestStreak = 0;

    final buckets = <String, ({String name, String eco, bool isWhite, int w, int d, int l})>{};
    final rivalMap = <String, ({String name, int w, int d, int l, int eloSum, int eloCnt})>{};
    final bestWins = <BestWinRecord>[];

    for (final g in games) {
      final isWhite = normUser.isEmpty
          ? true
          : g.white.trim().toLowerCase() == normUser;
      final isWin =
          (isWhite && g.result == '1-0') || (!isWhite && g.result == '0-1');
      final isDraw = g.result == '1/2-1/2';
      final isLoss =
          !isWin && !isDraw && (g.result == '1-0' || g.result == '0-1');

      if (isWin) {
        totalWins++;
        curStreak++;
        if (curStreak > longestStreak) longestStreak = curStreak;
      } else if (isDraw) {
        totalDraws++;
        curStreak = 0;
      } else if (isLoss) {
        totalLosses++;
        curStreak = 0;
      }

      final rawName = (g.openingName ?? 'Standard Chess').split(':').first.trim();
      final opName = rawName.isEmpty ? 'Standard Chess' : rawName;
      final key = '${opName.toLowerCase()}|${isWhite ? 'w' : 'b'}';
      final cur = buckets[key] ??
          (name: opName, eco: 'A00', isWhite: isWhite, w: 0, d: 0, l: 0);
      buckets[key] = (
        name: cur.name,
        eco: cur.eco,
        isWhite: cur.isWhite,
        w: cur.w + (isWin ? 1 : 0),
        d: cur.d + (isDraw ? 1 : 0),
        l: cur.l + (isLoss ? 1 : 0),
      );

      final oppName = isWhite ? g.black : g.white;
      final oppElo = isWhite ? g.blackRating : g.whiteRating;
      if (oppName.trim().isNotEmpty) {
        final rKey = oppName.trim().toLowerCase();
        final rCur = rivalMap[rKey] ??
            (name: oppName.trim(), w: 0, d: 0, l: 0, eloSum: 0, eloCnt: 0);
        rivalMap[rKey] = (
          name: rCur.name,
          w: rCur.w + (isWin ? 1 : 0),
          d: rCur.d + (isDraw ? 1 : 0),
          l: rCur.l + (isLoss ? 1 : 0),
          eloSum: rCur.eloSum + (oppElo != null && oppElo > 100 ? oppElo : 0),
          eloCnt: rCur.eloCnt + (oppElo != null && oppElo > 100 ? 1 : 0),
        );
      }

      if (isWin && oppElo != null && oppElo > 0) {
        bestWins.add(
          BestWinRecord(
            opponentName: oppName,
            opponentRating: oppElo,
            openingName: opName,
            pgn: g.pgn,
          ),
        );
      }
    }

    final totalScored = totalWins + totalDraws + totalLosses;
    final avgWinPct = totalScored > 0 ? (totalWins * 100.0) / totalScored : 50.0;

    final openingStats = buckets.values.map((b) {
      final total = b.w + b.d + b.l;
      final winRate = total > 0 ? (b.w * 100.0) / total : 0.0;
      final impact = total > 0
          ? ((winRate - avgWinPct) * math.sqrt(total) * 0.45)
          : 0.0;
      return OpeningStatSummary(
        name: b.name,
        eco: b.eco,
        isWhite: b.isWhite,
        games: total,
        wins: b.w,
        draws: b.d,
        losses: b.l,
        winRate: double.parse(winRate.toStringAsFixed(1)),
        eloImpactScore: double.parse(impact.toStringAsFixed(1)),
      );
    }).toList()
      ..sort((a, b) => b.games.compareTo(a.games));

    final pool = openingStats.where((o) => o.games >= 2).toList();
    final effectivePool = pool.isNotEmpty ? pool : openingStats;
    OpeningStatSummary? strongest;
    OpeningStatSummary? weakest;
    if (effectivePool.isNotEmpty) {
      final byImpactDesc = List<OpeningStatSummary>.from(effectivePool)
        ..sort((a, b) => b.eloImpactScore.compareTo(a.eloImpactScore));
      strongest = byImpactDesc.first;
      weakest = byImpactDesc.last;
      if (identical(strongest, weakest) && effectivePool.length == 1 && weakest.winRate >= 50.0) {
        weakest = null;
      }
    }

    final expectedGain90Days = weakest != null && weakest.winRate < 50.0
        ? (55 + ((50.0 - weakest.winRate) * 2.4)).round().clamp(55, 175)
        : 45;

    final rivals = rivalMap.values
        .map(
          (r) => RivalRecord(
            opponentName: r.name,
            games: r.w + r.d + r.l,
            wins: r.w,
            draws: r.d,
            losses: r.l,
            avgOpponentElo:
                r.eloCnt > 0 ? (r.eloSum / r.eloCnt).round() : null,
          ),
        )
        .toList()
      ..sort((a, b) => b.games.compareTo(a.games));

    bestWins.sort((a, b) => b.opponentRating.compareTo(a.opponentRating));

    return OnlineAnalyticsResult(
      openingStats: openingStats.take(12).toList(growable: false),
      recentWins: totalWins,
      recentDraws: totalDraws,
      recentLosses: totalLosses,
      longestWinStreak: longestStreak,
      rivals: rivals.take(6).toList(growable: false),
      strongestOpening: strongest,
      weakestOpening: weakest,
      expectedEloGain90Days: expectedGain90Days,
      bestWins: bestWins.take(3).toList(growable: false),
    );
  }
}

final onlineImportServiceProvider = Provider<OnlineImportService>((ref) {
  return OnlineImportService();
});
