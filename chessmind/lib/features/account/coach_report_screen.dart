import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../puzzles/puzzles_controller.dart';
import '../review/game_review_service.dart';
import 'guided_coach_plan.dart';

/// Auto-Generated Executive Coach Report (`/coach-report`).
/// Opens automatically when tapping the 3-game analysis notification or from Home.
/// Presents the player's Strengths (مزاياك), Weaknesses (عيوبك), Coach's Decision,
/// Priority Games to Review, and the Connected Guided Daily Chain.
class CoachReportScreen extends ConsumerWidget {
  const CoachReportScreen({super.key});

  Future<void> _executeStep(
    BuildContext context,
    WidgetRef ref,
    GuidedMissionStep step,
    PlayerGuidedPlan plan,
  ) async {
    final progressCtrl = ref.read(guidedChainProgressProvider.notifier);
    switch (step.id) {
      case 'fix_mistakes':
        await progressCtrl.markDone(step.id);
        if (context.mounted) context.push('/flashcards');
      case 'review_game':
        final game = plan.priorityGames.firstWhere(
          (g) => g.id == step.targetGameId,
          orElse: () => plan.priorityGames.first,
        );
        await progressCtrl.markDone(step.id);
        ref.read(reviewControllerProvider.notifier).analyzePgn(game.pgn);
        if (context.mounted) context.go('/games');
      case 'play_calibration':
        await progressCtrl.markDone(step.id);
        if (context.mounted) context.go('/play');
      case 'tactical_drills':
        final theme = step.puzzleTheme;
        if (theme != null && theme.isNotEmpty) {
          ref.read(puzzlesControllerProvider.notifier).selectTheme(theme);
        }
        await progressCtrl.markDone(step.id);
        if (context.mounted) context.push('/puzzles');
      case 'guided_lesson':
        await progressCtrl.markDone(step.id);
        if (context.mounted) context.go('/train');
      case 'weak_opening':
        await progressCtrl.markDone(step.id);
        if (context.mounted) context.push('/openings');
      default:
        await progressCtrl.markDone(step.id);
        if (context.mounted) context.go('/train');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final plan = ref.watch(playerGuidedPlanProvider);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final nextStep = plan.nextRequiredStep;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'تقرير المدرب وخطة اليوم' : 'Coach Report & Daily Plan',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'الإعدادات' : 'Settings',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: WideReadingColumn(
          maxWidth: 760,
          horizontalPadding: 18,
          child: ListView(
            padding: const EdgeInsets.only(top: 10, bottom: 36),
            children: [
              // 1) Executive Coach Decision Card
              LotusElevatedCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.emerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            color: AppColors.emerald,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAr
                                    ? 'مستواك: Elo ${plan.effectiveElo} • المرحلة ${plan.recommendedStage} من 14'
                                    : 'Level: Elo ${plan.effectiveElo} • Stage ${plan.recommendedStage} of 14',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isAr
                                    ? 'مبني تلقائياً على ${plan.analyzedGamesCount} مباراة (${plan.wins} فوز • ${plan.draws} تعادل • ${plan.losses} خسارة)'
                                    : 'Auto-built from ${plan.analyzedGamesCount} games (${plan.wins}W • ${plan.draws}D • ${plan.losses}L)',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      plan.coachDecision(isAr),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (nextStep != null) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _executeStep(context, ref, nextStep, plan),
                        icon: const Icon(Icons.play_arrow_rounded, size: 20),
                        label: Text(
                          '${nextStep.cta(isAr)} (${nextStep.stepNumber}/${plan.steps.length})',
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // 2) Strengths (مزاياك)
              LotusSectionHeader(
                title: isAr ? 'مزاياك (نقاط القوة)' : 'Your Strengths',
              ),
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in plan.strengths(isAr))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.emerald,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // 3) Weaknesses (عيوبك)
              LotusSectionHeader(
                title: isAr ? 'عيوبك (ما يجب إصلاحه الآن)' : 'Weaknesses to Fix Now',
              ),
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in plan.weaknesses(isAr))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: AppColors.amber,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // 4) Ordered Connected Daily Chain (سلسلة قرارات المدرب اليوم)
              LotusSectionHeader(
                title: isAr
                    ? 'سلسلة خطتك المقرّرة اليوم (${plan.completedStepsCount}/${plan.steps.length})'
                    : 'Your Assigned Daily Chain (${plan.completedStepsCount}/${plan.steps.length})',
              ),
              LotusGroupedList(
                children: [
                  for (final step in plan.steps)
                    LotusListRow(
                      icon: step.completed
                          ? Icons.check_circle_rounded
                          : (step.locked
                              ? Icons.lock_outline_rounded
                              : Icons.play_circle_filled_rounded),
                      iconColor: step.completed
                          ? AppColors.emerald
                          : (step.locked ? muted : AppColors.amber),
                      title: '${step.stepNumber}. ${step.title(isAr)}',
                      subtitle: step.locked
                          ? (isAr
                              ? 'تُفتح تلقائياً بعد إكمال الخطوة السابقة'
                              : 'Unlocks automatically after previous step')
                          : step.reason(isAr),
                      trailingText: step.completed
                          ? (isAr ? 'مكتمل' : 'Done')
                          : (step.locked
                              ? (isAr ? 'مقفول' : 'Locked')
                              : (isAr ? 'الآن' : 'Now')),
                      onTap: step.locked
                          ? () {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isAr
                                          ? 'أكمل الخطوة ${plan.nextRequiredStep?.stepNumber ?? 1} أولاً لإبقاء تدريبك مترابطاً (أو أوقف «التدريب التلقائي الموجّه» من الإعدادات).'
                                          : 'Finish Step ${plan.nextRequiredStep?.stepNumber ?? 1} first to follow the guided sequence (or turn off Guided Auto-Coach in Settings).',
                                    ),
                                  ),
                                );
                            }
                          : () => _executeStep(context, ref, step, plan),
                    ),
                ],
              ),

              // 5) Priority Games Auto-Selected for Review
              if (plan.priorityGames.isNotEmpty) ...[
                const SizedBox(height: 18),
                LotusSectionHeader(
                  title: isAr
                      ? 'المباريات المقرّر مراجعتها الآن'
                      : 'Priority Games Selected for Review',
                ),
                LotusGroupedList(
                  children: [
                    for (final g in plan.priorityGames)
                      LotusListRow(
                        icon: Icons.analytics_outlined,
                        title: '${g.white} ضد ${g.black}',
                        subtitle: '${g.result} • ${g.moveCount} ${isAr ? 'نقلة' : 'moves'}',
                        trailingText: isAr ? 'راجع الآن' : 'Review',
                        onTap: () {
                          ref.read(guidedChainProgressProvider.notifier).markDone('review_game');
                          ref.read(reviewControllerProvider.notifier).analyzePgn(g.pgn);
                          context.go('/games');
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
