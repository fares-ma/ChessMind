import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class PlayerRaritySpec {
  const PlayerRaritySpec({
    required this.tierIndex,
    required this.key,
    required this.nameAr,
    required this.nameEn,
    required this.accent,
    required this.secondary,
    required this.gamesReq,
    required this.streakReq,
    required this.masteryReq,
  });

  final int tierIndex;
  final String key;
  final String nameAr;
  final String nameEn;
  final Color accent;
  final Color secondary;
  final int gamesReq;
  final int streakReq;
  final int masteryReq;

  String name(bool isArabic) => isArabic ? nameAr : nameEn;
}

class PlayerRarityInfo {
  const PlayerRarityInfo({
    required this.tierIndex,
    required this.key,
    required this.nameAr,
    required this.nameEn,
    required this.accent,
    required this.secondary,
    required this.gamesCurrent,
    required this.gamesGoal,
    required this.streakCurrent,
    required this.streakGoal,
    required this.masteryCurrent,
    required this.masteryGoal,
    this.nextTierNameAr,
    this.nextTierNameEn,
  });

  final int tierIndex;
  final String key;
  final String nameAr;
  final String nameEn;
  final Color accent;
  final Color secondary;
  final int gamesCurrent;
  final int gamesGoal;
  final int streakCurrent;
  final int streakGoal;
  final int masteryCurrent;
  final int masteryGoal;
  final String? nextTierNameAr;
  final String? nextTierNameEn;

  String name(bool isArabic) => isArabic ? nameAr : nameEn;
  String? nextTierName(bool isArabic) =>
      isArabic ? nextTierNameAr : nextTierNameEn;
}

/// Computes the 6-tier Spectral Player Card Rarity (`Base` -> `Prismatic`)
/// and the `+1 / -1` forgiving daily streak.
class PlayerRarityCalculator {
  const PlayerRarityCalculator._();

  static const List<PlayerRaritySpec> specs = [
    PlayerRaritySpec(
      tierIndex: 0,
      key: 'base',
      nameAr: 'أساسي',
      nameEn: 'Base',
      accent: Color(0xFF8E97A6),
      secondary: Color(0xFF1A222D),
      gamesReq: 0,
      streakReq: 0,
      masteryReq: 0,
    ),
    PlayerRaritySpec(
      tierIndex: 1,
      key: 'bronze',
      nameAr: 'برونزي',
      nameEn: 'Bronze',
      accent: Color(0xFFCD7F32),
      secondary: Color(0xFF4A2E14),
      gamesReq: 3,
      streakReq: 2,
      masteryReq: 6,
    ),
    PlayerRaritySpec(
      tierIndex: 2,
      key: 'silver',
      nameAr: 'فضي',
      nameEn: 'Silver',
      accent: Color(0xFFCBD5E1),
      secondary: Color(0xFF334155),
      gamesReq: 8,
      streakReq: 5,
      masteryReq: 16,
    ),
    PlayerRaritySpec(
      tierIndex: 3,
      key: 'gold',
      nameAr: 'ذهبي',
      nameEn: 'Gold',
      accent: Color(0xFFE5C07B),
      secondary: Color(0xFF5C4518),
      gamesReq: 18,
      streakReq: 10,
      masteryReq: 35,
    ),
    PlayerRaritySpec(
      tierIndex: 4,
      key: 'blooming',
      nameAr: 'زمردي متفتح',
      nameEn: 'Blooming',
      accent: AppColors.emeraldNeon,
      secondary: Color(0xFF0E3D29),
      gamesReq: 35,
      streakReq: 18,
      masteryReq: 70,
    ),
    PlayerRaritySpec(
      tierIndex: 5,
      key: 'prismatic',
      nameAr: 'منشوري فاخر',
      nameEn: 'Prismatic',
      accent: AppColors.violet,
      secondary: Color(0xFF1A2B4C),
      gamesReq: 60,
      streakReq: 30,
      masteryReq: 120,
    ),
  ];

  static PlayerRarityInfo compute({
    required int totalGames,
    required int streakScore,
    required int masteryPointsTotal,
  }) {
    var achieved = 0;
    for (var i = 1; i < specs.length; i++) {
      final s = specs[i];
      if (totalGames >= s.gamesReq &&
          streakScore >= s.streakReq &&
          masteryPointsTotal >= s.masteryReq) {
        achieved = i;
      }
    }

    final cur = specs[achieved];
    final hasNext = achieved + 1 < specs.length;
    final goal = hasNext ? specs[achieved + 1] : cur;

    return PlayerRarityInfo(
      tierIndex: achieved,
      key: cur.key,
      nameAr: cur.nameAr,
      nameEn: cur.nameEn,
      accent: cur.accent,
      secondary: cur.secondary,
      gamesCurrent: totalGames,
      gamesGoal: goal.gamesReq,
      streakCurrent: streakScore,
      streakGoal: goal.streakReq,
      masteryCurrent: masteryPointsTotal,
      masteryGoal: goal.masteryReq,
      nextTierNameAr: hasNext ? goal.nameAr : null,
      nextTierNameEn: hasNext ? goal.nameEn : null,
    );
  }

  /// Forgiving streak: `+1` on active training days, `-1` per missed day (floor 0).
  static int computeForgivingStreak({
    required int currentScore,
    required String? lastTrainedDateKey,
    required String todayDateKey,
  }) {
    final safe = currentScore < 0 ? 0 : currentScore;
    if (lastTrainedDateKey == null || lastTrainedDateKey.trim().isEmpty) {
      return safe;
    }
    final last = DateTime.tryParse(lastTrainedDateKey.trim());
    final today = DateTime.tryParse(todayDateKey.trim());
    if (last == null || today == null) return safe;

    final lastUtc = DateTime.utc(last.year, last.month, last.day);
    final todayUtc = DateTime.utc(today.year, today.month, today.day);
    final deltaDays = todayUtc.difference(lastUtc).inDays;
    if (deltaDays <= 1) return safe;
    final missedDays = deltaDays - 1;
    return (safe - missedDays).clamp(0, 1000000);
  }

  /// Applies one training event on [todayDateKey] using the forgiving `+1/-1` model.
  static ({int score, String lastDate}) recordActiveDay({
    required int currentScore,
    required String? lastTrainedDateKey,
    required String todayDateKey,
  }) {
    if (lastTrainedDateKey == todayDateKey) {
      return (score: currentScore < 1 ? 1 : currentScore, lastDate: todayDateKey);
    }
    final decayed = computeForgivingStreak(
      currentScore: currentScore,
      lastTrainedDateKey: lastTrainedDateKey,
      todayDateKey: todayDateKey,
    );
    return (score: decayed + 1, lastDate: todayDateKey);
  }

  /// Whether yesterday can be recovered using the forgiving streak freeze/recovery
  /// (at most once per calendar day, only when yesterday had 0 activity and
  /// the user has an existing streak worth preserving/recovering).
  static bool canRecoverYesterday({
    required int streakScore,
    required String? lastTrainedDateKey,
    required String todayDateKey,
    required Map<String, int> dailyActivity,
    required String? lastRecoveryDateKey,
  }) {
    if (streakScore <= 0) return false;
    final today = DateTime.tryParse(todayDateKey.trim());
    if (today == null) return false;
    final todayUtc = DateTime.utc(today.year, today.month, today.day);
    String keyOf(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
    final yesterdayKey = keyOf(todayUtc.subtract(const Duration(days: 1)));
    final dayBeforeKey = keyOf(todayUtc.subtract(const Duration(days: 2)));

    // At most one recovery per rolling 7 days. Without this, a recovered
    // (fake-active) day made the next day recoverable too, so the streak could
    // grow every day with zero training.
    if (lastRecoveryDateKey != null) {
      final last = DateTime.tryParse(lastRecoveryDateKey.trim());
      if (last != null) {
        final lastUtc = DateTime.utc(last.year, last.month, last.day);
        if (todayUtc.difference(lastUtc).inDays < 7) return false;
      }
    }
    // Only a single missed day (yesterday) can be recovered, and only if the
    // user really trained the day before it.
    if ((dailyActivity[yesterdayKey] ?? 0) > 0) return false;
    if ((dailyActivity[dayBeforeKey] ?? 0) <= 0) return false;
    if (lastTrainedDateKey == null || lastTrainedDateKey.trim().isEmpty) {
      return false;
    }
    if (lastTrainedDateKey == yesterdayKey) return false;
    // Training today must not hide the recovery offer for yesterday.
    if (lastTrainedDateKey == todayDateKey) return true;
    final remaining = computeForgivingStreak(
      currentScore: streakScore,
      lastTrainedDateKey: lastTrainedDateKey,
      todayDateKey: todayDateKey,
    );
    return remaining > 0;
  }
}
