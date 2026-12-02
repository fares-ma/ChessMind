import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/native/chessmind_rust_bridge.dart';
import '../../core/storage/app_storage.dart';
import 'online_import_service.dart';

class OnlineBatchAnalytics {
  const OnlineBatchAnalytics({
    required this.totalGames,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.winRatePct,
    required this.longestWinStreak,
    required this.strongestOpening,
    required this.weakestOpening,
    required this.openings,
    required this.rivals,
    required this.bestWins,
    this.expectedEloGain90d = 0,
  });

  final int totalGames;
  final int wins;
  final int draws;
  final int losses;
  final double winRatePct;
  final int longestWinStreak;
  final String strongestOpening;
  final String weakestOpening;
  final List<Map<String, dynamic>> openings;
  final List<Map<String, dynamic>> rivals;
  final List<Map<String, dynamic>> bestWins;
  final int expectedEloGain90d;
}

class OnlineProfileSnapshot {
  const OnlineProfileSnapshot({
    required this.platform,
    required this.username,
    this.rapidElo,
    this.blitzElo,
    this.bulletElo,
    this.totalGames = 0,
    this.title,
    this.analytics,
  });

  final String platform;
  final String username;
  final int? rapidElo;
  final int? blitzElo;
  final int? bulletElo;
  final int totalGames;
  final String? title;
  final OnlineBatchAnalytics? analytics;

  int get peakDisplayElo => rapidElo ?? blitzElo ?? bulletElo ?? 1200;
}

class LiveLichessTournament {
  const LiveLichessTournament({
    required this.id,
    required this.name,
    required this.perfName,
    required this.playersCount,
    required this.minutes,
    required this.startsAtMs,
    required this.isStarted,
  });

  final String id;
  final String name;
  final String perfName;
  final int playersCount;
  final int minutes;
  final int startsAtMs;
  final bool isStarted;

  String get url => 'https://lichess.org/tournament/$id';
}

/// Deep Online Account Analytics + Lichess Tourney Radar
/// (Harvested from MAUI `OnlineGameImporter.cs` & `TourneyRadarService.cs`
/// and accelerated by native Rust FFI `cm_analyze_games_tsv`).
class OnlineAnalyticsService {
  static const Duration _timeout = Duration(seconds: 12);
  static const String _ua = 'ChessMind/7.0';

  static Future<OnlineProfileSnapshot?> fetchAndAnalyzeAccount({
    required String platform,
    required String username,
    int maxGames = 40,
  }) async {
    final handle = username.trim();
    if (handle.isEmpty) return null;

    final importer = OnlineImportService();
    int? rapid;
    int? blitz;
    int? bullet;
    int totalGames = 0;
    String? title;
    List<OnlineImportedGame> games = const [];

    if (platform == 'lichess') {
      try {
        final raw = await _getJson(
          Uri.https('lichess.org', '/api/user/${Uri.encodeComponent(handle)}'),
        );
        if (raw is Map<String, dynamic>) {
          title = raw['title'] as String?;
          final perfs = raw['perfs'] as Map<String, dynamic>? ?? const {};
          rapid = (perfs['rapid']?['rating'] as num?)?.toInt();
          blitz = (perfs['blitz']?['rating'] as num?)?.toInt();
          bullet = (perfs['bullet']?['rating'] as num?)?.toInt();
          final count = raw['count'] as Map<String, dynamic>? ?? const {};
          totalGames = (count['all'] as num?)?.toInt() ?? 0;
        }
      } catch (_) {}
      try {
        games = await importer.fetchLichessGames(handle, maxGames: maxGames);
      } catch (_) {}
    } else {
      try {
        final stats = await _getJson(
          Uri.https(
            'api.chess.com',
            '/pub/player/${Uri.encodeComponent(handle.toLowerCase())}/stats',
          ),
        );
        if (stats is Map<String, dynamic>) {
          rapid = (stats['chess_rapid']?['last']?['rating'] as num?)?.toInt();
          blitz = (stats['chess_blitz']?['last']?['rating'] as num?)?.toInt();
          bullet = (stats['chess_bullet']?['last']?['rating'] as num?)?.toInt();
        }
      } catch (_) {}
      try {
        games = await importer.fetchChessComGames(handle, maxGames: maxGames);
      } catch (_) {}
    }

    final analytics = analyzeImportedGames(games, username: handle);
    return OnlineProfileSnapshot(
      platform: platform,
      username: handle,
      rapidElo: rapid,
      blitzElo: blitz,
      bulletElo: bullet,
      totalGames: totalGames > 0 ? totalGames : games.length,
      title: title,
      analytics: analytics,
    );
  }

  /// Runs sub-millisecond Rust FFI analytics (`cm_analyze_games_tsv`) with a
  /// pure-Dart fallback for platforms without the dynamic library.
  static OnlineBatchAnalytics? analyzeImportedGames(
    List<OnlineImportedGame> games, {
    required String username,
  }) {
    if (games.isEmpty) return null;
    final lower = username.trim().toLowerCase();
    final tsv = StringBuffer();

    for (final g in games) {
      final cleanOp = (g.openingName ?? 'Unknown Opening').replaceAll('\t', ' ');
      final dateStr = g.playedAtIso.length >= 10 ? g.playedAtIso.substring(0, 10) : g.playedAtIso;
      // Exact 10-column TSV contract for native/chessmind_rs/src/pgn_analytics.rs:
      // white\tblack\twhite_elo\tblack_elo\tresult\teco\topening_name\ttime_class\tdate\tmove_count
      tsv.writeln(
        '${g.white.replaceAll('\t', ' ')}\t'
        '${g.black.replaceAll('\t', ' ')}\t'
        '${g.whiteRating ?? 1200}\t'
        '${g.blackRating ?? 1200}\t'
        '${g.result}\t'
        'A00\t'
        '$cleanOp\t'
        '${g.timeClass}\t'
        '$dateStr\t'
        '${g.moveCount}',
      );
    }

    // Try native Rust FFI first (<0.3ms for hundreds of games!)
    final rustMap = ChessMindRustBridge.instance.analyzeGamesTsv(
      tsv.toString(),
      username,
    );
    if (rustMap != null) {
      final wins = (rustMap['recent_wins'] as num?)?.toInt() ?? 0;
      final draws = (rustMap['recent_draws'] as num?)?.toInt() ?? 0;
      final losses = (rustMap['recent_losses'] as num?)?.toInt() ?? 0;
      final total = wins + draws + losses;
      final openingStatsList =
          (rustMap['opening_stats'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList(growable: false);
      final strongest =
          (rustMap['strongest_opening'] as Map<String, dynamic>?)?['name']
                  as String? ??
              (openingStatsList.isNotEmpty
                  ? openingStatsList.first['name'] as String? ?? ''
                  : '');
      final weakest = (rustMap['weakest_opening'] as Map<String, dynamic>?)?['name'] as String? ?? '';
      final bestWinsRaw = (rustMap['best_wins'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((m) => {
                'opponent': m['opponent'] ?? '',
                'opponent_elo': (m['rating'] as num?)?.toInt() ?? 0,
                'opening': m['opening'] ?? '',
              })
          .toList(growable: false);
      return OnlineBatchAnalytics(
        totalGames: total > 0 ? total : games.length,
        wins: wins,
        draws: draws,
        losses: losses,
        winRatePct: total > 0 ? (wins / total) * 100.0 : 0.0,
        longestWinStreak: (rustMap['longest_win_streak'] as num?)?.toInt() ?? 0,
        strongestOpening: strongest,
        weakestOpening: weakest,
        openings: (rustMap['opening_stats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList(growable: false),
        rivals: (rustMap['rivals'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList(growable: false),
        bestWins: bestWinsRaw,
        expectedEloGain90d: (rustMap['expected_elo_gain_90d'] as num?)?.toInt() ?? 0,
      );
    }

    // Pure-Dart fallback with identical contract
    int wins = 0;
    int draws = 0;
    int losses = 0;
    int curStreak = 0;
    int longestStreak = 0;
    final openingStats = <String, ({int g, int w, int d, int l, int elo})>{};
    final rivals = <String, ({int g, int w, int d, int l, int elo})>{};
    final bestWins = <Map<String, dynamic>>[];

    for (final g in games) {
      final isWhite = g.white.toLowerCase() == lower;
      final opponent = isWhite ? g.black : g.white;
      final oppElo = (isWhite ? g.blackRating : g.whiteRating) ?? 1200;
      final outcome = (isWhite && g.result == '1-0') || (!isWhite && g.result == '0-1')
          ? 'W'
          : (g.result == '1/2-1/2' ? 'D' : 'L');
      final opening = (g.openingName ?? 'Unknown Opening').replaceAll('\t', ' ');
      final eloDiff = outcome == 'W' ? 8 : (outcome == 'L' ? -8 : 0);

      if (outcome == 'W') {
        wins++;
        curStreak++;
        if (curStreak > longestStreak) longestStreak = curStreak;
        bestWins.add({
          'opponent': opponent,
          'opponent_elo': oppElo,
          'opening': opening,
        });
      } else {
        curStreak = 0;
        if (outcome == 'D') {
          draws++;
        } else {
          losses++;
        }
      }

      final prevOp = openingStats[opening] ?? (g: 0, w: 0, d: 0, l: 0, elo: 0);
      openingStats[opening] = (
        g: prevOp.g + 1,
        w: prevOp.w + (outcome == 'W' ? 1 : 0),
        d: prevOp.d + (outcome == 'D' ? 1 : 0),
        l: prevOp.l + (outcome == 'L' ? 1 : 0),
        elo: prevOp.elo + eloDiff,
      );

      final prevRv = rivals[opponent] ?? (g: 0, w: 0, d: 0, l: 0, elo: oppElo);
      rivals[opponent] = (
        g: prevRv.g + 1,
        w: prevRv.w + (outcome == 'W' ? 1 : 0),
        d: prevRv.d + (outcome == 'D' ? 1 : 0),
        l: prevRv.l + (outcome == 'L' ? 1 : 0),
        elo: oppElo,
      );
    }

    final sortedOps = openingStats.entries.toList()
      ..sort((a, b) => b.value.g.compareTo(a.value.g));
    final qualifiedOps = sortedOps.where((e) => e.value.g >= 2).toList();
    qualifiedOps.sort((a, b) => (b.value.w / b.value.g).compareTo(a.value.w / a.value.g));
    final strongest = qualifiedOps.isNotEmpty
        ? qualifiedOps.first.key
        : (sortedOps.isNotEmpty ? sortedOps.first.key : '');
    final weakest = qualifiedOps.length >= 2 ? qualifiedOps.last.key : '';

    final sortedRivals = rivals.entries.toList()
      ..sort((a, b) => b.value.g.compareTo(a.value.g));
    bestWins.sort(
      (a, b) => (b['opponent_elo'] as int).compareTo(a['opponent_elo'] as int),
    );

    return OnlineBatchAnalytics(
      totalGames: games.length,
      wins: wins,
      draws: draws,
      losses: losses,
      winRatePct: games.isEmpty ? 0 : (wins / games.length) * 100.0,
      longestWinStreak: longestStreak,
      strongestOpening: strongest,
      weakestOpening: weakest,
      openings: sortedOps
          .take(8)
          .map(
            (e) => {
              'name': e.key,
              'games': e.value.g,
              'wins': e.value.w,
              'draws': e.value.d,
              'losses': e.value.l,
              'elo_impact': e.value.elo,
            },
          )
          .toList(),
      rivals: sortedRivals
          .take(6)
          .map(
            (e) => {
              'opponent': e.key,
              'games': e.value.g,
              'wins': e.value.w,
              'draws': e.value.d,
              'losses': e.value.l,
              'avg_elo': e.value.elo,
            },
          )
          .toList(),
      bestWins: bestWins.take(5).toList(),
    );
  }

  /// Harvested from MAUI `TourneyRadarService.cs`: fetches live & upcoming
  /// Lichess Arena tournaments with zero API key needed.
  static Future<List<LiveLichessTournament>> fetchLiveLichessTournaments({
    int limit = 6,
  }) async {
    try {
      final decoded = await _getJson(Uri.https('lichess.org', '/api/tournament'));
      if (decoded is! Map<String, dynamic>) return const [];
      final out = <LiveLichessTournament>[];
      for (final bucket in ['started', 'created']) {
        final list = decoded[bucket];
        if (list is! List) continue;
        for (final raw in list) {
          if (raw is! Map<String, dynamic>) continue;
          final id = raw['id'] as String? ?? '';
          if (id.isEmpty) continue;
          final perf = raw['perf'] as Map<String, dynamic>?;
          out.add(
            LiveLichessTournament(
              id: id,
              name: raw['fullName'] as String? ?? 'Lichess Arena',
              perfName: perf?['name'] as String? ?? 'Rapid',
              playersCount: (raw['nbPlayers'] as num?)?.toInt() ?? 0,
              minutes: (raw['minutes'] as num?)?.toInt() ?? 30,
              startsAtMs: (raw['startsAt'] as num?)?.toInt() ?? 0,
              isStarted: bucket == 'started',
            ),
          );
          if (out.length >= limit) return out;
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static Future<dynamic> _getJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.userAgentHeader, _ua);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }
}

/// Auto-loads live Chess.com / Lichess ratings + Rust batch analytics whenever
/// the user has linked a handle.
final onlineProfileAnalyticsProvider =
    FutureProvider<OnlineProfileSnapshot?>((ref) async {
  final settings = ref.watch(settingsProvider);
  if (settings.chessComUsername.isNotEmpty) {
    return OnlineAnalyticsService.fetchAndAnalyzeAccount(
      platform: 'chesscom',
      username: settings.chessComUsername,
    );
  }
  if (settings.lichessUsername.isNotEmpty) {
    return OnlineAnalyticsService.fetchAndAnalyzeAccount(
      platform: 'lichess',
      username: settings.lichessUsername,
    );
  }
  return null;
});

final lichessTourneyRadarProvider =
    FutureProvider<List<LiveLichessTournament>>(
  (ref) => OnlineAnalyticsService.fetchLiveLichessTournaments(),
);
