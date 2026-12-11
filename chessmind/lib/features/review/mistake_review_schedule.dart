import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/storage/app_storage.dart';

/// Spaced-review schedule of one mistake card (keyed by the card's
/// `canonicalKey`), kept beside the existing 3-box mistake cards.
class MistakeSchedule {
  const MistakeSchedule({
    required this.step,
    required this.dueDay,
    required this.lastDay,
  });

  /// Index into [MistakeReviewScheduler.intervalsDays] of the interval that
  /// is running now; == intervalsDays.length once graduated.
  final int step;

  /// Local calendar day (`yyyy-mm-dd`) the card is due; null once graduated.
  final String? dueDay;

  /// Local calendar day of the last recorded result.
  final String lastDay;

  bool get graduated => dueDay == null;

  Map<String, dynamic> toJson() => {
        'step': step,
        'due': dueDay,
        'last': lastDay,
      };

  static MistakeSchedule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final step = raw['step'];
    final last = raw['last'];
    if (step is! int || last is! String) return null;
    final due = raw['due'];
    return MistakeSchedule(
      step: step,
      dueDay: due is String ? due : null,
      lastDay: last,
    );
  }
}

/// Pure +1 / +3 / +7 day spaced-review rules.
///
/// * First result for a card (solved or not): due tomorrow (+1 day).
/// * Solved cleanly when due: the next interval (+3, then +7 days); solved
///   when the +7 interval was due: graduated (no longer scheduled).
/// * Failed when due: back to +1 day.
/// * Any attempt before the due day changes nothing, so repeating a card
///   can't skip the waiting time (and never earns progress twice).
class MistakeReviewScheduler {
  const MistakeReviewScheduler._();

  static const List<int> intervalsDays = [1, 3, 7];

  static DateTime _day(DateTime t) {
    final l = t.toLocal();
    return DateTime(l.year, l.month, l.day);
  }

  static String dayKey(DateTime t) {
    final d = _day(t);
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  static DateTime? parseDay(String? key) {
    if (key == null) return null;
    final p = key.split('-');
    if (p.length != 3) return null;
    final y = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    final d = int.tryParse(p[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  static String _plusDays(DateTime now, int days) {
    final d = _day(now);
    return dayKey(DateTime(d.year, d.month, d.day + days));
  }

  static bool isDue(MistakeSchedule s, DateTime now) {
    final due = parseDay(s.dueDay);
    if (due == null) return false;
    return !_day(now).isBefore(due);
  }

  /// Next schedule after a result on [now].
  static MistakeSchedule record(
    MistakeSchedule? current, {
    required bool solvedCleanly,
    required DateTime now,
  }) {
    final today = dayKey(now);
    if (current == null) {
      return MistakeSchedule(
        step: 0,
        dueDay: _plusDays(now, intervalsDays[0]),
        lastDay: today,
      );
    }
    if (current.graduated || !isDue(current, now)) return current;
    if (!solvedCleanly) {
      return MistakeSchedule(
        step: 0,
        dueDay: _plusDays(now, intervalsDays[0]),
        lastDay: today,
      );
    }
    final next = current.step + 1;
    if (next >= intervalsDays.length) {
      return MistakeSchedule(
        step: intervalsDays.length,
        dueDay: null,
        lastDay: today,
      );
    }
    return MistakeSchedule(
      step: next,
      dueDay: _plusDays(now, intervalsDays[next]),
      lastDay: today,
    );
  }
}

/// Persisted schedules (SharedPreferences key [storageKey]).
class MistakeScheduleStore extends Notifier<Map<String, MistakeSchedule>> {
  static const String storageKey = 'review_mistake_schedule_v1';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  Map<String, MistakeSchedule> build() {
    final raw = ref.read(sharedPreferencesProvider).getString(storageKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, MistakeSchedule>{};
      for (final e in decoded.entries) {
        final s = MistakeSchedule.fromJson(e.value);
        if (s != null) out[e.key.toString()] = s;
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// Records a result for card [key]; returns the new schedule.
  MistakeSchedule record(String key, {required bool solvedCleanly, DateTime? now}) {
    final next = MistakeReviewScheduler.record(
      state[key],
      solvedCleanly: solvedCleanly,
      now: now ?? DateTime.now(),
    );
    if (identical(next, state[key])) return next;
    final updated = Map<String, MistakeSchedule>.from(state)..[key] = next;
    state = updated;
    _prefs.setString(
      storageKey,
      jsonEncode(updated.map((k, v) => MapEntry(k, v.toJson()))),
    );
    return next;
  }

  /// Card keys due on [now].
  Set<String> dueKeys([DateTime? now]) {
    final t = now ?? DateTime.now();
    return {
      for (final e in state.entries)
        if (MistakeReviewScheduler.isDue(e.value, t)) e.key,
    };
  }
}

final mistakeScheduleProvider =
    NotifierProvider<MistakeScheduleStore, Map<String, MistakeSchedule>>(
  MistakeScheduleStore.new,
);
