import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../data/puzzle_theme_catalog.dart';
import '../../data/puzzles_data.dart';

/// Attempts / clean solves of one puzzle theme.
class ThemeStat {
  const ThemeStat({this.attempts = 0, this.solved = 0});

  final int attempts;
  final int solved;

  /// Raw success rate (0..1); 0 when never attempted.
  double get rate => attempts == 0 ? 0 : solved / attempts;

  /// Laplace-smoothed rate used for ranking, so 0/1 is not "worse" than 3/10.
  double get smoothedRate => (solved + 1) / (attempts + 2);

  ThemeStat add({required bool solvedCleanly}) => ThemeStat(
        attempts: attempts + 1,
        solved: solved + (solvedCleanly ? 1 : 0),
      );

  Map<String, int> toJson() => {'a': attempts, 's': solved};

  factory ThemeStat.fromJson(Object? raw) {
    if (raw is! Map) return const ThemeStat();
    final a = (raw['a'] as num?)?.toInt() ?? 0;
    final s = (raw['s'] as num?)?.toInt() ?? 0;
    return ThemeStat(attempts: a < 0 ? 0 : a, solved: s.clamp(0, a < 0 ? 0 : a));
  }
}

/// Per-theme puzzle results, persisted locally (`puzzle_theme_stats_v1`).
/// Updated once per rated puzzle attempt (same rule as the puzzle rating).
class PuzzleThemeStatsNotifier extends Notifier<Map<String, ThemeStat>> {
  static const String prefsKey = 'puzzle_theme_stats_v1';

  @override
  Map<String, ThemeStat> build() {
    final raw = ref.read(sharedPreferencesProvider).getString(prefsKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return {
        for (final e in decoded.entries)
          if (canonicalPuzzleTheme(e.key.toString()) != null)
            canonicalPuzzleTheme(e.key.toString())!: ThemeStat.fromJson(e.value),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Records one rated attempt for every catalog theme of [puzzle].
  void recordPuzzle(ChessPuzzle puzzle, {required bool solvedCleanly}) {
    final themes = catalogThemesOf([...puzzle.effectiveTags, puzzle.theme]);
    if (themes.isEmpty) return;
    final next = Map<String, ThemeStat>.of(state);
    for (final t in themes) {
      next[t] = (next[t] ?? const ThemeStat()).add(solvedCleanly: solvedCleanly);
    }
    state = next;
    ref.read(sharedPreferencesProvider).setString(
          prefsKey,
          jsonEncode({for (final e in next.entries) e.key: e.value.toJson()}),
        );
  }
}

final puzzleThemeStatsProvider =
    NotifierProvider<PuzzleThemeStatsNotifier, Map<String, ThemeStat>>(
  PuzzleThemeStatsNotifier.new,
);

/// Result of [pickWeakestThemes].
class WeaknessPick {
  const WeaknessPick(this.themes, {required this.dataDriven});

  final List<String> themes;

  /// False when there was not enough history and themes were padded with
  /// untried core motifs.
  final bool dataDriven;
}

/// Core motifs used to pad a weakness session when history is thin.
const List<String> kWeaknessFallbackThemes = [
  'fork',
  'pin',
  'skewer',
  'discoveredAttack',
  'deflection',
  'intermezzo',
  'capturingDefender',
  'mate',
];

/// The [count] weakest themes by (smoothed) success rate among themes with at
/// least [minAttempts] attempts; ties go to the theme with more attempts.
/// Pads with the least-practised fallback motifs when history is thin.
WeaknessPick pickWeakestThemes(
  Map<String, ThemeStat> stats, {
  int count = 3,
  int minAttempts = 3,
}) {
  final qualified = stats.entries
      .where((e) => e.value.attempts >= minAttempts)
      .toList()
    ..sort((a, b) {
      final c = a.value.smoothedRate.compareTo(b.value.smoothedRate);
      if (c != 0) return c;
      final d = b.value.attempts.compareTo(a.value.attempts);
      return d != 0 ? d : a.key.compareTo(b.key);
    });
  final out = <String>[for (final e in qualified.take(count)) e.key];
  final dataDriven = out.length >= count;
  if (!dataDriven) {
    final pad = [
      // Attempted but below the threshold first (weakest first)…
      ...(stats.entries
              .where((e) => e.value.attempts > 0 && e.value.attempts < minAttempts)
              .toList()
            ..sort((a, b) => a.value.smoothedRate.compareTo(b.value.smoothedRate)))
          .map((e) => e.key),
      // …then untried core motifs.
      ...kWeaknessFallbackThemes.where((t) => (stats[t]?.attempts ?? 0) == 0),
      ...kWeaknessFallbackThemes,
    ];
    for (final t in pad) {
      if (out.length >= count) break;
      if (!out.contains(t)) out.add(t);
    }
  }
  return WeaknessPick(out, dataDriven: dataDriven);
}

/// Round-robin interleave of per-theme buckets (at most [perTheme] each),
/// skipping duplicate ids, so a session alternates motifs.
List<ChessPuzzle> interleaveThemeBuckets(
  List<List<ChessPuzzle>> buckets, {
  int perTheme = 4,
}) {
  final out = <ChessPuzzle>[];
  final seen = <String>{};
  final cursors = List<int>.filled(buckets.length, 0);
  final taken = List<int>.filled(buckets.length, 0);
  var progress = true;
  while (progress) {
    progress = false;
    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      while (taken[i] < perTheme && cursors[i] < b.length) {
        final p = b[cursors[i]++];
        if (seen.add(p.id)) {
          out.add(p);
          taken[i]++;
          progress = true;
          break;
        }
      }
    }
  }
  return out;
}

// ------------------------------------------------------------ daily puzzle

/// Today's daily puzzle completion, persisted so it survives restarts.
class DailyPuzzleProgress {
  const DailyPuzzleProgress({
    this.dateKey,
    this.puzzleId,
    this.solvedCleanly = false,
    this.revealed = false,
    this.streak = 0,
  });

  final String? dateKey;
  final String? puzzleId;
  final bool solvedCleanly;
  final bool revealed;

  /// Consecutive days with a completed daily puzzle.
  final int streak;

  bool isDoneOn(DateTime day) => dateKey == dailyDateKey(day);
}

String dailyDateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class DailyPuzzleProgressNotifier extends Notifier<DailyPuzzleProgress> {
  static const String kDate = 'daily_puzzle_done_date';
  static const String kId = 'daily_puzzle_done_id';
  static const String kClean = 'daily_puzzle_done_clean';
  static const String kRevealed = 'daily_puzzle_done_revealed';
  static const String kStreak = 'daily_puzzle_streak';

  @override
  DailyPuzzleProgress build() {
    final p = ref.read(sharedPreferencesProvider);
    return DailyPuzzleProgress(
      dateKey: p.getString(kDate),
      puzzleId: p.getString(kId),
      solvedCleanly: p.getBool(kClean) ?? false,
      revealed: p.getBool(kRevealed) ?? false,
      streak: p.getInt(kStreak) ?? 0,
    );
  }

  /// Marks today's daily puzzle done. The first result of the day is kept
  /// (re-solving it later does not upgrade a revealed attempt).
  void markDone(
    String puzzleId, {
    required bool solvedCleanly,
    bool revealed = false,
    DateTime? now,
  }) {
    final day = now ?? DateTime.now();
    final key = dailyDateKey(day);
    if (state.dateKey == key) return;
    final yesterday = dailyDateKey(day.subtract(const Duration(days: 1)));
    final streak = state.dateKey == yesterday ? state.streak + 1 : 1;
    state = DailyPuzzleProgress(
      dateKey: key,
      puzzleId: puzzleId,
      solvedCleanly: solvedCleanly && !revealed,
      revealed: revealed,
      streak: streak,
    );
    final p = ref.read(sharedPreferencesProvider);
    p.setString(kDate, key);
    p.setString(kId, puzzleId);
    p.setBool(kClean, state.solvedCleanly);
    p.setBool(kRevealed, revealed);
    p.setInt(kStreak, streak);
  }
}

final dailyPuzzleProgressProvider =
    NotifierProvider<DailyPuzzleProgressNotifier, DailyPuzzleProgress>(
  DailyPuzzleProgressNotifier.new,
);
