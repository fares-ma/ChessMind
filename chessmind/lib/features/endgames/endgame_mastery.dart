import 'dart:math' as math;

import '../../data/endgames_data.dart';

/// Spaced-repetition and clean-execution record for a single endgame drill.
class EndgameMasteryRecord {
  const EndgameMasteryRecord({
    required this.id,
    this.level = 0,
    this.attempts = 0,
    this.cleanWins = 0,
    this.mistakes = 0,
    this.needsRedrill = false,
    this.dueAtIso = '',
    this.lastPlayedIso = '',
  });

  static const int maxLevel = 5;

  static const List<Duration> intervals = [
    Duration.zero,
    Duration(minutes: 10),
    Duration(hours: 2),
    Duration(hours: 24),
    Duration(days: 3),
    Duration(days: 14),
  ];

  final String id;
  final int level;
  final int attempts;
  final int cleanWins;
  final int mistakes;
  final bool needsRedrill;
  final String dueAtIso;
  final String lastPlayedIso;

  bool get isMastered => level > 0 && !needsRedrill;

  DateTime? get dueAt => dueAtIso.isEmpty ? null : DateTime.tryParse(dueAtIso);

  bool isDue(DateTime now) {
    if (needsRedrill) return true;
    if (level <= 0) return false;
    final due = dueAt;
    if (due == null) return true;
    return !due.isAfter(now.toUtc());
  }

  EndgameMasteryRecord recordOutcome({
    required bool clean,
    int mistakeCount = 0,
    DateTime? now,
  }) {
    final stamp = (now ?? DateTime.now()).toUtc();
    final nextAttempts = attempts + 1;

    if (clean) {
      final nextLevel = (level + 1).clamp(1, maxLevel);
      final nextDue = stamp.add(intervals[nextLevel]).toIso8601String();
      return EndgameMasteryRecord(
        id: id,
        level: nextLevel,
        attempts: nextAttempts,
        cleanWins: cleanWins + 1,
        mistakes: mistakes,
        needsRedrill: false,
        dueAtIso: nextDue,
        lastPlayedIso: stamp.toIso8601String(),
      );
    }

    final nextLevel = level > 0 ? 1 : 0;
    return EndgameMasteryRecord(
      id: id,
      level: nextLevel,
      attempts: nextAttempts,
      cleanWins: cleanWins,
      mistakes: mistakes + math.max(1, mistakeCount),
      needsRedrill: true,
      dueAtIso: stamp.toIso8601String(),
      lastPlayedIso: stamp.toIso8601String(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'level': level,
        'attempts': attempts,
        'cleanWins': cleanWins,
        'mistakes': mistakes,
        'needsRedrill': needsRedrill,
        'dueAtIso': dueAtIso,
        'lastPlayedIso': lastPlayedIso,
      };

  factory EndgameMasteryRecord.fromJson(Map<String, dynamic> json) =>
      EndgameMasteryRecord(
        id: json['id'] as String? ?? '',
        level: (json['level'] as num?)?.toInt() ?? 0,
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        cleanWins: (json['cleanWins'] as num?)?.toInt() ?? 0,
        mistakes: (json['mistakes'] as num?)?.toInt() ?? 0,
        needsRedrill: json['needsRedrill'] as bool? ?? false,
        dueAtIso: json['dueAtIso'] as String? ?? '',
        lastPlayedIso: json['lastPlayedIso'] as String? ?? '',
      );
}

/// Manages an ordered endgame drill session that automatically re-queues any
/// drill solved with errors or shown moves until solved cleanly.
class EndgameSessionQueue {
  EndgameSessionQueue(
    List<EndgameDrill> initialDrills, {
    this.maxRequeuesPerDrill = 3,
  }) : _queue = List<EndgameDrill>.from(initialDrills);

  final int maxRequeuesPerDrill;
  final List<EndgameDrill> _queue;
  final Map<String, int> _requeueCounts = <String, int>{};
  final Set<String> _completedCleanIds = <String>{};
  int _cursor = 0;

  List<EndgameDrill> get items => List<EndgameDrill>.unmodifiable(_queue);
  int get cursor => _cursor;
  int get totalCount => _queue.length;
  int get completedCleanCount => _completedCleanIds.length;
  int get remainingCount => math.max(0, _queue.length - _cursor);

  EndgameDrill? get current =>
      _cursor < _queue.length ? _queue[_cursor] : null;

  bool get hasNext => _cursor + 1 < _queue.length;

  int requeueCountOf(String drillId) => _requeueCounts[drillId] ?? 0;

  /// Records the attempt result for [drill]. Returns true when [drill] is
  /// re-queued at the end of the session for clean mastery verification.
  bool recordDrillOutcome(EndgameDrill drill, {required bool clean}) {
    if (clean) {
      _completedCleanIds.add(drill.id);
      for (var i = _queue.length - 1; i > _cursor; i--) {
        if (_queue[i].id == drill.id) _queue.removeAt(i);
      }
      return false;
    }
    for (var i = _cursor + 1; i < _queue.length; i++) {
      if (_queue[i].id == drill.id) return false;
    }
    final count = _requeueCounts[drill.id] ?? 0;
    if (count >= maxRequeuesPerDrill) return false;
    _requeueCounts[drill.id] = count + 1;
    _queue.add(drill);
    return true;
  }

  /// Advances cursor to the next drill and returns it, or null if done.
  EndgameDrill? advance() {
    if (_cursor < _queue.length) {
      _cursor++;
    }
    return current;
  }
}

class EndgameRecommendation {
  const EndgameRecommendation({
    required this.drill,
    required this.reasonAr,
    required this.reasonEn,
    this.isDueReview = false,
  });

  final EndgameDrill drill;
  final String reasonAr;
  final String reasonEn;
  final bool isDueReview;

  String reason(bool isAr) => isAr ? reasonAr : reasonEn;
}

/// Selects personalized endgame drills prioritizing drills needing a clean
/// replay, then due spaced reviews, then progressive unmastered endgames
/// matched to [userElo].
List<EndgameRecommendation> recommendEndgamesForUser({
  required List<EndgameDrill> allDrills,
  required Set<String> completedIds,
  required Map<String, EndgameMasteryRecord> masteryMap,
  required int userElo,
  DateTime? now,
  int limit = 12,
}) {
  if (allDrills.isEmpty || limit <= 0) return const [];
  final clock = (now ?? DateTime.now()).toUtc();
  final out = <EndgameRecommendation>[];
  final seenIds = <String>{};

  // 1. Drills flagged for clean replay after mistakes / shown hints.
  for (final d in allDrills) {
    if (out.length >= limit) break;
    final rec = masteryMap[d.id];
    if (rec != null && rec.needsRedrill && seenIds.add(d.id)) {
      out.add(
        EndgameRecommendation(
          drill: d,
          isDueReview: true,
          reasonAr: 'أنهيتها بأخطاء سابقة — أعدها نظيفة لتثبيت الإتقان.',
          reasonEn: 'Finished with prior mistakes — replay cleanly to lock mastery.',
        ),
      );
    }
  }

  // 2. Due spaced-repetition endgames.
  for (final d in allDrills) {
    if (out.length >= limit) break;
    if (seenIds.contains(d.id)) continue;
    final rec = masteryMap[d.id];
    if (rec != null && rec.isDue(clock) && seenIds.add(d.id)) {
      out.add(
        EndgameRecommendation(
          drill: d,
          isDueReview: true,
          reasonAr: 'حان وقت مراجعتها لتثبيت الذاكرة بعيدة المدى.',
          reasonEn: 'Due for spaced review to reinforce long-term recall.',
        ),
      );
    }
  }

  // 3. Progressive unmastered drills round-robin across categories tuned to Elo.
  final targetDiff = userElo < 1100 ? 1 : (userElo < 1600 ? 2 : 3);
  final byCategory = <String, List<EndgameDrill>>{};
  for (final cat in kEndgameCategories) {
    final pool = allDrills
        .where((d) =>
            d.category == cat &&
            !completedIds.contains(d.id) &&
            !seenIds.contains(d.id))
        .toList()
      ..sort((a, b) {
        final da = (a.difficulty - targetDiff).abs();
        final db = (b.difficulty - targetDiff).abs();
        if (da != db) return da.compareTo(db);
        return a.isLotusPlayout == b.isLotusPlayout
            ? 0
            : (a.isLotusPlayout ? 1 : -1);
      });
    byCategory[cat] = pool;
  }

  var round = 0;
  while (out.length < limit) {
    var addedThisRound = false;
    for (final cat in kEndgameCategories) {
      final list = byCategory[cat]!;
      if (round < list.length) {
        final d = list[round];
        if (seenIds.add(d.id)) {
          out.add(
            EndgameRecommendation(
              drill: d,
              reasonAr: d.goalText(true),
              reasonEn: d.goalText(false),
            ),
          );
          addedThisRound = true;
          if (out.length >= limit) break;
        }
      }
    }
    if (!addedThisRound) break;
    round++;
  }

  // 4. Backfill if everything is mastered.
  for (final d in allDrills) {
    if (out.length >= limit) break;
    if (seenIds.add(d.id)) {
      out.add(
        EndgameRecommendation(
          drill: d,
          reasonAr: 'مراجعة حرة للحفاظ على حدة حساباتك في النهايات.',
          reasonEn: 'Bonus drill to keep your endgame calculation sharp.',
        ),
      );
    }
  }

  return out;
}
