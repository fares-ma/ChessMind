import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/motion/app_motion.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/lotus_components.dart';
import '../boss_catalog.dart';
import '../boss_controller.dart' show bossAdaptiveLossesKey, kBossFreePlayKey;
import '../characters/boss_character.dart';
import '../engine/boss_models.dart';
import '../nemesis_boss_generator.dart';

export '../boss_controller.dart' show kBossFreePlayKey;

class BossMapScreen extends ConsumerStatefulWidget {
  const BossMapScreen({
    super.key,
    this.initialStage,
    this.initialDifficulty,
  });

  /// Deep link `/boss-battles?stage=<stageId>[&difficulty=<tier>]`: opens
  /// this stage's sheet as soon as the map is shown.
  final BossStageId? initialStage;
  final BossDifficulty? initialDifficulty;

  @override
  ConsumerState<BossMapScreen> createState() => _BossMapScreenState();
}

class _BossMapScreenState extends ConsumerState<BossMapScreen> {
  @override
  void initState() {
    super.initState();
    final stageId = widget.initialStage;
    if (stageId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final stats = ref.read(userStatsProvider);
      final freePlay =
          ref.read(sharedPreferencesProvider).getBool(kBossFreePlayKey) ??
              false;
      final stage = BossCatalog.byId(stageId);
      _openStageSheet(
        context,
        stage: stage,
        progress: stats.bossProgress[stage.id.wire] ??
            BossStageProgress(unlocked: stage.order == 1),
        isUnlocked: freePlay || stats.isBossStageUnlocked(stage.id.wire),
        isArabic: ref.read(settingsProvider).isArabic,
        initialDifficulty: widget.initialDifficulty,
      );
    });
  }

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
                        ? 'اختر بطل العرش ليحمي ملكك الأبيض في مواجهة جيش العدو'
                        : 'Pair a Royal Defender Champion with your White King against the enemy army',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isAr
                        ? 'كل معركة تعلّمك فكرة تكتيكية. انتصر على السهل لفتح البطل التالي.'
                        : 'Each battle teaches one tactic. Win on Easy to unlock the next Champion.',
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
                  if (kDebugMode) ...[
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
                                ? 'وضع التجربة الحرة (فتح كل الأبطال)'
                                : 'Free Play (Unlock all 5 champions)',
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
                ],
              ),
            ),
            const SizedBox(height: 16),
            Builder(
              builder: (ctx) {
                final challenge = NemesisBossGenerator.generate(stats: stats);
                final stage = challenge.stage;
                final diffLabel = BossCatalog.difficultyName(
                  challenge.recommendedDifficulty,
                  isAr,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TactilePress(
                    pressedScale: 0.98,
                    child: Material(
                      key: const ValueKey('nemesis_boss_weekly_card'),
                      color: isDark
                          ? AppColors.darkSurface
                          : AppColors.lightSurface,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _openStageSheet(
                          context,
                          stage: stage,
                          progress: stats.bossProgress[stage.id.wire] ??
                              BossStageProgress(unlocked: stage.order == 1),
                          isUnlocked: true,
                          isWeeklyNemesis: true,
                          isArabic: isAr,
                          initialDifficulty: challenge.recommendedDifficulty,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: border,
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: surfaceElevated,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: border,
                                    width: 1.0,
                                  ),
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.shield_rounded,
                                    color: stage.accentColor,
                                    size: 26,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isAr
                                          ? 'تحدي الأسبوع · ${challenge.stage.name(isAr)}'
                                          : 'Weekly Nemesis · ${challenge.stage.name(false)}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      challenge.reason(isAr),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: muted,
                                        height: 1.3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: surfaceElevated,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: border,
                                    width: 0.9,
                                  ),
                                ),
                                child: Text(
                                  diffLabel,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            for (var i = 0; i < BossCatalog.stages.length; i++) ...[
              StaggeredEntrance(
                index: i,
                child: TactilePress(
                  pressedScale: 0.975,
                  child: _BossStageCard(
                    stage: BossCatalog.stages[i],
                    progress: stats.bossProgress[BossCatalog.stages[i].id.wire] ??
                        BossStageProgress(
                            unlocked: BossCatalog.stages[i].order == 1),
                    isUnlocked: freePlay ||
                        stats.isBossStageUnlocked(BossCatalog.stages[i].id.wire),
                    isArabic: isAr,
                    onTap: () => _openStageSheet(
                      context,
                      stage: BossCatalog.stages[i],
                      progress:
                          stats.bossProgress[BossCatalog.stages[i].id.wire] ??
                              BossStageProgress(
                                  unlocked: BossCatalog.stages[i].order == 1),
                      isUnlocked: freePlay ||
                          stats.isBossStageUnlocked(
                              BossCatalog.stages[i].id.wire),
                      isArabic: isAr,
                    ),
                  ),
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
    bool isWeeklyNemesis = false,
    BossDifficulty? initialDifficulty,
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
                ? 'انتصر في المرحلة السابقة على السهل لفتح هذا البطل'
                : 'Win the previous stage on Easy to unlock this Champion',
          ),
        ),
      );
      return;
    }

    // Adaptive default: the next tier not yet won; a strong player (rating
    // 1600+) with no star here starts on Medium. A deep link may override.
    final elo = ref.read(userStatsProvider).effectiveElo;
    var selected = initialDifficulty ??
        (!progress.easyWon
            ? (progress.stars == 0 && elo >= 1600
                ? BossDifficulty.medium
                : BossDifficulty.easy)
            : !progress.mediumWon
                ? BossDifficulty.medium
                : BossDifficulty.hard);
    final character = BossCharacters.forStage(stage.id);
    final prefs = ref.read(sharedPreferencesProvider);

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

          final sheetSurface =
              isDark ? AppColors.darkSurface : AppColors.lightSurface;
          final stageAccentFg = AppColors.ensureForegroundContrast(
            stage.accentColor,
            sheetSurface,
          );
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 66,
                              height: 66,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkSurfaceElevated
                                    : AppColors.lightSurfaceElevated,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: isDark
                                      ? AppColors.darkBorder
                                      : AppColors.lightBorder,
                                  width: 1.0,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.shield_rounded,
                                  color: stageAccentFg,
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
                                    style:
                                        sheetTheme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${isArabic ? 'ضد' : 'vs'} ${character.name(isArabic)} · ${stage.archetype(isArabic)}',
                                    style: sheetTheme.textTheme.labelMedium
                                        ?.copyWith(
                                      color: stageAccentFg,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    character.personality(isArabic),
                                    style: sheetTheme.textTheme.bodySmall
                                        ?.copyWith(
                                      color: muted,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _SheetFactRow(
                          leading: Icon(
                            Icons.school_outlined,
                            size: 20,
                            color: stageAccentFg,
                          ),
                          title:
                              '${isArabic ? 'الدرس' : 'Lesson'}: ${character.tacticInfo.name(isArabic)}',
                          body: character.tacticInfo.rule(isArabic),
                        ),
                        const SizedBox(height: 8),
                        _SheetFactRow(
                          leading: Icon(
                            Icons.auto_awesome_outlined,
                            size: 20,
                            color: stageAccentFg,
                          ),
                          title: isArabic ? 'قدرات بطلك' : 'Champion Abilities',
                          body: stage.subtitle(isArabic),
                        ),
                        const SizedBox(height: 18),
                        AnimatedSlidingPillTabs(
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
                                    ? AppColors.emeraldText(isDark)
                                    : sheetTheme.colorScheme.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      BossCatalog.difficultyName(
                                          selected, isArabic),
                                      style: sheetTheme.textTheme.titleSmall
                                          ?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      BossCatalog.difficultyDesc(
                                          selected, isArabic),
                                      style: sheetTheme.textTheme.bodySmall
                                          ?.copyWith(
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
                                      ? AppColors.emeraldText(isDark)
                                      : sheetTheme.colorScheme.primary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!(prefs.getBool(kBossFreePlayKey) ?? false) &&
                            (prefs.getInt(
                                  bossAdaptiveLossesKey(stage.id, selected),
                                ) ??
                                0) >=
                                2) ...[
                          const SizedBox(height: 8),
                          Text(
                            isArabic
                                ? 'خسرت هنا مرتين متتاليتين، لذلك لن يزيد الزعيم قوته في هذه المعركة.'
                                : 'You lost here twice in a row, so the boss will not power up this battle.',
                            style: sheetTheme.textTheme.bodySmall?.copyWith(
                              color: muted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      final nemesisSuffix = isWeeklyNemesis ? '&nemesis=1' : '';
                      context.push(
                        '/boss-battles/play/${stage.id.wire}?difficulty=${selected.wire}$nemesisSuffix',
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(isArabic ? 'ابدأ المعركة' : 'Start Battle'),
                  ),
                ),
              ],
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
    final baseSurface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final elevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final locked = !isUnlocked || !stage.isPlayableInCurrentBuild;
    final stars = progress.stars;
    final character = BossCharacters.forStage(stage.id);
    final accent = AppColors.ensureForegroundContrast(
      stage.accentColor,
      baseSurface,
    );

    return Opacity(
      opacity: locked ? 0.60 : 1.0,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: baseSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                width: 1.0,
              ),
              boxShadow: isDark
                  ? const []
                  : const [
                      BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: elevated,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color:
                          isDark ? AppColors.darkBorder : AppColors.lightBorder,
                      width: 1.0,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.shield_rounded,
                      color: accent,
                      size: 32,
                    ),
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
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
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
                      const SizedBox(height: 3),
                      Text(
                        isArabic
                            ? 'ضد ${character.name(true)} · تكتيك: ${character.tacticInfo.name(true)}'
                            : 'vs ${character.name(false)} · Tactic: ${character.tacticInfo.name(false)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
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
        ),
      ),
    );
  }
}

class _SheetFactRow extends StatelessWidget {
  const _SheetFactRow({
    required this.leading,
    required this.title,
    required this.body,
  });

  final Widget leading;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkTextMuted
        : AppColors.lightTextMuted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 24, height: 22, child: Center(child: leading)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: muted, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
