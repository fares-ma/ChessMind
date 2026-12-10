import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/courses_data.dart';
import '../../data/endgames_data.dart';
import '../../data/lotus_courses_loader.dart';
import '../../data/openings_data.dart';
import '../account/connect_accounts_sheet.dart';
import '../account/guided_coach_plan.dart';
import '../account/player_calibration_service.dart';
import '../courses/courses_controller.dart';
import '../courses/courses_screen.dart';
import '../courses/lotus_lesson_player.dart';
import '../endgames/endgames_screen.dart';
import '../openings/dynamic_opening_course_service.dart';
import '../openings/openings_controller.dart';
import '../profile/ranks_and_badges.dart';
import '../puzzles/puzzles_controller.dart';
import '../puzzles/puzzles_screen.dart';
import '../review/game_review_service.dart';

/// Tab 1: Lotus-Inspired Board-First Learn Home.
/// - Clean top header with Streak pill, Tools icon, and circular Profile avatar.
/// - 4 colorful mode pills: Foundations | Openings | Puzzles | Endgames.
/// - Foundations, Openings, and Endgames render full-color winding stepping-stone paths;
///   Puzzles opens directly into the interactive puzzle board.
class TrainHomeScreen extends ConsumerStatefulWidget {
  const TrainHomeScreen({super.key});

  @override
  ConsumerState<TrainHomeScreen> createState() => _TrainHomeScreenState();
}

class _TrainHomeScreenState extends ConsumerState<TrainHomeScreen> {
  int _subTab = 0;

  void _openToolsSheet(
    BuildContext context,
    bool isAr,
    int mistakeCount, {
    required bool isCalibrated,
  }) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAr ? 'أدوات التدريب والمدرب' : 'Training Tools & Coach',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              LotusGroupedList(
                children: [
                  LotusListRow(
                    icon: Icons.public_rounded,
                    iconColor: AppColors.emerald,
                    title: isAr ? 'اللعب المباشر (أونلاين)' : 'Live Online Multiplayer',
                    subtitle: isAr
                        ? 'غرف خاصة، تحدي الأصدقاء، وبحث سريع'
                        : 'Private rooms, friend challenges & quick pairing',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.push('/multiplayer');
                    },
                  ),
                  LotusListRow(
                    icon: Icons.auto_awesome_rounded,
                    iconColor: Theme.of(ctx).colorScheme.primary,
                    title: isAr
                        ? 'خطة المدرب اليومية والتقرير'
                        : 'Today’s Coach Plan & Report',
                    subtitle: isAr
                        ? 'خطة مذاكرتك الشخصية وتحليل نقاط القوة والضعف'
                        : 'Personalized daily training steps & full diagnosis',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.push('/coach-report');
                    },
                  ),
                  LotusListRow(
                    icon: Icons.link_rounded,
                    iconColor: AppColors.sectionPuzzles,
                    title: isAr
                        ? 'ربط Chess.com أو Lichess'
                        : 'Link Chess.com or Lichess',
                    subtitle: isAr
                        ? 'ضبط مستواك تلقائياً وسحب آخر مبارياتك'
                        : 'Auto-calibrate your stage & sync recent games',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      ConnectAccountsSheet.show(
                        context,
                        initialPlatform: 'chesscom',
                      );
                    },
                  ),
                  LotusListRow(
                    icon: Icons.style_outlined,
                    title: isAr ? 'بطاقات أخطائك' : 'Mistake Flashcards',
                    subtitle: isAr
                        ? 'تدرّب على الفرص الضائعة من مبارياتك الحقيقية'
                        : 'Drill missed tactics from your real games',
                    trailingText: '$mistakeCount',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.push('/flashcards');
                    },
                  ),
                  LotusListRow(
                    icon: Icons.visibility_outlined,
                    title: isAr ? 'رؤية الرقعة السريعة' : 'Board Vision',
                    subtitle: isAr
                        ? 'تحدي 30 ثانية لتمييز المربعات فوراً'
                        : '30-second square recognition speed drill',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.push('/board-vision');
                    },
                  ),
                  LotusListRow(
                    icon: Icons.biotech_outlined,
                    title: isAr ? 'مختبر المواقف (FEN)' : 'Position Lab (FEN)',
                    subtitle: isAr
                        ? 'تحليل أي موقف مخصّص ضد Stockfish'
                        : 'Analyze any custom position with Stockfish',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.push('/position-lab');
                    },
                  ),
                  if (!isCalibrated)
                    LotusListRow(
                      icon: Icons.quiz_outlined,
                      title: isAr ? 'اختبار تحديد المستوى' : 'Placement Test',
                      subtitle: isAr
                          ? '8 مواقف سريعة لضبط مرحلتك على السلم'
                          : '8 quick positions to calibrate your stage',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context.push('/placement');
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final lotusDb = ref.watch(lotusCoursesDatabaseProvider).value;

    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final accent = settings.accentTheme;

    return Scaffold(
      body: SafeArea(
        child: WideReadingColumn(
          maxWidth: 760,
          horizontalPadding: 0,
          child: Column(
            children: [
              // Clean Lotus Top Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Row(
                  children: [
                    if (!isWide) ...[
                      ChessMindBrandLogo(
                        size: 32,
                        iconOption: settings.appIcon,
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        isAr ? 'تعلّم' : 'Learn',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    _TopPillButton(
                      icon: Icons.local_fire_department_rounded,
                      iconColor: theme.colorScheme.primary,
                      label: '${stats.effectiveForgivingStreak}',
                      onTap: () => context.push('/profile'),
                    ),
                    const SizedBox(width: 8),
                    _TopCircleIconButton(
                      icon: Icons.grid_view_outlined,
                      onTap: () => _openToolsSheet(
                        context,
                        isAr,
                        stats.activeMistakeCardsCount,
                        isCalibrated: stats.placementCompleted ||
                            stats.placementEstimatedElo != null ||
                            settings.lichessUsername.isNotEmpty ||
                            settings.chessComUsername.isNotEmpty,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _TopCircleIconButton(
                      icon: Icons.person_outline_rounded,
                      onTap: () => context.push('/account'),
                    ),
                  ],
                ),
              ),

              // 4-Pillar Section Switcher
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: LotusSegmentedTabs(
                  labels: isAr
                      ? const ['الأساسيات', 'الافتتاحيات', 'ألغاز', 'نهايات']
                      : const ['Foundations', 'Openings', 'Puzzles', 'Endgames'],
                  selectedIndex: _subTab,
                  activeColors: [
                    accent.sectionColor(LotusSection.foundations, isDark: isDark),
                    accent.sectionColor(LotusSection.openings, isDark: isDark),
                    accent.sectionColor(LotusSection.puzzles, isDark: isDark),
                    accent.sectionColor(LotusSection.endgames, isDark: isDark),
                  ],
                  onChanged: (idx) => setState(() => _subTab = idx),
                ),
              ),
              const SizedBox(height: 10),

              // Active Mode View
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey(_subTab),
                    child: switch (_subTab) {
                      0 => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _LotusSnakeLadderView(
                            isAr: isAr,
                            accent: accent,
                            xp: stats.xp,
                            lotusDb: lotusDb,
                            completedIds: stats.completedLessonIds,
                            effectiveElo: stats.effectiveElo,
                            isCalibrated: stats.placementCompleted ||
                                stats.placementEstimatedElo != null ||
                                settings.lichessUsername.isNotEmpty ||
                                settings.chessComUsername.isNotEmpty,
                          ),
                        ),
                      1 => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _OpeningsSnakeView(
                            isAr: isAr,
                            accent: accent,
                          ),
                        ),
                      2 => const PuzzlesScreen(embedded: true),
                      _ => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _EndgamesSnakeView(
                            isAr: isAr,
                            accent: accent,
                          ),
                        ),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rank Progress Card matching Lotus Chess `2_Course.png` top card.
class _LotusRankProgressCard extends StatelessWidget {
  const _LotusRankProgressCard({
    required this.xp,
    required this.isAr,
    required this.onPrevStage,
    required this.onNextStage,
    required this.onOpenProfile,
  });

  final int xp;
  final bool isAr;
  final VoidCallback? onPrevStage;
  final VoidCallback? onNextStage;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final currentRank = rankForXp(xp);
    final nextRank = nextRankForXp(xp);
    final progress = progressToNextRank(xp);

    final startColor = currentRank.color;
    final endColor = nextRank?.color ?? currentRank.color;

    return LotusElevatedCard(
      onTap: onOpenProfile,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      radius: 20,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'الرتبة الحالية' : 'Current Rank',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      currentRank.title(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: 16.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      isAr ? 'الرتبة التالية' : 'Next Rank',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      nextRank?.title(isAr) ?? (isAr ? 'الأعلى' : 'Max'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 16.5,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _MiniChevronButton(
                icon: isAr
                    ? Icons.chevron_right_rounded
                    : Icons.chevron_left_rounded,
                onTap: onPrevStage,
                muted: muted,
              ),
              const SizedBox(width: 4),
              RankShieldEmblem(
                rank: currentRank,
                size: 40,
                active: true,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final trackW = constraints.maxWidth;
                      final thumbLeft =
                          ((trackW - 22) * progress.clamp(0.08, 0.92))
                              .clamp(0.0, math.max(0.0, trackW - 22))
                              .toDouble();
                      return SizedBox(
                        height: 24,
                        child: Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [
                            Container(
                              height: 3,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkBorder
                                    : AppColors.lightSurfaceElevated,
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                            FractionallySizedBox(
                              widthFactor: progress.clamp(0.18, 1.0),
                              child: Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [startColor, endColor],
                                  ),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                            PositionedDirectional(
                              start: thumbLeft,
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(7),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [startColor, endColor],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: startColor.withValues(alpha: 0.28),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              RankShieldEmblem(
                rank: nextRank ?? currentRank,
                size: 40,
                active: nextRank == null,
              ),
              const SizedBox(width: 4),
              _MiniChevronButton(
                icon: isAr
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                onTap: onNextStage,
                muted: muted,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniChevronButton extends StatelessWidget {
  const _MiniChevronButton({
    required this.icon,
    required this.onTap,
    required this.muted,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          icon,
          size: 20,
          color: onTap == null ? muted.withValues(alpha: 0.32) : muted,
        ),
      ),
    );
  }
}

/// Foundations Winding Path (clean Rank Card -> Saturated Violet Banner -> Path).
class _LotusSnakeLadderView extends ConsumerStatefulWidget {
  const _LotusSnakeLadderView({
    required this.isAr,
    required this.accent,
    required this.xp,
    required this.lotusDb,
    required this.completedIds,
    required this.effectiveElo,
    required this.isCalibrated,
  });

  final bool isAr;
  final AppAccentTheme accent;
  final int xp;
  final LotusCoursesDatabase? lotusDb;
  final Set<String> completedIds;
  final int effectiveElo;
  final bool isCalibrated;

  @override
  ConsumerState<_LotusSnakeLadderView> createState() =>
      _LotusSnakeLadderViewState();
}

class _LotusSnakeLadderViewState extends ConsumerState<_LotusSnakeLadderView> {
  int? _manualChapterIndex;

  void _openChapterPicker(
    BuildContext context, {
    required List<_LadderChapter> allChapters,
    required int recommendedIdx,
    required int currentIdx,
  }) {
    final isAr = widget.isAr;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final maxH = (MediaQuery.sizeOf(ctx).height * 0.76).clamp(360.0, 620.0);
        return SizedBox(
          height: maxH,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr
                      ? 'جميع أقسام الأساسيات (${allChapters.length})'
                      : 'All Foundations Sections (${allChapters.length})',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.isCalibrated
                      ? (isAr
                          ? 'مستواك المعاير: Elo ${widget.effectiveElo} — القسم المقترح ${recommendedIdx + 1}'
                          : 'Calibrated Elo ${widget.effectiveElo} — Recommended Section ${recommendedIdx + 1}')
                      : (isAr
                          ? 'اختر أي قسم للانتقال إليه مباشرة'
                          : 'Pick any section to jump right in'),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: ListView.separated(
                    itemCount: allChapters.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final ch = allChapters[idx];
                      final isSelected = idx == currentIdx;
                      final isRecommended =
                          widget.isCalibrated && idx == recommendedIdx;
                      final bracket =
                          PlayerCalibrationService.eloBracketForChapter(idx);

                      return LotusElevatedCard(
                        onTap: () {
                          setState(() => _manualChapterIndex = idx);
                          Navigator.of(ctx).pop();
                        },
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        radius: 16,
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : (isDark
                                        ? AppColors.darkSurfaceElevated
                                        : AppColors.lightSurfaceElevated),
                              ),
                              child: Text(
                                '${idx + 1}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: isSelected
                                      ? theme.colorScheme.onPrimary
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ch.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$bracket • ${ch.completedCount}/${ch.nodes.length}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isRecommended)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      AppColors.emerald.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  isAr ? 'مستواك' : 'Your Level',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.emerald,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allChapters = _buildLadderChapters(
      isAr,
      widget.lotusDb,
      widget.completedIds,
    );
    if (allChapters.isEmpty) return const SizedBox.shrink();

    final recommendedIdx = widget.isCalibrated
        ? PlayerCalibrationService.recommendedChapterIndexForElo(
            widget.effectiveElo,
            totalChapters: allChapters.length,
          )
        : 0;
    final startIdx =
        (_manualChapterIndex ?? recommendedIdx).clamp(0, allChapters.length - 1);
    final currentChapter = allChapters[startIdx];

    String? activeNodeId;
    _LadderNode? activeNode;
    for (final node in currentChapter.nodes) {
      if (!node.completed) {
        activeNodeId = node.id;
        activeNode = node;
        break;
      }
    }
    activeNode ??=
        currentChapter.nodes.isNotEmpty ? currentChapter.nodes.first : null;
    activeNodeId ??= activeNode?.id;

    final plan = ref.watch(playerGuidedPlanProvider);
    final stats = ref.watch(userStatsProvider);
    final nextStep = plan.nextRequiredStep;

    final sectionBg = widget.accent
        .sectionColor(LotusSection.foundations, isDark: isDark);
    final sectionBgDeep = widget.accent
        .sectionColorDeep(LotusSection.foundations, isDark: isDark);

    final eloBracket = PlayerCalibrationService.eloBracketForChapter(startIdx);
    final hasPrev = startIdx > 0;
    final hasNext = startIdx + 1 < allChapters.length;

    void runDailyStep(GuidedMissionStep step) {
      switch (step.id) {
        case 'fix_mistakes':
          context.push('/flashcards');
        case 'review_game':
          if (plan.priorityGames.isNotEmpty) {
            final game = plan.priorityGames.firstWhere(
              (g) => g.id == step.targetGameId,
              orElse: () => plan.priorityGames.first,
            );
            ref.read(reviewControllerProvider.notifier).analyzePgn(game.pgn);
          }
          context.go('/games');
        case 'play_calibration':
          context.go('/play');
        case 'tactical_drills':
          final themeId = step.puzzleTheme;
          if (themeId != null && themeId.isNotEmpty) {
            ref.read(puzzlesControllerProvider.notifier).selectTheme(themeId);
          }
          context.push('/puzzles');
        case 'guided_lesson':
          if (activeNode != null) {
            _launchNode(context, ref, activeNode);
          } else {
            context.push('/coach-report');
          }
        case 'weak_opening':
          context.push('/openings');
        default:
          context.push('/coach-report');
      }
    }

    return ListView(
      padding: const EdgeInsets.only(top: 2, bottom: 44),
      children: [
        _LotusRankProgressCard(
          xp: widget.xp,
          isAr: isAr,
          onPrevStage: hasPrev
              ? () => setState(() => _manualChapterIndex = startIdx - 1)
              : null,
          onNextStage: hasNext
              ? () => setState(() => _manualChapterIndex = startIdx + 1)
              : null,
          onOpenProfile: () => context.push('/profile'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 6),
          child: LotusElevatedCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            radius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      size: 18,
                      color: nextStep == null
                          ? AppColors.emerald
                          : sectionBg,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isAr ? 'تمرينك اليومي' : "Today's Workout",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: sectionBg.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${plan.completedStepsCount}/${plan.steps.length}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: sectionBg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => context.push('/coach-report'),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          isAr ? 'تقرير' : 'Report',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: sectionBg,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        nextStep != null
                            ? nextStep.title(isAr)
                            : (isAr
                                ? 'اكتملت خطة اليوم — أحسنت!'
                                : "Today's plan complete — well done!"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.darkText
                              : AppColors.lightText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: nextStep != null
                          ? () => runDailyStep(nextStep)
                          : () => context.push('/coach-report'),
                      style: FilledButton.styleFrom(
                        backgroundColor: nextStep != null
                            ? sectionBg
                            : AppColors.emerald,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        nextStep != null
                            ? (isAr ? 'ابدأ التمرين' : 'Start Step')
                            : (isAr ? 'عرض' : 'View'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
                if (stats.canRecoverYesterdayStreak) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: () => ref
                          .read(userStatsProvider.notifier)
                          .recoverYesterdayStreak(),
                      icon: const Icon(
                        Icons.local_fire_department_rounded,
                        size: 16,
                        color: AppColors.amber,
                      ),
                      label: Text(
                        isAr
                            ? 'استعادة سلسلة الأمس'
                            : "Recover Yesterday's Streak",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.amber,
                        side: BorderSide(
                          color: AppColors.amber.withValues(alpha: 0.55),
                        ),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        _SectionBanner(
          eyebrow: isAr
              ? 'الأساسيات، القسم ${startIdx + 1} • $eloBracket'
              : 'FOUNDATIONS, SECTION ${startIdx + 1} • $eloBracket',
          title: currentChapter.title,
          progressLabel:
              '${currentChapter.completedCount}/${currentChapter.nodes.length}',
          color: sectionBg,
          colorDeep: sectionBgDeep,
          onTap: () => _openChapterPicker(
            context,
            allChapters: allChapters,
            recommendedIdx: recommendedIdx,
            currentIdx: startIdx,
          ),
        ),
        const SizedBox(height: 18),
        _SnakeChapterPath(
          nodes: currentChapter.nodes
              .map(
                (n) => _SnakeNode(
                  id: n.id,
                  title: n.title,
                  completed: n.completed,
                  isPractice: n.isPractice,
                  onTap: () => _launchNode(context, ref, n),
                ),
              )
              .toList(growable: false),
          activeNodeId: activeNodeId,
          sectionColor: sectionBg,
          sectionColorDeep: sectionBgDeep,
          accent: widget.accent,
          isAr: isAr,
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasPrev) ...[
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _manualChapterIndex = startIdx - 1),
                icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                label: Text(isAr ? 'القسم السابق' : 'Previous'),
              ),
              const SizedBox(width: 10),
            ],
            if (hasNext)
              FilledButton.icon(
                onPressed: () =>
                    setState(() => _manualChapterIndex = startIdx + 1),
                icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                label: Text(
                  isAr
                      ? 'القسم التالي (${startIdx + 2})'
                      : 'Next Section (${startIdx + 2})',
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: () => _openChapterPicker(
                  context,
                  allChapters: allChapters,
                  recommendedIdx: recommendedIdx,
                  currentIdx: startIdx,
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 17),
                label: Text(
                  isAr
                      ? 'جميع الأقسام (${allChapters.length})'
                      : 'All ${allChapters.length} Sections',
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _launchNode(BuildContext context, WidgetRef ref, _LadderNode node) {
    if (node.lotusChapter != null && node.lotusLesson != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LotusLessonPlayerPage(
            chapter: node.lotusChapter!,
            lesson: node.lotusLesson!,
          ),
        ),
      );
      return;
    }
    if (node.legacyChapter != null && node.legacyLesson != null) {
      ref
          .read(coursesControllerProvider.notifier)
          .loadLesson(node.legacyChapter!, node.legacyLesson!);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const LessonPlayerPage(),
        ),
      );
      return;
    }
    context.push('/courses');
  }

  static List<_LadderChapter> _buildLadderChapters(
    bool isAr,
    LotusCoursesDatabase? lotusDb,
    Set<String> completedIds,
  ) {
    if (lotusDb != null && lotusDb.chapters.isNotEmpty) {
      return lotusDb.chapters.map((ch) {
        final lessons = ch.allLessons;
        return _LadderChapter(
          title: ch.title(isAr),
          nodes: [
            for (var i = 0; i < lessons.length; i++)
              _LadderNode(
                id: lessons[i].id,
                title: lessons[i].title(isAr),
                completed: completedIds.contains(lessons[i].id),
                isPractice: i.isOdd ||
                    lessons[i].titleEn.toLowerCase().contains('practice'),
                lotusChapter: ch,
                lotusLesson: lessons[i],
              ),
          ],
        );
      }).toList(growable: false);
    }

    return kCourseChapters.map((ch) {
      return _LadderChapter(
        title: ch.title(isAr),
        nodes: [
          for (var i = 0; i < ch.lessons.length; i++)
            _LadderNode(
              id: ch.lessons[i].id,
              title: ch.lessons[i].title(isAr),
              completed: completedIds.contains(ch.lessons[i].id),
              isPractice: i.isOdd ||
                  ch.lessons[i].titleEn.toLowerCase().contains('practice'),
              legacyChapter: ch,
              legacyLesson: ch.lessons[i],
            ),
        ],
      );
    }).toList(growable: false);
  }
}

/// Tab 1 (Openings): Crimson Saturated Banner + Winding Openings Path.
class _OpeningsSnakeView extends ConsumerStatefulWidget {
  const _OpeningsSnakeView({
    required this.isAr,
    required this.accent,
  });

  final bool isAr;
  final AppAccentTheme accent;

  @override
  ConsumerState<_OpeningsSnakeView> createState() => _OpeningsSnakeViewState();
}

class _OpeningsSnakeViewState extends ConsumerState<_OpeningsSnakeView> {
  static const _categories = <String>[
    'open',
    'semiOpen',
    'closed',
    'indian',
    'flank',
  ];

  int _categoryIndex = 0;
  Side? _sideFilter;
  List<OpeningLine> _personalLines = const [];
  String _personalKey = '';
  bool _loadingPersonal = false;

  Future<void> _ensurePersonalLines(
    String key,
    List<SavedGame> games,
    Set<String> handles,
    Side? filterSide,
  ) async {
    if (_personalKey == key) return;
    _personalKey = key;
    if (games.isEmpty) {
      if (mounted) {
        setState(() {
          _personalLines = const [];
          _loadingPersonal = false;
        });
      }
      return;
    }
    if (mounted) {
      setState(() => _loadingPersonal = true);
    }
    try {
      final built = await DynamicOpeningCourseGenerator.buildFromUserGames(
        games: games,
        playerHandles: handles,
        filterSide: filterSide,
      );
      if (!mounted || _personalKey != key) return;
      setState(() => _personalLines = built);
    } finally {
      if (mounted && _personalKey == key) {
        setState(() => _loadingPersonal = false);
      }
    }
  }

  void _openCategoryPicker(BuildContext context) {
    final isAr = widget.isAr;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sectionColor = widget.accent
        .sectionColor(LotusSection.openings, isDark: isDark);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? 'أقسام الافتتاحيات' : 'Opening Sections',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            LotusGroupedList(
              children: List.generate(_categories.length, (i) {
                final cat = _categories[i];
                final count =
                    kOpeningLines.where((l) => l.category == cat).length;
                return LotusListRow(
                  icon: Icons.menu_book_rounded,
                  iconColor: i == _categoryIndex ? sectionColor : null,
                  title: openingCategoryLabel(cat, isAr),
                  trailingText: '$count',
                  onTap: () {
                    setState(() => _categoryIndex = i);
                    Navigator.of(ctx).pop();
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final openingsState = ref.watch(openingsControllerProvider);
    final stats = ref.watch(userStatsProvider);
    final settings = ref.watch(settingsProvider);
    final handles = <String>{
      if (settings.lichessUsername.trim().isNotEmpty)
        settings.lichessUsername.trim(),
      if (settings.chessComUsername.trim().isNotEmpty)
        settings.chessComUsername.trim(),
    };
    final pKey =
        '${stats.savedGames.length}|${stats.savedGames.isNotEmpty ? stats.savedGames.first.id : ''}|${_sideFilter?.name ?? 'all'}|${handles.join(',')}';
    if (_personalKey != pKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _ensurePersonalLines(pKey, stats.savedGames, handles, _sideFilter);
        }
      });
    }
    final activeCat = _categories[_categoryIndex];
    final catLines = kOpeningLines
        .where((l) => l.category == activeCat)
        .toList(growable: false);
    final lines = _sideFilter == null
        ? catLines
        : catLines.where((l) => l.side == _sideFilter).toList(growable: false);

    final sectionColor = widget.accent
        .sectionColor(LotusSection.openings, isDark: isDark);
    final sectionColorDeep = widget.accent
        .sectionColorDeep(LotusSection.openings, isDark: isDark);

    bool isLineDone(OpeningLine line) {
      final card = openingsState.sm2Cards[line.id];
      return card != null && (card.repetitions > 0 || card.correctReviews > 0);
    }

    final completedCount = lines.where(isLineDone).length;
    String? activeId;
    for (final line in lines) {
      if (!isLineDone(line)) {
        activeId = line.id;
        break;
      }
    }
    activeId ??= lines.isNotEmpty ? lines.first.id : null;

    return ListView(
      padding: const EdgeInsets.only(top: 2, bottom: 44),
      children: [
        _SectionBanner(
          eyebrow: isAr
              ? 'الافتتاحيات، القسم ${_categoryIndex + 1} / ${_categories.length}'
              : 'OPENINGS, SECTION ${_categoryIndex + 1} / ${_categories.length}',
          title: openingCategoryLabel(activeCat, isAr),
          progressLabel: '$completedCount/${lines.length}',
          color: sectionColor,
          colorDeep: sectionColorDeep,
          onTap: () => _openCategoryPicker(context),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(isAr ? 'الكل' : 'All'),
              selected: _sideFilter == null,
              onSelected: (_) => setState(() => _sideFilter = null),
            ),
            ChoiceChip(
              label: Text(isAr ? 'الأبيض' : 'White'),
              selected: _sideFilter == Side.white,
              onSelected: (_) => setState(() => _sideFilter = Side.white),
            ),
            ChoiceChip(
              label: Text(isAr ? 'الأسود' : 'Black'),
              selected: _sideFilter == Side.black,
              onSelected: (_) => setState(() => _sideFilter = Side.black),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_personalLines.isNotEmpty || _loadingPersonal)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: LotusElevatedCard(
              padding: const EdgeInsets.all(14),
              radius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.auto_stories_rounded,
                        size: 18,
                        color: sectionColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'افتتاحيات من مبارياتك'
                              : 'Built From Your Games',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      Text(
                        '${_personalLines.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: sectionColor,
                        ),
                      ),
                    ],
                  ),
                  if (_loadingPersonal && _personalLines.isEmpty) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(minHeight: 2),
                  ] else ...[
                    const SizedBox(height: 8),
                    for (final line in _personalLines.take(4)) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          ref
                              .read(openingsControllerProvider.notifier)
                              .loadLineInExplorer(line);
                          context.push('/openings');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 7,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: sectionColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  line.eco,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: sectionColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      line.name(isAr),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      line.idea(isAr),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Theme.of(context).hintColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.play_arrow_rounded,
                                size: 20,
                                color: sectionColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Text(
              isAr
                  ? 'لا توجد خطوط لهذا اللون في هذا القسم — اختر "الكل" أو افتح المستكشف.'
                  : 'No lines for this side in this section — select All or open Explorer.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).hintColor),
            ),
          )
        else
        _SnakeChapterPath(
          nodes: [
            for (var i = 0; i < lines.length; i++)
              _SnakeNode(
                id: lines[i].id,
                title: lines[i].name(isAr),
                completed: isLineDone(lines[i]),
                isPractice: i.isOdd,
                onTap: () {
                  ref
                      .read(openingsControllerProvider.notifier)
                      .loadLineInExplorer(lines[i]);
                  context.push('/openings');
                },
              ),
          ],
          activeNodeId: activeId,
          sectionColor: sectionColor,
          sectionColorDeep: sectionColorDeep,
          accent: widget.accent,
          isAr: isAr,
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: () => context.push('/opening-tree'),
              icon: const Icon(Icons.account_tree_outlined, size: 17),
              label: Text(isAr ? 'شجرة الافتتاحيات' : 'Explorer Tree'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () => context.push('/flash-positions'),
              icon: const Icon(Icons.flash_on_outlined, size: 17),
              label: Text(isAr ? 'مواقف الفلاش' : 'Flash Positions'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Tab 3 (Endgames): Emerald Saturated Banner + 5-Section Winding Endgames Path.
class _EndgamesSnakeView extends ConsumerStatefulWidget {
  const _EndgamesSnakeView({
    required this.isAr,
    required this.accent,
  });

  final bool isAr;
  final AppAccentTheme accent;

  @override
  ConsumerState<_EndgamesSnakeView> createState() => _EndgamesSnakeViewState();
}

class _EndgamesSnakeViewState extends ConsumerState<_EndgamesSnakeView> {
  int _categoryIndex = 0;

  void _openCategoryPicker(
    BuildContext context,
    AppStrings s,
    List<EndgameDrill> allDrills,
    Set<String> completedIds,
  ) {
    final isAr = widget.isAr;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sectionColor = widget.accent
        .sectionColor(LotusSection.endgames, isDark: isDark);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? 'أقسام النهايات (5)' : 'Endgame Sections (5)',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            LotusGroupedList(
              children: List.generate(kEndgameCategories.length, (i) {
                final cat = kEndgameCategories[i];
                final drills =
                    allDrills.where((d) => d.category == cat).toList();
                final done =
                    drills.where((d) => completedIds.contains(d.id)).length;
                return LotusListRow(
                  icon: Icons.flag_rounded,
                  iconColor: i == _categoryIndex ? sectionColor : null,
                  title: s.endgameCategoryLabel(cat),
                  trailingText: '$done/${drills.length}',
                  onTap: () {
                    setState(() => _categoryIndex = i);
                    Navigator.of(ctx).pop();
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final s = AppStrings.of(isAr);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stats = ref.watch(userStatsProvider);
    final allDrills =
        ref.watch(endgamesDatabaseProvider).value ?? kEndgameDrills;
    final activeCat = kEndgameCategories[_categoryIndex];
    final drills =
        allDrills.where((d) => d.category == activeCat).toList(growable: false);

    final sectionColor = widget.accent
        .sectionColor(LotusSection.endgames, isDark: isDark);
    final sectionColorDeep = widget.accent
        .sectionColorDeep(LotusSection.endgames, isDark: isDark);

    final completedCount =
        drills.where((d) => stats.completedEndgameIds.contains(d.id)).length;
    String? activeId;
    for (final d in drills) {
      if (!stats.completedEndgameIds.contains(d.id)) {
        activeId = d.id;
        break;
      }
    }
    activeId ??= drills.isNotEmpty ? drills.first.id : null;

    return ListView(
      padding: const EdgeInsets.only(top: 2, bottom: 44),
      children: [
        _SectionBanner(
          eyebrow: isAr
              ? 'النهايات، القسم ${_categoryIndex + 1} / ${kEndgameCategories.length}'
              : 'ENDGAMES, SECTION ${_categoryIndex + 1} / ${kEndgameCategories.length}',
          title: s.endgameCategoryLabel(activeCat),
          progressLabel: '$completedCount/${drills.length}',
          color: sectionColor,
          colorDeep: sectionColorDeep,
          onTap: () => _openCategoryPicker(
            context,
            s,
            allDrills,
            stats.completedEndgameIds,
          ),
        ),
        const SizedBox(height: 18),
        _SnakeChapterPath(
          nodes: [
            for (var i = 0; i < drills.length; i++)
              _SnakeNode(
                id: drills[i].id,
                title: drills[i].title(isAr),
                completed: stats.completedEndgameIds.contains(drills[i].id),
                isPractice: i.isOdd,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => EndgamePlayScreen(
                        drill: drills[i],
                        allDrills: allDrills,
                      ),
                    ),
                  );
                },
              ),
          ],
          activeNodeId: activeId,
          sectionColor: sectionColor,
          sectionColorDeep: sectionColorDeep,
          accent: widget.accent,
          isAr: isAr,
        ),
        const SizedBox(height: 14),
        Center(
          child: OutlinedButton.icon(
            onPressed: () => context.push('/playout'),
            icon: const Icon(Icons.psychology_alt_outlined, size: 17),
            label: Text(
              isAr ? 'تدريب الاستكمال + السبب' : 'Playout & Show Why',
            ),
          ),
        ),
      ],
    );
  }
}

class _LadderChapter {
  const _LadderChapter({required this.title, required this.nodes});
  final String title;
  final List<_LadderNode> nodes;
  int get completedCount => nodes.where((n) => n.completed).length;
}

class _LadderNode {
  const _LadderNode({
    required this.id,
    required this.title,
    required this.completed,
    required this.isPractice,
    this.lotusChapter,
    this.lotusLesson,
    this.legacyChapter,
    this.legacyLesson,
  });

  final String id;
  final String title;
  final bool completed;
  final bool isPractice;
  final LotusCourseChapter? lotusChapter;
  final LotusCourseLesson? lotusLesson;
  final CourseChapter? legacyChapter;
  final CourseLesson? legacyLesson;
}

class _SnakeNode {
  const _SnakeNode({
    required this.id,
    required this.title,
    required this.completed,
    required this.isPractice,
    required this.onTap,
  });

  final String id;
  final String title;
  final bool completed;
  final bool isPractice;
  final VoidCallback onTap;
}

/// Full-width saturated colored section banner matching Lotus `2_Course.png`.
class _SectionBanner extends StatelessWidget {
  const _SectionBanner({
    required this.eyebrow,
    required this.title,
    required this.progressLabel,
    required this.color,
    required this.colorDeep,
    required this.onTap,
  });

  final String eyebrow;
  final String title;
  final String progressLabel;
  final Color color;
  final Color colorDeep;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return LotusPressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, colorDeep],
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    progressLabel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: Colors.white,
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

/// Clean Lotus-style winding stepping-stone path:
/// - No dashed grey wires.
/// - Large saturated circles (`74px`, active `80px` with outer ring).
/// - White star/dumbbell icons inside; side `START / ابدأ` bubble beside active node.
/// - Minimal label shown ONLY beneath the active node + ChessMind mascot on the opposite curve.
class _SnakeChapterPath extends StatelessWidget {
  const _SnakeChapterPath({
    required this.nodes,
    required this.activeNodeId,
    required this.sectionColor,
    required this.sectionColorDeep,
    required this.accent,
    required this.isAr,
  });

  final List<_SnakeNode> nodes;
  final String? activeNodeId;
  final Color sectionColor;
  final Color sectionColorDeep;
  final AppAccentTheme accent;
  final bool isAr;

  static const double _stepHeight = 118.0;
  static const List<double> _xPattern = [0.16, 0.28, 0.14, -0.10, -0.25, -0.10];

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final isRtlDir = Directionality.of(context) == TextDirection.rtl;
        final totalHeight = nodes.length * _stepHeight + 64;

        final centers = List<Offset>.generate(nodes.length, (i) {
          final rawFrac = _xPattern[i % _xPattern.length];
          final frac = isRtlDir ? -rawFrac : rawFrac;
          final cx = (w / 2) + frac * w.clamp(240.0, 380.0);
          final cy = 54.0 + i * _stepHeight;
          return Offset(cx, cy);
        });

        // Place mascot opposite the upper curve if there are at least 2 nodes.
        final mascotOnLeft = centers.length >= 2 && centers[1].dx > w * 0.5;
        final mascotCenterX = mascotOnLeft ? w * 0.22 : w * 0.78;
        final mascotTop = centers.length >= 3 ? 132.0 : 80.0;

        return SizedBox(
          height: totalHeight,
          width: w,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (nodes.length >= 2)
                Positioned(
                  left: mascotCenterX - 44,
                  top: mascotTop,
                  child: IgnorePointer(
                    child: LotusPathMascot(
                      accentColor: accent.isUnifiedNeutral
                          ? sectionColor
                          : accent.primary,
                      size: 88,
                    ),
                  ),
                ),
              for (var i = 0; i < nodes.length; i++)
                _buildPositionedNode(
                  context,
                  canvasWidth: w,
                  isDark: isDark,
                  node: nodes[i],
                  center: centers[i],
                  isActive: nodes[i].id == activeNodeId,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPositionedNode(
    BuildContext context, {
    required double canvasWidth,
    required bool isDark,
    required _SnakeNode node,
    required Offset center,
    required bool isActive,
  }) {
    final theme = Theme.of(context);
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final coreSize = isActive ? 80.0 : 74.0;
    final outerSize = isActive ? 94.0 : 74.0;

    final Widget coreCircle = Container(
      width: coreSize,
      height: coreSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isActive
            ? accent.activeGradient(isDark: isDark)
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  sectionColor,
                  sectionColorDeep,
                ],
              ),
        boxShadow: [
          BoxShadow(
            color: (isActive ? accent.primary : sectionColor)
                .withValues(alpha: isDark ? 0.28 : 0.24),
            blurRadius: isActive ? 16 : 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            node.isPractice
                ? Icons.fitness_center_rounded
                : Icons.star_rounded,
            size: isActive ? 36 : 33,
            color: isActive && accent.isUnifiedNeutral
                ? (isDark ? accent.onPrimary : Colors.white)
                : Colors.white,
          ),
          if (node.completed && !isActive)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.emerald,
                  border: Border.all(
                    color: isDark ? AppColors.darkBg : AppColors.lightBg,
                    width: 2,
                  ),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );

    final Widget nodeWidget = isActive
        ? Container(
            width: outerSize,
            height: outerSize,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark ? AppColors.darkBg : AppColors.lightBg,
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFD4D4D8),
                width: 3.5,
              ),
            ),
            child: coreCircle,
          )
        : coreCircle;

    final circleLeft = (center.dx - outerSize / 2)
        .clamp(4.0, math.max(4.0, canvasWidth - outerSize - 4))
        .toDouble();
    final circleTop = center.dy - outerSize / 2;

    // Place side bubble on whichever side of the active circle has more horizontal room.
    final bubbleOnLeft = center.dx >= canvasWidth * 0.5;
    final bubbleMaxWidth = math
        .min(
          140.0,
          bubbleOnLeft
              ? math.max(72.0, circleLeft - 10.0)
              : math.max(72.0, canvasWidth - (circleLeft + outerSize) - 10.0),
        )
        .toDouble();

    final labelWidth = math.min(200.0, wSafeLabel(canvasWidth)).toDouble();
    final labelLeft = (center.dx - labelWidth / 2)
        .clamp(8.0, math.max(8.0, canvasWidth - labelWidth - 8))
        .toDouble();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: circleLeft,
          top: circleTop,
          child: LotusPressable(
            onTap: node.onTap,
            pressedScale: 0.92,
            child: nodeWidget,
          ),
        ),
        if (isActive)
          Positioned(
            left: bubbleOnLeft ? null : circleLeft + outerSize + 8,
            right: bubbleOnLeft
                ? (canvasWidth - circleLeft + 8)
                : null,
            top: circleTop + (outerSize - 34) / 2,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
              child: LotusFloatingBubble(
                label: isAr ? 'ابدأ' : 'START',
                accentColor: isDark ? accent.primary : accent.primaryDark,
                sidePointer: true,
                pointerOnRight: bubbleOnLeft,
              ),
            ),
          ),
        if (isActive)
          Positioned(
            left: labelLeft,
            top: circleTop + outerSize + 5,
            width: labelWidth,
            child: Text(
              node.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? AppColors.darkText : muted,
              ),
            ),
          ),
      ],
    );
  }

  static double wSafeLabel(double canvasWidth) =>
      math.max(120.0, canvasWidth - 16.0);
}

class _TopPillButton extends StatelessWidget {
  const _TopPillButton({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LotusPressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopCircleIconButton extends StatelessWidget {
  const _TopCircleIconButton({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LotusPressable(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          shape: BoxShape.circle,
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            width: 0.75,
          ),
        ),
        child: Icon(icon, size: 18),
      ),
    );
  }
}
