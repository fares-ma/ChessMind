import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/chess_sound_service.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';
import '../../features/profile/ranks_and_badges.dart';
import 'starburst_celebration.dart';

/// Celebratory post-session summary modal (Lotus / MAUI SessionSummaryPage parity).
class SessionSummaryDialog extends ConsumerWidget {
  const SessionSummaryDialog({
    super.key,
    required this.titleAr,
    required this.titleEn,
    required this.xpEarned,
    this.accuracyPct,
    this.correctCount,
    this.totalCount,
    this.subtitleAr,
    this.subtitleEn,
  });

  final String titleAr;
  final String titleEn;
  final int xpEarned;
  final double? accuracyPct;
  final int? correctCount;
  final int? totalCount;
  final String? subtitleAr;
  final String? subtitleEn;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    required String titleAr,
    required String titleEn,
    required int xpEarned,
    double? accuracyPct,
    int? correctCount,
    int? totalCount,
    String? subtitleAr,
    String? subtitleEn,
    bool playVoice = true,
    bool rankedUp = false,
    bool streakIncreased = false,
  }) async {
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    final sfxType = rankedUp
        ? ChessSoundType.rankUp
        : (streakIncreased
            ? ChessSoundType.streak
            : ChessSoundType.lessonDone);
    await sound.play(
      sfxType,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    if (playVoice && settings.voiceCoachEnabled) {
      final clipKey = rankedUp
          ? 'rank_up'
          : (streakIncreased ? 'streak_up' : 'lesson_complete');
      await sound.playVoiceClip(
        clipKey,
        isArabic: settings.isArabic,
        voiceEnabled: settings.voiceCoachEnabled,
      );
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => SessionSummaryDialog(
        titleAr: titleAr,
        titleEn: titleEn,
        xpEarned: xpEarned,
        accuracyPct: accuracyPct,
        correctCount: correctCount,
        totalCount: totalCount,
        subtitleAr: subtitleAr,
        subtitleEn: subtitleEn,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final forgivingStreak = stats.effectiveForgivingStreak;
    final rank = rankForXp(stats.xp);
    final progress = progressToNextRank(stats.xp);
    final accentPrimary = Theme.of(context).colorScheme.primary;
    final accentDeep =
        Color.lerp(accentPrimary, Colors.black, 0.22) ?? accentPrimary;
    final acc = accuracyPct ??
        (correctCount != null && totalCount != null && totalCount! > 0
            ? (correctCount! / totalCount!) * 100.0
            : null);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 124,
                height: 112,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    StarburstCelebrationOverlay(
                      enabled: !settings.reduceVisualEffects,
                      size: 120,
                      primaryColor: accentPrimary,
                      secondaryColor: AppColors.amber,
                    ),
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [accentPrimary, accentDeep],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: accentPrimary.withValues(alpha: 0.35),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.local_fire_department_rounded,
                        size: 38,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? '$forgivingStreak يوم متتالي'
                    : '$forgivingStreak Day Streak',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: accentPrimary,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                isAr ? titleAr : titleEn,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              if ((isAr ? subtitleAr : subtitleEn) != null) ...[
                const SizedBox(height: 6),
                Text(
                  (isAr ? subtitleAr : subtitleEn)!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).hintColor,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _MetricChip(
                      icon: Icons.star_rounded,
                      color: AppColors.amber,
                      value: '+$xpEarned XP',
                      label: isAr ? 'خبرة مكتسبة' : 'XP Earned',
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (acc != null)
                    Expanded(
                      child: _MetricChip(
                        icon: Icons.track_changes_rounded,
                        color: AppColors.emerald,
                        value: '${acc.round()}%',
                        label: isAr ? 'الدقة' : 'Accuracy',
                      ),
                    ),
                  if (acc != null) const SizedBox(width: 8),
                  Expanded(
                    child: _MetricChip(
                      icon: Icons.local_fire_department_rounded,
                      color: AppColors.orange,
                      value: '$forgivingStreak',
                      label: isAr ? 'السلسلة' : 'Streak',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _WeeklyStreakDotsRow(
                dailyActivity: stats.dailyActivity,
                isAr: isAr,
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: rank.color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: rank.color.withValues(alpha: 0.35)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        RankShieldEmblem(rank: rank, size: 32, active: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rank.title(isAr),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: rank.color,
                            ),
                          ),
                        ),
                        Text(
                          '${stats.xp} XP',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        valueColor: AlwaysStoppedAnimation(rank.color),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accentPrimary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(isAr ? 'متابعة التدريب' : 'Continue Training'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeeklyStreakDotsRow extends StatelessWidget {
  const _WeeklyStreakDotsRow({
    required this.dailyActivity,
    required this.isAr,
  });

  final Map<String, int> dailyActivity;
  final bool isAr;

  static String _weekdayShort(int weekday, bool isAr) {
    if (isAr) {
      return const ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'][weekday - 1];
    }
    return const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final theme = Theme.of(context);
    final accentPrimary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : const Color(0xFFF6F4F1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: List.generate(7, (i) {
          final day = today.subtract(Duration(days: 6 - i));
          final active = (dailyActivity[UserStats.dateKey(day)] ?? 0) > 0;
          final isToday = i == 6;
          return Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _weekdayShort(day.weekday, isAr),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                    color: isToday
                        ? accentPrimary
                        : theme.hintColor,
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? accentPrimary
                        : theme.dividerColor.withValues(alpha: 0.25),
                    border: isToday && !active
                        ? Border.all(
                            color: accentPrimary,
                            width: 1.5,
                          )
                        : null,
                  ),
                  child: active
                      ? Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: theme.colorScheme.onPrimary,
                        )
                      : null,
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              color: Theme.of(context).hintColor,
            ),
          ),
        ],
      ),
    );
  }
}
