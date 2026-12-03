import 'dart:collection';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../data/opening_stats_loader.dart';

/// Source selector for the Opening Explorer statistics panel.
enum ExplorerSource {
  offline,
  lichess,
  masters,
}

/// Client for Lichess Opening Explorer (`/masters` and `/lichess`) with
/// a 256-entry LRU cache and graceful offline/auth error handling.
class LichessExplorerService {
  static const Duration _timeout = Duration(seconds: 12);
  static const int _maxCacheEntries = 256;
  static const String _userAgent = 'ChessMind/4.0';

  final LinkedHashMap<String, OpeningPositionStats> _cache =
      LinkedHashMap<String, OpeningPositionStats>();

  /// Parses Lichess `/masters` or `/lichess` JSON into [OpeningPositionStats].
  static OpeningPositionStats? parseExplorerJson(
    String body,
    String positionKey,
  ) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final rawMoves = decoded['moves'];
      if (rawMoves is! List<dynamic>) return null;

      final moves = <OpeningMoveStat>[];
      for (final item in rawMoves) {
        if (item is! Map<String, dynamic>) continue;
        final uci = (item['uci'] as String? ?? '').trim();
        final san = (item['san'] as String? ?? '').trim();
        if (uci.isEmpty || san.isEmpty) continue;

        final white = (item['white'] as num?)?.toInt() ?? 0;
        final draws = (item['draws'] as num?)?.toInt() ?? 0;
        final black = (item['black'] as num?)?.toInt() ?? 0;
        final avgRating = (item['averageRating'] as num?)?.toInt() ?? 0;

        moves.add(
          OpeningMoveStat(
            uci: uci,
            san: san,
            whiteWins: white < 0 ? 0 : white,
            draws: draws < 0 ? 0 : draws,
            blackWins: black < 0 ? 0 : black,
            avgElo: avgRating < 0 ? 0 : avgRating,
          ),
        );
      }

      return OpeningPositionStats(
        positionKey: positionKey,
        moves: moves,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches live opening statistics from Lichess Explorer for [fen].
  ///
  /// Returns `null` when [source] is [ExplorerSource.offline], [apiToken] is
  /// empty, or any HTTP/network error occurs.
  Future<OpeningPositionStats?> fetchOnline({
    required String fen,
    required List<String> prefixUci,
    required ExplorerSource source,
    required String apiToken,
  }) async {
    final token = apiToken.trim();
    if (source == ExplorerSource.offline) {
      return null;
    }

    final cleanFen = fen.trim();
    if (cleanFen.isEmpty) return null;

    final cacheKey = '${source.name}|$cleanFen';
    final cached = _cache.remove(cacheKey);
    if (cached != null) {
      _cache[cacheKey] = cached;
      return cached;
    }

    final encFen = Uri.encodeQueryComponent(cleanFen);
    final uri = switch (source) {
      ExplorerSource.masters =>
        Uri.parse('https://explorer.lichess.ovh/masters?fen=$encFen'),
      ExplorerSource.lichess => Uri.parse(
          'https://explorer.lichess.ovh/lichess?fen=$encFen'
          '&ratings=1200,1400,1600,1800,2000,2200'
          '&speeds=blitz,rapid,classical',
        ),
      ExplorerSource.offline => null,
    };
    if (uri == null) return null;

    try {
      final headers = <String, String>{
        'User-Agent': _userAgent,
        'Accept': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final res = await http
          .get(
            uri,
            headers: headers,
          )
          .timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }

      final positionKey = prefixUci
          .map((m) => m.trim())
          .where((m) => m.isNotEmpty)
          .join(' ');
      final parsed = parseExplorerJson(res.body, positionKey);
      if (parsed != null) {
        _putCache(cacheKey, parsed);
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  void _putCache(String key, OpeningPositionStats value) {
    _cache.remove(key);
    while (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }
}

/// Provider for [LichessExplorerService].
final lichessExplorerServiceProvider = Provider<LichessExplorerService>(
  (ref) => LichessExplorerService(),
);
