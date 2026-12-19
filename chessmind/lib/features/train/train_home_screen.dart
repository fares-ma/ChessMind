import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/motion/app_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/mini_chess_board.dart';
import '../../data/courses_data.dart';
import '../../data/endgames_data.dart';
import '../../data/lotus_courses_loader.dart';
import '../../data/openings_data.dart';
import '../account/habit_detector_service.dart';
import '../account/player_calibration_service.dart';
import '../courses/courses_controller.dart';
import '../courses/courses_screen.dart';
import '../courses/lotus_lesson_player.dart';
import '../endgames/endgames_screen.dart';
import '../openings/openings_controller.dart';
import '../openings/pro_opening_picker_sheet.dart';
import '../openings/training/flash_session.dart';
import '../profile/ranks_and_badges.dart';
import '../puzzles/puzzles_controller.dart';

/// Tab 1: Lotus-Inspired Board-First Learn Home.
/// - Clean top header with Streak pill, Tools icon, and circular Profile avatar.
/// - 3 animated sliding pill tabs: Foundations | Openings | Endgames
///   (Puzzles now has its own primary tab in the 4-tab dock).
class TrainHomeScreen extends ConsumerStatefulWidget {
  const TrainHomeScreen({super.key, this.initialTab});

  final int? initialTab;

  @override
  ConsumerState<TrainHomeScreen> createState() => _TrainHomeScreenState();
}

class _TrainHomeScreenState extends ConsumerState<TrainHomeScreen> {
  late int _subTab = (widget.initialTab ?? 0).clamp(0, 2);

  @override
  void didUpdateWidget(covariant TrainHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != null && widget.initialTab != oldWidget.initialTab) {
      final next = widget.initialTab!.clamp(0, 2);
      if (next != _subTab) {
        setState(() => _subTab = next);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(
      settingsProvider.select(
        (st) => (
          isArabic: st.isArabic,
          accentTheme: st.accentTheme,
          hasHandles: st.lichessUsername.isNotEmpty ||
              st.chessComUsername.isNotEmpty,
        ),
      ),
    );
    final stats = ref.watch(
      userStatsProvider.select(
        (st) => (
          effectiveForgivingStreak: st.effectiveForgivingStreak,
          placementCompleted: st.placementCompleted,
          xp: st.xp,
          placementEstimatedElo: st.placementEstimatedElo,
          completedLessonIds: st.completedLessonIds,
          effectiveElo: st.effectiveElo,
        ),
      ),
    );
    final lotusDb = ref.watch(lotusCoursesDatabaseProvider).value;

    final isAr = ui.isArabic;
    final theme = Theme.of(context);
    final accent = ui.accentTheme;
    final screenSize = MediaQuery.sizeOf(context);
    final hasSideRail =
        screenSize.width >= 960 && screenSize.width > screenSize.height;
    final displayRankXp = effectiveRankXp(
      xp: stats.xp,
      calibratedElo: stats.placementEstimatedElo,
    );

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
                    Expanded(
                      child: Text(
                        'ChessMind',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    _TopPillButton(
                      icon: Icons.local_fire_department_rounded,
                      iconColor: theme.colorScheme.primary,
                      label: '${stats.effectiveForgivingStreak}',
                      semanticLabel: isAr
                          ? 'سلسلة ${stats.effectiveForgivingStreak} يوم — الملف الشخصي'
                          : '${stats.effectiveForgivingStreak}-day streak — Profile',
                      onTap: () => context.push('/profile'),
                    ),
                    if (!hasSideRail) ...[
                      const SizedBox(width: 4),
                      _TopCircleIconButton(
                        icon: Icons.person_outline_rounded,
                        tooltip: isAr ? 'الحساب والإعدادات' : 'Account & Settings',
                        onTap: () => context.push('/account'),
                      ),
                    ],
                  ],
                ),
              ),

              // Section tabs (animated sliding capsule with tactile press)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: AnimatedSlidingPillTabs(
                  labels: isAr
                      ? const ['الأساسيات', 'الافتتاحيات', 'نهايات']
                      : const ['Foundations', 'Openings', 'Endgames'],
                  icons: const [
                    Icons.route_rounded,
                    Icons.menu_book_rounded,
                    Icons.flag_rounded,
                  ],
                  selectedIndex: _subTab.clamp(0, 2),
                  onChanged: (idx) => setState(() => _subTab = idx),
                ),
              ),
              const SizedBox(height: 14),

              // Active Mode View
              Expanded(
                child: AnimatedSwitcher(
                  duration: AppMotion.reduce(context)
                      ? Duration.zero
                      : AppMotion.normal,
                  switchInCurve: AppMotion.curve,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey(_subTab),
                    child: switch (_subTab) {
                      0 => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _LotusSnakeLadderView(
                            isAr: isAr,
                            accent: accent,
                            xp: displayRankXp,
                            lotusDb: lotusDb,
                            completedIds: stats.completedLessonIds,
                            effectiveElo: stats.effectiveElo,
                            isCalibrated: stats.placementCompleted ||
                                stats.placementEstimatedElo != null ||
                                ui.hasHandles,
                          ),
                        ),
                      1 => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _OpeningsSnakeView(
                            isAr: isAr,
                            accent: accent,
                          ),
                        ),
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

    // Monochrome progress: the rank art carries the colour, not the bar.
    final startColor = theme.colorScheme.onSurface.withValues(alpha: 0.85);
    final endColor = startColor;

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
                icon: Icons.chevron_left_rounded, // auto-mirrors in RTL
                tooltip: isAr ? 'القسم السابق' : 'Previous section',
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
                                      color: Colors.black.withValues(alpha: 0.10),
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
                icon: Icons.chevron_right_rounded, // auto-mirrors in RTL
                tooltip: isAr ? 'القسم التالي' : 'Next section',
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
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final Color muted;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: 20,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      padding: EdgeInsets.zero,
      color: onTap == null ? muted.withValues(alpha: 0.32) : muted,
      icon: Icon(icon),
    );
    return btn;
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
                          ? 'مستواك: Elo ${widget.effectiveElo} — القسم المقترح ${recommendedIdx + 1}'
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

    final baseIdx = widget.isCalibrated
        ? PlayerCalibrationService.recommendedChapterIndexForElo(
            widget.effectiveElo,
            totalChapters: allChapters.length,
          )
        : 0;
    var recommendedIdx = baseIdx;
    while (recommendedIdx < allChapters.length - 1 &&
        allChapters[recommendedIdx].nodes.every((n) => n.completed)) {
      recommendedIdx++;
    }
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

    final sectionBg = widget.accent
        .sectionColor(LotusSection.foundations, isDark: isDark);
    final sectionBgDeep = widget.accent
        .sectionColorDeep(LotusSection.foundations, isDark: isDark);

    final hasPrev = startIdx > 0;
    final hasNext = startIdx + 1 < allChapters.length;

    final warmup = ref.watch(dailySmartWarmupProvider);

    return ListView(
      padding: const EdgeInsets.only(top: 2, bottom: 44),
      children: [
        if (!warmup.isEmpty) ...[
          _DailySmartWarmupCard(
            plan: warmup,
            isAr: isAr,
            onLaunch: () => _launchWarmupItem(context, ref, warmup.items.first),
          ),
          const SizedBox(height: 10),
        ],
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
        const SizedBox(height: 6),
        _SectionBanner(
          eyebrow: isAr
              ? 'القسم ${startIdx + 1}'
              : 'Section ${startIdx + 1}',
          title: currentChapter.title,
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
        if (hasNext) ...[
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              key: const ValueKey('foundations_too_easy_skip'),
              onPressed: () =>
                  setState(() => _manualChapterIndex = startIdx + 1),
              child: Text(
                isAr
                    ? 'هذا سهل جداً بالنسبة لي'
                    : 'This is too easy for me',
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _launchNode(BuildContext context, WidgetRef ref, _LadderNode node) {
    if (node.lotusChapter != null && node.lotusLesson != null) {
      Navigator.of(context, rootNavigator: true).push(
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
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const LessonPlayerPage(),
        ),
      );
      return;
    }
    context.go('/train?tab=courses');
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
  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final openingsState = ref.watch(openingsControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    List<OpeningLine> linesFor(Side side) {
      final rep = openingsState.repertoireLines
          .where((l) => l.side == side)
          .toList(growable: false);
      if (rep.isNotEmpty) return rep;
      return kOpeningLines
          .where((l) => l.side == side)
          .toList(growable: false);
    }

    final whiteLines = linesFor(Side.white);
    final blackLines = linesFor(Side.black);

    Widget sectionHeader(Side side) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: side == Side.white
                      ? const Color(0xFFF5F5F4)
                      : const Color(0xFF1F2937),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.35)
                        : Colors.black.withValues(alpha: 0.25),
                    width: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                side == Side.white
                    ? (isAr ? 'الأبيض' : 'White')
                    : (isAr ? 'الأسود' : 'Black'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );

    void openLine(OpeningLine line) {
      ref.read(openingsControllerProvider.notifier).startLearnLine(line);
      context.push('/openings');
    }

    void openAdd(Side side) => showProOpeningPickerSheet(
          context,
          initialSide: side,
          onStartedTraining: () => context.push('/openings'),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 44),
      children: [
        sectionHeader(Side.white),
        _OpeningsVisualGrid(
          lines: whiteLines,
          isAr: isAr,
          addCardKey: const ValueKey('openings_visual_add_card'),
          onSelectLine: openLine,
          onAddOpening: () => openAdd(Side.white),
        ),
        const SizedBox(height: 22),
        sectionHeader(Side.black),
        _OpeningsVisualGrid(
          lines: blackLines,
          isAr: isAr,
          addCardKey: const ValueKey('openings_visual_add_black'),
          onSelectLine: openLine,
          onAddOpening: () => openAdd(Side.black),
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
    final endgameStats = ref.watch(
      userStatsProvider.select(
        (st) => (
          completedEndgameIds: st.completedEndgameIds,
          endgameMastery: st.endgameMastery,
        ),
      ),
    );
    final allDrills =
        ref.watch(endgamesDatabaseProvider).value ?? kEndgameDrills;
    final activeCat = kEndgameCategories[_categoryIndex];
    final drills =
        allDrills.where((d) => d.category == activeCat).toList(growable: false);

    final sectionColor = widget.accent
        .sectionColor(LotusSection.endgames, isDark: isDark);
    final sectionColorDeep = widget.accent
        .sectionColorDeep(LotusSection.endgames, isDark: isDark);

    String? activeId;
    for (final d in drills) {
      if (!endgameStats.completedEndgameIds.contains(d.id)) {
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
              ? 'القسم ${_categoryIndex + 1}'
              : 'Section ${_categoryIndex + 1}',
          title: s.endgameCategoryLabel(activeCat),
          color: sectionColor,
          colorDeep: sectionColorDeep,
          onTap: () => _openCategoryPicker(
            context,
            s,
            allDrills,
            endgameStats.completedEndgameIds,
          ),
        ),
        const SizedBox(height: 18),
        _SnakeChapterPath(
          nodes: [
            for (var i = 0; i < drills.length; i++)
              _SnakeNode(
                id: drills[i].id,
                title: drills[i].title(isAr),
                completed: endgameStats.completedEndgameIds.contains(drills[i].id),
                isPractice: i.isOdd,
                onTap: () {
                  Navigator.of(context, rootNavigator: true).push(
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
        if (_categoryIndex + 1 < kEndgameCategories.length) ...[
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              key: const ValueKey('endgames_too_easy_skip'),
              onPressed: () => setState(() => _categoryIndex++),
              child: Text(
                isAr
                    ? 'هذا سهل جداً بالنسبة لي'
                    : 'This is too easy for me',
              ),
            ),
          ),
        ],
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
    required this.color,
    required this.colorDeep,
    required this.onTap,
  });

  final String eyebrow;
  final String title;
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
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 6,
              offset: const Offset(0, 2),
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
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 22,
              color: Colors.white.withValues(alpha: 0.9),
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

  static const double _stepHeight = 134.0;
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

        // Place mascot opposite the upper curve, offset cleanly past Node 0's 2-line title.
        final mascotOnLeft = centers.length >= 2 && centers[1].dx > w * 0.5;
        final mascotCenterX = mascotOnLeft ? w * 0.19 : w * 0.81;
        final mascotTop = centers.length >= 3 ? 176.0 : 124.0;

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
                    child: ExcludeSemantics(
                      child: LotusPathMascot(
                        accentColor: accent.isUnifiedNeutral
                            ? sectionColor
                            : accent.primary,
                        size: 82,
                      ),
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
        // Lotus: only the current and finished steps carry the colour;
        // upcoming steps are quiet white/grey discs.
        gradient: isActive
            ? accent.activeGradient(isDark: isDark)
            : node.completed
                ? LinearGradient(colors: [sectionColor, sectionColorDeep])
                : null,
        color: (isActive || node.completed)
            ? null
            : (isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.07),
            blurRadius: isActive ? 14 : 8,
            offset: const Offset(0, 3),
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
            color: (isActive || node.completed)
                ? (isActive && accent.isUnifiedNeutral
                    ? (isDark ? accent.onPrimary : Colors.white)
                    : Colors.white)
                : muted.withValues(alpha: 0.55),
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
          // Every node shows its title beneath the circle; keep tooltip and
          // semantics for screen readers and completed markers.
          child: Tooltip(
            message: node.completed
                ? '${node.title} ✓'
                : node.title,
            child: Semantics(
              label: node.completed
                  ? '${node.title} — ${isAr ? 'مكتمل' : 'completed'}'
                  : node.title,
              child: LotusPressable(
                onTap: node.onTap,
                pressedScale: 0.92,
                child: nodeWidget,
              ),
            ),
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
                // Every lesson done: the highlighted node is a replay.
                label: node.completed
                    ? (isAr ? 'مراجعة' : 'REVIEW')
                    : (isAr ? 'ابدأ' : 'START'),
                accentColor: isDark ? accent.primary : accent.primaryDark,
                sidePointer: true,
                pointerOnRight: bubbleOnLeft,
              ),
            ),
          ),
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
              fontSize: isActive ? 12.5 : 11.5,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
              color: isActive
                  ? (isDark ? AppColors.darkText : theme.colorScheme.onSurface)
                  : muted,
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
    this.semanticLabel,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      button: true,
      child: LotusPressable(
      onTap: onTap,
      // 44 dp tall hit area around the 32 dp pill.
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        color: Colors.transparent,
        child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Lotus Chess flame (assets/icons/badges/flame_new.webp).
            Image.asset(
              'assets/icons/badges/flame_new.webp',
              width: 16,
              height: 16,
              errorBuilder: (_, _, _) => Icon(icon, size: 15, color: iconColor),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      ),
      ),
    );
  }
}

class _TopCircleIconButton extends StatelessWidget {
  const _TopCircleIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final button = LotusPressable(
      onTap: onTap,
      // 44×44 hit area (WCAG 2.5.5) around a 38 dp visual circle.
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
        child: Icon(
          icon,
          size: 23,
          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
        ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(
      message: tooltip!,
      child: Semantics(label: tooltip, child: button),
    );
  }
}

({String fen, Set<Square> highlights}) _openingEndSnapshot(OpeningLine line) {
  Position pos = Chess.initial;
  Square? fromSq;
  Square? toSq;
  for (final uci in line.movesUci.take(8)) {
    final m = Move.parse(uci);
    if (m == null || !pos.isLegal(m)) break;
    final norm = m is NormalMove ? pos.normalizeMove(m) : m;
    if (norm is NormalMove) {
      fromSq = norm.from;
      toSq = norm.to;
    }
    pos = pos.playUnchecked(norm);
  }
  return (
    fen: pos.fen,
    highlights: {?fromSq, ?toSq},
  );
}

/// Lotus-style visual mini-board opening cards grid (2 cols phone, 4 cols tablet).
class _OpeningsVisualGrid extends ConsumerWidget {
  const _OpeningsVisualGrid({
    required this.lines,
    required this.isAr,
    required this.onSelectLine,
    required this.onAddOpening,
    this.addCardKey = const ValueKey('openings_visual_add_card'),
  });

  final List<OpeningLine> lines;
  final bool isAr;
  final ValueChanged<OpeningLine> onSelectLine;
  final VoidCallback onAddOpening;
  final Key addCardKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boardTheme = ref.watch(settingsProvider.select((s) => s.boardTheme));
    final previewLines = lines.take(7).toList(growable: false);
    final titles = buildDistinctOpeningTitles(previewLines, isAr);
    final totalItems = previewLines.length + 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 560;
        final cols = isTablet ? 4 : 2;
        final cardW = ((constraints.maxWidth - (cols - 1) * 10) / cols)
            .clamp(100.0, 210.0);
        final miniSize = (cardW - 20).clamp(76.0, 165.0);
        final textScale = MediaQuery.textScalerOf(context).scale(12.5);
        final titleSlotHeight = (textScale * 2.55).clamp(32.0, 56.0);
        final extent = miniSize + titleSlotHeight + 28.0;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: totalItems,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            mainAxisExtent: extent,
          ),
          itemBuilder: (_, idx) {
            if (idx == previewLines.length) {
              return LotusElevatedCard(
                key: addCardKey,
                onTap: onAddOpening,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                radius: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: titleSlotHeight,
                      child: Center(
                        child: Text(
                          isAr ? 'أضف افتتاحية' : 'Add opening',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Center(
                          child: Icon(Icons.add_rounded, size: 36),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            final line = previewLines[idx];
            final snap = _openingEndSnapshot(line);
            return LotusElevatedCard(
              key: ValueKey('opening_visual_${line.id}'),
              onTap: () => onSelectLine(line),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              radius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: titleSlotHeight,
                    child: Center(
                      child: Text(
                        titles[idx],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Center(
                      child: MiniChessBoard(
                        fen: snap.fen,
                        size: miniSize,
                        orientation: line.side,
                        boardTheme: boardTheme,
                        highlightedSquares: snap.highlights,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

void _launchWarmupItem(
  BuildContext context,
  WidgetRef ref,
  DailyWarmupItem item,
) {
  switch (item.kind) {
    case WarmupItemKind.srsPuzzle:
      ref.read(puzzlesControllerProvider.notifier).openPuzzleById(item.targetId);
      ref.read(puzzlesDirectStartNonceProvider.notifier).trigger();
      context.go('/puzzles');
    case WarmupItemKind.weaknessPuzzle:
      ref.read(puzzlesControllerProvider.notifier).selectTheme(item.targetId);
      ref.read(puzzlesDirectStartNonceProvider.notifier).trigger();
      context.go('/puzzles');
    case WarmupItemKind.dueOpening:
      final oState = ref.read(openingsControllerProvider);
      OpeningLine? line;
      for (final l in oState.repertoireLines) {
        if (l.id == item.targetId) {
          line = l;
          break;
        }
      }
      if (line != null) {
        ref.read(openingsControllerProvider.notifier).startLearnLine(line);
      } else {
        ref
            .read(openingsControllerProvider.notifier)
            .startSession(OpeningSessionMode.rehearse);
      }
      context.push('/openings');
    case WarmupItemKind.priorityEndgame:
      EndgameDrill? drill;
      for (final d in kEndgameDrills) {
        if (d.id == item.targetId) {
          drill = d;
          break;
        }
      }
      final target = drill ?? kEndgameDrills.first;
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => EndgamePlayScreen(drill: target),
        ),
      );
  }
}

class _DailySmartWarmupCard extends StatelessWidget {
  const _DailySmartWarmupCard({
    required this.plan,
    required this.isAr,
    required this.onLaunch,
  });

  final DailySmartWarmupPlan plan;
  final bool isAr;
  final VoidCallback onLaunch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final count = plan.items.length;
    final title = isAr
        ? 'إحماء اليوم الذكي · $count تمارين جاهزة'
        : 'Daily Smart Warmup · $count ready';
    final habit = plan.topHabit;

    return Material(
      key: const ValueKey('daily_smart_warmup_card'),
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onLaunch,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      habit != null
                          ? '${habit.title(isAr)} · ${plan.items.first.title(isAr)}'
                          : plan.items.first.title(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
