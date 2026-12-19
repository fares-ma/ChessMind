import 'dart:math' as math;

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

  /// Lotus Chess 4.0.6 achievement shield art (`assets/icons/achievements/`).
  String badgeAsset({required bool active}) =>
      'assets/icons/achievements/${id}_${active ? 'active' : 'inactive'}.webp';
}

const kChessRanks = <ChessRank>[
  ChessRank(
    id: 'starter',
    minXp: 0,
    titleAr: 'البادئ',
    titleEn: 'Starter',
    icon: Icons.shield_outlined,
    color: Color(0xFF6A87F0),
    stars: 1,
  ),
  ChessRank(
    id: 'beginner',
    minXp: 100,
    titleAr: 'مبتدئ',
    titleEn: 'Beginner',
    icon: Icons.shield_rounded,
    color: Color(0xFF1F9D5A),
    stars: 1,
  ),
  ChessRank(
    id: 'novice',
    minXp: 250,
    titleAr: 'هاوي',
    titleEn: 'Novice',
    icon: Icons.shield_rounded,
    color: Color(0xFF1E88B8),
    stars: 2,
  ),
  ChessRank(
    id: 'apprentice',
    minXp: 500,
    titleAr: 'متدرّب',
    titleEn: 'Apprentice',
    icon: Icons.shield_rounded,
    color: Color(0xFFC2408F),
    stars: 2,
  ),
  ChessRank(
    id: 'graduate',
    minXp: 900,
    titleAr: 'متمكّن',
    titleEn: 'Graduate',
    icon: Icons.shield_rounded,
    color: Color(0xFF8B5CC4),
    stars: 3,
  ),
  ChessRank(
    id: 'adept',
    minXp: 1400,
    titleAr: 'بارع',
    titleEn: 'Adept',
    icon: Icons.shield_rounded,
    color: Color(0xFF00876D),
    stars: 3,
  ),
  ChessRank(
    id: 'expert',
    minXp: 2100,
    titleAr: 'خبير',
    titleEn: 'Expert',
    icon: Icons.shield_rounded,
    color: Color(0xFFC9133B),
    stars: 3,
  ),
  ChessRank(
    id: 'master',
    minXp: 3000,
    titleAr: 'أستاذ',
    titleEn: 'Master',
    icon: Icons.workspace_premium_rounded,
    color: Color(0xFF0B5CAD),
    stars: 4,
  ),
  ChessRank(
    id: 'grandmaster',
    minXp: 4200,
    titleAr: 'أستاذ كبير',
    titleEn: 'Grandmaster',
    icon: Icons.emoji_events_rounded,
    color: Color(0xFF13803A),
    stars: 5,
  ),
  ChessRank(
    id: 'legend',
    minXp: 6000,
    titleAr: 'أسطورة',
    titleEn: 'Legend',
    icon: Icons.auto_awesome_rounded,
    color: Color(0xFFB8860B),
    stars: 5,
  ),
];

/// Rank shield emblem using the Lotus Chess 4.0.6 achievement art
/// (`assets/icons/achievements/<rank>_<active|inactive>.webp`), with the
/// original vector medallion as a fallback if the image cannot load.
class RankShieldEmblem extends StatelessWidget {
  const RankShieldEmblem({
    super.key,
    required this.rank,
    this.size = 44,
    this.active = true,
    this.useLotusArt = true,
  });

  final ChessRank rank;
  final double size;
  final bool active;

  /// When false, always paints the vector medallion (used by share previews
  /// that must not depend on image decoding).
  final bool useLotusArt;

  @override
  Widget build(BuildContext context) {
    final label = rank.title(Directionality.of(context) == TextDirection.rtl);
    if (!useLotusArt) {
      return Semantics(label: label, child: _buildVector(context));
    }
    return Semantics(
      label: label,
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          rank.badgeAsset(active: active),
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (context, _, _) => _buildVector(context),
        ),
      ),
    );
  }

  Widget _buildVector(BuildContext context) {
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
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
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

/// Minimum rank-XP equivalent granted by a verified or calibrated Elo rating,
/// so strong online players (e.g. Elo 2600+) don't appear as "Starter".
int rankFloorXpForElo(int? calibratedElo) {
  if (calibratedElo == null || calibratedElo < 400) return 0;
  if (calibratedElo >= 2800) return 6000;
  if (calibratedElo >= 2400) return 4200;
  if (calibratedElo >= 2100) return 3000;
  if (calibratedElo >= 1800) return 2100;
  if (calibratedElo >= 1500) return 1400;
  if (calibratedElo >= 1250) return 900;
  if (calibratedElo >= 1000) return 500;
  if (calibratedElo >= 700) return 250;
  return 100;
}

/// Effective progression XP used to derive display ranks across Train, Profile,
/// and Account Hub.
int effectiveRankXp({required int xp, int? calibratedElo}) =>
    math.max(xp, rankFloorXpForElo(calibratedElo));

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

  /// Lotus Chess 4.0.6 badge art for this achievement (`assets/icons/badges/`).
  String get artAsset =>
      'assets/icons/badges/${(_kAchievementArt[id] ?? _kDefaultArt).$1}.webp';

  /// Monochrome glyph art (tinted with the theme colour) vs full-colour art.
  bool get tintArt => (_kAchievementArt[id] ?? _kDefaultArt).$2;
}

const _kDefaultArt = ('medal_bronze', false);

/// achievement id -> (badge file, is a monochrome glyph to tint).
const _kAchievementArt = <String, (String, bool)>{
  'first_puzzle': ('medal_bronze', false),
  'puzzles_25': ('medal_silver', false),
  'puzzles_75': ('medal_gold', false),
  'streak_3': ('flame_new', false),
  'streak_7': ('flame_new', false),
  'rush_10': ('post_sprinter', true),
  'endgames_5': ('trophy_bronze', false),
  'endgames_16': ('trophy_gold', false),
  'courses_1': ('post_won', true),
  'checkpoint_1': ('trophy_silver', false),
  'repertoire_6': ('post_giant_slayer', true),
  'games_reviewed_3': ('post_marathon', true),
};

/// Full-colour (unlocked) or greyed-out (locked) achievement badge art.
class AchievementBadgeArt extends StatelessWidget {
  const AchievementBadgeArt({
    super.key,
    required this.achievement,
    required this.unlocked,
    this.size = 40,
  });

  final ChessAchievement achievement;
  final bool unlocked;
  final double size;

  static const _greyscale = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.55, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glyphColor = unlocked ? achievement.color : theme.hintColor;
    Widget art = Image.asset(
      achievement.artAsset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      color: achievement.tintArt ? glyphColor : null,
      colorBlendMode: achievement.tintArt ? BlendMode.srcIn : null,
      errorBuilder: (context, _, _) =>
          Icon(achievement.icon, color: glyphColor, size: size * 0.6),
    );
    if (!unlocked && !achievement.tintArt) {
      art = ColorFiltered(colorFilter: _greyscale, child: art);
    }
    return ExcludeSemantics(
      child: SizedBox(width: size, height: size, child: Center(child: art)),
    );
  }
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
    titleAr: 'باني الافتتاحيات',
    titleEn: 'Opening Architect',
    descAr: 'أضف 6 افتتاحيات إلى قائمتك',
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
