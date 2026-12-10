import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/lotus_components.dart';
import '../boss_catalog.dart';
import '../engine/boss_models.dart';
import '../widgets/boss_piece_art.dart';

const kBossFreePlayKey = 'boss_free_play_unlocked';

class BossMapScreen extends ConsumerStatefulWidget {
  const BossMapScreen({super.key});

  @override
  ConsumerState<BossMapScreen> createState() => _BossMapScreenState();
}

class _BossMapScreenState extends ConsumerState<BossMapScreen> {
  Future<void> _setFreePlay(bool value) async {
    await ref.read(sharedPreferencesProvider).setBool(kBossFreePlayKey, value);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final prefs = ref.watch(sharedPreferencesProvider);
    final freePlay = prefs.getBool(kBossFreePlayKey) ?? false;
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final surfaceElevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final totalStars = stats.totalBossStars;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop()
            ? null
            : IconButton(
                tooltip: isAr ? 'العودة' : 'Back',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => context.go('/play'),
              ),
        title: Text(isAr ? 'معارك الزعماء' : 'Boss Battles'),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 14),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: border.withValues(alpha: 0.8),
                width: 0.75,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.star_rounded,
                  color: AppColors.amber,
                  size: 16,
                ),
                const SizedBox(width: 4),
                Text(
                  '$totalStars/15',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: WideReadingColumn(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            LotusElevatedCard(
              padding: const EdgeInsets.all(18),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr
                        ? 'مواجهة خاصة ضد جيش الشطرنج الكامل'
                        : 'Asymmetric Battles vs Full 16-Piece Army',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isAr
                        ? 'اهزم كل مرحلة على المستوى السهل لفتح المرحلة التالية وجمع 15 نجمة.'
                        : 'Win each stage on Easy or higher to unlock the next Boss and collect all 15 stars.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (totalStars / 15.0).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: surfaceElevated,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Divider(
                    height: 1,
                    thickness: 0.75,
                    color: border.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.lock_open_rounded,
                        size: 18,
                        color: freePlay ? theme.colorScheme.primary : muted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'وضع التجربة الحرة (فتح كل الزعماء)'
                              : 'Free Play (Unlock all 5 stages)',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: freePlay,
                        onChanged: _setFreePlay,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final stage in BossCatalog.stages) ...[
              _BossStageCard(
                stage: stage,
                progress: stats.bossProgress[stage.id.wire] ??
                    BossStageProgress(unlocked: stage.order == 1),
                isUnlocked: freePlay || stats.isBossStageUnlocked(stage.id.wire),
                isArabic: isAr,
                onTap: () => _openStageSheet(
                  context,
                  stage: stage,
                  progress: stats.bossProgress[stage.id.wire] ??
                      BossStageProgress(unlocked: stage.order == 1),
                  isUnlocked:
                      freePlay || stats.isBossStageUnlocked(stage.id.wire),
                  isArabic: isAr,
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  void _openStageSheet(
    BuildContext context, {
    required BossStageMeta stage,
    required BossStageProgress progress,
    required bool isUnlocked,
    required bool isArabic,
  }) {
    if (!stage.isPlayableInCurrentBuild) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${stage.name(isArabic)} — ${stage.comingLabel(isArabic)}',
          ),
        ),
      );
      return;
    }
    if (!isUnlocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'اهزم المرحلة السابقة على المستوى السهل لفتح هذا الزعيم'
                : 'Win the previous stage on Easy to unlock this Boss',
          ),
        ),
      );
      return;
    }

    var selected = !progress.easyWon
        ? BossDifficulty.easy
        : !progress.mediumWon
            ? BossDifficulty.medium
            : BossDifficulty.hard;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final sheetTheme = Theme.of(ctx);
          final isDark = sheetTheme.brightness == Brightness.dark;
          final muted =
              isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
          final surfaceElevated = isDark
              ? AppColors.darkSurfaceElevated
              : AppColors.lightSurfaceElevated;
          final border =
              isDark ? AppColors.darkBorder : AppColors.lightBorder;
          final selectedIndex = BossDifficulty.values.indexOf(selected);
          final completed = switch (selected) {
            BossDifficulty.easy => progress.easyWon,
            BossDifficulty.medium => progress.mediumWon,
            BossDifficulty.hard => progress.hardWon,
          };
          final xp = switch (selected) {
            BossDifficulty.easy => '+100 XP',
            BossDifficulty.medium => '+200 XP',
            BossDifficulty.hard => '+350 XP',
          };

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (stage.heroAssetPath != null)
                        Container(
                          width: 56,
                          height: 56,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: surfaceElevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: border.withValues(alpha: 0.75),
                              width: 0.75,
                            ),
                          ),
                          child: BossPieceArt(
                            assetPath: stage.heroAssetPath!,
                            size: 44,
                            fallback: Icon(
                              Icons.shield_outlined,
                              color: sheetTheme.colorScheme.primary,
                              size: 32,
                            ),
                          ),
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${stage.order}. ${stage.name(isArabic)}',
                              style: sheetTheme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              stage.subtitle(isArabic),
                              style: sheetTheme.textTheme.bodySmall?.copyWith(
                                color: muted,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  LotusSegmentedTabs(
                    labels: isArabic
                        ? const ['سهل', 'متوسط', 'صعب']
                        : const ['Easy', 'Medium', 'Hard'],
                    selectedIndex: selectedIndex,
                    onChanged: (idx) => setSheetState(
                      () => selected = BossDifficulty.values[idx],
                    ),
                  ),
                  const SizedBox(height: 12),
                  LotusElevatedCard(
                    padding: const EdgeInsets.all(14),
                    radius: 14,
                    child: Row(
                      children: [
                        Icon(
                          completed
                              ? Icons.check_circle_rounded
                              : Icons.star_outline_rounded,
                          color: completed
                              ? AppColors.emerald
                              : sheetTheme.colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                BossCatalog.difficultyName(selected, isArabic),
                                style: sheetTheme.textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                BossCatalog.difficultyDesc(selected, isArabic),
                                style: sheetTheme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          completed
                              ? (isArabic ? 'مكتمل' : 'Earned')
                              : xp,
                          style: sheetTheme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: completed
                                ? AppColors.emerald
                                : sheetTheme.colorScheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      context.push(
                        '/boss-battles/play/${stage.id.wire}?difficulty=${selected.wire}',
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(isArabic ? 'ابدأ المعركة' : 'Start Battle'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BossStageCard extends StatelessWidget {
  const _BossStageCard({
    required this.stage,
    required this.progress,
    required this.isUnlocked,
    required this.isArabic,
    required this.onTap,
  });

  final BossStageMeta stage;
  final BossStageProgress progress;
  final bool isUnlocked;
  final bool isArabic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final surfaceElevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final locked = !isUnlocked || !stage.isPlayableInCurrentBuild;
    final stars = progress.stars;

    return Opacity(
      opacity: locked ? 0.62 : 1.0,
      child: LotusElevatedCard(
        padding: const EdgeInsets.all(14),
        radius: 18,
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: border.withValues(alpha: 0.75),
                  width: 0.75,
                ),
              ),
              child: stage.heroAssetPath != null
                  ? BossPieceArt(
                      assetPath: stage.heroAssetPath!,
                      size: 44,
                      fallback: Icon(
                        Icons.shield_outlined,
                        color: muted,
                        size: 28,
                      ),
                    )
                  : Icon(
                      Icons.lock_clock_rounded,
                      color: muted,
                      size: 28,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${stage.order}. ${stage.name(isArabic)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!stage.isPlayableInCurrentBuild)
                        Text(
                          stage.comingLabel(isArabic),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: muted,
                          ),
                        )
                      else if (!isUnlocked)
                        Icon(Icons.lock_rounded, size: 17, color: muted)
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(
                            3,
                            (i) => Icon(
                              i < stars
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 18,
                              color: i < stars
                                  ? AppColors.amber
                                  : theme.disabledColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    stage.subtitle(isArabic),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    stage.archetype(isArabic),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
