import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/coach/coach_text.dart';
import '../../../core/motion/app_motion.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/lotus_components.dart';
import '../boss_catalog.dart';
import '../boss_controller.dart';
import '../engine/boss_models.dart';
import '../widgets/boss_board_widget.dart';
import '../widgets/boss_briefing_sheet.dart';
import '../widgets/boss_hud.dart';
import '../widgets/boss_piece_art.dart';
import '../widgets/boss_summary_dialog.dart';

class BossBattleScreen extends ConsumerStatefulWidget {
  const BossBattleScreen({
    super.key,
    required this.stageId,
    required this.difficulty,
  });

  final BossStageId stageId;
  final BossDifficulty difficulty;

  @override
  ConsumerState<BossBattleScreen> createState() => _BossBattleScreenState();
}

class _BossBattleScreenState extends ConsumerState<BossBattleScreen> {
  bool _summaryShownForCurrentGame = false;

  /// False until this screen's own battle has been started. The provider is
  /// global, so until then it still holds the previous battle (or the
  /// default board) and must not be rendered.
  bool _battleReady = false;

  /// Non-null (0..2) while the 3-step first-time spotlight is visible.
  int? _spotlightStep;

  String? _calloutText;
  Timer? _calloutTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(bossBattleProvider.notifier)
          .startBattle(widget.stageId, widget.difficulty);
      setState(() => _battleReady = true);
      _maybeShowInitialBriefing();
    });
  }

  @override
  void didUpdateWidget(covariant BossBattleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stageId != widget.stageId ||
        oldWidget.difficulty != widget.difficulty) {
      _summaryShownForCurrentGame = false;
      _battleReady = false;
      _spotlightStep = null;
      _calloutTimer?.cancel();
      _calloutText = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(bossBattleProvider.notifier)
            .startBattle(widget.stageId, widget.difficulty);
        setState(() => _battleReady = true);
        if (oldWidget.stageId != widget.stageId) {
          _maybeShowInitialBriefing();
        }
      });
    }
  }

  @override
  void dispose() {
    _calloutTimer?.cancel();
    super.dispose();
  }

  Future<void> _maybeShowInitialBriefing() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final key = 'boss_briefing_seen_${widget.stageId.wire}';
    if (prefs.getBool(key) == true) return;
    if (!mounted) return;
    setState(() => _spotlightStep = 0);
  }

  Future<void> _dismissSpotlight() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final key = 'boss_briefing_seen_${widget.stageId.wire}';
    await prefs.setBool(key, true);
    if (mounted) {
      setState(() => _spotlightStep = null);
    }
  }

  void _triggerCallout(String text) {
    _calloutTimer?.cancel();
    setState(() => _calloutText = text);
    _calloutTimer = Timer(const Duration(milliseconds: 1900), () {
      if (!mounted) return;
      setState(() => _calloutText = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      settingsProvider.select(
        (st) => (
          isArabic: st.isArabic,
          boardTheme: st.boardTheme,
          pieceSet: st.pieceSet,
          showCoordinates: st.showCoordinates,
          showPossibleMoves: st.showPossibleMoves,
          colorBlindMode: st.colorBlindMode,
          reduceVisualEffects: st.reduceVisualEffects,
          fastMoves: st.fastMoves,
        ),
      ),
    );
    final settings = ref.read(settingsProvider);
    final ui = ref.watch(bossBattleProvider);
    final ctrl = ref.read(bossBattleProvider.notifier);
    final isAr = settings.isArabic;
    final stage = BossCatalog.byId(ui.state.stage);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surfaceElevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    final diffShortLabel = switch (ui.state.difficulty) {
      BossDifficulty.easy => isAr ? 'سهل' : 'Easy',
      BossDifficulty.medium => isAr ? 'متوسط' : 'Medium',
      BossDifficulty.hard => isAr ? 'صعب' : 'Hard',
    };

    ref.listen<BossBattleUiState>(bossBattleProvider, (prev, next) {
      if (prev?.fxRevision != next.fxRevision) {
        final callout = next.combatCallout(isAr);
        if (callout != null && callout.isNotEmpty) {
          _triggerCallout(callout);
        }
      }
      if (!next.isGameOver) {
        _summaryShownForCurrentGame = false;
      } else if (next.rewardResult != null && !_summaryShownForCurrentGame) {
        _summaryShownForCurrentGame = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final liveUi = ref.read(bossBattleProvider);
          if (!liveUi.isGameOver) return;
          _openSummaryDialog(
            liveUi,
            BossCatalog.byId(liveUi.state.stage),
            ref.read(settingsProvider).isArabic,
            ctrl,
          );
        });
      }
    });

    if (!_battleReady) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            BossCatalog.byId(widget.stageId).name(isAr),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
          ),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsetsDirectional.only(end: 6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: stage.accentColor,
              ),
            ),
            Flexible(
              child: Text(
                stage.name(isAr),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: border.withValues(alpha: 0.75),
                  width: 0.75,
                ),
              ),
              child: Text(
                diffShortLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: isAr ? 'تحذير التعادل' : 'Stalemate warning',
            onPressed: ctrl.toggleStalemateWarning,
            icon: Icon(
              ui.showStalemateWarning
                  ? Icons.warning_amber_rounded
                  : Icons.warning_amber_outlined,
              size: 20,
              color: ui.showStalemateWarning ? stage.accentColor : null,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: isAr ? 'شرح قدرات بطلك' : "Your champion's powers",
            onPressed: () =>
                showBossBriefingSheet(context, stage: stage, isArabic: isAr),
            icon: const Icon(Icons.help_outline_rounded, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: isAr ? 'إعادة المعركة' : 'Rematch',
            onPressed: () {
              _summaryShownForCurrentGame = false;
              _calloutTimer?.cancel();
              _calloutText = null;
              ctrl.rematch();
            },
            icon: const Icon(Icons.replay_rounded, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 820;
                final boardMax = isWide
                    ? math.min(
                        constraints.maxHeight - 40,
                        constraints.maxWidth * 0.56,
                      )
                    : math.min(
                        constraints.maxWidth - 20,
                        math.max(220.0, constraints.maxHeight - 235),
                      );
                final boardSize = math.max(220.0, boardMax);

                final hud = BossHud(
                  ui: ui,
                  settings: settings,
                  onAdvanceIntro: ctrl.advanceIntro,
                  onSkipIntro: ctrl.skipIntro,
                  showIntroActions: _spotlightStep == null,
                );
                final showBanner =
                    ui.targetingMode != BossTargetingMode.none ||
                        ui.feedbackMessage != null;
                final banner = SizedBox(
                  height: 52,
                  width: double.infinity,
                  child: showBanner
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                          child: Align(
                            alignment: Alignment.center,
                            child: _ContextualActionBanner(
                              ui: ui,
                              stage: stage,
                              isArabic: isAr,
                              ctrl: ctrl,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                );

                final dock = _ActiveAbilityDock(
                  ui: ui,
                  stage: stage,
                  isArabic: isAr,
                  ctrl: ctrl,
                  onShowSummary: ui.isGameOver
                      ? () => _openSummaryDialog(ui, stage, isAr, ctrl)
                      : null,
                );

                Widget boardOf(double size) => Center(
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        BossBoardWidget(
                          size: size,
                          hint: ui.hint,
                          state: ui.state,
                          legalActions: ui.legalActions,
                          boardTheme: settings.boardTheme,
                          pieceSet: settings.pieceSet,
                          selectedSquare: ui.selectedSquare,
                          lastMoveFrom: ui.lastMoveFrom,
                          lastMoveTo: ui.lastMoveTo,
                          queenLeapArmed: ui.queenLeapArmed,
                          targetingMode: ui.targetingMode,
                          blastPreviewCenter: ui.blastPreviewCenter,
                          showCoordinates: settings.showCoordinates,
                          showPossibleMoves: settings.showPossibleMoves,
                          colorBlindMode: settings.colorBlindMode,
                          showStalemateWarning: ui.showStalemateWarning,
                          reduceVisualEffects: settings.reduceVisualEffects,
                          fastMoves: settings.fastMoves,
                          recentEvents: ui.recentEvents,
                          fxRevision: ui.fxRevision,
                          onSquareTap: ctrl.onSquareTapped,
                          onDragMove: ctrl.onDragMove,
                        ),
                        if (_calloutText != null)
                          Positioned(
                            top: 8,
                            left: 12,
                            right: 12,
                            child: IgnorePointer(
                              child: Center(
                                child: AnimatedOpacity(
                                  duration: settings.reduceVisualEffects
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  opacity: _calloutText != null ? 1 : 0,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xEB141110),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: const Color(0x40FFFFFF),
                                        width: 0.9,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x28000000),
                                          blurRadius: 6,
                                          offset: Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      _calloutText!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
                final board = boardOf(boardSize);

                if (isWide) {
                  return Row(
                    children: [
                      Expanded(flex: 6, child: board),
                      Expanded(
                        flex: 4,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              hud,
                              const SizedBox(height: 10),
                              banner,
                              const SizedBox(height: 6),
                              dock,
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                }

                if (constraints.maxHeight < 520) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                          child: hud,
                        ),
                        banner,
                        board,
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          child: dock,
                        ),
                      ],
                    ),
                  );
                }

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                      child: hud,
                    ),
                    banner,
                    // The board takes whatever height the HUD, banner and dock leave.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) => boardOf(
                          math.max(
                            160.0,
                            math.min(c.maxWidth - 20, c.maxHeight - 4),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                      child: dock,
                    ),
                  ],
                );
              },
            ),
            if (_spotlightStep != null)
              _BossSpotlightOverlay(
                stage: stage,
                step: _spotlightStep!,
                isArabic: isAr,
                onNext: () {
                  if (_spotlightStep! >= 2) {
                    _dismissSpotlight();
                  } else {
                    setState(() => _spotlightStep = _spotlightStep! + 1);
                  }
                },
                onSkip: _dismissSpotlight,
              ),
          ],
        ),
      ),
    );
  }

  void _openSummaryDialog(
    BossBattleUiState ui,
    BossStageMeta stage,
    bool isAr,
    BossBattleController ctrl,
  ) {
    final nextId = switch (stage.id) {
      BossStageId.hexKing => BossStageId.alienPawn,
      BossStageId.alienPawn => BossStageId.arcaneBoss,
      BossStageId.arcaneBoss => BossStageId.alienUfo,
      BossStageId.alienUfo => BossStageId.theWall,
      _ => null,
    };
    final nextStageMeta = nextId != null ? BossCatalog.byId(nextId) : null;
    final nextUnlocked = nextStageMeta != null &&
        ((ref.read(sharedPreferencesProvider).getBool(kBossFreePlayKey) ??
                false) ||
            ref
                .read(userStatsProvider)
                .isBossStageUnlocked(nextStageMeta.id.wire));
    final canAdvance = ui.state.outcome == BossOutcome.whiteWin &&
        nextStageMeta != null &&
        nextStageMeta.isPlayableInCurrentBuild &&
        nextUnlocked;

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => BossSummaryDialog(
        stage: stage,
        difficulty: ui.state.difficulty,
        outcome: ui.state.outcome,
        outcomeReason: ui.state.outcomeReason,
        turns: ui.playerMovesCount,
        captures: ui.capturesCount,
        abilitiesUsed: ui.abilitiesUsedCount,
        rewardResult: ui.rewardResult,
        isFreePlay: ui.isFreePlay,
        isPractice: ui.isPractice,
        review: ui.review,
        stageStars: ref.read(userStatsProvider).bossProgress[stage.id.wire]?.stars ?? 0,
        register: coachRegisterOf(ref.read(settingsProvider)),
        onRetryFromMistake: ui.review?.worst != null
            ? () {
                Navigator.of(ctx).pop();
                _summaryShownForCurrentGame = false;
                ctrl.retryFromMistake();
              }
            : null,
        isArabic: isAr,
        onRematch: () {
          Navigator.of(ctx).pop();
          _summaryShownForCurrentGame = false;
          ctrl.rematch();
        },
        onBackToMap: () {
          Navigator.of(ctx).pop();
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/boss-battles');
          }
        },
        onNextStage: canAdvance
            ? () {
                Navigator.of(ctx).pop();
                _summaryShownForCurrentGame = false;
                context.pushReplacement(
                  '/boss-battles/play/${nextStageMeta.id.wire}?difficulty=${ui.state.difficulty.wire}',
                );
              }
            : null,
      ),
    );
  }
}

class _ActiveAbilityDock extends StatelessWidget {
  const _ActiveAbilityDock({
    required this.ui,
    required this.stage,
    required this.isArabic,
    required this.ctrl,
    this.onShowSummary,
  });

  final BossBattleUiState ui;
  final BossStageMeta stage;
  final bool isArabic;
  final BossBattleController ctrl;
  final VoidCallback? onShowSummary;

  @override
  Widget build(BuildContext context) {
    final s = ui.state;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final undoSurface =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface;
    final undoBorder = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final playing = onShowSummary == null;
    return Row(
      children: [
        if (playing && s.difficulty != BossDifficulty.easy) ...[
          _FocusAbilityButton(
            icon: Icons.history_rounded,
            cost: kBossRewindCost,
            focus: ui.focus,
            enabled: ui.canRewind,
            tooltip: isArabic
                ? 'رجعة: تلغي نقلتك الأخيرة ورد الزعيم ($kBossRewindCost تركيز)'
                : 'Rewind: take back your last move and the boss reply ($kBossRewindCost Focus)',
            onTap: ctrl.useRewind,
          ),
          const SizedBox(width: 8),
        ],
        if (playing) ...[
          _FocusAbilityButton(
            icon: Icons.lightbulb_outline_rounded,
            cost: kBossInsightCost,
            focus: ui.focus,
            enabled: ui.canInsight,
            tooltip: isArabic
                ? 'بصيرة: سهم بأحسن نقلة حسب المحرك ($kBossInsightCost تركيز)'
                : "Insight: an arrow shows the engine's best move ($kBossInsightCost Focus)",
            onTap: ctrl.useInsight,
          ),
          const SizedBox(width: 8),
        ],
        if (s.difficulty == BossDifficulty.easy) ...[
          Tooltip(
            message: isArabic ? 'تراجع (السهل فقط)' : 'Undo (Easy only)',
            child: Opacity(
              opacity: ui.canUndo ? 1.0 : 0.4,
              child: Material(
                color: undoSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: undoBorder.withValues(alpha: 0.8),
                    width: 0.75,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: ui.canUndo ? ctrl.undoLastTurn : null,
                  child: SizedBox(
                    width: 48,
                    height: 52,
                    child: Icon(
                      Icons.undo_rounded,
                      size: 20,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: onShowSummary != null
              ? FilledButton.icon(
                  onPressed: onShowSummary,
                  icon: const Icon(Icons.assessment_rounded),
                  label: Text(
                    isArabic ? 'عرض ملخص المعركة' : 'View Boss Summary',
                  ),
                )
              : _buildStageControls(context, s),
        ),
      ],
    );
  }

  Widget _buildStageControls(BuildContext context, BossState s) {
    final theme = Theme.of(context);
    if (s.stage == BossStageId.theWall) {
      if (s.wallHp <= 0 || s.wallRank < 0) {
        return LotusElevatedCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          radius: 14,
          child: Row(
            children: [
              const Icon(
                Icons.broken_image_outlined,
                color: AppColors.coral,
                size: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isArabic
                      ? 'انهار الجدار. أكمل المعركة بالملك وفرسان الرمح الباقين.'
                      : 'The Wall collapsed. Fight on with your King and Lancers.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      final canAdvance = !ui.isBotThinking &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.wallAdvance);
      final canRetreat = !ui.isBotThinking &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.wallRetreat);
      final canSummon = !ui.isBotThinking &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.summonSpear);
      final summonArmed = ui.targetingMode == BossTargetingMode.summonSpear;

      return Row(
        children: [
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.arrow_upward_rounded,
              label: isArabic ? 'تقدّم' : 'Advance',
              active: false,
              enabled: canAdvance,
              accentColor: stage.accentColor,
              onTap: ctrl.advanceWall,
              onDisabledTap: () => ctrl.showFeedback(
                isArabic
                    ? 'مسار الجدار مسدود للأمام — افتح مساحة بفرسان الرمح'
                    : 'Advance blocked — clear space ahead or push diagonally',
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.arrow_downward_rounded,
              label: isArabic ? 'تراجع' : 'Retreat',
              active: false,
              enabled: canRetreat,
              accentColor: stage.accentColor,
              onTap: ctrl.retreatWall,
              onDisabledTap: () => ctrl.showFeedback(
                isArabic
                    ? 'لا يمكن التراجع بالحصن للخلف الآن'
                    : 'Bastion cannot retreat right now',
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.add_moderator_rounded,
              label: summonArmed
                  ? (isArabic ? 'اختر مربعاً' : 'Pick Sq')
                  : (isArabic
                      ? (s.turnNumber >= 8 ? 'فارسين ×2' : 'استدعاء')
                      : (s.turnNumber >= 8 ? 'Summon ×2' : 'Summon')),
              active: summonArmed,
              enabled: canSummon,
              accentColor: stage.accentColor,
              onTap: ctrl.toggleSummonSpear,
              onDisabledTap: () => ctrl.showFeedback(
                isArabic
                    ? 'لا يوجد مربع فارغ متاح للاستدعاء أمام الجدار'
                    : 'No empty summon square ahead of the Wall',
              ),
            ),
          ),
        ],
      );
    }

    if (s.stage == BossStageId.arcaneBoss) {
      final canFrost = !ui.isBotThinking &&
          s.arcaneEnergy >= 5 &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.frostLock);
      final canBlast = !ui.isBotThinking &&
          s.arcaneEnergy >= 10 &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.arcaneBlast);
      final canShield = !ui.isBotThinking &&
          s.arcaneEnergy >= 12 &&
          s.arcaneShieldHp == 0 &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.arcaneShield);
      final blastArmed = ui.targetingMode == BossTargetingMode.arcaneBlast;
      final previewReady = blastArmed && ui.blastPreviewCenter != null;

      return Row(
        children: [
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.ac_unit_rounded,
              label: isArabic ? 'تجميد (5)' : 'Frost (5)',
              active: ui.targetingMode == BossTargetingMode.frostLock,
              enabled: canFrost,
              accentColor: stage.accentColor,
              onTap: ctrl.toggleFrostLock,
              onDisabledTap: () => ctrl.showFeedback(
                s.arcaneEnergy < 5
                    ? (isArabic
                        ? 'تحتاج 5 طاقة للتجميد — معك ${s.arcaneEnergy} حالياً'
                        : 'Need 5 Energy for Frost Lock (${s.arcaneEnergy} now)')
                    : (isArabic
                        ? 'لا توجد قطعة هدف متاحة للتجميد'
                        : 'No valid enemy target for Frost Lock'),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: previewReady
                  ? Icons.check_circle_rounded
                  : Icons.flare_rounded,
              label: previewReady
                  ? (isArabic ? 'تأكيد 3×3' : 'Cast 3×3')
                  : (isArabic ? 'انفجار (10)' : 'Blast (10)'),
              active: blastArmed,
              enabled: previewReady || canBlast,
              accentColor: stage.accentColor,
              onTap:
                  previewReady ? ctrl.confirmArcaneBlast : ctrl.toggleArcaneBlast,
              onDisabledTap: () => ctrl.showFeedback(
                s.arcaneEnergy < 10
                    ? (isArabic
                        ? 'تحتاج 10 طاقة للانفجار — معك ${s.arcaneEnergy} حالياً'
                        : 'Need 10 Energy for 3×3 Blast (${s.arcaneEnergy} now)')
                    : (isArabic
                        ? 'لا توجد أهداف خصم داخل نطاق الانفجار'
                        : 'No enemy cluster in 3×3 blast reach'),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: s.arcaneShieldHp > 0
                  ? Icons.verified_user_rounded
                  : Icons.shield_rounded,
              label: s.arcaneShieldHp > 0
                  ? (isArabic ? 'الدرع مفعّل' : 'Shield Active')
                  : (isArabic ? 'درع (12)' : 'Shield (12)'),
              active: false,
              enabled: canShield,
              accentColor: stage.accentColor,
              onTap: ctrl.castArcaneShield,
              onDisabledTap: () => ctrl.showFeedback(
                s.arcaneShieldHp > 0
                    ? (isArabic
                        ? 'درع الرون مفعّل بالفعل على الخيميائي'
                        : 'Rune Shield is already active')
                    : (isArabic
                        ? 'تحتاج 12 طاقة للدرع — معك ${s.arcaneEnergy} حالياً'
                        : 'Need 12 Energy for Shield (${s.arcaneEnergy} now)'),
              ),
            ),
          ),
        ],
      );
    }

    if (s.stage == BossStageId.alienUfo) {
      final canBeam = !ui.isBotThinking &&
          !ui.isGameOver &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.tractorBeam);
      final beamArmed = ui.targetingMode == BossTargetingMode.tractorBeam;
      final canSwap = !ui.isBotThinking &&
          !ui.isGameOver &&
          s.specialCd == 0 &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.warpSwap);
      final swapArmed = ui.targetingMode == BossTargetingMode.warpSwap;
      return Row(
        children: [
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.radar_rounded,
              label: beamArmed
                  ? (isArabic ? 'اختر قطعة' : 'Pick Foe')
                  : (isArabic ? 'شعاع التقييد' : 'Restraint Beam'),
              active: beamArmed,
              enabled: canBeam,
              accentColor: stage.accentColor,
              onTap: ctrl.toggleTractorBeam,
              onDisabledTap: () => ctrl.showFeedback(
                isArabic
                    ? 'اقترب بالراعي من قطعة خصم كبيرة لتقييدها بالشعاع'
                    : 'Move Shepherd onto a line with a major foe to cast Restraint Beam',
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.swap_calls_rounded,
              label: s.specialCd > 0
                  ? (isArabic ? 'تبديل (${s.specialCd})' : 'Warp (${s.specialCd})')
                  : swapArmed
                      ? (isArabic ? 'اختر هدفاً' : 'Pick Target')
                      : (isArabic ? 'تبديل أبعاد' : 'Warp Swap'),
              active: swapArmed,
              enabled: canSwap,
              accentColor: stage.accentColor,
              onTap: ctrl.toggleWarpSwap,
              onDisabledTap: () => ctrl.showFeedback(
                s.specialCd > 0
                    ? (isArabic
                        ? 'تبديل الأبعاد جاهز بعد ${s.specialCd} أدوار'
                        : 'Warp Swap ready in ${s.specialCd} turn(s)')
                    : (isArabic
                        ? 'قيّد قطعة أولاً أو اقترب من الملك للتبديل'
                        : 'Bind a piece first or free a square beside your King'),
              ),
            ),
          ),
        ],
      );
    }

    if (s.stage == BossStageId.hexKing) {
      final leapReady = s.queenLeapCd == 0 && !ui.isBotThinking && !ui.isGameOver;
      final canPull = !ui.isBotThinking &&
          !ui.isGameOver &&
          s.specialCd == 0 &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.gravityPull);
      final pullArmed = ui.targetingMode == BossTargetingMode.gravityPull;
      return Row(
        children: [
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.auto_awesome_rounded,
              label: s.queenLeapCd > 0
                  ? (isArabic
                      ? 'قفزة (${s.queenLeapCd})'
                      : 'Leap (${s.queenLeapCd})')
                  : ui.queenLeapArmed
                      ? (isArabic ? 'اختر الهبوط' : 'Pick Sq')
                      : (isArabic ? 'قفزة الوزير' : 'Queen Leap'),
              active: ui.queenLeapArmed,
              enabled: leapReady,
              accentColor: stage.accentColor,
              onTap: ctrl.toggleQueenLeap,
              onDisabledTap: () => ctrl.showFeedback(
                s.queenLeapCd > 0
                    ? (isArabic
                        ? 'قفزة الوزير جاهزة بعد ${s.queenLeapCd} أدوار'
                        : 'Queen Leap ready in ${s.queenLeapCd} turn(s)')
                    : (isArabic
                        ? 'انتظر انتهاء دور الخصم'
                        : 'Wait for opponent reply'),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.compress_rounded,
              label: s.specialCd > 0
                  ? (isArabic ? 'سحب (${s.specialCd})' : 'Pull (${s.specialCd})')
                  : pullArmed
                      ? (isArabic ? 'اختر هدفاً' : 'Pick Target')
                      : (isArabic ? 'سحب / إنقاذ' : 'Pull / Guard'),
              active: pullArmed,
              enabled: canPull,
              accentColor: stage.accentColor,
              onTap: ctrl.toggleGravityPull,
              onDisabledTap: () => ctrl.showFeedback(
                s.specialCd > 0
                    ? (isArabic
                        ? 'السحب / الإنقاذ جاهز بعد ${s.specialCd} أدوار'
                        : 'Pull / Guard ready in ${s.specialCd} turn(s)')
                    : (isArabic
                        ? 'لا يوجد هدف متاح للسحب أو الإنقاذ حالياً'
                        : 'No valid Pull or Rescue target right now'),
              ),
            ),
          ),
        ],
      );
    }

    final marchReady = s.hiveMarchCd == 0 && !ui.isBotThinking && !ui.isGameOver;
    final canMutate = !ui.isBotThinking &&
        !ui.isGameOver &&
        s.mutateCharges > 0 &&
        ui.legalActions
            .any((a) => a.action.kind == BossActionKind.instantMutate);
    final mutateArmed = ui.targetingMode == BossTargetingMode.instantMutate;
    return Row(
      children: [
        Expanded(
          child: _AbilityMiniBtn(
            icon: Icons.groups_rounded,
            label: s.hiveMarchCd > 0
                ? (isArabic
                    ? 'زحف (${s.hiveMarchCd})'
                    : 'March (${s.hiveMarchCd})')
                : (isArabic ? 'زحف السرب' : 'Hive March'),
            active: false,
            enabled: marchReady,
            accentColor: stage.accentColor,
            onTap: ctrl.triggerHiveMarch,
            onDisabledTap: () => ctrl.showFeedback(
              s.hiveMarchCd > 0
                  ? (isArabic
                      ? 'زحف السرب جاهز بعد ${s.hiveMarchCd} أدوار'
                      : 'Hive March ready in ${s.hiveMarchCd} turn(s)')
                  : (isArabic
                      ? 'لا يمكن تحريك السرب للأمام الآن'
                      : 'No Locust pawn can advance right now'),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _AbilityMiniBtn(
            icon: Icons.science_rounded,
            label: mutateArmed
                ? (isArabic ? 'اختر فرداً' : 'Pick Pawn')
                : (isArabic
                    ? 'طفرة (${s.mutateCharges})'
                    : 'Mutate (${s.mutateCharges})'),
            active: mutateArmed,
            enabled: canMutate,
            accentColor: stage.accentColor,
            onTap: ctrl.toggleInstantMutate,
            onDisabledTap: () => ctrl.showFeedback(
              s.mutateCharges <= 0
                  ? (isArabic
                      ? 'اجمع 3 أكلات لشحن ترقية فورية لطليعة خارقة'
                      : 'Score 3 captures to charge Instant Mutate')
                  : (isArabic
                      ? 'لا يوجد بيدق جحفل متاح للترقية'
                      : 'No Locust pawn available to mutate'),
            ),
          ),
        ),
      ],
    );
  }
}

class _AbilityMiniBtn extends StatelessWidget {
  const _AbilityMiniBtn({
    required this.icon,
    required this.label,
    required this.active,
    required this.enabled,
    required this.accentColor,
    required this.onTap,
    this.onDisabledTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final Color accentColor;
  final VoidCallback onTap;
  final VoidCallback? onDisabledTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final activeFg = ThemeData.estimateBrightnessForColor(accentColor) ==
            Brightness.dark
        ? Colors.white
        : const Color(0xFF141110);
    final fg = active ? activeFg : theme.colorScheme.onSurface;

    return TactilePress(
      enabled: enabled,
      pressedScale: 0.94,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.48,
        child: Material(
          color: active ? accentColor : surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: active ? accentColor : border.withValues(alpha: 0.8),
              width: active ? 1.1 : 0.75,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? onTap : onDisabledTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: active ? activeFg : accentColor,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContextualActionBanner extends StatelessWidget {
  const _ContextualActionBanner({
    required this.ui,
    required this.stage,
    required this.isArabic,
    required this.ctrl,
  });

  final BossBattleUiState ui;
  final BossStageMeta stage;
  final bool isArabic;
  final BossBattleController ctrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = stage.accentColor;
    final isTargeting = ui.targetingMode != BossTargetingMode.none;

    String text;
    IconData icon = Icons.info_outline_rounded;
    final showConfirmBlast = ui.targetingMode == BossTargetingMode.arcaneBlast &&
        ui.blastPreviewCenter != null;

    if (ui.feedbackMessage != null) {
      text = ui.feedbackMessage!;
      icon = Icons.tips_and_updates_rounded;
    } else {
      switch (ui.targetingMode) {
        case BossTargetingMode.queenLeap:
          icon = Icons.auto_awesome_rounded;
          text = isArabic
              ? 'اختر أي مربع قفزة وزير لتوجيه الداهية'
              : 'Tap any highlighted square for Gambit Queen Leap';
        case BossTargetingMode.gravityPull:
          icon = Icons.compress_rounded;
          text = isArabic
              ? 'اختر قطعة خصم لسحبها وتجميدها أو أنقذ حليفاً'
              : 'Select an enemy to pull & freeze or rescue an ally';
        case BossTargetingMode.instantMutate:
          icon = Icons.science_rounded;
          text = isArabic
              ? 'اختر بيدق جحفل لترقيته فوراً إلى طليعة خارقة'
              : 'Select a Locust pawn to evolve immediately';
        case BossTargetingMode.frostLock:
          icon = Icons.ac_unit_rounded;
          text = isArabic
              ? 'اختر قطعة خصم لتجميدها ومنعها من الحركة'
              : 'Select an enemy piece to freeze in place';
        case BossTargetingMode.arcaneBlast:
          icon = Icons.flare_rounded;
          if (ui.blastPreviewCenter != null) {
            final impact = ctrl.previewBlastImpact(ui.blastPreviewCenter!);
            text = isArabic
                ? 'سيصيب ${impact.enemiesHit} قطع ويسترد +${impact.energyRefund} طاقة'
                : 'Hits ${impact.enemiesHit} foes · +${impact.energyRefund} Energy';
          } else {
            text = isArabic
                ? 'اضغط مربعاً مظللاً لمعاينة منطقة انفجار 3×3'
                : 'Tap a highlighted square to preview 3×3 impact';
          }
        case BossTargetingMode.tractorBeam:
          icon = Icons.radar_rounded;
          text = isArabic
              ? 'اختر قطعة خصم لتقييدها وإقصائها خلال دورين'
              : 'Select a highlighted enemy piece to seal in 2 turns';
        case BossTargetingMode.warpSwap:
          icon = Icons.swap_calls_rounded;
          text = isArabic
              ? 'اختر قطعة مقيّدة أو مربعاً بجوار ملكك للتبديل'
              : 'Select a Spellbound piece or King-guard square to swap';
        case BossTargetingMode.wallMove:
          icon = Icons.swap_vert_rounded;
          text = isArabic
              ? 'اضغط الصف الأمامي لتقديم الحصن أو الخلفي للتراجع'
              : 'Tap the rank ahead to advance or behind to retreat';
        case BossTargetingMode.summonSpear:
          icon = Icons.add_moderator_rounded;
          text = isArabic
              ? 'اختر مربعاً أمام الجدار لاستدعاء فارس الرمح'
              : 'Tap a square ahead of the Wall to summon Spear Knight';
        case BossTargetingMode.none:
          text = '';
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.darkSurfaceElevated
            : AppColors.lightSurfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 0.9,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ),
          if (showConfirmBlast) ...[
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                foregroundColor: accent,
              ),
              onPressed: ctrl.confirmArcaneBlast,
              child: Text(isArabic ? 'تأكيد' : 'Cast'),
            ),
          ],
          const SizedBox(width: 4),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: isTargeting ? ctrl.cancelTargeting : ctrl.clearFeedback,
            child: Text(
              isTargeting
                  ? (isArabic ? 'إلغاء' : 'Cancel')
                  : (isArabic ? 'حسناً' : 'OK'),
            ),
          ),
        ],
      ),
    );
  }
}

class _BossSpotlightOverlay extends StatelessWidget {
  const _BossSpotlightOverlay({
    required this.stage,
    required this.step,
    required this.isArabic,
    required this.onNext,
    required this.onSkip,
  });

  final BossStageMeta stage;
  final int step;
  final bool isArabic;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = stage.accentColor;
    final pts = stage.briefingPoints;
    final idx = step.clamp(0, pts.length - 1);
    final pt = pts[idx];
    final isLast = idx >= pts.length - 1;

    return Positioned.fill(
      child: Material(
        color: const Color(0xA60B0A09),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color:
                          isDark ? AppColors.darkBorder : AppColors.lightBorder,
                      width: 1.0,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x24000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (stage.heroAssetPath != null)
                            Container(
                              width: 48,
                              height: 48,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkSurface
                                    : AppColors.lightSurfaceElevated,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isDark
                                      ? AppColors.darkBorder
                                      : AppColors.lightBorder,
                                ),
                              ),
                              child: BossPieceArt(
                                assetPath: stage.heroAssetPath!,
                                size: 36,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stage.name(isArabic),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${idx + 1} / ${pts.length}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: accent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(pt.icon, color: accent, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pt.title(isArabic),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  pt.body(isArabic),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          TextButton(
                            onPressed: onSkip,
                            child: Text(isArabic ? 'تخطي' : 'Skip'),
                          ),
                          const Spacer(),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor:
                                  ThemeData.estimateBrightnessForColor(accent) ==
                                          Brightness.dark
                                      ? Colors.white
                                      : const Color(0xFF141110),
                            ),
                            onPressed: onNext,
                            child: Text(
                              isLast
                                  ? (isArabic ? 'ابدأ اللعب' : 'Start Playing')
                                  : (isArabic ? 'التالي' : 'Next'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A Focus ability: icon plus one dot per Focus point it costs.
class _FocusAbilityButton extends StatelessWidget {
  const _FocusAbilityButton({
    required this.icon,
    required this.cost,
    required this.focus,
    required this.enabled,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final int cost;
  final int focus;
  final bool enabled;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final primary = theme.colorScheme.primary;
    return TactilePress(
      enabled: enabled,
      pressedScale: 0.92,
      child: Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Material(
            color: surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: border.withValues(alpha: 0.8), width: 0.75),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: enabled ? onTap : null,
              child: SizedBox(
                width: 48,
                height: 52,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: primary),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < cost; i++)
                          Container(
                            width: 4,
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < focus ? primary : border,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
