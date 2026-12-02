import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/chess_sound_service.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';
import '../../features/profile/ranks_and_badges.dart';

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
  }) async {
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    await sound.play(
      ChessSoundType.lessonDone,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    if (playVoice && settings.voiceCoachEnabled) {
      await sound.playVoiceClip(
        'lesson_complete',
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
    final isAr = ref.watch(settingsProvider).isArabic;
    final stats = ref.watch(userStatsProvider);
    final rank = rankForXp(stats.xp);
    final progress = progressToNextRank(stats.xp);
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
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [AppColors.emerald, AppColors.amber],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  size: 36,
                  color: Color(0xFF061E14),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isAr ? titleAr : titleEn,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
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
                      value: '${stats.currentDailyStreak}',
                      label: isAr ? 'السلسلة' : 'Streak',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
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
                        Icon(rank.icon, size: 18, color: rank.color),
                        const SizedBox(width: 6),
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
