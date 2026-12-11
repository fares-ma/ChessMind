import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Opening-specific persistence for the position-based flash deck, the
/// learn-phase state, rank-test bookkeeping and session preferences.
///
/// This file only owns NEW keys (all prefixed `openings_` and suffixed `_v1`)
/// and never touches the legacy SM-2 key `openings_sm2_cards`, which keeps
/// being written by the openings controller as a line-level mirror so the
/// existing cloud sync (`learned_lines`) and other screens keep working.
class OpeningTrainingStore {
  OpeningTrainingStore(this._prefs);

  final SharedPreferences _prefs;

  static const kPositionDeck = 'openings_position_deck_v1';
  static const kLearnedLines = 'openings_learned_lines_v1';
  static const kDeckMigrated = 'openings_deck_migrated_v1';
  static const kRankXpAwarded = 'openings_rank_xp_awarded_v1';
  static const kRankTestPassedRank = 'openings_rank_test_passed_rank_v1';
  static const kRankTestLastFailIso = 'openings_rank_test_last_fail_v1';
  static const kNewLinesCap = 'openings_session_new_cap_v1';
  static const kCrushingIntroSeen = 'openings_crushing_intro_seen_v1';

  Map<String, dynamic> _readMap(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return <String, dynamic>{};
  }

  Map<String, dynamic> readPositionDeck() => _readMap(kPositionDeck);

  Future<void> writePositionDeck(Map<String, dynamic> json) =>
      _prefs.setString(kPositionDeck, jsonEncode(json));

  /// lineId -> ISO timestamp of when the learn phase was completed.
  Map<String, String> readLearnedLines() {
    final m = _readMap(kLearnedLines);
    return {
      for (final e in m.entries)
        if (e.value is String) e.key: e.value as String,
    };
  }

  Future<void> writeLearnedLines(Map<String, String> learned) =>
      _prefs.setString(kLearnedLines, jsonEncode(learned));

  bool get deckMigrated => _prefs.getBool(kDeckMigrated) ?? false;

  Future<void> markDeckMigrated() => _prefs.setBool(kDeckMigrated, true);

  /// Highest overall opening rank index for which XP was already granted.
  int get rankXpAwarded => _prefs.getInt(kRankXpAwarded) ?? 0;

  Future<void> setRankXpAwarded(int rank) =>
      _prefs.setInt(kRankXpAwarded, rank);

  int get rankTestPassedRank => _prefs.getInt(kRankTestPassedRank) ?? 0;

  Future<void> setRankTestPassedRank(int rank) =>
      _prefs.setInt(kRankTestPassedRank, rank);

  DateTime? get rankTestLastFail =>
      DateTime.tryParse(_prefs.getString(kRankTestLastFailIso) ?? '');

  Future<void> setRankTestLastFail(DateTime? at) => at == null
      ? _prefs.remove(kRankTestLastFailIso)
      : _prefs.setString(kRankTestLastFailIso, at.toUtc().toIso8601String());

  int get newLinesCap => (_prefs.getInt(kNewLinesCap) ?? 3).clamp(1, 10);

  Future<void> setNewLinesCap(int cap) =>
      _prefs.setInt(kNewLinesCap, cap.clamp(1, 10));

  bool get crushingIntroSeen => _prefs.getBool(kCrushingIntroSeen) ?? false;

  Future<void> markCrushingIntroSeen() =>
      _prefs.setBool(kCrushingIntroSeen, true);
}
