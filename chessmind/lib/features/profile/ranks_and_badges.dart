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
    this.stars = 1,
  });

  final String id;
  final int minXp;
  final String titleAr;
  final String titleEn;
  final IconData icon;
  final Color color;
  final int stars;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
}

const kChessRanks = <ChessRank>[
  ChessRank(
    id: 'starter',
    minXp: 0,
    titleAr: 'البادئ',
    titleEn: 'Starter',
    icon: Icons.shield_outlined,
    color: Color(0xFF94A3B8),
    stars: 1,
  ),
  ChessRank(
    id: 'beginner',
    minXp: 100,
    titleAr: 'مبتدئ',
    titleEn: 'Beginner',
    icon: Icons.shield_rounded,
    color: Color(0xFF3B82F6),
    stars: 1,
  ),
  ChessRank(
    id: 'novice',
    minXp: 250,
    titleAr: 'هاوي',
    titleEn: 'Novice',
    icon: Icons.shield_rounded,
    color: Color(0xFF10B981),
    stars: 2,
  ),
  ChessRank(
    id: 'apprentice',
    minXp: 500,
    titleAr: 'متدرّب',
    titleEn: 'Apprentice',
    icon: Icons.shield_rounded,
    color: Color(0xFF14B8A6),
    stars: 2,
  ),
  ChessRank(
    id: 'graduate',
    minXp: 900,
    titleAr: 'متمكّن',
    titleEn: 'Graduate',
    icon: Icons.shield_rounded,
    color: Color(0xFF06B6D4),
    stars: 3,
  ),
  ChessRank(
    id: 'adept',
    minXp: 1400,
    titleAr: 'بارع',
    titleEn: 'Adept',
    icon: Icons.shield_rounded,
    color: Color(0xFF8B5CF6),
    stars: 3,
  ),
  ChessRank(
    id: 'expert',
    minXp: 2100,
    titleAr: 'خبير',
    titleEn: 'Expert',
    icon: Icons.shield_rounded,
    color: Color(0xFFC8143C),
    stars: 3,
  ),
  ChessRank(
    id: 'master',
    minXp: 3000,
    titleAr: 'أستاذ',
    titleEn: 'Master',
    icon: Icons.workspace_premium_rounded,
    color: Color(0xFFFF6A00),
    stars: 4,
  ),
  ChessRank(
    id: 'grandmaster',
    minXp: 4200,
    titleAr: 'أستاذ كبير',
    titleEn: 'Grandmaster',
    icon: Icons.emoji_events_rounded,
    color: Color(0xFFF59E0B),
    stars: 5,
  ),
  ChessRank(
    id: 'legend',
    minXp: 6000,
    titleAr: 'أسطورة',
    titleEn: 'Legend',
    icon: Icons.auto_awesome_rounded,
    color: Color(0xFFE11D48),
    stars: 5,
  ),
];

/// Vector shield medallion emblem matching Lotus Chess's 10-rank badges.
class RankShieldEmblem extends StatelessWidget {
  const RankShieldEmblem({
    super.key,
    required this.rank,
    this.size = 44,
    this.active = true,
  });

  final ChessRank rank;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final circleBg = active
        ? rank.color
        : (isDark ? const Color(0xFF2A3340) : const Color(0xFFE5E7EB));
    final shieldStroke = active
        ? const Color(0xFFFDE047)
        : (isDark ? const Color(0xFF4B5563) : const Color(0xFF9CA3AF));
    final shieldFill = active
        ? Color.lerp(rank.color, Colors.black, 0.16)!
        : (isDark ? const Color(0xFF374151) : const Color(0xFFD1D5DB));
    final starColor = active
        ? const Color(0xFFFDE047)
        : Colors.white.withValues(alpha: isDark ? 0.45 : 0.85);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: circleBg,
        boxShadow: active
            ? [
                BoxShadow(
                  color: rank.color.withValues(alpha: 0.28),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : const [],
      ),
      child: CustomPaint(
        painter: _RankShieldPainter(
          shieldFill: shieldFill,
          shieldStroke: shieldStroke,
          starColor: starColor,
          stars: rank.stars,
        ),
      ),
    );
  }
}

class _RankShieldPainter extends CustomPainter {
  const _RankShieldPainter({
    required this.shieldFill,
    required this.shieldStroke,
    required this.starColor,
    required this.stars,
  });

  final Color shieldFill;
  final Color shieldStroke;
  final Color starColor;
  final int stars;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final shield = Path()
      ..moveTo(w * 0.28, h * 0.24)
      ..lineTo(w * 0.72, h * 0.24)
      ..lineTo(w * 0.72, h * 0.52)
      ..quadraticBezierTo(w * 0.72, h * 0.70, w * 0.50, h * 0.78)
      ..quadraticBezierTo(w * 0.28, h * 0.70, w * 0.28, h * 0.52)
      ..close();

    canvas.drawPath(shield, Paint()..color = shieldFill);
    canvas.drawPath(
      shield,
      Paint()
        ..color = shieldStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.055).clamp(1.4, 2.8)
        ..strokeJoin = StrokeJoin.round,
    );

    // Top bar inside shield
    canvas.drawLine(
      Offset(w * 0.37, h * 0.33),
      Offset(w * 0.63, h * 0.33),
      Paint()
        ..color = starColor
        ..strokeWidth = (w * 0.045).clamp(1.2, 2.2)
        ..strokeCap = StrokeCap.round,
    );

    // Star dots arranged inside the shield
    final count = stars.clamp(1, 5);
    final dotR = (w * 0.042).clamp(1.2, 2.4);
    final starPaint = Paint()..color = starColor;
    if (count == 1) {
      canvas.drawCircle(Offset(w * 0.50, h * 0.51), dotR * 1.15, starPaint);
    } else if (count == 2) {
      canvas.drawCircle(Offset(w * 0.42, h * 0.51), dotR, starPaint);
      canvas.drawCircle(Offset(w * 0.58, h * 0.51), dotR, starPaint);
    } else if (count == 3) {
      canvas.drawCircle(Offset(w * 0.50, h * 0.45), dotR, starPaint);
      canvas.drawCircle(Offset(w * 0.41, h * 0.57), dotR, starPaint);
      canvas.drawCircle(Offset(w * 0.59, h * 0.57), dotR, starPaint);
    } else if (count == 4) {
      canvas.drawCircle(Offset(w * 0.42, h * 0.44), dotR * 0.9, starPaint);
      canvas.drawCircle(Offset(w * 0.58, h * 0.44), dotR * 0.9, starPaint);
      canvas.drawCircle(Offset(w * 0.42, h * 0.58), dotR * 0.9, starPaint);
      canvas.drawCircle(Offset(w * 0.58, h * 0.58), dotR * 0.9, starPaint);
    } else {
      canvas.drawCircle(Offset(w * 0.42, h * 0.43), dotR * 0.85, starPaint);
      canvas.drawCircle(Offset(w * 0.58, h * 0.43), dotR * 0.85, starPaint);
      canvas.drawCircle(Offset(w * 0.50, h * 0.51), dotR * 0.85, starPaint);
      canvas.drawCircle(Offset(w * 0.42, h * 0.59), dotR * 0.85, starPaint);
      canvas.drawCircle(Offset(w * 0.58, h * 0.59), dotR * 0.85, starPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RankShieldPainter oldDelegate) =>
      oldDelegate.shieldFill != shieldFill ||
      oldDelegate.shieldStroke != shieldStroke ||
      oldDelegate.starColor != starColor ||
      oldDelegate.stars != stars;
}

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
    titleAr: 'باني الترسانة',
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
