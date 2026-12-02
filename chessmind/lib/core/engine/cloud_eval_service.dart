import 'dart:collection';
import 'dart:convert';
import 'dart:io' show HttpClient, HttpHeaders;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A single Principal Variation (PV) line returned by Lichess Cloud Eval.
///
/// Both [centipawns] and [mateIn] are from White's perspective.
class CloudEvalLine {
  const CloudEvalLine({
    required this.rank,
    required this.movesUci,
    this.centipawns,
    this.mateIn,
  });

  final int rank;
  final List<String> movesUci;
  final int? centipawns;
  final int? mateIn;

  /// Formats the evaluation from White's perspective (e.g. `+0.2`, `-1.5`, `M3`, `-M2`).
  String scoreLabel() {
    if (mateIn != null) {
      return mateIn! >= 0 ? 'M$mateIn' : '-M${mateIn!.abs()}';
    }
    final cp = centipawns ?? 0;
    if (cp == 0) return '0.0';
    final formatted = (cp.abs() / 100.0).toStringAsFixed(1);
    if (formatted == '0.0') return '0.0';
    return cp > 0 ? '+$formatted' : '-$formatted';
  }
}

/// Depth-60+ multi-PV evaluation result from Lichess Cloud Eval.
class CloudEvalResult {
  const CloudEvalResult({
    required this.fen,
    required this.depth,
    required this.knodes,
    required this.lines,
  });

  final String fen;
  final int depth;
  final int knodes;
  final List<CloudEvalLine> lines;
}

/// Client for Lichess Cloud Evaluation (`/api/cloud-eval`) with 256-entry
/// LRU cache and silent fallback on 404/network errors.
class CloudEvalService {
  static const Duration _timeout = Duration(seconds: 8);
  static const int _maxCacheEntries = 256;
  static const String _userAgent = 'ChessMind/4.0';

  final LinkedHashMap<String, CloudEvalResult> _cache =
      LinkedHashMap<String, CloudEvalResult>();

  /// Parses Lichess `/api/cloud-eval` JSON into a [CloudEvalResult].
  static CloudEvalResult? parseCloudEvalJson(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;

      final fen = (decoded['fen'] as String? ?? '').trim();
      final depth = (decoded['depth'] as num?)?.toInt() ?? 0;
      final knodes = (decoded['knodes'] as num?)?.toInt() ?? 0;
      final rawPvs = decoded['pvs'];
      if (rawPvs is! List<dynamic> || rawPvs.isEmpty) return null;

      final lines = <CloudEvalLine>[];
      for (var i = 0; i < rawPvs.length; i++) {
        final item = rawPvs[i];
        if (item is! Map<String, dynamic>) continue;
        final movesRaw = (item['moves'] as String? ?? '').trim();
        if (movesRaw.isEmpty) continue;

        final movesUci = movesRaw
            .split(RegExp(r'\s+'))
            .where((m) => m.isNotEmpty)
            .toList(growable: false);
        if (movesUci.isEmpty) continue;

        final cp = (item['cp'] as num?)?.toInt();
        final mate = (item['mate'] as num?)?.toInt();
        if (cp == null && mate == null) continue;

        lines.add(
          CloudEvalLine(
            rank: lines.length + 1,
            movesUci: List<String>.unmodifiable(movesUci),
            centipawns: cp,
            mateIn: mate,
          ),
        );
      }

      if (lines.isEmpty) return null;
      return CloudEvalResult(
        fen: fen,
        depth: depth,
        knodes: knodes,
        lines: List<CloudEvalLine>.unmodifiable(lines),
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches cached Lichess Cloud Evaluation for [fen], returning `null` on
  /// cache miss (HTTP 404) or offline/network errors.
  Future<CloudEvalResult?> fetchCloudEval(
    String fen, {
    int multiPv = 3,
  }) async {
    final cleanFen = fen.trim();
    if (cleanFen.isEmpty) return null;

    final clampedMultiPv = multiPv.clamp(1, 5);
    final cacheKey = '$cleanFen|$clampedMultiPv';
    final cached = _cache.remove(cacheKey);
    if (cached != null) {
      _cache[cacheKey] = cached;
      return cached;
    }

    final encFen = Uri.encodeQueryComponent(cleanFen);
    final uri = Uri.parse(
      'https://lichess.org/api/cloud-eval?fen=$encFen&multiPv=$clampedMultiPv',
    );

    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }

      final parsed = parseCloudEvalJson(body);
      if (parsed != null) {
        _putCache(cacheKey, parsed);
      }
      return parsed;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _putCache(String key, CloudEvalResult value) {
    _cache.remove(key);
    while (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }
}

/// Provider for [CloudEvalService].
final cloudEvalServiceProvider = Provider<CloudEvalService>(
  (ref) => CloudEvalService(),
);
