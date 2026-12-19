import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/coach/coach_phrases.dart';
import '../../core/coach/graded_hints.dart';
import '../../core/coach/impulse_detector_service.dart';
import '../../core/coach/inline_what_if_controller.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/motion/app_motion.dart';
import '../../core/router/shell_nav_state.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/mini_chess_board.dart';
import '../../data/puzzle_theme_catalog.dart';
import '../../data/puzzles_data.dart';
import '../../data/puzzles_database_loader.dart';
import '../profile/ranks_and_badges.dart';
import '../train/playout_and_position_lab_screen.dart';
import 'daily_puzzle_service.dart';
import 'puzzle_progress_store.dart';
import 'puzzles_controller.dart';
import 'weakness_radar_screen.dart';

/// Title shown for [puzzle]: the motif name is hidden until solved in mixed,
/// daily and Weakness Radar sessions (it would spoil the tactic).
String visiblePuzzleTitle(ChessPuzzle puzzle, PuzzlesState pState, bool isAr) {
  if (!pState.hideMotifTitle) return puzzle.title(isAr);
  return isAr ? 'لغز · ${puzzle.rating}' : 'Puzzle · ${puzzle.rating}';
}

void openWeaknessRadar(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const WeaknessRadarScreen()),
  );
}

class PuzzlesScreen extends ConsumerStatefulWidget {
  const PuzzlesScreen({super.key, this.embedded = false, this.inShell = false});

  final bool embedded;
  final bool inShell;

  @override
  ConsumerState<PuzzlesScreen> createState() => _PuzzlesScreenState();
}

class _PuzzlesScreenState extends ConsumerState<PuzzlesScreen> {
  /// Embedded / shell puzzles open on a calm Lotus-style home first.
  bool _started = false;
  bool _reportedHidden = false;
  int _lastDirectStartNonce = 0;
  WhatIfState? _whatIf;
  int _whatIfToken = 0;
  String? _whatIfAnchorPuzzleKey;

  @override
  void initState() {
    super.initState();
    final nonce = ref.read(puzzlesDirectStartNonceProvider);
    if (nonce > 0) {
      _lastDirectStartNonce = nonce;
      _started = true;
    }
  }

  void _resetWhatIf() {
    _whatIfToken++;
    _whatIf = null;
    _whatIfAnchorPuzzleKey = null;
  }

  Future<void> _onWhatIfMove(PuzzlesState pState, Move move) async {
    final anchorPos = _whatIf?.active == true
        ? _whatIf!.currentPosition
        : pState.position;
    if (!anchorPos.isLegal(move)) return;
    final anchorFen = _whatIf?.active == true
        ? _whatIf!.anchorFen
        : pState.position.fen;
    final prevBranch = _whatIf?.active == true
        ? _whatIf!.branchMoves
        : const <Move>[];
    final token = ++_whatIfToken;
    final played = anchorPos.playUnchecked(move);
    setState(() {
      _whatIfAnchorPuzzleKey =
          '${pState.currentPuzzle.id}_${pState.moveCursor}_${pState.status.name}';
      _whatIf = WhatIfState(
        active: true,
        anchorFen: anchorFen,
        currentPosition: played,
        branchMoves: [...prevBranch, move],
        lastMove: move,
        thinking: true,
      );
    });
    final res = await InlineWhatIfService.evaluateUserBranch(
      currentPos: anchorPos,
      anchorFen: anchorFen,
      previousBranch: prevBranch,
      userMove: move,
      engine: ref.read(chessEngineProvider),
    );
    if (!mounted || token != _whatIfToken) return;
    setState(() => _whatIf = res);
  }
  ShellNavHiddenNotifier? _shellNavNotifier;

  void _syncShellNavVisibility(bool shouldHide) {
    if (!widget.inShell || _reportedHidden == shouldHide) return;
    _reportedHidden = shouldHide;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _shellNavNotifier?.setHidden(shouldHide, branch: 1);
    });
  }

  @override
  void dispose() {
    if (_reportedHidden) {
      final notifier = _shellNavNotifier;
      Future.microtask(() => notifier?.setHidden(false, branch: 1));
    }
    super.dispose();
  }

  void _startSession(String? themeId) {
    ref.read(puzzlesControllerProvider.notifier).selectTheme(themeId);
    setState(() => _started = true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(puzzlesDirectStartNonceProvider, (prev, next) {
      if (next > _lastDirectStartNonce && mounted) {
        setState(() {
          _lastDirectStartNonce = next;
          _started = true;
        });
      }
    });
    ref.watch(
      settingsProvider.select(
        (st) => (
          locale: st.locale,
          coachEgyptian: st.coachEgyptian,
          boardTheme: st.boardTheme,
          pieceSet: st.pieceSet,
          showCoordinates: st.showCoordinates,
        ),
      ),
    );
    final settings = ref.read(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    ref.watch(
      userStatsProvider.select(
        (st) => (
          puzzleElo: st.puzzleElo,
          xp: st.xp,
          placementEstimatedElo: st.placementEstimatedElo,
          solvedCount: st.puzzlesSolvedIds.length,
          puzzleRushBest: st.puzzleRushBest,
          effectiveForgivingStreak: st.effectiveForgivingStreak,
        ),
      ),
    );
    final stats = ref.read(userStatsProvider);
    final pState = ref.watch(puzzlesControllerProvider);
    final ctrl = ref.read(puzzlesControllerProvider.notifier);

    final puzzle = pState.currentPuzzle;
    final alreadySolved = stats.puzzlesSolvedIds.contains(puzzle.id);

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
                        _PuzzleHeaderCard(
                          puzzle: puzzle,
                          pState: pState,
                          alreadySolved: alreadySolved,
                          isAr: isAr,
                          statusLine: _statusLine(pState, s, settings),
                        ),
                        if (pState.hintStep > 0 &&
                            pState.status == PuzzleStatus.playing) ...[
                          const SizedBox(height: 8),
                          _buildHintBanner(pState, settings),
                        ],
                        if (pState.status == PuzzleStatus.wrong &&
                            pState.wrongState != null) ...[
                          const SizedBox(height: 8),
                          _buildWrongPanel(pState, settings),
                        ],
                        if (pState.status == PuzzleStatus.solved) ...[
                          const SizedBox(height: 8),
                          if (_whatIf?.active == true) ...[
                            if (_whatIf!.verdict(isAr) != null)
                              Text(
                                _whatIf!.verdict(isAr)!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            const SizedBox(height: 6),
                            WhatIfReturnPill(
                              isArabic: isAr,
                              compact: true,
                              onPressed: () => setState(_resetWhatIf),
                            ),
                          ] else
                            _buildSolvedBanner(pState, settings),
                        ],
                        if (pState.isWeaknessSession) ...[
                          const SizedBox(height: 8),
                          _WeaknessSessionBanner(
                            themes: pState.weaknessThemes,
                            isAr: isAr,
                            onExit: ctrl.exitWeaknessSession,
                          ),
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
                if (pState.isWeaknessSession)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: _WeaknessSessionBanner(
                      themes: pState.weaknessThemes,
                      isAr: isAr,
                      onExit: ctrl.exitWeaknessSession,
                    ),
                  ),
                if (pState.isRushMode)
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
                    builder: (context, inner) {
                      final viewport = MediaQuery.sizeOf(context);
                      final isPortrait = viewport.height >= viewport.width;
                      final maxCap = isPortrait
                          ? inner.maxWidth
                          : (inner.maxWidth >= 600 ? 740.0 : 520.0);
                      // Reserve constant room for the cue strip + action bar so the
                      // board never shifts vertically between short and multi-line cues.
                      final cueReserve = pState.isRushMode ? 0.0 : 148.0;
                      final rawSize = math.min(
                        inner.maxWidth,
                        inner.maxHeight - cueReserve,
                      );
                      final boardSize = rawSize <= 140
                          ? math.max(100.0, rawSize)
                          : rawSize.clamp(140.0, maxCap).toDouble();

                      return Column(
                        children: [
                          _buildBoard(
                            settings: settings,
                            pState: pState,
                            ctrl: ctrl,
                            boardSize: boardSize,
                            edgeToEdge: boardSize >= inner.maxWidth - 2,
                          ),
                          if (!pState.isRushMode) ...[
                            LotusFixedCueSlot(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: ctrl.cancelAutoAdvance,
                                child: _buildBoardCueStrip(
                                  puzzle: puzzle,
                                  pState: pState,
                                  isAr: isAr,
                                  settings: settings,
                                  ctrl: ctrl,
                                ),
                              ),
                            ),
                            const Spacer(),
                            _buildActionControls(
                              s: s,
                              pState: pState,
                              ctrl: ctrl,
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                            ),
                          ],
                        ],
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

    if (widget.inShell) {
      _shellNavNotifier = ref.read(shellNavHiddenProvider.notifier);
      final inSpecialSession = pState.isRushMode || pState.isWeaknessSession;
      _syncShellNavVisibility(_started || inSpecialSession);
      if (!_started && !inSpecialSession) {
        return Scaffold(
          appBar: AppBar(
            title: Text(
              s.navPuzzles,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
            ),
            actions: [
              Semantics(
                button: true,
                label: isAr
                    ? 'سلسلة الأيام: ${stats.effectiveForgivingStreak}'
                    : 'Day streak: ${stats.effectiveForgivingStreak}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => context.push('/profile'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.local_fire_department_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${stats.effectiveForgivingStreak}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: isAr ? 'الحساب والإعدادات' : 'Account & Settings',
                onPressed: () => context.push('/account'),
                icon: const Icon(Icons.person_outline_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: _PuzzlesHome(
              isAr: isAr,
              rating: stats.puzzleElo,
              solved: stats.puzzlesSolvedIds.length,
              onStart: _startSession,
              onStartDaily: () async {
                final bundle = await ref.read(dailyPuzzleProvider.future);
                if (!mounted) return;
                ctrl.openCustomPuzzle(bundle.puzzle, isDaily: true);
                setState(() => _started = true);
              },
              onStartRush: () {
                ctrl.toggleRushMode();
                setState(() => _started = true);
              },
            ),
          ),
        );
      }
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (pState.isRushMode) {
            ctrl.stopPuzzleRush();
          } else if (pState.isWeaknessSession) {
            ctrl.exitWeaknessSession();
          }
          setState(() => _started = false);
        },
        child: Scaffold(
          appBar: AppBar(
            leading: inSpecialSession
                ? null
                : IconButton(
                    key: const ValueKey('puzzles_back_home'),
                    tooltip: isAr ? 'رجوع' : 'Back',
                    onPressed: () => setState(() => _started = false),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
            title: inSpecialSession
                ? Text(
                    s.navPuzzles,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
                  )
                : null,
          ),
          body: SafeArea(child: body),
        ),
      );
    }

    if (widget.embedded) {
      final inSpecialSession = pState.isRushMode || pState.isWeaknessSession;
      if (!_started && !inSpecialSession) {
        return _PuzzlesHome(
          isAr: isAr,
          rating: stats.puzzleElo,
          solved: stats.puzzlesSolvedIds.length,
          onStart: _startSession,
        );
      }
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (pState.isRushMode) {
            ctrl.stopPuzzleRush();
          } else if (pState.isWeaknessSession) {
            ctrl.exitWeaknessSession();
          }
          setState(() => _started = false);
        },
        child: Column(
          children: [
            if (!inSpecialSession)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('puzzles_back_home'),
                  onPressed: () => setState(() => _started = false),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(isAr ? 'أنواع الألغاز' : 'Puzzle types'),
                ),
              ),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.navPuzzles,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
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
    final rangeLabel = selectedIdx >= 0
        ? kRatingBrackets[selectedIdx].label
        : (isAr ? 'مختلط' : 'Mixed');
    final activeRank = rankForXp(
      effectiveRankXp(
        xp: stats.xp,
        calibratedElo: stats.placementEstimatedElo,
      ),
    );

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

    // Lotus minimal puzzle HUD: rank shield + rating | - range + stepper only.
    // Keep stepper IconButtons outside FittedBox so tap targets stay >= 48x48dp.
    return Row(
      children: [
        RankShieldEmblem(rank: activeRank, size: 30),
        const SizedBox(width: 6),
        Flexible(
          flex: 2,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${stats.puzzleElo}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                if ((pState.ratingDelta ?? 0) != 0) ...[
                  const SizedBox(width: 6),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      pState.ratingDelta! > 0
                          ? '+${pState.ratingDelta}'
                          : '${pState.ratingDelta}',
                      semanticsLabel: isAr
                          ? 'تغيّر التقييم ${pState.ratingDelta}'
                          : 'Rating change ${pState.ratingDelta}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: pState.ratingDelta! > 0
                            ? AppColors.emeraldText(
                                Theme.of(context).brightness == Brightness.dark,
                              )
                            : AppColors.coralText(
                                Theme.of(context).brightness == Brightness.dark,
                              ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          flex: 3,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: isAr ? 'تقليل المستوى' : 'Decrease rating band',
                onPressed: () => stepLevel(-1),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.remove_rounded, size: 19),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    rangeLabel,
                    maxLines: 1,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: muted,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: isAr ? 'رفع المستوى' : 'Increase rating band',
                onPressed: selectedIdx + 1 >= kRatingBrackets.length
                    ? null
                    : () => stepLevel(1),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.add_rounded, size: 19),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Result line of a solved puzzle: clean / helped / revealed, plus the XP
  /// this attempt earned.
  String _solvedText(PuzzlesState pState, AppSettings settings) {
    if (pState.solutionRevealed) {
      return CoachPhrases.solutionShownShort.of(settings);
    }
    return pState.madeMistakeInAttempt
        ? CoachPhrases.solvedWithHelp.of(settings)
        : CoachPhrases.wellDone.of(settings);
  }

  Widget _buildSolvedBanner(PuzzlesState pState, AppSettings settings) {
    final banner = pState.solutionRevealed
        ? LotusExplanationBar(text: _solvedText(pState, settings))
        : LotusFeedbackBanner(
            isSuccess: true,
            text: _solvedText(pState, settings),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        banner,
        MotifTeachingCard(
          puzzle: pState.currentPuzzle,
          isAr: settings.isArabic,
          compact: true,
        ),
      ],
    );
  }

  /// The wrong-move sentence: the opponent's refutation is a quiet arrow on
  /// the board; this is the one short line that explains it. "Try again"
  /// lives in the existing action row (the hint button's slot).
  String _wrongText(PuzzlesState pState, AppSettings settings) {
    final fb = pState.wrongState?.feedback;
    final base = fb == null
        ? CoachPhrases.notQuite.of(settings)
        : fb.line.of(settings);
    final puzzle = pState.currentPuzzle;
    final themeId = primaryCatalogTheme([...puzzle.effectiveTags, puzzle.theme]);
    final info = themeId == null ? null : kPuzzleThemeById[themeId];
    if (info == null) return base;
    final isAr = settings.isArabic;
    final cue = isAr
        ? ' • الفكرة: ${info.title(true)}'
        : ' • Look for: ${info.title(false)}';
    return '$base$cue';
  }

  Widget _buildWrongPanel(PuzzlesState pState, AppSettings settings) {
    return Text(
      _wrongText(pState, settings),
      key: const ValueKey('puzzle_wrong_line'),
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 13.5, height: 1.4),
    );
  }

  Widget _buildBoardCueStrip({
    required ChessPuzzle puzzle,
    required PuzzlesState pState,
    required bool isAr,
    required AppSettings settings,
    required PuzzlesController ctrl,
  }) {
    final impulse = ref.watch(impulseSessionProvider);
    if (pState.status == PuzzleStatus.solved || pState.solutionRevealed) {
      if (_whatIf?.active == true) {
        final verdict = _whatIf!.verdict(isAr) ??
            (isAr ? 'جاري تحليل النقلة...' : 'Evaluating branch...');
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              verdict,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            WhatIfReturnPill(
              isArabic: isAr,
              compact: true,
              onPressed: () => setState(_resetWhatIf),
            ),
          ],
        );
      }
      final ds = pState.dailyStats;
      if (ds == null) {
        return _buildSolvedBanner(pState, settings);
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
          _buildSolvedBanner(pState, settings),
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
      final showBrake = impulse.isBrakeActive && settings.smartBrakeEnabled;
      if (pState.wrongState != null) {
        if (!showBrake) {
          return LotusExplanationBar(
            key: const ValueKey('puzzle_wrong_line'),
            text: _wrongText(pState, settings),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LotusExplanationBar(
              key: const ValueKey('smart_brake_cue'),
              text: isAr
                  ? 'تأنَّ 3 ثوانٍ — افحص ردود الخصم'
                  : 'Pause 3 seconds — check opponent replies',
            ),
            const SizedBox(height: 6),
            LotusExplanationBar(
              key: const ValueKey('puzzle_wrong_line'),
              text: _wrongText(pState, settings),
            ),
          ],
        );
      }
      if (showBrake) {
        return LotusExplanationBar(
          key: const ValueKey('smart_brake_cue'),
          text: isAr
              ? 'تأنَّ 3 ثوانٍ — افحص ردود الخصم'
              : 'Pause 3 seconds — check opponent replies',
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LotusFeedbackBanner(
          isSuccess: false,
          text: CoachPhrases.notQuite.of(settings),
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
              onPressed: ctrl.showSolution,
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: Text(isAr ? 'أظهر الحل' : 'Show solution'),
            ),
          ],
        ),
      );
    }
    final turnLabel = pState.playerSide == Side.white
        ? (isAr ? 'دور الأبيض' : 'White to move')
        : (isAr ? 'دور الأسود' : 'Black to move');
    final daily = ref.watch(dailyPuzzleProgressProvider);
    if (pState.isDailyPuzzle &&
        pState.hintStep == 0 &&
        daily.isDoneOn(DateTime.now())) {
      return LotusExplanationBar(
        text: isAr
            ? 'حللت لغز اليوم ✓ — يمكنك التدرّب عليه مجددًا • $turnLabel'
            : "Today's puzzle is done ✓ — replay it for practice • $turnLabel",
      );
    }
    final cue = pState.hintStep > 0 ? _hintText(pState, settings) : turnLabel;
    return LotusExplanationBar(text: cue);
  }

  Widget _buildBoard({
    required AppSettings settings,
    required PuzzlesState pState,
    required PuzzlesController ctrl,
    required double boardSize,
    bool edgeToEdge = false,
  }) {
    final puzzleKey =
        '${pState.currentPuzzle.id}_${pState.moveCursor}_${pState.status.name}';
    if (_whatIf != null && _whatIfAnchorPuzzleKey != puzzleKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _whatIfAnchorPuzzleKey != puzzleKey) {
          setState(_resetWhatIf);
        }
      });
    }
    final canWhatIf = !pState.isRushMode &&
        (pState.status == PuzzleStatus.solved || pState.solutionRevealed);
    final activeWhatIf = canWhatIf && _whatIf?.active == true ? _whatIf : null;
    final boardPos = activeWhatIf?.currentPosition ?? pState.position;
    final canMoveOnBoard = pState.isRushMode
        ? (pState.rushActive && !pState.rushGameOver)
        : (canWhatIf ||
            (pState.status != PuzzleStatus.solved && pState.wrongState == null));
    final canTouchRetry = !pState.isRushMode &&
        pState.status == PuzzleStatus.wrong &&
        pState.wrongState != null &&
        !pState.wrongState!.isPending;
    final shapes = activeWhatIf != null
        ? <Shape>{
            if (activeWhatIf.engineReplyMove is NormalMove)
              Arrow(
                color: AppColors.emerald.withValues(alpha: 0.78),
                orig: (activeWhatIf.engineReplyMove! as NormalMove).from,
                dest: (activeWhatIf.engineReplyMove! as NormalMove).to,
              ),
          }
        : (pState.isRushMode ? const <Shape>{} : pState.shapes);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        ctrl.cancelAutoAdvance();
        if (canTouchRetry) {
          ctrl.retryAfterWrongMove();
        }
      },
      child: ChessBoardWrapper(
        size: boardSize,
        edgeToEdge: edgeToEdge,
        orientation: pState.playerSide,
        boardTheme: settings.boardTheme,
        pieceSet: settings.pieceSet,
        showCoordinates: settings.showCoordinates,
        shapes: shapes,
        annotations:
            (pState.solutionRevealed || activeWhatIf != null) ? const {} : pState.annotations,
        onMove: (move, {viaDragAndDrop}) {
          if (canWhatIf) {
            ctrl.cancelAutoAdvance();
            _onWhatIfMove(pState, move);
          } else {
            ctrl.onUserMove(move);
          }
        },
        gameData: GameData(
          fen: boardPos.fen,
          playerSide: !canMoveOnBoard
              ? PlayerSide.none
              : (canWhatIf
                  ? PlayerSide.both
                  : (pState.playerSide == Side.white
                      ? PlayerSide.white
                      : PlayerSide.black)),
          sideToMove: boardPos.turn,
          validMoves: makeLegalMoves(boardPos),
          lastMove: activeWhatIf?.lastMove ?? pState.lastMove,
          kingSquareInCheck: boardPos.isCheck
              ? boardPos.board.kingOf(boardPos.turn)
              : null,
        ),
      ),
    );
  }

  /// Text of the current graded hint stage.
  String _hintText(PuzzlesState pState, AppSettings settings) =>
      hintStageLine(
        stage: pState.hintStep,
        idea: pState.hintIdea,
        pos: pState.wrongState?.before ?? pState.position,
        expected: pState.expectedMove,
      ).of(settings);

  Widget _buildHintBanner(PuzzlesState pState, AppSettings settings) {
    return Text(
      _hintText(pState, settings),
      maxLines: 4,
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
    final finished = pState.status == PuzzleStatus.solved ||
        pState.status == PuzzleStatus.failed;
    final settings = ref.read(settingsProvider);
    final hintsLeft = pState.hintStep < kMaxHintStage;
    // While a wrong move is explained, the same button becomes "Try again".
    final explainingWrong =
        pState.status == PuzzleStatus.wrong && pState.wrongState != null;
    // Lotus minimal puzzle controls: only Hint/Retry + Show solution/Next
    // (plus a quiet analyze icon after completion).
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: ValueKey(
                explainingWrong
                    ? 'puzzle_retry_wrong_button'
                    : 'puzzle_hint_button',
              ),
              onPressed: explainingWrong
                  ? ctrl.retryAfterWrongMove
                  : (finished
                      ? ctrl.retryPuzzle
                      : (hintsLeft ? ctrl.showHint : null)),
              icon: Icon(
                (finished || explainingWrong)
                    ? Icons.refresh_rounded
                    : Icons.lightbulb_outline_rounded,
                size: 18,
              ),
              label: Text(
                explainingWrong
                    ? CoachPhrases.tryAgain.of(settings)
                    : (finished ? s.retry : s.hint),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 8),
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
          if (finished) ...[
            const SizedBox(width: 6),
            IconButton(
              key: const ValueKey('puzzle_analyze_after_done'),
              tooltip: s.isArabic ? 'تحليل الموقف' : 'Analyze position',
              onPressed: () {
                Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PositionAnalyzerScreen(
                      initialFen: pState.position.fen,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.search_rounded),
            ),
          ],
        ],
      ),
    );
  }

  String _statusLine(PuzzlesState pState, AppStrings s, AppSettings settings) {
    switch (pState.status) {
      case PuzzleStatus.solved:
        if (pState.solutionRevealed) {
          return CoachPhrases.solutionShown.of(settings);
        }
        if (pState.madeMistakeInAttempt) {
          return CoachPhrases.solvedWithHelpShort.of(settings);
        }
        return s.puzzleSolved;
      case PuzzleStatus.wrong:
        return CoachPhrases.notQuite.of(settings);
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
                        visiblePuzzleTitle(puzzle, pState, isAr),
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
                tooltip: s.isArabic ? 'إغلاق السباق' : 'Close rush',
                onPressed: onStop,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.close_rounded, size: 20),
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

/// Short motif teaching card shown after a puzzle is solved (AR+EN).
class MotifTeachingCard extends StatelessWidget {
  const MotifTeachingCard({
    super.key,
    required this.puzzle,
    required this.isAr,
    this.compact = false,
  });

  final ChessPuzzle puzzle;
  final bool isAr;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final id = primaryCatalogTheme([...puzzle.effectiveTags, puzzle.theme]);
    final info = id == null ? null : kPuzzleThemeById[id];
    if (info == null) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final fg = isDark ? AppColors.darkText : AppColors.lightText;
    final accent = isDark ? AppColors.sky : const Color(0xFF0369A1);
    return Padding(
      key: const ValueKey('puzzle_motif_teaching_card'),
      padding: EdgeInsets.fromLTRB(12, compact ? 4 : 6, 12, 0),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 5 : 8,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.school_rounded, size: compact ? 15 : 18, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: isAr
                          ? 'الفكرة: ${info.title(true)} — '
                          : 'Motif: ${info.title(false)} — ',
                      style: TextStyle(fontWeight: FontWeight.w700, color: fg),
                    ),
                    TextSpan(
                      text: info.teach(isAr),
                      style: TextStyle(color: fg.withValues(alpha: 0.86)),
                    ),
                  ],
                ),
                maxLines: compact ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: compact ? 11.5 : 12.5, height: 1.25),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeaknessSessionBanner extends StatelessWidget {
  const _WeaknessSessionBanner({
    required this.themes,
    required this.isAr,
    required this.onExit,
  });

  final List<String> themes;
  final bool isAr;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: AppColors.coral.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.radar_rounded, size: 18, color: AppColors.coral),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isAr
                  ? 'جلسة رادار الضعف: ${themes.length} مواضيع مختلطة'
                  : 'Weakness Radar session: ${themes.length} mixed themes',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
          TextButton(
            onPressed: onExit,
            child: Text(isAr ? 'إنهاء' : 'Exit'),
          ),
        ],
      ),
    );
  }
}


typedef PuzzleMotifDiagram = ({
  String fen,
  int minFile,
  int maxFile,
  int minRank,
  int maxRank,
  List<MiniBoardArrow> arrows,
});

const Map<String, PuzzleMotifDiagram> kPuzzleMotifDiagrams = {
  'fork': (
    fen: '4r1k1/5q2/3N4/8/8/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.d6, to: Square.e8, color: Color(0xFF1F9D55)),
      MiniBoardArrow(from: Square.d6, to: Square.f7, color: Color(0xFF1F9D55)),
    ],
  ),
  'pin': (
    fen: '6k1/5q2/8/3B4/8/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.d5, to: Square.g8, color: Color(0xFF1F9D55)),
    ],
  ),
  'skewer': (
    fen: '4q3/8/4k3/8/4R3/8/8/K7 b - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.e4, to: Square.e8, color: Color(0xFF1F9D55)),
    ],
  ),
  'discoveredAttack': (
    fen: '4k1q1/8/4B3/8/4R3/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.e6, to: Square.g8, color: Color(0xFF1F9D55)),
      MiniBoardArrow(from: Square.e4, to: Square.e8, color: Color(0xFFEF4444)),
    ],
  ),
  'doubleCheck': (
    fen: '4r1k1/8/5N2/3Q4/8/8/8/K7 b - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.f6, to: Square.g8, color: Color(0xFF1F9D55)),
      MiniBoardArrow(from: Square.d5, to: Square.g8, color: Color(0xFF1F9D55)),
    ],
  ),
  'xRayAttack': (
    fen: '4r1k1/5p2/8/4R3/4Q3/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.e4, to: Square.e8, color: Color(0xFF1F9D55)),
    ],
  ),
  'deflection': (
    fen: '4r1k1/5ppp/8/3R4/3Q4/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.d5, to: Square.e5, color: Color(0xFF1F9D55)),
      MiniBoardArrow(from: Square.e8, to: Square.e5, color: Color(0xFFEF4444)),
    ],
  ),
  'capturingDefender': (
    fen: '6k1/5pp1/4n3/3BR1q1/8/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.d5, to: Square.e6, color: Color(0xFF1F9D55)),
      MiniBoardArrow(from: Square.e5, to: Square.g5, color: Color(0xFFEF4444)),
    ],
  ),
  'intermezzo': (
    fen: '6k1/5ppp/4q3/3R4/4Q3/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.d5, to: Square.d8, color: Color(0xFF1F9D55)),
    ],
  ),
  'clearance': (
    fen: '5rk1/5pp1/8/4R3/3Q4/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.e5, to: Square.h5, color: Color(0xFF1F9D55)),
      MiniBoardArrow(from: Square.d4, to: Square.g7, color: Color(0xFFEF4444)),
    ],
  ),
  'sacrifice': (
    fen: '5r1k/6pp/4Q2N/8/8/8/8/K7 w - - 0 1',
    minFile: 3,
    maxFile: 7,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.e6, to: Square.g8, color: Color(0xFF1F9D55)),
    ],
  ),
  'trappedPiece': (
    fen: '6k1/p1p5/1b6/8/PPP5/8/8/6K1 w - - 0 1',
    minFile: 0,
    maxFile: 4,
    minRank: 3,
    maxRank: 7,
    arrows: [
      MiniBoardArrow(from: Square.c4, to: Square.c5, color: Color(0xFF1F9D55)),
    ],
  ),
};

/// Lotus-style puzzles home: rating + solved + daily goal + visual motif diagrams.
class _PuzzlesHome extends ConsumerWidget {
  const _PuzzlesHome({
    required this.isAr,
    required this.rating,
    required this.solved,
    required this.onStart,
    this.onStartDaily,
    this.onStartRush,
  });

  final bool isAr;
  final int rating;
  final int solved;
  final ValueChanged<String?> onStart;
  final VoidCallback? onStartDaily;
  final VoidCallback? onStartRush;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final boardTheme = ref.watch(settingsProvider.select((s) => s.boardTheme));
    final themes = kPuzzleThemeCatalog
        .where((t) => t.group == PuzzleThemeGroup.tactics)
        .take(12)
        .toList();
    final solvedToday = ref.watch(
      userStatsProvider.select((s) => s.puzzlesSolvedToday),
    );
    final dailyGoalTarget = 5;
    final dailyGoalProgress = math.min(solvedToday, dailyGoalTarget);

    Widget stat(String label, String value) => Expanded(
          child: LotusElevatedCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12.5, color: muted)),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        );

    final dailyGoalCard = LotusElevatedCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.flag_rounded,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAr ? 'الهدف اليومي' : 'Daily goal',
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ),
              Text(
                '$dailyGoalProgress/$dailyGoalTarget',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAr ? 'حل $dailyGoalTarget ألغاز' : 'Solve $dailyGoalTarget puzzles',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: dailyGoalProgress / dailyGoalTarget,
              minHeight: 5,
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 600;
        final cols = isTablet ? 4 : 2;
        final gridPad = 36.0 + (cols - 1) * 10.0;
        final cardW = ((constraints.maxWidth - gridPad) / cols).clamp(110.0, 220.0);
        final miniSize = (cardW - 20).clamp(84.0, 172.0);
        final textScale = MediaQuery.textScalerOf(context).scale(12.5);
        final titleAllowance = (textScale * 2.95) + 28.0;
        final extent = miniSize + titleAllowance;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isTablet)
                            Row(
                              children: [
                                stat(
                                  isAr ? 'تصنيف الألغاز' : 'Puzzle rating',
                                  '$rating',
                                ),
                                const SizedBox(width: 10),
                                stat(isAr ? 'ألغاز محلولة' : 'Solved', '$solved'),
                                const SizedBox(width: 10),
                                Expanded(child: dailyGoalCard),
                              ],
                            )
                          else ...[
                            Row(
                              children: [
                                stat(
                                  isAr ? 'تصنيف الألغاز' : 'Puzzle rating',
                                  '$rating',
                                ),
                                const SizedBox(width: 10),
                                stat(isAr ? 'ألغاز محلولة' : 'Solved', '$solved'),
                              ],
                            ),
                            const SizedBox(height: 10),
                            dailyGoalCard,
                          ],
                          const SizedBox(height: 18),
                          Text(
                            isAr ? 'أنواع الألغاز' : 'Puzzle types',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        mainAxisExtent: extent,
                      ),
                      itemCount: themes.length,
                      itemBuilder: (context, i) {
                        final t = themes[i];
                        final diag = kPuzzleMotifDiagrams[t.id];
                        return StaggeredEntrance(
                          index: i,
                          child: TactilePress(
                            pressedScale: 0.96,
                            child: LotusElevatedCard(
                              key: ValueKey('puzzle_type_${t.id}'),
                              onTap: () => onStart(t.id),
                              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                              radius: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    t.title(isAr),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Expanded(
                                    child: Center(
                                      child: diag == null
                                          ? MiniChessBoard(
                                              fen: Chess.initial.fen,
                                              size: miniSize,
                                              boardTheme: boardTheme,
                                            )
                                          : MiniChessBoard(
                                              fen: diag.fen,
                                              size: miniSize,
                                              boardTheme: boardTheme,
                                              minFile: diag.minFile,
                                              maxFile: diag.maxFile,
                                              minRank: diag.minRank,
                                              maxRank: diag.maxRank,
                                              arrows: diag.arrows,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (onStartDaily != null || onStartRush != null)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            if (onStartDaily != null)
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const ValueKey(
                                    'puzzles_home_daily_card',
                                  ),
                                  onPressed: onStartDaily,
                                  icon: const Icon(Icons.today_rounded, size: 18),
                                  label: Text(
                                    isAr ? 'لغز اليوم' : 'Daily puzzle',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            if (onStartDaily != null && onStartRush != null)
                              const SizedBox(width: 10),
                            if (onStartRush != null)
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const ValueKey('puzzles_home_rush_card'),
                                  onPressed: onStartRush,
                                  icon: const Icon(Icons.bolt_rounded, size: 18),
                                  label: Text(
                                    isAr ? 'تحدي السرعة' : 'Puzzle Rush',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  const SliverPadding(
                    padding: EdgeInsets.only(bottom: 16),
                    sliver: SliverToBoxAdapter(child: SizedBox(height: 12)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: TactilePress(
                child: FilledButton(
                  key: const ValueKey('puzzles_start'),
                  onPressed: () => onStart(null),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(isAr ? 'ابدأ حل الألغاز' : 'Start solving'),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
