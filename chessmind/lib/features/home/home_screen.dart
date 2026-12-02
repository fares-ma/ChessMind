import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/courses_data.dart';
import '../../data/endgames_data.dart';
import '../../data/puzzles_data.dart';
import '../openings/openings_controller.dart';
import '../profile/ranks_and_badges.dart';
import '../puzzles/daily_puzzle_service.dart';
import '../puzzles/puzzles_controller.dart';
import '../review/game_review_service.dart';
import '../train/placement_and_roadmap.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final engine = ref.watch(chessEngineProvider);
    final dueCardsCount = ref.watch(
      openingsControllerProvider.select((o) => o.dueCount),
    );
    final repertoireLinesCount = ref.watch(
      openingsControllerProvider.select((o) => o.repertoireLines.length),
    );
    final dailyAsync = ref.watch(dailyPuzzleProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;

    // Indexed SQLite + cloud totals (zero cold-start gzip decompression on Home!)
    const openingsCount = 3865;
    const puzzlesCount = 9821;
    final fallbackPuzzle =
        kChessPuzzles[DateTime.now().day % kChessPuzzles.length];
    final dailyBundle = dailyAsync.value ??
        DailyPuzzleBundle(
          puzzle: fallbackPuzzle,
          isLive: false,
          gameId: fallbackPuzzle.id,
          whitePlayer: 'White',
          blackPlayer: 'Black',
        );
    final featuredPuzzle = dailyBundle.puzzle;
    final rank = rankForXp(stats.xp);
    final rankProgress = progressToNextRank(stats.xp);
    final nextLesson = nextUnfinishedLesson(stats.completedLessonIds);
    final miniWeeks = StreakCalendarHelper.buildWeeks(
      stats.dailyActivity,
      weeks: 12,
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const ChessMindBrandLogo(size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.appTitle,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  Text(
                    engine.isNativeStockfish ? s.engineStockfish : s.engineDart,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.emerald,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => context.push('/profile'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: rank.color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: rank.color.withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(rank.icon, size: 15, color: rank.color),
                  const SizedBox(width: 4),
                  Text(
                    '${stats.xp} XP',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: rank.color,
                    ),
                  ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () =>
                ref.read(settingsProvider.notifier).toggleLocale(),
            child: Text(
              isAr ? 'EN' : 'عربي',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            tooltip: s.navSettings,
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, outerConstraints) {
          final isWideQuick = outerConstraints.maxWidth >= 720;
          final mainList = ResponsiveContentBox(
            maxWidth: 1080,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                // Hero Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.emerald.withValues(alpha: 0.22),
                        AppColors.teal.withValues(alpha: 0.08),
                      ],
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.emerald.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.welcomeTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.welcomeDesc,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _LibraryBadge(
                            icon: Icons.menu_book_rounded,
                            color: AppColors.sky,
                            label: '$openingsCount ${s.openingsLibraryCount}',
                          ),
                          _LibraryBadge(
                            icon: Icons.extension_rounded,
                            color: AppColors.emerald,
                            label: '$puzzlesCount ${s.puzzlesLibraryCount}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => context.go('/play'),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: Text(
                                s.startPlaying,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () => context.push('/profile'),
                            icon: Icon(rank.icon, size: 18, color: rank.color),
                            label: Text(
                              rank.title(isAr),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // Stats Row
                Row(
                  children: [
                    Expanded(
                      child: _StatTile(
                        icon: Icons.bolt_rounded,
                        color: AppColors.amber,
                        value: '${stats.puzzleElo}',
                        label: s.puzzleRating,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatTile(
                        icon: Icons.local_fire_department_rounded,
                        color: AppColors.orange,
                        value: '${stats.currentDailyStreak}',
                        label: s.dailyStreak,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatTile(
                        icon: Icons.extension_rounded,
                        color: AppColors.emerald,
                        value: '${stats.puzzlesSolvedIds.length}/$puzzlesCount',
                        label: s.solvedLabel,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatTile(
                        icon: Icons.flag_rounded,
                        color: AppColors.sky,
                        value:
                            '${stats.completedEndgameIds.length}/${kEndgameDrills.length}',
                        label: s.endgamesMastered,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Daily Streak Mini-Heatmap Card
                Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => context.push('/profile'),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(rank.icon, color: rank.color, size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${rank.title(isAr)} • ${stats.xp} XP',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${s.longestStreak}: ${stats.longestDailyStreak}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Theme.of(context).hintColor,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.chevron_right_rounded, size: 18),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: rankProgress,
                              minHeight: 6,
                              color: rank.color,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: miniWeeks.map((week) {
                                return Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 4,
                                  ),
                                  child: Column(
                                    children: week.map((cell) {
                                      final color = switch (cell.level) {
                                        0 => Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.45),
                                        1 => AppColors.emerald.withValues(
                                          alpha: 0.35,
                                        ),
                                        2 => AppColors.emerald.withValues(
                                          alpha: 0.58,
                                        ),
                                        3 => AppColors.emerald.withValues(
                                          alpha: 0.8,
                                        ),
                                        _ => AppColors.emerald,
                                      };
                                      return Container(
                                        width: 10,
                                        height: 10,
                                        margin: const EdgeInsets.only(
                                          bottom: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: color,
                                          borderRadius: BorderRadius.circular(
                                            2.5,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Continue Course + Due Flash Cards Row
                Row(
                  children: [
                    Expanded(
                      child: _QuickCard(
                        icon: Icons.route_rounded,
                        color: AppColors.sky,
                        title: s.continueCourse,
                        subtitle: nextLesson != null
                            ? nextLesson.title(isAr)
                            : '${stats.completedLessonIds.length}/${kAllCourseLessons.length} ${s.lessonCompleted}',
                        onTap: () => context.push('/courses'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickCard(
                        icon: Icons.bolt_rounded,
                        color: AppColors.amber,
                        title: s.flashModeTab,
                        subtitle: dueCardsCount > 0
                            ? '$dueCardsCount ${s.dueCardsLabel}'
                            : '$repertoireLinesCount ${s.repertoireTab}',
                        onTap: () => context.push('/openings'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Featured / Lichess Daily Puzzle Card
                Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: (dailyBundle.isLive
                              ? AppColors.emerald
                              : AppColors.amber)
                          .withValues(alpha: 0.16),
                      child: Icon(
                        Icons.psychology_rounded,
                        color: dailyBundle.isLive
                            ? AppColors.emerald
                            : AppColors.amber,
                      ),
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            dailyBundle.isLive
                                ? s.lichessDailyPuzzle
                                : s.dailyPuzzle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (dailyBundle.isLive) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.emerald.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.emerald.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              s.liveDailyBadge,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.emerald,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      dailyBundle.isLive &&
                              dailyBundle.whitePlayer.isNotEmpty &&
                              dailyBundle.blackPlayer.isNotEmpty
                          ? '${featuredPuzzle.title(isAr)} • ${dailyBundle.whitePlayer} vs ${dailyBundle.blackPlayer}'
                          : '${featuredPuzzle.title(isAr)} • ${featuredPuzzle.rating}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: FilledButton(
                      onPressed: () {
                        ref
                            .read(puzzlesControllerProvider.notifier)
                            .openCustomPuzzle(featuredPuzzle);
                        context.go('/puzzles');
                      },
                      child: Text(s.solveNow),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Quick Access Grid
                Text(
                  s.quickAccess,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: isWideQuick ? 4 : 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: isWideQuick ? 1.35 : 1.50,
                  children: [
                    _QuickCard(
                      icon: Icons.school_rounded,
                      color: AppColors.teal,
                      title: s.navCourses,
                      subtitle:
                          '${stats.completedLessonIds.length}/${kAllCourseLessons.length}',
                      onTap: () => context.push('/courses'),
                    ),
                    _QuickCard(
                      icon: Icons.menu_book_rounded,
                      color: AppColors.amber,
                      title: s.navOpenings,
                      subtitle: '$openingsCount ECO • ${s.flashModeTab}',
                      onTap: () => context.push('/openings'),
                    ),
                    _QuickCard(
                      icon: Icons.flag_rounded,
                      color: AppColors.sky,
                      title: s.navEndgames,
                      subtitle: '${kEndgameDrills.length} ${s.endgamesMastered}',
                      onTap: () => context.push('/endgames'),
                    ),
                    _QuickCard(
                      icon: Icons.analytics_rounded,
                      color: AppColors.emerald,
                      title: s.navReview,
                      subtitle: '${s.importOnline} • PGN',
                      onTap: () => context.go('/review'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  isAr ? 'أدوات التدريب' : 'Training Tools',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.bolt_rounded, size: 16, color: AppColors.amber),
                      label: Text(
                        isAr ? 'مواقف الفلاش' : 'Flash Positions',
                      ),
                      onPressed: () => context.push('/flash-positions'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.account_tree_rounded, size: 16, color: AppColors.sky),
                      label: Text(
                        isAr ? 'شجرة الافتتاحيات' : 'Opening Tree',
                      ),
                      onPressed: () => context.push('/opening-tree'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.style_rounded, size: 16),
                      label: Text(
                        isAr
                            ? 'بطاقات الأخطاء (${stats.activeMistakeCardsCount})'
                            : 'Mistakes (${stats.activeMistakeCardsCount})',
                      ),
                      onPressed: () => context.push('/flashcards'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.quiz_outlined, size: 16),
                      label: Text(
                        isAr ? 'تحديد المستوى' : 'Placement Test',
                      ),
                      onPressed: () => context.push('/placement'),
                    ),
                    ActionChip(
                      avatar: Icon(
                        settings.isRegisteredAccount
                            ? Icons.verified_user_rounded
                            : Icons.person_add_alt_1_rounded,
                        size: 16,
                        color: AppColors.emerald,
                      ),
                      label: Text(
                        settings.isRegisteredAccount
                            ? (isAr ? 'حسابي' : 'My Account')
                            : (isAr ? 'حفظ التقدم' : 'Sign In'),
                      ),
                      onPressed: () => context.push('/account'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      leading: const Icon(Icons.tune_rounded, size: 19),
                      title: Text(
                        isAr ? 'المزيد من أدوات التدريب المتقدمة' : 'More Training Tools',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ActionChip(
                                avatar: const Icon(Icons.route_rounded, size: 16),
                                label: Text(
                                  isAr ? 'خطة 90 يوم' : '90-Day Plan',
                                ),
                                onPressed: () => context.push('/roadmap'),
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.psychology_alt_rounded, size: 16),
                                label: Text(
                                  isAr ? 'Playout + السبب' : 'Playout & Why',
                                ),
                                onPressed: () => context.push('/playout'),
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.biotech_rounded, size: 16),
                                label: Text(
                                  isAr ? 'مختبر FEN' : 'Position Lab',
                                ),
                                onPressed: () => context.push('/position-lab'),
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.visibility_rounded, size: 16),
                                label: Text(
                                  isAr ? 'رؤية الرقعة' : 'Board Vision',
                                ),
                                onPressed: () => context.push('/board-vision'),
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.workspace_premium_rounded, size: 16),
                                label: Text(isAr ? 'اختبار الرتبة' : 'Rank Test'),
                                onPressed: () => context.push('/rank-test'),
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.auto_fix_high_rounded, size: 16),
                                label: Text(
                                  isAr ? 'معالج الإعداد' : 'Setup Wizard',
                                ),
                                onPressed: () => context.push('/onboarding'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                // Recent Saved Games
                Text(
                  s.recentGames,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (stats.savedGames.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        s.noSavedGames,
                        style: TextStyle(color: Theme.of(context).hintColor),
                      ),
                    ),
                  )
                else
                  ...stats.savedGames.take(8).map(
                    (g) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.emerald.withValues(
                              alpha: 0.14,
                            ),
                            child: Text(
                              g.result,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppColors.emerald,
                              ),
                            ),
                          ),
                          title: Text(
                            g.title,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${g.moveCount} ${s.movesLabel} • ${s.tapToReview}',
                          ),
                          trailing: IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 20,
                            ),
                            onPressed: () => ref
                                .read(userStatsProvider.notifier)
                                .deleteGame(g.id),
                          ),
                          onTap: () {
                            ref
                                .read(reviewControllerProvider.notifier)
                                .analyzePgn(g.pgn);
                            context.go('/review');
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );

          if (ResponsiveLayout.isExpandedTablet(outerConstraints.maxWidth)) {
            final rarity = stats.playerRarity;
            final proj = SkillCalibrator.computeEloProjection(
              currentElo: stats.effectiveElo,
              completedItems: stats.completedLessonIds.length,
              totalItems: 162,
              lessonsPerDay: 2,
            );
            return SplitTelemetryCockpit(
              telemetryPane: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Text(
                    isAr ? 'القياس المباشر' : 'Live Telemetry',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rarity.name(isAr),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: rarity.accent,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Elo ~${stats.effectiveElo} • 90d ~${proj.projectedElo90d}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isAr
                                ? 'سلسلة: ${stats.effectiveForgivingStreak}'
                                : 'Streak: ${stats.effectiveForgivingStreak}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: () => context.push('/roadmap'),
                    icon: const Icon(Icons.route_rounded),
                    label: Text(isAr ? 'خطة 6 مراحل' : '6-Stage Plan'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/position-lab'),
                    icon: const Icon(Icons.biotech_rounded),
                    label: Text(isAr ? 'مختبر FEN' : 'Position Lab'),
                  ),
                ],
              ),
              primaryPane: mainList,
              inspectorPane: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Text(
                    isAr ? 'المدرب والتدريب السريع' : 'Quick Drills',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                    leading: const Icon(Icons.style_rounded, color: AppColors.amber),
                    title: Text(isAr ? 'بطاقات الأخطاء' : 'Mistake Cards'),
                    subtitle: Text('${stats.activeMistakeCardsCount}'),
                    onTap: () => context.push('/flashcards'),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                    leading: const Icon(Icons.visibility_rounded, color: AppColors.sky),
                    title: Text(isAr ? 'رؤية الرقعة' : 'Board Vision'),
                    subtitle: Text('Best: ${stats.bestVisionScore}'),
                    onTap: () => context.push('/board-vision'),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                    leading: const Icon(Icons.psychology_alt_rounded, color: AppColors.emerald),
                    title: Text(isAr ? 'Playout' : 'Coach Playout'),
                    onTap: () => context.push('/playout'),
                  ),
                ],
              ),
            );
          }

          return mainList;
        },
      ),
    );
  }
}

class _LibraryBadge extends StatelessWidget {
  const _LibraryBadge({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 2),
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

class _QuickCard extends StatelessWidget {
  const _QuickCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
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
      ),
    );
  }
}
