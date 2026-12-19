import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/chess_sound_service.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';
import '../../features/profile/ranks_and_badges.dart';

/// Calm, single-card matte post-session summary modal.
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
    final rankXp = effectiveRankXp(
      xp: stats.xp,
      calibratedElo: stats.placementEstimatedElo,
    );
    final rank = rankForXp(rankXp);
    final progress = progressToNextRank(rankXp);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accentPrimary = theme.colorScheme.primary;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final elevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final acc = accuracyPct ??
        (correctCount != null && totalCount != null && totalCount! > 0
            ? (correctCount! / totalCount!) * 100.0
            : null);

    final summaryParts = <String>[
      '+$xpEarned XP',
      if (acc != null) '${isAr ? 'الدقة' : 'Accuracy'} ${acc.round()}%',
      isAr ? 'السلسلة $forgivingStreak' : '$forgivingStreak-day streak',
    ];

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accentPrimary.withValues(alpha: 0.14),
                ),
                child: Icon(
                  Icons.check_rounded,
                  size: 30,
                  color: accentPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isAr ? titleAr : titleEn,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if ((isAr ? subtitleAr : subtitleEn) != null) ...[
                const SizedBox(height: 4),
                Text(
                  (isAr ? subtitleAr : subtitleEn)!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ],
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: elevated,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(
                      summaryParts.join('  ·  '),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        RankShieldEmblem(rank: rank, size: 26, active: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rank.title(isAr),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Text(
                          '$rankXp XP',
                          style: TextStyle(
                            fontSize: 12,
                            color: muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                        valueColor: AlwaysStoppedAnimation(accentPrimary),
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
                    foregroundColor: theme.colorScheme.onPrimary,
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
