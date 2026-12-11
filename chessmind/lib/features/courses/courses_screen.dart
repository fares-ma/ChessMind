import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/courses_data.dart';
import '../../data/lotus_courses_loader.dart';
import 'courses_controller.dart';
import 'lesson_snippet_rules.dart';
import 'lotus_lesson_player.dart';

class CoursesScreen extends ConsumerWidget {
  const CoursesScreen({super.key, this.embedded = false});

  final bool embedded;

  static double _nodeAlignmentX(int order) {
    final stepMod = (order - 1) % 4;
    return switch (stepMod) {
      0 => 0.0,
      1 => 0.34,
      2 => 0.0,
      _ => -0.34,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final stats = ref.watch(userStatsProvider);
    final lotusDb = ref.watch(lotusCoursesDatabaseProvider).value;
    final hasLotus = lotusDb != null && lotusDb.chapters.isNotEmpty;

    final allLegacyLessons = kAllCourseLessons;
    final totalCount = hasLotus ? lotusDb.totalLessons : allLegacyLessons.length;
    final completedCount = hasLotus
        ? lotusDb.chapters
            .expand((c) => c.allLessons)
            .where((l) => stats.completedLessonIds.contains(l.id))
            .length
        : allLegacyLessons
            .where((l) => stats.completedLessonIds.contains(l.id))
            .length;
    final nextLesson = nextUnfinishedLesson(stats.completedLessonIds);
    // "Continue" = first unfinished lesson (in the order shown below) whose
    // exercises the learner can actually complete — never a dead end.
    final nextLotus = hasLotus
        ? nextContinueLesson(
            lotusDb.chapters.expand((c) => c.allLessons),
            stats.completedLessonIds,
          )
        : null;

    final body = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          children: [
            _CourseHeroCard(
              isAr: isAr,
              s: s,
              completedCount: completedCount,
              totalCount: totalCount,
              xp: stats.xp,
              nextLesson: nextLesson,
              continueTitleOverride: hasLotus ? nextLotus?.title(isAr) : null,
              subtitleOverride: hasLotus
                  ? (isAr
                      ? '${lotusDb.totalChapters} فصلاً • ${lotusDb.totalSections} قسماً • ${lotusDb.totalLessons} درساً تفاعلياً'
                      : '${lotusDb.totalChapters} Chapters • ${lotusDb.totalSections} Sections • ${lotusDb.totalLessons} Interactive Lessons')
                  : null,
              onContinue: hasLotus
                  ? (nextLotus == null
                      ? null
                      : () {
                          final ch = lotusDb.chapters.firstWhere(
                            (c) => c.chapterId == nextLotus.chapterId,
                          );
                          _openLotusLesson(context, ch, nextLotus);
                        })
                  : (nextLesson == null
                      ? null
                      : () {
                          final ch = chapterForLesson(nextLesson.id);
                          if (ch != null) {
                            _openLesson(context, ref, ch, nextLesson);
                          }
                        }),
            ),
            const SizedBox(height: 18),
            if (hasLotus)
              ..._buildLotusChapters(
                context,
                lotusDb,
                isAr,
                stats.completedLessonIds,
              )
            else
              for (final track in CourseTrack.values) ...[
                _TrackDivider(
                  track: track,
                  isAr: isAr,
                  completedIds: stats.completedLessonIds,
                ),
                const SizedBox(height: 12),
                ..._buildChaptersForTrack(
                  context,
                  ref,
                  track,
                  isAr,
                  s,
                  stats.completedLessonIds,
                  nextLesson?.id,
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: embedded
          ? null
          : AppBar(
              title: Text(
                s.coursesTitle,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
      body: body,
    );
  }

  List<Widget> _buildLotusChapters(
    BuildContext context,
    LotusCoursesDatabase db,
    bool isAr,
    Set<String> completedIds,
  ) {
    final widgets = <Widget>[];
    for (var i = 0; i < db.chapters.length; i++) {
      final ch = db.chapters[i];
      final alignX = _nodeAlignmentX(ch.order);
      widgets.add(
        _LotusChapterPathCard(
          chapter: ch,
          alignmentX: alignX,
          isAr: isAr,
          completedIds: completedIds,
          onTapLesson: (lesson) => _openLotusLesson(context, ch, lesson),
        ),
      );
      if (i < db.chapters.length - 1) {
        final nextAlign = _nodeAlignmentX(db.chapters[i + 1].order);
        widgets.add(
          CurvedCoursePathConnector(
            fromAlignmentX: alignX,
            toAlignmentX: nextAlign,
            color: AppColors.emerald,
          ),
        );
      }
    }
    return widgets;
  }

  List<Widget> _buildChaptersForTrack(
    BuildContext context,
    WidgetRef ref,
    CourseTrack track,
    bool isAr,
    AppStrings s,
    Set<String> completedIds,
    String? nextLessonId,
  ) {
    final chapters = kCourseChapters.where((c) => c.track == track).toList();
    final widgets = <Widget>[];
    for (var i = 0; i < chapters.length; i++) {
      final ch = chapters[i];
      final alignmentX = _nodeAlignmentX(ch.order);
      widgets.add(
        _ChapterPathBlock(
          chapter: ch,
          alignmentX: alignmentX,
          isAr: isAr,
          s: s,
          completedIds: completedIds,
          nextLessonId: nextLessonId,
          showConnectorTop: i > 0,
          onTapLesson: (lesson) => _openLesson(context, ref, ch, lesson),
        ),
      );
      if (i < chapters.length - 1) {
        final nextAlign = _nodeAlignmentX(chapters[i + 1].order);
        widgets.add(
          CurvedCoursePathConnector(
            fromAlignmentX: alignmentX,
            toAlignmentX: nextAlign,
            color: ch.isCheckpoint ? AppColors.amber : AppColors.emerald,
          ),
        );
      }
    }
    return widgets;
  }

  void _openLesson(
    BuildContext context,
    WidgetRef ref,
    CourseChapter chapter,
    CourseLesson lesson,
  ) {
    ref.read(coursesControllerProvider.notifier).loadLesson(chapter, lesson);
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => const LessonPlayerPage(),
      ),
    );
  }

  void _openLotusLesson(
    BuildContext context,
    LotusCourseChapter chapter,
    LotusCourseLesson lesson,
  ) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => LotusLessonPlayerPage(chapter: chapter, lesson: lesson),
      ),
    );
  }
}

class CurvedCoursePathConnector extends StatelessWidget {
  const CurvedCoursePathConnector({
    super.key,
    required this.fromAlignmentX,
    required this.toAlignmentX,
    required this.color,
  });

  final double fromAlignmentX;
  final double toAlignmentX;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      width: double.infinity,
      child: CustomPaint(
        painter: _CurvedCoursePathPainter(
          fromAlignmentX: fromAlignmentX,
          toAlignmentX: toAlignmentX,
          color: color,
        ),
      ),
    );
  }
}

class _CurvedCoursePathPainter extends CustomPainter {
  const _CurvedCoursePathPainter({
    required this.fromAlignmentX,
    required this.toAlignmentX,
    required this.color,
  });

  final double fromAlignmentX;
  final double toAlignmentX;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final startX = size.width * 0.5 + (fromAlignmentX * size.width * 0.36);
    final endX = size.width * 0.5 + (toAlignmentX * size.width * 0.36);
    final path = Path()
      ..moveTo(startX, 0)
      ..cubicTo(
        startX,
        size.height * 0.5,
        endX,
        size.height * 0.5,
        endX,
        size.height,
      );

    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.22)
      ..strokeWidth = 7
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final linePaint = Paint()
      ..color = color.withValues(alpha: 0.72)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, glowPaint);
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _CurvedCoursePathPainter old) =>
      old.fromAlignmentX != fromAlignmentX ||
      old.toAlignmentX != toAlignmentX ||
      old.color != color;
}

class _LotusChapterPathCard extends StatelessWidget {
  const _LotusChapterPathCard({
    required this.chapter,
    required this.alignmentX,
    required this.isAr,
    required this.completedIds,
    required this.onTapLesson,
  });

  final LotusCourseChapter chapter;
  final double alignmentX;
  final bool isAr;
  final Set<String> completedIds;
  final void Function(LotusCourseLesson) onTapLesson;

  @override
  Widget build(BuildContext context) {
    final lessons = chapter.allLessons;
    final doneCount = lessons.where((l) => completedIds.contains(l.id)).length;
    final total = lessons.length;
    final progress = total == 0 ? 0.0 : doneCount / total;
    final isComplete = doneCount == total && total > 0;
    final accent = isComplete ? AppColors.emeraldNeon : AppColors.sky;

    return Column(
      children: [
        Align(
          alignment: Alignment(alignmentX, 0),
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.14),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 62,
                  height: 62,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 4.5,
                    backgroundColor: Theme.of(context).dividerColor,
                    color: accent,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${chapter.order}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        color: accent,
                      ),
                    ),
                    Text(
                      '$doneCount/$total',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ExpansionTile(
            initiallyExpanded: chapter.order == 1,
            tilePadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            title: Text(
              chapter.title(isAr),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            subtitle: Text(
              isAr
                  ? '${chapter.sections.length} أقسام • $doneCount/$total دروس'
                  : '${chapter.sections.length} sections • $doneCount/$total lessons',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).hintColor,
              ),
            ),
            children: [
              for (final sec in chapter.sections) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      sec.title(isAr),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: AppColors.emerald,
                      ),
                    ),
                  ),
                ),
                for (final lesson in sec.lessons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: Theme.of(context)
                              .dividerColor
                              .withValues(alpha: 0.7),
                        ),
                      ),
                      leading: Icon(
                        completedIds.contains(lesson.id)
                            ? Icons.check_circle_rounded
                            : Icons.play_circle_outline_rounded,
                        color: completedIds.contains(lesson.id)
                            ? AppColors.emerald
                            : AppColors.sky,
                      ),
                      title: Text(
                        lesson.title(isAr),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      trailing: Text(
                        '+${lesson.xpReward} XP',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.amber,
                        ),
                      ),
                      onTap: () => onTapLesson(lesson),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CourseHeroCard extends StatelessWidget {
  const _CourseHeroCard({
    required this.isAr,
    required this.s,
    required this.completedCount,
    required this.totalCount,
    required this.xp,
    required this.nextLesson,
    required this.onContinue,
    this.continueTitleOverride,
    this.subtitleOverride,
  });

  final bool isAr;
  final AppStrings s;
  final int completedCount;
  final int totalCount;
  final int xp;
  final CourseLesson? nextLesson;
  final VoidCallback? onContinue;
  final String? continueTitleOverride;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final ratio = totalCount == 0 ? 0.0 : completedCount / totalCount;
    return Card(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              AppColors.emerald.withValues(alpha: 0.14),
              AppColors.sky.withValues(alpha: 0.06),
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 54,
                  height: 54,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: ratio,
                        strokeWidth: 5,
                        backgroundColor: Theme.of(context).dividerColor,
                        color: AppColors.emerald,
                      ),
                      Text(
                        '${(ratio * 100).round()}%',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.coursesTitle,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitleOverride ?? s.coursesSubtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).hintColor,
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
                _StatPill(
                  icon: Icons.check_circle_outline_rounded,
                  label: '$completedCount/$totalCount',
                  color: AppColors.emerald,
                ),
                const SizedBox(width: 8),
                _StatPill(
                  icon: Icons.bolt_rounded,
                  label: '$xp XP',
                  color: AppColors.amber,
                ),
              ],
            ),
            if ((continueTitleOverride ?? nextLesson?.title(isAr)) != null &&
                onContinue != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onContinue,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    '${s.continueCourse}: ${continueTitleOverride ?? nextLesson!.title(isAr)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackDivider extends StatelessWidget {
  const _TrackDivider({
    required this.track,
    required this.isAr,
    required this.completedIds,
  });

  final CourseTrack track;
  final bool isAr;
  final Set<String> completedIds;

  @override
  Widget build(BuildContext context) {
    final trackLessons = kCourseChapters
        .where((c) => c.track == track)
        .expand((c) => c.lessons)
        .toList();
    final done = trackLessons.where((l) => completedIds.contains(l.id)).length;
    final color = switch (track) {
      CourseTrack.foundations => AppColors.emerald,
      CourseTrack.tactics => AppColors.amber,
      CourseTrack.strategyEndgames => AppColors.sky,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            switch (track) {
              CourseTrack.foundations => Icons.school_rounded,
              CourseTrack.tactics => Icons.flash_on_rounded,
              CourseTrack.strategyEndgames => Icons.emoji_events_rounded,
            },
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              track.label(isAr),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: color,
              ),
            ),
          ),
          Text(
            '$done/${trackLessons.length}',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChapterPathBlock extends StatelessWidget {
  const _ChapterPathBlock({
    required this.chapter,
    required this.alignmentX,
    required this.isAr,
    required this.s,
    required this.completedIds,
    required this.nextLessonId,
    required this.showConnectorTop,
    required this.onTapLesson,
  });

  final CourseChapter chapter;
  final double alignmentX;
  final bool isAr;
  final AppStrings s;
  final Set<String> completedIds;
  final String? nextLessonId;
  final bool showConnectorTop;
  final void Function(CourseLesson) onTapLesson;

  @override
  Widget build(BuildContext context) {
    final doneCount =
        chapter.lessons.where((l) => completedIds.contains(l.id)).length;
    final total = chapter.lessons.length;
    final chapterProgress = total == 0 ? 0.0 : doneCount / total;
    final isComplete = doneCount == total && total > 0;
    final isCheckpoint = chapter.isCheckpoint;

    final accentColor = isCheckpoint
        ? AppColors.amber
        : (isComplete ? AppColors.emerald : AppColors.sky);

    return Column(
      children: [
        if (showConnectorTop)
          Container(
            width: 3,
            height: 10,
            color: accentColor.withValues(alpha: 0.35),
          ),
        // Winding circular progress node
        Align(
          alignment: Alignment(alignmentX, 0),
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accentColor.withValues(alpha: 0.14),
              boxShadow: isCheckpoint
                  ? [
                      BoxShadow(
                        color: AppColors.amber.withValues(alpha: 0.25),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 62,
                  height: 62,
                  child: CircularProgressIndicator(
                    value: chapterProgress,
                    strokeWidth: 4.5,
                    backgroundColor: Theme.of(context).dividerColor,
                    color: accentColor,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isCheckpoint)
                      Icon(
                        isComplete
                            ? Icons.workspace_premium_rounded
                            : Icons.emoji_events_rounded,
                        color: AppColors.amber,
                        size: 22,
                      )
                    else
                      Text(
                        '${chapter.order}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: accentColor,
                        ),
                      ),
                    Text(
                      '$doneCount/$total',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isCheckpoint
                  ? AppColors.amber.withValues(alpha: 0.65)
                  : (isComplete
                        ? AppColors.emerald.withValues(alpha: 0.5)
                        : Theme.of(context).dividerColor),
              width: isCheckpoint ? 1.5 : 1,
            ),
          ),
          child: Container(
            decoration: isCheckpoint
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: [
                        AppColors.amber.withValues(alpha: 0.12),
                        AppColors.orange.withValues(alpha: 0.04),
                      ],
                    ),
                  )
                : null,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isCheckpoint) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.stars_rounded,
                              size: 14,
                              color: AppColors.amber,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              s.checkpointLabel,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppColors.amber,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        chapter.title(isAr),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  chapter.subtitle(isAr),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).hintColor,
                  ),
                ),
                const SizedBox(height: 10),
                ...chapter.lessons.map((lesson) {
                  final done = completedIds.contains(lesson.id);
                  final isNext = lesson.id == nextLessonId;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: isNext
                          ? accentColor.withValues(alpha: 0.12)
                          : Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onTapLesson(lesson),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isNext
                                  ? accentColor.withValues(alpha: 0.6)
                                  : Theme.of(context)
                                        .dividerColor
                                        .withValues(alpha: 0.7),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                done
                                    ? Icons.check_circle_rounded
                                    : (isNext
                                          ? Icons.play_circle_fill_rounded
                                          : Icons.radio_button_unchecked_rounded),
                                color: done
                                    ? AppColors.emerald
                                    : (isNext
                                          ? accentColor
                                          : Theme.of(context).hintColor),
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  lesson.title(isAr),
                                  style: TextStyle(
                                    fontWeight: isNext
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.amber.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '+${lesson.xpReward} XP',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.amber,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const LotusChevron(size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class LessonPlayerPage extends ConsumerWidget {
  const LessonPlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final state = ref.watch(coursesControllerProvider);
    final ctrl = ref.read(coursesControllerProvider.notifier);
    final step = state.currentStep;

    final totalSteps = state.lesson.steps.length;
    final progressValue =
        (state.stepIndex + (state.stepCompleted ? 1 : 0)) / totalSteps;

    final Color coachBg;
    final Color coachBorder;
    if (state.lessonCompleted) {
      coachBg = state.chapter.isCheckpoint
          ? AppColors.amber.withValues(alpha: 0.16)
          : AppColors.emerald.withValues(alpha: 0.14);
      coachBorder =
          state.chapter.isCheckpoint ? AppColors.amber : AppColors.emerald;
    } else if (state.stepCompleted) {
      coachBg = AppColors.emerald.withValues(alpha: 0.12);
      coachBorder = AppColors.emerald;
    } else if (state.wrongAttempt) {
      coachBg = AppColors.coral.withValues(alpha: 0.12);
      coachBorder = AppColors.coral;
    } else {
      coachBg = Theme.of(context).cardTheme.color ?? AppColors.darkSurface;
      coachBorder = Theme.of(context).dividerColor;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          state.lesson.title(isAr),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16.5),
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 14),
            child: Center(
              child: Chip(
                label: Text(
                  '${state.stepIndex + 1}/$totalSteps',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isSplit = constraints.maxWidth >= 760 &&
                constraints.maxWidth > constraints.maxHeight * 0.95;

            if (isSplit) {
              final boardSize = math
                  .min(constraints.maxHeight - 24, constraints.maxWidth * 0.54)
                  .clamp(220.0, 620.0);

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: boardSize + 24,
                    child: Center(
                      child: _buildBoard(
                        settings: settings,
                        state: state,
                        step: step,
                        ctrl: ctrl,
                        boardSize: boardSize,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(4, 12, 16, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildProgressBar(
                            context,
                            progressValue: progressValue,
                            isCheckpoint: state.chapter.isCheckpoint,
                          ),
                          const SizedBox(height: 12),
                          _buildCoachCard(
                            state: state,
                            step: step,
                            isAr: isAr,
                            s: s,
                            coachBg: coachBg,
                            coachBorder: coachBorder,
                          ),
                          const SizedBox(height: 14),
                          _buildControlsRow(
                            context,
                            state: state,
                            step: step,
                            ctrl: ctrl,
                            s: s,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _buildProgressBar(
                        context,
                        progressValue: progressValue,
                        isCheckpoint: state.chapter.isCheckpoint,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _buildCoachCard(
                        state: state,
                        step: step,
                        isAr: isAr,
                        s: s,
                        coachBg: coachBg,
                        coachBorder: coachBorder,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, boardConstraints) {
                          final rawSize = math.min(
                            boardConstraints.maxWidth - 24,
                            boardConstraints.maxHeight - 8,
                          );
                          final boardSize = rawSize <= 140
                              ? math.max(100.0, rawSize)
                              : rawSize.clamp(140.0, 560.0);
                          return Center(
                            child: _buildBoard(
                              settings: settings,
                              state: state,
                              step: step,
                              ctrl: ctrl,
                              boardSize: boardSize,
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                      child: _buildControlsRow(
                        context,
                        state: state,
                        step: step,
                        ctrl: ctrl,
                        s: s,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildProgressBar(
    BuildContext context, {
    required double progressValue,
    required bool isCheckpoint,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: progressValue.clamp(0.0, 1.0),
        minHeight: 7,
        backgroundColor: Theme.of(context).dividerColor,
        color: isCheckpoint ? AppColors.amber : AppColors.emerald,
      ),
    );
  }

  Widget _buildCoachCard({
    required CoursesState state,
    required LessonStep step,
    required bool isAr,
    required AppStrings s,
    required Color coachBg,
    required Color coachBorder,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: coachBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: coachBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            step.explanation(isAr),
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                state.stepCompleted
                    ? Icons.check_circle_rounded
                    : (state.wrongAttempt
                          ? Icons.error_outline_rounded
                          : Icons.touch_app_rounded),
                size: 16,
                color: state.stepCompleted
                    ? (state.lessonCompleted && state.chapter.isCheckpoint
                          ? AppColors.amber
                          : AppColors.emerald)
                    : (state.wrongAttempt ? AppColors.coral : AppColors.sky),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  state.lessonCompleted && state.chapter.isCheckpoint
                      ? '${s.checkpointPassed} (+${state.lesson.xpReward} XP)'
                      : (state.stepCompleted
                            ? s.lessonStepCorrect
                            : (state.wrongAttempt
                                  ? s.lessonStepWrong
                                  : s.tryMovePrompt)),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: state.stepCompleted
                        ? (state.lessonCompleted && state.chapter.isCheckpoint
                              ? AppColors.amber
                              : AppColors.emerald)
                        : (state.wrongAttempt
                              ? AppColors.coral
                              : AppColors.sky),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBoard({
    required AppSettings settings,
    required CoursesState state,
    required LessonStep step,
    required CoursesController ctrl,
    required double boardSize,
  }) {
    return ChessBoardWrapper(
      size: boardSize,
      orientation: state.orientation,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      shapes: state.shapes,
      annotations: state.annotations,
      onMove: (move, {viaDragAndDrop}) => ctrl.onUserMove(move),
      gameData: GameData(
        fen: state.position.fen,
        playerSide:
            (state.stepCompleted ||
                    state.waitingForOpponent ||
                    !step.isInteractive)
                ? PlayerSide.none
                : (state.position.turn == Side.white
                      ? PlayerSide.white
                      : PlayerSide.black),
        sideToMove: state.position.turn,
        validMoves: makeLegalMoves(state.position),
        lastMove: state.lastMove,
        kingSquareInCheck: state.position.isCheck
            ? state.position.board.kingOf(state.position.turn)
            : null,
      ),
    );
  }

  Widget _buildControlsRow(
    BuildContext context, {
    required CoursesState state,
    required LessonStep step,
    required CoursesController ctrl,
    required AppStrings s,
  }) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: (state.stepCompleted || !step.isInteractive)
                ? null
                : ctrl.requestHint,
            icon: const Icon(
              Icons.lightbulb_outline_rounded,
              size: 18,
            ),
            label: Text(
              s.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: ctrl.retryStep,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(
              s.retry,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            onPressed: state.canAdvance
                ? () {
                    if (state.isLastStep) {
                      ctrl.nextStep();
                      Navigator.of(context).pop();
                    } else {
                      ctrl.nextStep();
                    }
                  }
                : null,
            icon: Icon(
              state.isLastStep
                  ? Icons.check_rounded
                  : Icons.arrow_forward_rounded,
              size: 18,
            ),
            label: Text(
              state.isLastStep ? s.lessonCompleted : s.nextStep,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}
