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
import '../../data/puzzles_data.dart';
import '../../data/puzzles_database_loader.dart';
import 'daily_puzzle_service.dart';
import 'puzzles_controller.dart';

const String _allBracketsKey = '__all__';

class PuzzlesScreen extends ConsumerStatefulWidget {
  const PuzzlesScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<PuzzlesScreen> createState() => _PuzzlesScreenState();
}

class _PuzzlesScreenState extends ConsumerState<PuzzlesScreen> {
  bool _showAdvancedFilters = false;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final pState = ref.watch(puzzlesControllerProvider);
    final ctrl = ref.read(puzzlesControllerProvider.notifier);

    final puzzle = pState.currentPuzzle;
    final alreadySolved = stats.puzzlesSolvedIds.contains(puzzle.id);
    final showFilters = _showAdvancedFilters || pState.isRushMode;

    final body = LayoutBuilder(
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
                    pState: pState,
                    ctrl: ctrl,
                    boardSize: boardSize,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(4, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!pState.isRushMode) ...[
                        _buildLotusPuzzleHud(
                          context,
                          stats: stats,
                          puzzle: puzzle,
                          pState: pState,
                          ctrl: ctrl,
                          isAr: isAr,
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (showFilters) ...[
                        _buildModeAndFiltersBar(
                          context,
                          s: s,
                          pState: pState,
                          ctrl: ctrl,
                          horizontalPadding: EdgeInsets.zero,
                        ),
                        const SizedBox(height: 6),
                      ],
                      if (!pState.isRushMode) ...[
                        if (showFilters) ...[
                          _buildThemeBar(
                            s: s,
                            pState: pState,
                            ctrl: ctrl,
                            padding: EdgeInsets.zero,
                          ),
                          const SizedBox(height: 10),
                        ],
                        _PuzzleHeaderCard(
                          puzzle: puzzle,
                          pState: pState,
                          alreadySolved: alreadySolved,
                          isAr: isAr,
                          statusLine: _statusLine(pState, s),
                        ),
                        if (pState.hintStep > 0 &&
                            pState.status != PuzzleStatus.solved) ...[
                          const SizedBox(height: 8),
                          _buildHintBanner(puzzle, isAr),
                        ],
                        const SizedBox(height: 12),
                        _buildActionControls(
                          s: s,
                          pState: pState,
                          ctrl: ctrl,
                          padding: EdgeInsets.zero,
                        ),
                      ] else
                        _buildRushCards(
                          pState: pState,
                          stats: stats,
                          s: s,
                          isAr: isAr,
                          ctrl: ctrl,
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
                if (!pState.isRushMode)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
                    child: _buildLotusPuzzleHud(
                      context,
                      stats: stats,
                      puzzle: puzzle,
                      pState: pState,
                      ctrl: ctrl,
                      isAr: isAr,
                    ),
                  ),
                if (showFilters)
                  _buildModeAndFiltersBar(
                    context,
                    s: s,
                    pState: pState,
                    ctrl: ctrl,
                    horizontalPadding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  ),
                if (!pState.isRushMode && showFilters) ...[
                  _buildThemeBar(
                    s: s,
                    pState: pState,
                    ctrl: ctrl,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  const SizedBox(height: 6),
                ] else if (pState.isRushMode)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: _buildRushCards(
                      pState: pState,
                      stats: stats,
                      s: s,
                      isAr: isAr,
                      ctrl: ctrl,
                    ),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, boardConstraints) {
                      final rawSize = math.min(
                        boardConstraints.maxWidth,
                        boardConstraints.maxHeight,
                      );
                      final boardSize = rawSize <= 140
                          ? math.max(100.0, rawSize)
                          : rawSize.clamp(140.0, 560.0);
                      return Align(
                        alignment: Alignment.bottomCenter,
                        child: _buildBoard(
                          settings: settings,
                          pState: pState,
                          ctrl: ctrl,
                          boardSize: boardSize,
                          edgeToEdge: true,
                        ),
                      );
                    },
                  ),
                ),
                if (!pState.isRushMode) ...[
                  _buildBoardCueStrip(
                    puzzle: puzzle,
                    pState: pState,
                    isAr: isAr,
                    onShowWhy: ctrl.showSolution,
                  ),
                  _buildActionControls(
                    s: s,
                    pState: pState,
                    ctrl: ctrl,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );

    if (widget.embedded) {
      return body;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.navPuzzles,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'فلاتر' : 'Filters',
            onPressed: () =>
                setState(() => _showAdvancedFilters = !_showAdvancedFilters),
            icon: Icon(
              _showAdvancedFilters ? Icons.close_rounded : Icons.tune_rounded,
            ),
          ),
        ],
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _buildLotusPuzzleHud(
    BuildContext context, {
    required UserStats stats,
    required ChessPuzzle puzzle,
    required PuzzlesState pState,
    required PuzzlesController ctrl,
    required bool isAr,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    final selectedIdx = pState.selectedBracketId == null
        ? -1
        : kRatingBrackets.indexWhere((b) => b.id == pState.selectedBracketId);
    final levelNum = selectedIdx >= 0 ? selectedIdx + 1 : 0;
    final levelTitle = levelNum == 0
        ? (isAr ? 'كل المستويات' : 'All Levels')
        : (isAr ? 'المستوى $levelNum' : 'Level $levelNum');
    final rangeLabel = selectedIdx >= 0
        ? kRatingBrackets[selectedIdx].label
        : '${puzzle.rating} • ${pState.puzzleIndex + 1}/${pState.filteredPuzzles.length}';

    void stepLevel(int delta) {
      if (delta < 0) {
        if (selectedIdx > 0) {
          ctrl.selectRatingBracket(kRatingBrackets[selectedIdx - 1].id);
        } else if (selectedIdx == 0) {
          ctrl.selectRatingBracket(null);
        } else {
          ctrl.selectRatingBracket(kRatingBrackets.first.id);
        }
      } else {
        if (selectedIdx < 0) {
          ctrl.selectRatingBracket(kRatingBrackets.first.id);
        } else if (selectedIdx + 1 < kRatingBrackets.length) {
          ctrl.selectRatingBracket(kRatingBrackets[selectedIdx + 1].id);
        }
      }
    }

    return Row(
      children: [
        Text(
          '${stats.puzzleElo}',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        if (stats.puzzleStreak > 0) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 3),
                Text(
                  '${stats.puzzleStreak}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: () => stepLevel(-1),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: const Icon(Icons.remove_rounded, size: 20),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        levelTitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      Text(
                        rangeLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    onPressed: selectedIdx + 1 >= kRatingBrackets.length
                        ? null
                        : () => stepLevel(1),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: const Icon(Icons.add_rounded, size: 20),
                  ),
                  if (widget.embedded)
                    IconButton(
                      tooltip: isAr ? 'فلاتر' : 'Filters',
                      onPressed: () => setState(
                        () => _showAdvancedFilters = !_showAdvancedFilters,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: Icon(
                        _showAdvancedFilters
                            ? Icons.close_rounded
                            : Icons.tune_rounded,
                        size: 19,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBoardCueStrip({
    required ChessPuzzle puzzle,
    required PuzzlesState pState,
    required bool isAr,
    required VoidCallback onShowWhy,
  }) {
    if (pState.status == PuzzleStatus.solved) {
      final ds = pState.dailyStats;
      if (ds == null) {
        return LotusFeedbackBanner(
          isSuccess: true,
          text: isAr ? 'أحسنت!' : 'Well done',
        );
      }
      final pctTxt = ds.fasterThanPercent != null
          ? (isAr
              ? 'أسرع من ${ds.fasterThanPercent}% اليوم${ds.userRank != null ? ' • الترتيب #${ds.userRank}' : ''}'
              : 'Faster than ${ds.fasterThanPercent}% today${ds.userRank != null ? ' • Rank #${ds.userRank}' : ''}')
          : (isAr
              ? '${ds.solvedCount}/${ds.totalPlayers} حلّوا لغز اليوم'
              : '${ds.solvedCount}/${ds.totalPlayers} solved today');
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LotusFeedbackBanner(
            isSuccess: true,
            text: isAr ? 'أحسنت!' : 'Well done',
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.emerald.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              pctTxt,
              style: const TextStyle(
                color: AppColors.emerald,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      );
    }
    if (pState.status == PuzzleStatus.wrong) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: LotusFeedbackBanner(
                isSuccess: false,
                text: isAr
                    ? 'نقلة غير صحيحة — حاول مجدداً'
                    : 'Not quite — try again',
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: onShowWhy,
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: Text(isAr ? 'أظهر السبب' : 'Show Why'),
            ),
          ],
        ),
      );
    }
    if (pState.status == PuzzleStatus.failed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: LotusFeedbackBanner(
                isSuccess: false,
                text: isAr
                    ? 'محاولة خاطئة — راجع الحل أو أعد المحاولة'
                    : 'Incorrect move — view solution or retry',
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: onShowWhy,
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: Text(isAr ? 'أظهر السبب' : 'Show Why'),
            ),
          ],
        ),
      );
    }
    final turnLabel = pState.playerSide == Side.white
        ? (isAr ? 'دور الأبيض' : 'White to move')
        : (isAr ? 'دور الأسود' : 'Black to move');
    final cue = pState.hintStep > 0
        ? puzzle.hintText(isAr)
        : '${puzzle.title(isAr)} • $turnLabel';
    return LotusExplanationBar(text: cue);
  }

  Widget _buildBoard({
    required AppSettings settings,
    required PuzzlesState pState,
    required PuzzlesController ctrl,
    required double boardSize,
    bool edgeToEdge = false,
  }) {
    final canMoveOnBoard = pState.isRushMode
        ? (pState.rushActive && !pState.rushGameOver)
        : pState.status != PuzzleStatus.solved;

    return ChessBoardWrapper(
      size: boardSize,
      edgeToEdge: edgeToEdge,
      orientation: pState.playerSide,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      shapes: pState.isRushMode ? const {} : pState.shapes,
      annotations: pState.annotations,
      onMove: (move, {viaDragAndDrop}) => ctrl.onUserMove(move),
      gameData: GameData(
        fen: pState.position.fen,
        playerSide: !canMoveOnBoard
            ? PlayerSide.none
            : (pState.playerSide == Side.white
                  ? PlayerSide.white
                  : PlayerSide.black),
        sideToMove: pState.position.turn,
        validMoves: makeLegalMoves(pState.position),
        lastMove: pState.lastMove,
        kingSquareInCheck: pState.position.isCheck
            ? pState.position.board.kingOf(pState.position.turn)
            : null,
      ),
    );
  }

  Widget _buildModeAndFiltersBar(
    BuildContext context, {
    required AppStrings s,
    required PuzzlesState pState,
    required PuzzlesController ctrl,
    required EdgeInsetsGeometry horizontalPadding,
  }) {
    final activeBracket = pState.selectedBracketId == null
        ? null
        : kRatingBrackets
              .where((b) => b.id == pState.selectedBracketId)
              .firstOrNull;

    return Padding(
      padding: horizontalPadding,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
            FilterChip(
              avatar: const Icon(Icons.tune_rounded, size: 16),
              label: Text(
                s.nearMyElo,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              selected: pState.nearMyElo && !pState.isRushMode,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => ctrl.toggleNearMyElo(),
            ),
            const SizedBox(width: 6),
            FilterChip(
              avatar: Icon(
                Icons.bolt_rounded,
                size: 17,
                color: pState.isRushMode
                    ? AppColors.amber
                    : Theme.of(context).iconTheme.color,
              ),
              label: Text(
                s.puzzleRush,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              selected: pState.isRushMode,
              selectedColor: AppColors.amber.withValues(alpha: 0.2),
              checkmarkColor: AppColors.amber,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => ctrl.toggleRushMode(),
            ),
            const SizedBox(width: 6),
            ActionChip(
              avatar: Icon(
                Icons.today_rounded,
                size: 16,
                color: pState.isDailyPuzzle ? AppColors.emerald : null,
              ),
              label: Text(
                ref.read(settingsProvider).isArabic ? 'لغز اليوم' : 'Daily',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                final bundle = await ref.read(dailyPuzzleProvider.future);
                if (!context.mounted) return;
                ctrl.openCustomPuzzle(bundle.puzzle, isDaily: true);
              },
            ),
            if (!pState.isRushMode) ...[
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: s.ratingBracket,
                onSelected: (value) {
                  ctrl.selectRatingBracket(
                    value == _allBracketsKey ? null : value,
                  );
                },
                itemBuilder: (context) => [
                  PopupMenuItem<String>(
                    value: _allBracketsKey,
                    child: Row(
                      children: [
                        Icon(
                          pState.selectedBracketId == null
                              ? Icons.check_rounded
                              : Icons.all_inclusive_rounded,
                          size: 16,
                          color: pState.selectedBracketId == null
                              ? AppColors.emerald
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Text(s.allRatings),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  ...kRatingBrackets.map(
                    (b) => PopupMenuItem<String>(
                      value: b.id,
                      child: Row(
                        children: [
                          Icon(
                            pState.selectedBracketId == b.id
                                ? Icons.check_rounded
                                : Icons.leaderboard_outlined,
                            size: 16,
                            color: pState.selectedBracketId == b.id
                                ? AppColors.emerald
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Text(b.label),
                        ],
                      ),
                    ),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: activeBracket != null
                        ? AppColors.emerald.withValues(alpha: 0.16)
                        : Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: activeBracket != null
                          ? AppColors.emerald
                          : Theme.of(context).dividerColor,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.leaderboard_rounded,
                        size: 15,
                        color: activeBracket != null
                            ? AppColors.emerald
                            : Theme.of(context).hintColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        activeBracket?.label ?? s.ratingBracket,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: activeBracket != null
                              ? AppColors.emerald
                              : null,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.arrow_drop_down_rounded, size: 17),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.sky.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.extension_rounded,
                      size: 13.5,
                      color: AppColors.sky,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${pState.filteredPuzzles.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.sky,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
  }

  Widget _buildThemeBar({
    required AppStrings s,
    required PuzzlesState pState,
    required PuzzlesController ctrl,
    required EdgeInsetsGeometry padding,
  }) {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: padding,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: ChoiceChip(
              label: Text(s.allThemes),
              selected: pState.selectedTheme == null,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => ctrl.selectTheme(null),
            ),
          ),
          ...kAll24PuzzleThemes.map(
            (theme) => Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                label: Text(s.themeLabel(theme)),
                selected: pState.selectedTheme == theme,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => ctrl.selectTheme(theme),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHintBanner(ChessPuzzle puzzle, bool isAr) {
    return Text(
      puzzle.hintText(isAr),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 12,
        color: AppColors.amber,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _buildRushCards({
    required PuzzlesState pState,
    required UserStats stats,
    required AppStrings s,
    required bool isAr,
    required PuzzlesController ctrl,
  }) {
    if (!pState.rushActive && !pState.rushGameOver) {
      return _RushStartCard(
        s: s,
        bestScore: stats.puzzleRushBest,
        onStart: ctrl.startPuzzleRush,
      );
    }
    if (pState.rushActive && !pState.rushGameOver) {
      return _RushHudCard(
        pState: pState,
        s: s,
        onStop: ctrl.stopPuzzleRush,
      );
    }
    return _RushGameOverCard(
      score: pState.rushScore,
      bestScore: stats.puzzleRushBest,
      isAr: isAr,
      s: s,
      onPlayAgain: ctrl.startPuzzleRush,
      onExit: ctrl.stopPuzzleRush,
    );
  }

  Widget _buildActionControls({
    required AppStrings s,
    required PuzzlesState pState,
    required PuzzlesController ctrl,
    required EdgeInsetsGeometry padding,
  }) {
    final isAr = s.isArabic;
    final finished = pState.status == PuzzleStatus.solved ||
        pState.status == PuzzleStatus.failed;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          IconButton.outlined(
            onPressed: ctrl.previousPuzzle,
            icon: Icon(
              isAr ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: finished ? ctrl.retryPuzzle : ctrl.showHint,
              icon: Icon(
                finished ? Icons.refresh_rounded : Icons.lightbulb_outline_rounded,
                size: 18,
              ),
              label: Text(
                finished ? s.retry : s.hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: finished
                ? FilledButton.icon(
                    onPressed: ctrl.nextPuzzle,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Text(
                      s.nextPuzzle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                : OutlinedButton.icon(
                    onPressed: ctrl.showSolution,
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: Text(
                      s.showSolution,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          IconButton.outlined(
            onPressed: ctrl.nextPuzzle,
            icon: Icon(
              isAr ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            ),
          ),
        ],
      ),
    );
  }

  String _statusLine(PuzzlesState pState, AppStrings s) {
    switch (pState.status) {
      case PuzzleStatus.solved:
        return s.puzzleSolved;
      case PuzzleStatus.wrong:
        return s.wrongMove;
      case PuzzleStatus.playing:
      case PuzzleStatus.failed:
        return pState.playerSide == Side.white
            ? s.findBestMoveWhite
            : s.findBestMoveBlack;
    }
  }
}

class _PuzzleHeaderCard extends StatelessWidget {
  const _PuzzleHeaderCard({
    required this.puzzle,
    required this.pState,
    required this.alreadySolved,
    required this.isAr,
    required this.statusLine,
  });

  final ChessPuzzle puzzle;
  final PuzzlesState pState;
  final bool alreadySolved;
  final bool isAr;
  final String statusLine;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: pState.status == PuzzleStatus.solved
              ? AppColors.emerald
              : (pState.status == PuzzleStatus.wrong
                    ? AppColors.coral
                    : Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: pState.playerSide == Side.white
                  ? const Color(0xFFF3F4F6)
                  : const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.45)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        puzzle.title(isAr),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    if (alreadySolved) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.verified_rounded,
                        size: 16,
                        color: AppColors.emerald,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  statusLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: pState.status == PuzzleStatus.solved
                        ? AppColors.emerald
                        : (pState.status == PuzzleStatus.wrong
                              ? AppColors.coral
                              : Theme.of(context).hintColor),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${puzzle.rating}  •  ${pState.puzzleIndex + 1}/${pState.filteredPuzzles.length}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RushStartCard extends StatelessWidget {
  const _RushStartCard({
    required this.s,
    required this.bestScore,
    required this.onStart,
  });

  final AppStrings s;
  final int bestScore;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, color: AppColors.amber, size: 22),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  s.puzzleRush,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${s.puzzleRushBestLabel}: $bestScore',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.amber,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            s.puzzleRushDesc,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: theme.hintColor),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: Text(s.puzzleRushStart),
            ),
          ),
        ],
      ),
    );
  }
}

class _RushHudCard extends StatelessWidget {
  const _RushHudCard({
    required this.pState,
    required this.s,
    required this.onStop,
  });

  final PuzzlesState pState;
  final AppStrings s;
  final VoidCallback onStop;

  String _formatClock(int seconds) {
    final safe = seconds.clamp(0, 5999);
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final sec = (safe % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lowTime = pState.rushSecondsLeft <= 30;
    final sideLabel = pState.playerSide == Side.white
        ? s.findBestMoveWhite
        : s.findBestMoveBlack;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: pState.status == PuzzleStatus.wrong
              ? AppColors.coral
              : AppColors.amber.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Score pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: AppColors.emerald,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${pState.rushScore}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.emerald,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Timer pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (lowTime ? AppColors.coral : AppColors.amber)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 15,
                      color: lowTime ? AppColors.coral : AppColors.amber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _formatClock(pState.rushSecondsLeft),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: lowTime ? AppColors.coral : AppColors.amber,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              // 3 Heart strikes
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  PuzzlesController.rushMaxStrikes,
                  (i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: Icon(
                      i < pState.rushStrikesLeft
                          ? Icons.favorite
                          : Icons.favorite_border,
                      size: 18,
                      color: i < pState.rushStrikesLeft
                          ? AppColors.coral
                          : theme.hintColor.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: onStop,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: pState.playerSide == Side.white
                      ? const Color(0xFFF3F4F6)
                      : const Color(0xFF1F2937),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.grey.withValues(alpha: 0.5)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pState.status == PuzzleStatus.wrong ? s.wrongMove : sideLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: pState.status == PuzzleStatus.wrong
                        ? AppColors.coral
                        : theme.hintColor,
                  ),
                ),
              ),
              Text(
                'Elo ${pState.currentPuzzle.rating}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RushGameOverCard extends StatelessWidget {
  const _RushGameOverCard({
    required this.score,
    required this.bestScore,
    required this.isAr,
    required this.s,
    required this.onPlayAgain,
    required this.onExit,
  });

  final int score;
  final int bestScore;
  final bool isAr;
  final AppStrings s;
  final VoidCallback onPlayAgain;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.emoji_events_rounded,
                color: AppColors.amber,
                size: 24,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'انتهى تحدي السرعة!' : 'Puzzle Rush Complete!',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                isAr ? 'النتيجة: $score' : 'Score: $score',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.emerald,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${s.puzzleRushBestLabel}: $bestScore',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.amber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onPlayAgain,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(s.playAgain),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onExit,
                child: Text(isAr ? 'الوضع العادي' : 'Normal Mode'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
