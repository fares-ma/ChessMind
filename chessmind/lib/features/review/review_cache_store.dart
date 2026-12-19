import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'game_review_service.dart';

/// Canonical cache key derived from PGN move text (ignoring header whitespace
/// and trivial formatting differences).
String canonicalPgnKey(String pgn) {
  final lines = pgn.split(RegExp(r'\r?\n'));
  final metaLines = <String>[];
  final moveLines = <String>[];
  for (final raw in lines) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.startsWith('[')) {
      final lower = trimmed.toLowerCase();
      if (lower.startsWith('[fen ') || lower.startsWith('[variant ')) {
        metaLines.add(trimmed);
      }
      continue;
    }
    moveLines.add(trimmed);
  }
  final body = (moveLines.isNotEmpty ? moveLines.join(' ') : pgn.trim())
      .replaceAll(RegExp(r'\{[^}]*\}'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (metaLines.isEmpty) return body;
  metaLines.sort();
  return '${metaLines.join('|')}|$body';
}

/// In-memory LRU cache of full [GameReviewReport]s for instant 0ms review loads.
class ReviewCacheStore {
  ReviewCacheStore({this.maxEntries = 16});

  final int maxEntries;
  final LinkedHashMap<String, GameReviewReport> _cache =
      LinkedHashMap<String, GameReviewReport>();

  int get length => _cache.length;

  GameReviewReport? get(String pgn) {
    final key = canonicalPgnKey(pgn);
    if (key.isEmpty) return null;
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
    }
    return hit;
  }

  void put(String pgn, GameReviewReport report) {
    final key = canonicalPgnKey(pgn);
    if (key.isEmpty) return;
    _cache.remove(key);
    _cache[key] = report;
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  bool contains(String pgn) {
    final key = canonicalPgnKey(pgn);
    return key.isNotEmpty && _cache.containsKey(key);
  }

  void clear() => _cache.clear();
}

final reviewCacheStoreProvider = Provider<ReviewCacheStore>(
  (ref) => ReviewCacheStore(),
);
