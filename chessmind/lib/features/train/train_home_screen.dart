import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/courses_data.dart';
import '../../data/endgames_data.dart';
import '../../data/lotus_courses_loader.dart';
import '../../data/puzzles_data.dart';
import '../account/auto_blunder_service.dart';
import '../account/chess_accounts_service.dart';
import '../account/connect_accounts_sheet.dart';
import '../account/guided_coach_plan.dart';
import '../account/player_calibration_service.dart';
import '../courses/courses_controller.dart';
import '../courses/courses_screen.dart';
import '../courses/lotus_lesson_player.dart';
import '../openings/openings_controller.dart';
import '../puzzles/daily_puzzle_service.dart';
import '../puzzles/puzzles_controller.dart';
import '../review/game_review_service.dart';

/// Tab 1: Authentic Lotus Chess Main Screen — Winding Stepping-Stone Snake/Ladder Path.
/// - Clean top header with Streak pill, Tools icon, and circular Profile avatar (no Account tab in bottom bar).
/// - 4 calm Lotus mode pills: السلم (Path) | الافتتاحيات (Openings) | الألغاز (Puzzles) | النهايات (Endgames).
/// - Default view renders the signature winding stepping-stone ladder (`item_snake` + `path_node` + `start_bubble`)
///   backed by all 162 real interactive lessons!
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
                isAr ? 'أدوات التدريب' : 'Training Tools',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              LotusGroupedList(
                children: [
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
                          ? '5 مواقف سريعة لضبط مرحلتك على السلم'
                          : '5 quick positions to calibrate your stage',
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
    final dueCardsCount = ref.watch(
      openingsControllerProvider.select((o) => o.dueCount),
    );
    final repertoireLinesCount = ref.watch(
      openingsControllerProvider.select((o) => o.repertoireLines.length),
    );
    final dailyAsync = ref.watch(dailyPuzzleProvider);
    final lotusDb = ref.watch(lotusCoursesDatabaseProvider).value;

    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    final fallbackPuzzle =
        kChessPuzzles[DateTime.now().day % kChessPuzzles.length];
    final dailyPuzzle = dailyAsync.value?.puzzle ?? fallbackPuzzle;

    return Scaffold(
      body: SafeArea(
        child: WideReadingColumn(
          maxWidth: 760,
          horizontalPadding: 18,
          child: Column(
            children: [
              // Lotus Minimalist Top Header (Profile Avatar in top corner, NOT bottom bar)
              Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 14),
                child: Row(
                  children: [
                    if (!isWide) ...[
                      const ChessMindBrandLogo(size: 32),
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
                    // Streak pill
                    _TopPillButton(
                      icon: Icons.local_fire_department_rounded,
                      iconColor: AppColors.amber,
                      label: '${stats.currentDailyStreak}',
                      onTap: () => context.push('/profile'),
                    ),
                    const SizedBox(width: 8),
                    // Quiet Tools menu button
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
                    // Top-corner Profile / Account avatar (Lotus Chess pattern)
                    _TopCircleIconButton(
                      icon: Icons.person_outline_rounded,
                      onTap: () => context.push('/account'),
                    ),
                  ],
                ),
              ),

              // Lotus Mode Switcher Pills (official Lotus Chess 4.0.6 labels)
              LotusSegmentedTabs(
                labels: isAr
                    ? const ['الأساسيات', 'الافتتاحيات', 'ألغاز', 'نهايات']
                    : const ['Foundations', 'Openings', 'Puzzles', 'Endgames'],
                selectedIndex: _subTab,
                onChanged: (idx) => setState(() => _subTab = idx),
              ),
              const SizedBox(height: 14),

              // Active Mode View
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey(_subTab),
                    child: switch (_subTab) {
                      0 => _LotusSnakeLadderView(
                          isAr: isAr,
                          lotusDb: lotusDb,
                          completedIds: stats.completedLessonIds,
                          effectiveElo: stats.effectiveElo,
                          activeMistakeCount: stats.activeMistakeCardsCount,
                          isCalibrated: stats.placementCompleted ||
                              stats.placementEstimatedElo != null ||
                              settings.lichessUsername.isNotEmpty ||
                              settings.chessComUsername.isNotEmpty,
                          hasLinkedAccount:
                              settings.lichessUsername.isNotEmpty ||
                                  settings.chessComUsername.isNotEmpty,
                        ),
                      1 => _OpeningsSubView(
                          isAr: isAr,
                          dueCardsCount: dueCardsCount,
                          repertoireLinesCount: repertoireLinesCount,
                        ),
                      2 => _PuzzlesSubView(
                          isAr: isAr,
                          puzzleElo: stats.puzzleElo,
                          solvedCount: stats.puzzlesSolvedIds.length,
                          dailyPuzzle: dailyPuzzle,
                          onSolveDaily: () {
                            ref
                                .read(puzzlesControllerProvider.notifier)
                                .openCustomPuzzle(dailyPuzzle);
                            context.push('/puzzles');
                          },
                          onOpenAllPuzzles: () => context.push('/puzzles'),
                        ),
                      _ => _EndgamesSubView(
                          isAr: isAr,
                          completedCount: stats.completedEndgameIds.length,
                          totalCount:
                              ref.watch(endgamesDatabaseProvider).value?.length ??
                                  kEndgameDrills.length,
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

/// Winding Stepping-Stone Snake/Ladder Path (`item_snake` + `path_node` + `start_bubble`).
/// Automatically places the player at their Elo-calibrated chapter across all 14 stages,
/// with a 1-tap Chapter Switcher, tactile 3D nodes, dual-tone dashed/solid Bézier path,
/// and breathing animated halo on the active lesson.
class _LotusSnakeLadderView extends ConsumerStatefulWidget {
  const _LotusSnakeLadderView({
    required this.isAr,
    required this.lotusDb,
    required this.completedIds,
    required this.effectiveElo,
    required this.activeMistakeCount,
    required this.isCalibrated,
    required this.hasLinkedAccount,
  });

  final bool isAr;
  final LotusCoursesDatabase? lotusDb;
  final Set<String> completedIds;
  final int effectiveElo;
  final int activeMistakeCount;
  final bool isCalibrated;
  final bool hasLinkedAccount;

  @override
  ConsumerState<_LotusSnakeLadderView> createState() =>
      _LotusSnakeLadderViewState();
}

class _LotusSnakeLadderViewState extends ConsumerState<_LotusSnakeLadderView> {
  int? _manualChapterIndex;

  void _openCoachStudyDigestSheet(
    BuildContext context, {
    required bool isAr,
    required CoachStudyDigest? digest,
    required int activeMistakeCount,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final pTheme = digest?.primaryTheme ?? 'hangingPiece';
    final focusLabel = isAr
        ? CoachStudyDigest.themeLabelAr(pTheme)
        : CoachStudyDigest.themeLabelEn(pTheme);

    var isDeepScanning = false;
    var scanCancelled = false;
    var scanGameIdx = 0;
    var scanTotalGames = 0;
    var scanPlyDone = 0;
    var scanTotalPlies = 0;
    int? deepFoundCount;
    var currentMistakeCount = activeMistakeCount;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final savedGames = ref.read(userStatsProvider).savedGames;
          final settings = ref.read(settingsProvider);
          final handles = <String>{
            if (settings.lichessUsername.trim().isNotEmpty)
              settings.lichessUsername.trim(),
            if (settings.chessComUsername.trim().isNotEmpty)
              settings.chessComUsername.trim(),
          };
          final engine = ref.read(chessEngineProvider);

          Future<void> runDeepScan() async {
            if (isDeepScanning || savedGames.isEmpty) return;
            scanCancelled = false;
            setSheetState(() {
              isDeepScanning = true;
              deepFoundCount = null;
              scanGameIdx = 0;
              scanTotalGames = math.min(3, savedGames.length);
              scanPlyDone = 0;
              scanTotalPlies = 0;
            });
            try {
              final deepCards = await AutoBlunderExtractor.extractDeepWithStockfish(
                savedGames,
                usernames: handles,
                engine: engine,
                maxGames: 3,
                maxCards: 6,
                isCancelled: () => scanCancelled,
                onProgress: (gIdx, gTotal, pDone, pTotal) {
                  if (!ctx.mounted) return;
                  setSheetState(() {
                    scanGameIdx = gIdx;
                    scanTotalGames = gTotal;
                    scanPlyDone = pDone;
                    scanTotalPlies = pTotal;
                  });
                },
              );
              if (!scanCancelled) {
                final statsCtrl = ref.read(userStatsProvider.notifier);
                for (final c in deepCards) {
                  statsCtrl.upsertMistakeCard(c);
                }
                if (ctx.mounted) {
                  setSheetState(() {
                    deepFoundCount = deepCards.length;
                    currentMistakeCount =
                        ref.read(userStatsProvider).activeMistakeCardsCount;
                  });
                }
              }
            } finally {
              if (ctx.mounted) {
                setSheetState(() => isDeepScanning = false);
              }
            }
          }

          final double? progressValue = (scanTotalGames > 0 && scanTotalPlies > 0)
              ? ((scanGameIdx + (scanPlyDone / scanTotalPlies)) / scanTotalGames)
                  .clamp(0.0, 1.0)
              : null;

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr
                        ? 'ملخص أخطائك وخطة المذاكرة'
                        : 'Your Mistake Digest & Study Plan',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    digest != null
                        ? digest.studyRecommendation(isAr)
                        : (isAr
                            ? 'استخرجنا أهم الفرص التكتيكية والأخطاء من مبارياتك الأخيرة لتتدرب عليها فوراً.'
                            : 'We extracted the key blunders and missed tactics from your recent games.'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: muted,
                      height: 1.5,
                    ),
                  ),
                  if (isDeepScanning) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.emerald.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.emerald.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.memory_rounded,
                                size: 18,
                                color: AppColors.emerald,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isAr
                                      ? 'تحليل عميق (${engine.engineDisplayName}): مباراة ${scanGameIdx + 1}/$scanTotalGames • نقلة $scanPlyDone/$scanTotalPlies'
                                      : 'Deep scan (${engine.engineDisplayName}): game ${scanGameIdx + 1}/$scanTotalGames • ply $scanPlyDone/$scanTotalPlies',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => scanCancelled = true,
                                child: Text(isAr ? 'إلغاء' : 'Cancel'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: progressValue,
                              minHeight: 6,
                              color: AppColors.emerald,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (deepFoundCount != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.emerald.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        deepFoundCount! > 0
                            ? (isAr
                                ? '✓ تم رصد $deepFoundCount أغلاط تكتيكية عميقة بـ Stockfish 19 وإضافتها لبطاقات التدريب!'
                                : '✓ Found $deepFoundCount deep Stockfish 19 blunders and added them to your Mistake Flashcards!')
                            : (isAr
                                ? '✓ تحليل Stockfish 19 العميق اكتمل — لا توجد أخطاء فادحة (>= 1.8 بيدق) في آخر 3 مباريات!'
                                : '✓ Deep Stockfish 19 scan complete — zero major blunders (>= 1.8 pawns) in your last 3 games!'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.emerald,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  LotusGroupedList(
                    children: [
                      if (currentMistakeCount > 0)
                        LotusListRow(
                          icon: Icons.style_outlined,
                          title: isAr
                              ? 'تدرّب على بطاقات أغلاطك ($currentMistakeCount)'
                              : 'Drill Your Mistake Flashcards ($currentMistakeCount)',
                          subtitle: isAr
                              ? 'أعد لعب المواقف الحرجة التي أخطأت فيها حتى تتقنها'
                              : 'Replay the exact critical positions from your games',
                          onTap: () {
                            Navigator.of(ctx).pop();
                            context.push('/flashcards');
                          },
                        ),
                      if (savedGames.isNotEmpty)
                        LotusListRow(
                          icon: Icons.memory_rounded,
                          title: isAr
                              ? 'تحليل عميق بـ Stockfish 19 لآخر 3 مباريات'
                              : 'Deep Stockfish 19 Scan (Last 3 Games)',
                          subtitle: isAr
                              ? 'يكشف الأخطاء العميقة (2-3 نقلات) ويحوّلها تلقائياً لبطاقات تدريب أوفلاين'
                              : 'Finds deeper 2–3 move tactical & positional blunders offline',
                          onTap: isDeepScanning ? () {} : runDeepScan,
                        ),
                      LotusListRow(
                        icon: Icons.extension_outlined,
                        title: isAr
                            ? 'ذاكر ألغاز: $focusLabel'
                            : 'Practice "$focusLabel" Puzzles',
                        subtitle: isAr
                            ? 'تدريب تكتيكي موجّه لعلاج أبرز نقطة ضعف ظهرت في مبارياتك'
                            : 'Targeted tactical drills matched to your primary weakness',
                        onTap: () {
                          Navigator.of(ctx).pop();
                          final targetPuzzleTheme =
                              pTheme == 'opening' ? 'opening' : pTheme;
                          ref
                              .read(puzzlesControllerProvider.notifier)
                              .selectTheme(targetPuzzleTheme);
                          context.push('/puzzles');
                        },
                      ),
                      if (digest?.weakestOpeningName != null)
                        LotusListRow(
                          icon: Icons.menu_book_outlined,
                          title: isAr
                              ? 'راجع افتتاحية: ${digest!.weakestOpeningName}'
                              : 'Study Opening: ${digest!.weakestOpeningName}',
                          subtitle: isAr
                              ? 'نسبة فوزك الحالية ${digest.weakestOpeningWinRate?.toStringAsFixed(0) ?? '0'}% — استكشف النقلات الأفضل'
                              : 'Current win rate ${digest.weakestOpeningWinRate?.toStringAsFixed(0) ?? '0'}% — explore main lines',
                          onTap: () {
                            Navigator.of(ctx).pop();
                            context.push('/openings');
                          },
                        ),
                      LotusListRow(
                        icon: Icons.analytics_outlined,
                        title: isAr
                            ? 'مراجعة المباريات نقلة بنقلة مع Stockfish'
                            : 'Move-by-Move Stockfish Game Review',
                        subtitle: isAr
                            ? 'افتح شاشة التحليل الكامل لمبارياتك المستوردة'
                            : 'Open full engine evaluation for your imported games',
                        onTap: () {
                          Navigator.of(ctx).pop();
                          context.go('/review');
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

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
                      ? 'جميع مراحل السلم (${allChapters.length})'
                      : 'All Ladder Stages (${allChapters.length})',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.isCalibrated
                      ? (isAr
                          ? 'مستواك المعاير: Elo ${widget.effectiveElo} — المرحلة المقترحة هي المرحلة ${recommendedIdx + 1}'
                          : 'Calibrated Elo ${widget.effectiveElo} — Recommended Stage ${recommendedIdx + 1}')
                      : (isAr
                          ? 'اختر أي مرحلة للبدء منها أو اربط حسابك لتحديد مستواك تلقائياً'
                          : 'Pick any stage to jump to, or link your account to auto-place'),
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
                      final isSkippedBelow =
                          widget.isCalibrated && idx < recommendedIdx;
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
                                  color: AppColors.emerald.withValues(alpha: 0.16),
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
                              )
                            else if (isSkippedBelow)
                              Text(
                                isAr ? 'متخطّى' : 'Placed above',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: muted,
                                  fontWeight: FontWeight.w600,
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

    // Show a focused, silky 2-chapter window starting right at the player's
    // calibrated (or manually picked) stage with ALL lessons unlocked.
    final visibleChapters = allChapters.sublist(
      startIdx,
      math.min(startIdx + 2, allChapters.length),
    );

    // Attach the bouncing "Start / ابدأ" bubble to the first unfinished node
    // in the player's current chapter window.
    String? activeNodeId;
    for (final ch in visibleChapters) {
      for (final node in ch.nodes) {
        if (!node.completed) {
          activeNodeId = node.id;
          break;
        }
      }
      if (activeNodeId != null) break;
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final hasNextWindow = startIdx + visibleChapters.length < allChapters.length;
    final syncState = ref.watch(accountSyncProvider);
    final latestDigest = syncState.latestDigest;
    final autoCoach = ref.watch(settingsProvider.select((s) => s.autoCoachEnabled));
    final guidedPlan = ref.watch(playerGuidedPlanProvider);

    Future<void> runGuidedStep(GuidedMissionStep step) async {
      final progressCtrl = ref.read(guidedChainProgressProvider.notifier);
      switch (step.id) {
        case 'fix_mistakes':
          await progressCtrl.markDone(step.id);
          if (context.mounted) context.push('/flashcards');
        case 'review_game':
          if (guidedPlan.priorityGames.isNotEmpty) {
            final game = guidedPlan.priorityGames.firstWhere(
              (g) => g.id == step.targetGameId,
              orElse: () => guidedPlan.priorityGames.first,
            );
            await progressCtrl.markDone(step.id);
            ref.read(reviewControllerProvider.notifier).analyzePgn(game.pgn);
            if (context.mounted) context.go('/games');
          }
        case 'play_calibration':
          await progressCtrl.markDone(step.id);
          if (context.mounted) context.go('/play');
        case 'tactical_drills':
          if (step.puzzleTheme != null && step.puzzleTheme!.isNotEmpty) {
            ref
                .read(puzzlesControllerProvider.notifier)
                .selectTheme(step.puzzleTheme);
          }
          await progressCtrl.markDone(step.id);
          if (context.mounted) context.push('/puzzles');
        case 'guided_lesson':
          await progressCtrl.markDone(step.id);
          for (final ch in visibleChapters) {
            for (final n in ch.nodes) {
              if (n.id == activeNodeId) {
                if (context.mounted) _launchNode(context, ref, n);
                return;
              }
            }
          }
          if (visibleChapters.isNotEmpty &&
              visibleChapters.first.nodes.isNotEmpty &&
              context.mounted) {
            _launchNode(context, ref, visibleChapters.first.nodes.first);
          }
        case 'weak_opening':
          await progressCtrl.markDone(step.id);
          if (context.mounted) context.push('/openings');
      }
    }

    final nextStep = guidedPlan.nextRequiredStep;

    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 48),
      children: [
        // Auto-Pilot Guided Daily Mission Chain (Default ON; toggleable to manual in Settings)
        if (autoCoach)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LotusElevatedCard(
              padding: const EdgeInsets.all(15),
              radius: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 18,
                        color: AppColors.emerald,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'خطتك المقرّرة اليوم (${guidedPlan.completedStepsCount}/${guidedPlan.steps.length})'
                              : 'Today’s Assigned Plan (${guidedPlan.completedStepsCount}/${guidedPlan.steps.length})',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => context.push('/coach-report'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          isAr ? 'التقرير الكامل' : 'Full Report',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Compact visual 4-step connected chain indicator
                  Row(
                    children: [
                      for (var i = 0; i < guidedPlan.steps.length; i++) ...[
                        Expanded(
                          child: Container(
                            height: 5,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              color: guidedPlan.steps[i].completed
                                  ? AppColors.emerald
                                  : (!guidedPlan.steps[i].locked
                                      ? AppColors.amber
                                      : theme.dividerColor.withValues(alpha: 0.4)),
                            ),
                          ),
                        ),
                        if (i < guidedPlan.steps.length - 1)
                          const SizedBox(width: 5),
                      ],
                    ],
                  ),
                  const SizedBox(height: 11),
                  if (nextStep != null) ...[
                    Text(
                      '${isAr ? 'الخطوة' : 'Step'} ${nextStep.stepNumber}: ${nextStep.title(isAr)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      nextStep.reason(isAr),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 11),
                    FilledButton.icon(
                      onPressed: () => runGuidedStep(nextStep),
                      icon: const Icon(Icons.play_arrow_rounded, size: 19),
                      label: Text(
                        nextStep.cta(isAr),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ] else ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.verified_rounded,
                          color: AppColors.emerald,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'أنجزت خطة اليوم بالكامل! استمر في السُلّم أو راجع تقريرك.'
                                : 'All daily guided steps completed! Continue your ladder or view your report.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.emerald,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          )
        // Classic Manual Mode ("تمرين اليوم": عزّز vs اكتشف) when Auto-Pilot is turned OFF
        else if (widget.completedIds.isNotEmpty || widget.activeMistakeCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LotusElevatedCard(
              padding: const EdgeInsets.all(14),
              radius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr ? 'تمرين اليوم' : "Today's Workout",
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            if (widget.activeMistakeCount > 0) {
                              context.push('/flashcards');
                            } else {
                              context.push('/openings');
                            }
                          },
                          icon: const Icon(Icons.replay_rounded, size: 17),
                          label: Text(
                            isAr ? 'عزّز' : 'Strengthen',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            for (final ch in visibleChapters) {
                              for (final n in ch.nodes) {
                                if (n.id == activeNodeId) {
                                  _launchNode(context, ref, n);
                                  return;
                                }
                              }
                            }
                            if (visibleChapters.isNotEmpty &&
                                visibleChapters.first.nodes.isNotEmpty) {
                              _launchNode(
                                context,
                                ref,
                                visibleChapters.first.nodes.first,
                              );
                            }
                          },
                          icon: const Icon(Icons.explore_outlined, size: 17),
                          label: Text(
                            isAr ? 'اكتشف' : 'Discover',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        // Top Personalized Calibration Strip (Lotus-style jump-to-level banner)
        if (widget.isCalibrated)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LotusElevatedCard(
              onTap: () => _openChapterPicker(
                context,
                allChapters: allChapters,
                recommendedIdx: recommendedIdx,
                currentIdx: startIdx,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              radius: 16,
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.emerald.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.auto_graph_rounded,
                      size: 18,
                      color: AppColors.emerald,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr
                              ? 'مسارك مضبوط على Elo ${widget.effectiveElo}'
                              : 'Path calibrated to Elo ${widget.effectiveElo}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          recommendedIdx > 0 && startIdx == recommendedIdx
                              ? (isAr
                                  ? 'تخطّينا أول $recommendedIdx مراحل أساسية • المرحلة ${startIdx + 1} من ${allChapters.length}'
                                  : 'Skipped first $recommendedIdx basic stages • Stage ${startIdx + 1} of ${allChapters.length}')
                              : (isAr
                                  ? 'المرحلة ${startIdx + 1} من ${allChapters.length} • اضغط للتنقل بين المراحل'
                                  : 'Stage ${startIdx + 1} of ${allChapters.length} • Tap to switch stages'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.unfold_more_rounded, size: 18, color: muted),
                ],
              ),
            ),
          )
        else if (!widget.hasLinkedAccount)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LotusElevatedCard(
              onTap: () => ConnectAccountsSheet.show(
                context,
                initialPlatform: 'chesscom',
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              radius: 16,
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkSurfaceElevated
                          : AppColors.lightSurfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.bolt_rounded, size: 18),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr
                              ? 'تخطّ المراحل السهلة وابدأ من مستواك'
                              : 'Skip basics & start at your real level',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          isAr
                              ? 'اربط Chess.com أو Lichess لضبط السلم تلقائياً من تقييمك'
                              : 'Link Chess.com or Lichess to auto-calibrate your path',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: muted),
                ],
              ),
            ),
          ),

        // Auto-extracted missed tactics & Coach Post-Game Study Digest
        if (widget.activeMistakeCount > 0 || latestDigest != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LotusElevatedCard(
              onTap: () => _openCoachStudyDigestSheet(
                context,
                isAr: isAr,
                digest: latestDigest,
                activeMistakeCount: widget.activeMistakeCount,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              radius: 16,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.flash_on_rounded,
                      size: 19,
                      color: AppColors.amber,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          latestDigest != null
                              ? latestDigest.headline(isAr)
                              : (isAr
                                  ? 'وجدنا ${widget.activeMistakeCount} فرص ضائعة في مبارياتك'
                                  : '${widget.activeMistakeCount} missed tactics from your games'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          latestDigest != null
                              ? latestDigest.studyRecommendation(isAr)
                              : (isAr
                                  ? 'تدرّب عليها في دقيقة وحوّل أخطاءك إلى قوة'
                                  : 'Drill them in 1 minute to lock in the pattern'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: muted),
                ],
              ),
            ),
          ),

        // Stepping-stone chapters in the current window
        for (var i = 0; i < visibleChapters.length; i++) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ChapterBanner(
                  chapterIndex: startIdx + i + 1,
                  totalChapters: allChapters.length,
                  title: visibleChapters[i].title,
                  eloBracket: PlayerCalibrationService.eloBracketForChapter(
                    startIdx + i,
                  ),
                  isRecommended:
                      widget.isCalibrated && (startIdx + i) == recommendedIdx,
                  completed: visibleChapters[i].completedCount,
                  total: visibleChapters[i].nodes.length,
                  isAr: isAr,
                  onTap: () => _openChapterPicker(
                    context,
                    allChapters: allChapters,
                    recommendedIdx: recommendedIdx,
                    currentIdx: startIdx,
                  ),
                ),
                const SizedBox(height: 18),
                _SnakeChapterPath(
                  nodes: visibleChapters[i].nodes,
                  activeNodeId: activeNodeId,
                  isAr: isAr,
                  onTapNode: (node) => _launchNode(context, ref, node),
                ),
              ],
            ),
          ),
        ],

        // Bottom stage navigation actions
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (startIdx > 0) ...[
                OutlinedButton.icon(
                  onPressed: () => setState(
                    () => _manualChapterIndex = math.max(0, startIdx - 1),
                  ),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                  label: Text(isAr ? 'المرحلة السابقة' : 'Previous'),
                ),
                const SizedBox(width: 10),
              ],
              if (hasNextWindow)
                FilledButton.icon(
                  onPressed: () => setState(
                    () => _manualChapterIndex =
                        math.min(allChapters.length - 1, startIdx + 1),
                  ),
                  icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                  label: Text(
                    isAr
                        ? 'المرحلة التالية (${startIdx + 2})'
                        : 'Next Stage (${startIdx + 2})',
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
                        ? 'جميع المراحل (${allChapters.length})'
                        : 'All ${allChapters.length} Stages',
                  ),
                ),
            ],
          ),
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
          nodes: lessons.map((l) {
            return _LadderNode(
              id: l.id,
              title: l.title(isAr),
              completed: completedIds.contains(l.id),
              icon: _iconForLessonIndex(lessons.indexOf(l)),
              lotusChapter: ch,
              lotusLesson: l,
            );
          }).toList(growable: false),
        );
      }).toList(growable: false);
    }

    return kCourseChapters.map((ch) {
      return _LadderChapter(
        title: ch.title(isAr),
        nodes: ch.lessons.map((l) {
          return _LadderNode(
            id: l.id,
            title: l.title(isAr),
            completed: completedIds.contains(l.id),
            icon: _iconForLessonIndex(ch.lessons.indexOf(l)),
            legacyChapter: ch,
            legacyLesson: l,
          );
        }).toList(growable: false),
      );
    }).toList(growable: false);
  }

  static IconData _iconForLessonIndex(int i) {
    const icons = [
      Icons.play_arrow_rounded,
      Icons.bolt_rounded,
      Icons.extension_outlined,
      Icons.shield_outlined,
      Icons.auto_awesome_outlined,
      Icons.flag_outlined,
      Icons.psychology_outlined,
      Icons.emoji_events_outlined,
    ];
    return icons[i % icons.length];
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
    required this.icon,
    this.lotusChapter,
    this.lotusLesson,
    this.legacyChapter,
    this.legacyLesson,
  });

  final String id;
  final String title;
  final bool completed;
  final IconData icon;
  final LotusCourseChapter? lotusChapter;
  final LotusCourseLesson? lotusLesson;
  final CourseChapter? legacyChapter;
  final CourseLesson? legacyLesson;
}

class _ChapterBanner extends StatelessWidget {
  const _ChapterBanner({
    required this.chapterIndex,
    required this.totalChapters,
    required this.title,
    required this.eloBracket,
    required this.isRecommended,
    required this.completed,
    required this.total,
    required this.isAr,
    required this.onTap,
  });

  final int chapterIndex;
  final int totalChapters;
  final String title;
  final String eloBracket;
  final bool isRecommended;
  final int completed;
  final int total;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final ratio = total > 0 ? completed / total : 0.0;

    return LotusElevatedCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: isRecommended
                      ? AppColors.emerald.withValues(alpha: 0.16)
                      : (isDark
                          ? AppColors.darkSurfaceElevated
                          : AppColors.lightSurfaceElevated),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isAr
                      ? 'المرحلة $chapterIndex / $totalChapters'
                      : 'STAGE $chapterIndex / $totalChapters',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isRecommended ? AppColors.emerald : muted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  eloBracket,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$completed / $total',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: muted),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 16.5,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: ratio),
              duration: const Duration(milliseconds: 480),
              curve: Curves.easeOutCubic,
              builder: (_, val, _) => LinearProgressIndicator(
                value: val,
                minHeight: 5,
                backgroundColor: isDark
                    ? AppColors.darkSurfaceElevated
                    : AppColors.lightSurfaceElevated,
                valueColor: AlwaysStoppedAnimation<Color>(
                  ratio >= 1.0 ? AppColors.emerald : theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders the smooth dual-tone Bézier S-curve connector behind tactile 3D stepping-stone nodes.
class _SnakeChapterPath extends StatelessWidget {
  const _SnakeChapterPath({
    required this.nodes,
    required this.activeNodeId,
    required this.isAr,
    required this.onTapNode,
  });

  final List<_LadderNode> nodes;
  final String? activeNodeId;
  final bool isAr;
  final ValueChanged<_LadderNode> onTapNode;

  static const double _stepHeight = 122.0;
  static const List<double> _xPattern = [0.0, 0.25, 0.0, -0.25];

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final upcomingLineColor = (isDark ? AppColors.darkBorder : AppColors.lightBorder)
        .withValues(alpha: 0.95);
    final completedLineColor = AppColors.emerald.withValues(alpha: 0.72);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final totalHeight = nodes.length * _stepHeight + 34;

        final centers = List<Offset>.generate(nodes.length, (i) {
          final frac = _xPattern[i % _xPattern.length];
          final cx = (w / 2) + frac * w.clamp(250.0, 440.0);
          final cy = 60.0 + i * _stepHeight;
          return Offset(cx, cy);
        });

        final completedFlags = nodes.map((n) => n.completed).toList(growable: false);

        return SizedBox(
          height: totalHeight,
          width: w,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Dual-tone S-curve connecting path (solid completed / soft dashed upcoming)
              Positioned.fill(
                child: CustomPaint(
                  painter: _SnakeLinePainter(
                    centers: centers,
                    completedFlags: completedFlags,
                    upcomingColor: upcomingLineColor,
                    completedColor: completedLineColor,
                  ),
                ),
              ),
              // Stepping-stone nodes
              for (var i = 0; i < nodes.length; i++)
                _buildPositionedNode(
                  context,
                  index: i,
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
    required int index,
    required _LadderNode node,
    required Offset center,
    required bool isActive,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final nodeSize = isActive ? 74.0 : 62.0;

    final circleBg = isActive
        ? theme.colorScheme.primary
        : (node.completed
            ? (isDark
                ? AppColors.darkSurfaceElevated
                : AppColors.lightSurfaceElevated)
            : (isDark ? AppColors.darkSurface : AppColors.lightSurface));
    final iconColor = isActive
        ? theme.colorScheme.onPrimary
        : (node.completed ? AppColors.emerald : muted);
    final borderColor = isActive
        ? theme.colorScheme.primary
        : (node.completed
            ? AppColors.emerald.withValues(alpha: 0.65)
            : (isDark ? AppColors.darkBorder : AppColors.lightBorder));
    final bevelColor = isActive
        ? (isDark ? const Color(0xFFBDBDBD) : const Color(0xFF000000))
        : (node.completed
            ? AppColors.emerald.withValues(alpha: 0.35)
            : (isDark ? const Color(0xFF0A0B0E) : const Color(0xFFD5D7DD)));

    Widget circleNode = Container(
      width: nodeSize,
      height: nodeSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: circleBg,
        border: Border.all(
          color: borderColor,
          width: isActive ? 2.5 : 1.5,
        ),
        boxShadow: [
          // Signature tactile 3D Lotus stepping-stone bevel
          BoxShadow(
            color: bevelColor,
            blurRadius: 0,
            offset: Offset(0, isActive ? 4.5 : 3.5),
          ),
          BoxShadow(
            color: isActive
                ? theme.colorScheme.primary
                    .withValues(alpha: isDark ? 0.24 : 0.16)
                : Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
            blurRadius: isActive ? 20 : 10,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            node.completed ? Icons.check_rounded : node.icon,
            size: isActive ? 29 : 23,
            color: iconColor,
          ),
          // Small discrete step index badge at bottom-right
          if (!isActive)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                width: 19,
                height: 19,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: node.completed
                      ? AppColors.emerald
                      : (isDark
                          ? AppColors.darkSurfaceElevated
                          : AppColors.lightSurfaceElevated),
                  border: Border.all(
                    color: isDark ? AppColors.darkBg : AppColors.lightBg,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: node.completed ? Colors.white : muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (isActive) {
      circleNode = _PulsingActiveHalo(
        color: theme.colorScheme.primary,
        size: nodeSize,
        child: circleNode,
      );
    }

    return Positioned(
      left: center.dx - 86,
      top: center.dy - (isActive ? 78 : 31),
      width: 172,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isActive) ...[
            LotusFloatingBubble(label: isAr ? 'ابدأ' : 'Start'),
            const SizedBox(height: 6),
          ],
          LotusPressable(
            onTap: () => onTapNode(node),
            pressedScale: 0.92,
            child: circleNode,
          ),
          const SizedBox(height: 9),
          Text(
            node.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              height: 1.25,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              color: isActive ? theme.colorScheme.onSurface : muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle breathing concentric halo ring around the active stepping-stone node.
class _PulsingActiveHalo extends StatefulWidget {
  const _PulsingActiveHalo({
    required this.color,
    required this.size,
    required this.child,
  });

  final Color color;
  final double size;
  final Widget child;

  @override
  State<_PulsingActiveHalo> createState() => _PulsingActiveHaloState();
}

class _PulsingActiveHaloState extends State<_PulsingActiveHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        final t = Curves.easeInOutSine.transform(_ctrl.value);
        final ringPad = 7.0 + t * 5.0;
        return SizedBox(
          width: widget.size + 24,
          height: widget.size + 24,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size + ringPad * 2,
                height: widget.size + ringPad * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: widget.color.withValues(alpha: 0.28 - t * 0.16),
                    width: 2.0,
                  ),
                ),
              ),
              ?child,
            ],
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _SnakeLinePainter extends CustomPainter {
  _SnakeLinePainter({
    required this.centers,
    required this.completedFlags,
    required this.upcomingColor,
    required this.completedColor,
  });

  final List<Offset> centers;
  final List<bool> completedFlags;
  final Color upcomingColor;
  final Color completedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (centers.length < 2) return;

    final solidPaint = Paint()
      ..color = completedColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    final dashedPaint = Paint()
      ..color = upcomingColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < centers.length - 1; i++) {
      final a = centers[i];
      final b = centers[i + 1];
      final midY = (a.dy + b.dy) / 2;
      final seg = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(a.dx, midY, b.dx, midY, b.dx, b.dy);

      final isDoneSeg = i < completedFlags.length && completedFlags[i];
      if (isDoneSeg) {
        canvas.drawPath(seg, solidPaint);
      } else {
        for (final metric in seg.computeMetrics()) {
          var dist = 0.0;
          const dashLen = 8.0;
          const gapLen = 7.0;
          while (dist < metric.length) {
            final end = math.min(dist + dashLen, metric.length);
            canvas.drawPath(metric.extractPath(dist, end), dashedPaint);
            dist += dashLen + gapLen;
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnakeLinePainter oldDelegate) =>
      oldDelegate.centers != centers ||
      oldDelegate.completedFlags != completedFlags ||
      oldDelegate.upcomingColor != upcomingColor ||
      oldDelegate.completedColor != completedColor;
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

class _OpeningsSubView extends StatelessWidget {
  const _OpeningsSubView({
    required this.isAr,
    required this.dueCardsCount,
    required this.repertoireLinesCount,
  });

  final bool isAr;
  final int dueCardsCount;
  final int repertoireLinesCount;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 36),
      children: [
        LotusFocusCard(
          eyebrow: isAr ? 'مخزونك الشخصي' : 'YOUR REPERTOIRE',
          title: dueCardsCount > 0
              ? (isAr
                  ? '$dueCardsCount تفريعة جاهزة للمراجعة اليوم'
                  : '$dueCardsCount lines ready for review today')
              : (isAr ? 'مراجعة الافتتاحيات بالتكرار المتباعد' : 'Spaced-Repetition Openings'),
          subtitle: isAr
              ? 'تدرّب خطوة بخطوة على أكثر الردود التي ستواجهها فعلاً في مبارياتك.'
              : 'Drill the exact lines you face most often in real games.',
          ctaLabel: isAr ? 'ابدأ تدريب الفلاش' : 'Start Flash Drill',
          onPressed: () => context.push('/openings'),
        ),
        const SizedBox(height: 16),
        LotusGroupedList(
          children: [
            LotusListRow(
              icon: Icons.account_tree_outlined,
              title: isAr ? 'شجرة الافتتاحيات التفاعلية' : 'Opening Explorer Tree',
              subtitle: isAr
                  ? 'استكشف الردود ومعدلات الفوز نقلة بنقلة'
                  : 'Explore top replies and win rates move by move',
              trailingText: repertoireLinesCount > 0 ? '$repertoireLinesCount' : null,
              onTap: () => context.push('/opening-tree'),
            ),
            LotusListRow(
              icon: Icons.flash_on_outlined,
              title: isAr ? 'مواقف الفلاش السريعة' : 'Flash Positions',
              subtitle: isAr
                  ? 'تمييز الخطط النموذجية في ثوانٍ'
                  : 'Pattern recognition drills in seconds',
              onTap: () => context.push('/flash-positions'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PuzzlesSubView extends StatelessWidget {
  const _PuzzlesSubView({
    required this.isAr,
    required this.puzzleElo,
    required this.solvedCount,
    required this.dailyPuzzle,
    required this.onSolveDaily,
    required this.onOpenAllPuzzles,
  });

  final bool isAr;
  final int puzzleElo;
  final int solvedCount;
  final ChessPuzzle dailyPuzzle;
  final VoidCallback onSolveDaily;
  final VoidCallback onOpenAllPuzzles;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 36),
      children: [
        LotusFocusCard(
          eyebrow: isAr ? 'لغز اليوم' : 'DAILY PUZZLE',
          title: dailyPuzzle.title(isAr),
          subtitle: isAr
              ? 'تقييم اللغز ${dailyPuzzle.rating} • تقييمك التكتيكي $puzzleElo'
              : 'Puzzle rating ${dailyPuzzle.rating} • Your rating $puzzleElo',
          ctaLabel: isAr ? 'حل لغز اليوم' : 'Solve Daily Puzzle',
          onPressed: onSolveDaily,
        ),
        const SizedBox(height: 16),
        LotusGroupedList(
          children: [
            LotusListRow(
              icon: Icons.extension_outlined,
              title: isAr ? 'أنواع الألغاز' : 'Puzzle Types',
              subtitle: isAr
                  ? '181,309 لغز أوفلاين حسب الفكرة والمستوى'
                  : '181,309 offline puzzles by motif & rating',
              trailingText: '$solvedCount',
              onTap: onOpenAllPuzzles,
            ),
            LotusListRow(
              icon: Icons.style_outlined,
              title: isAr ? 'بطاقات أخطائك الشخصية' : 'Personal Mistake Cards',
              subtitle: isAr
                  ? 'حوّل أخطاء مبارياتك إلى تمارين تكتيكية'
                  : 'Turn your own blunders into spaced drills',
              onTap: () => context.push('/flashcards'),
            ),
          ],
        ),
      ],
    );
  }
}

class _EndgamesSubView extends StatelessWidget {
  const _EndgamesSubView({
    required this.isAr,
    required this.completedCount,
    required this.totalCount,
  });

  final bool isAr;
  final int completedCount;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 36),
      children: [
        LotusFocusCard(
          eyebrow: isAr ? 'إتقان النهايات' : 'ENDGAME MASTERY',
          title: isAr ? 'النهايات الأساسية ضد المحرك' : 'Essential Endgames',
          subtitle: isAr
              ? 'أكملت $completedCount من $totalCount نهاية عملية.'
              : 'Completed $completedCount of $totalCount practical endgames.',
          progress: totalCount > 0 ? completedCount / totalCount : 0,
          ctaLabel: isAr ? 'ابدأ التدريب' : 'Practice Endgames',
          onPressed: () => context.push('/endgames'),
        ),
        const SizedBox(height: 16),
        LotusGroupedList(
          children: [
            LotusListRow(
              icon: Icons.psychology_alt_outlined,
              title: isAr ? 'تمرين Playout + السبب' : 'Playout & Show Why',
              subtitle: isAr
                  ? 'حسّم المواقف الرابحة ضد البوت مع شرح الأخطاء'
                  : 'Convert winning positions with instant feedback',
              onTap: () => context.push('/playout'),
            ),
          ],
        ),
      ],
    );
  }
}
