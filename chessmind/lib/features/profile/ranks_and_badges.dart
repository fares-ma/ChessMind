import 'package:flutter/material.dart';

import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';

class ChessRank {
  const ChessRank({
    required this.id,
    required this.minXp,
    required this.titleAr,
    required this.titleEn,
    required this.icon,
    required this.color,
  });

  final String id;
  final int minXp;
  final String titleAr;
  final String titleEn;
  final IconData icon;
  final Color color;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
}

const kChessRanks = <ChessRank>[
  ChessRank(
    id: 'pawn',
    minXp: 0,
    titleAr: 'جندي',
    titleEn: 'Pawn',
    icon: Icons.shield_outlined,
    color: Color(0xFF94A3B8),
  ),
  ChessRank(
    id: 'knight',
    minXp: 150,
    titleAr: 'فارس',
    titleEn: 'Knight',
    icon: Icons.bolt_rounded,
    color: AppColors.emerald,
  ),
  ChessRank(
    id: 'bishop',
    minXp: 400,
    titleAr: 'فيل',
    titleEn: 'Bishop',
    icon: Icons.auto_awesome_rounded,
    color: AppColors.teal,
  ),
  ChessRank(
    id: 'rook',
    minXp: 800,
    titleAr: 'رخ',
    titleEn: 'Rook',
    icon: Icons.account_balance_rounded,
    color: AppColors.sky,
  ),
  ChessRank(
    id: 'queen',
    minXp: 1400,
    titleAr: 'وزير',
    titleEn: 'Queen',
    icon: Icons.diamond_rounded,
    color: Color(0xFFA855F7),
  ),
  ChessRank(
    id: 'cm',
    minXp: 2200,
    titleAr: 'أستاذ مرشح',
    titleEn: 'Candidate Master',
    icon: Icons.military_tech_rounded,
    color: AppColors.amber,
  ),
  ChessRank(
    id: 'master',
    minXp: 3400,
    titleAr: 'أستاذ',
    titleEn: 'Master',
    icon: Icons.workspace_premium_rounded,
    color: AppColors.orange,
  ),
  ChessRank(
    id: 'gm',
    minXp: 5000,
    titleAr: 'أستاذ كبير',
    titleEn: 'Grandmaster',
    icon: Icons.emoji_events_rounded,
    color: Color(0xFFFACC15),
  ),
];

ChessRank rankForXp(int xp) {
  var current = kChessRanks.first;
  for (final rank in kChessRanks) {
    if (xp >= rank.minXp) {
      current = rank;
    } else {
      break;
    }
  }
  return current;
}

ChessRank? nextRankForXp(int xp) {
  for (final rank in kChessRanks) {
    if (xp < rank.minXp) {
      return rank;
    }
  }
  return null;
}

double progressToNextRank(int xp) {
  final current = rankForXp(xp);
  final next = nextRankForXp(xp);
  if (next == null) return 1.0;
  final span = next.minXp - current.minXp;
  if (span <= 0) return 1.0;
  return ((xp - current.minXp) / span).clamp(0.0, 1.0);
}

class ChessAchievement {
  const ChessAchievement({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.descAr,
    required this.descEn,
    required this.icon,
    required this.color,
    required this.isUnlocked,
  });

  final String id;
  final String titleAr;
  final String titleEn;
  final String descAr;
  final String descEn;
  final IconData icon;
  final Color color;
  final bool Function(UserStats stats) isUnlocked;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String description(bool isArabic) => isArabic ? descAr : descEn;
}

final kChessAchievements = <ChessAchievement>[
  ChessAchievement(
    id: 'first_puzzle',
    titleAr: 'أول لغز',
    titleEn: 'First Spark',
    descAr: 'حل لغزاً تكتيكياً واحداً على الأقل',
    descEn: 'Solve at least 1 tactical puzzle',
    icon: Icons.extension_rounded,
    color: AppColors.emerald,
    isUnlocked: (s) => s.puzzlesSolvedIds.isNotEmpty,
  ),
  ChessAchievement(
    id: 'puzzles_25',
    titleAr: 'صياد التكتيك',
    titleEn: 'Tactics Hunter',
    descAr: 'حل 25 لغزاً تكتيكياً',
    descEn: 'Solve 25 tactical puzzles',
    icon: Icons.gps_fixed_rounded,
    color: AppColors.teal,
    isUnlocked: (s) => s.puzzlesSolvedIds.length >= 25,
  ),
  ChessAchievement(
    id: 'puzzles_75',
    titleAr: 'عين الصقر',
    titleEn: 'Sharp Tactician',
    descAr: 'حل 75 لغزاً تكتيكياً',
    descEn: 'Solve 75 tactical puzzles',
    icon: Icons.psychology_rounded,
    color: AppColors.sky,
    isUnlocked: (s) => s.puzzlesSolvedIds.length >= 75,
  ),
  ChessAchievement(
    id: 'streak_3',
    titleAr: 'انطلاقة 3 أيام',
    titleEn: '3-Day Habit',
    descAr: 'حافظ على نشاط متواصل لمدة 3 أيام',
    descEn: 'Maintain a 3-day training streak',
    icon: Icons.local_fire_department_rounded,
    color: AppColors.amber,
    isUnlocked: (s) =>
        s.longestDailyStreak >= 3 || s.currentDailyStreak >= 3,
  ),
  ChessAchievement(
    id: 'streak_7',
    titleAr: 'أسبوع كامل',
    titleEn: 'Weekly Warrior',
    descAr: 'حافظ على نشاط متواصل لمدة 7 أيام',
    descEn: 'Maintain a 7-day training streak',
    icon: Icons.whatshot_rounded,
    color: AppColors.orange,
    isUnlocked: (s) =>
        s.longestDailyStreak >= 7 || s.currentDailyStreak >= 7,
  ),
  ChessAchievement(
    id: 'rush_10',
    titleAr: 'سرعة البرق',
    titleEn: 'Speed Demon',
    descAr: 'سجّل 10 نقاط أو أكثر في تحدي السرعة',
    descEn: 'Score 10+ in Puzzle Rush',
    icon: Icons.bolt_rounded,
    color: AppColors.amber,
    isUnlocked: (s) => s.puzzleRushBest >= 10,
  ),
  ChessAchievement(
    id: 'endgames_5',
    titleAr: 'متقن النهايات',
    titleEn: 'Endgame Apprentice',
    descAr: 'أتقن 5 تمارين في النهايات',
    descEn: 'Master 5 endgame drills',
    icon: Icons.flag_rounded,
    color: AppColors.emerald,
    isUnlocked: (s) => s.completedEndgameIds.length >= 5,
  ),
  ChessAchievement(
    id: 'endgames_16',
    titleAr: 'أستاذ النهايات',
    titleEn: 'Endgame Virtuoso',
    descAr: 'أتقن 16 تمريناً في النهايات',
    descEn: 'Master 16 endgame drills',
    icon: Icons.emoji_events_rounded,
    color: Color(0xFFFACC15),
    isUnlocked: (s) => s.completedEndgameIds.length >= 16,
  ),
  ChessAchievement(
    id: 'courses_1',
    titleAr: 'طالب مجتهد',
    titleEn: 'First Lesson',
    descAr: 'أكمل أول درس في مسار التعلّم',
    descEn: 'Complete your first course lesson',
    icon: Icons.menu_book_rounded,
    color: AppColors.sky,
    isUnlocked: (s) => s.completedLessonIds.isNotEmpty,
  ),
  ChessAchievement(
    id: 'checkpoint_1',
    titleAr: 'اجتياز التحدي',
    titleEn: 'Checkpoint Victor',
    descAr: 'اجتز نقطة تفتيش واحدة على الأقل',
    descEn: 'Pass at least 1 course checkpoint',
    icon: Icons.verified_rounded,
    color: AppColors.teal,
    isUnlocked: (s) => s.completedCheckpointIds.isNotEmpty,
  ),
  ChessAchievement(
    id: 'repertoire_6',
    titleAr: 'مبني الترسانة',
    titleEn: 'Opening Architect',
    descAr: 'أضف 6 خطوط افتتاحية إلى ترسانتك',
    descEn: 'Build 6 lines in your opening repertoire',
    icon: Icons.auto_stories_rounded,
    color: Color(0xFFA855F7),
    isUnlocked: (s) => s.repertoireLinesCount >= 6,
  ),
  ChessAchievement(
    id: 'games_reviewed_3',
    titleAr: 'محلل المباريات',
    titleEn: 'Game Analyst',
    descAr: 'راجع وحلّل 3 مباريات',
    descEn: 'Review and analyze 3 games',
    icon: Icons.analytics_rounded,
    color: AppColors.emeraldDark,
    isUnlocked: (s) => s.gamesReviewedCount >= 3,
  ),
];

List<ChessAchievement> unlockedAchievements(UserStats stats) =>
    kChessAchievements.where((a) => a.isUnlocked(stats)).toList();

class StreakDayCell {
  const StreakDayCell({
    required this.dateKey,
    required this.date,
    required this.count,
    required this.level,
  });

  final String dateKey;
  final DateTime date;
  final int count;
  final int level;
}

class StreakCalendarHelper {
  StreakCalendarHelper._();

  static int levelForCount(int count) {
    if (count <= 0) return 0;
    if (count == 1) return 1;
    if (count <= 3) return 2;
    if (count <= 6) return 3;
    return 4;
  }

  /// Builds [weeks] columns of 7 days ending on [now] (or today).
  static List<List<StreakDayCell>> buildWeeks(
    Map<String, int> activity, {
    int weeks = 16,
    DateTime? now,
  }) {
    if (weeks <= 0) return const [];
    final ref = now ?? DateTime.now();
    final endUtc = DateTime.utc(ref.year, ref.month, ref.day);
    final totalDays = weeks * 7;
    final startUtc = endUtc.subtract(Duration(days: totalDays - 1));

    final columns = <List<StreakDayCell>>[];
    for (var w = 0; w < weeks; w++) {
      final days = <StreakDayCell>[];
      for (var d = 0; d < 7; d++) {
        final day = startUtc.add(Duration(days: w * 7 + d));
        final key = UserStats.dateKey(day);
        final count = activity[key] ?? 0;
        days.add(
          StreakDayCell(
            dateKey: key,
            date: day,
            count: count,
            level: levelForCount(count),
          ),
        );
      }
      columns.add(days);
    }
    return columns;
  }
}
