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

  Future<void> _maybeShowInitialBriefing() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final key = 'boss_briefing_seen_${widget.stageId.wire}';
    if (prefs.getBool(key) == true) return;
    await prefs.setBool(key, true);
    if (!mounted) return;
    final stage = BossCatalog.byId(widget.stageId);
    final isAr = ref.read(settingsProvider).isArabic;
    await showBossBriefingSheet(context, stage: stage, isArabic: isAr);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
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
        titleSpacing: 4,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                ui.character.name(isAr),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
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
            tooltip: isAr ? 'تحذير التعادل' : 'Stalemate warning',
            onPressed: ctrl.toggleStalemateWarning,
            icon: Icon(
              ui.showStalemateWarning
                  ? Icons.warning_amber_rounded
                  : Icons.warning_amber_outlined,
              color: ui.showStalemateWarning ? theme.colorScheme.primary : null,
            ),
          ),
          IconButton(
            tooltip: isAr ? 'شرح قدرات بطلك' : "Your champion's powers",
            onPressed: () =>
                showBossBriefingSheet(context, stage: stage, isArabic: isAr),
            icon: const Icon(Icons.help_outline_rounded),
          ),
          IconButton(
            tooltip: isAr ? 'إعادة المعركة' : 'Rematch',
            onPressed: () {
              _summaryShownForCurrentGame = false;
              ctrl.rematch();
            },
            icon: const Icon(Icons.replay_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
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
            );
            final dock = _ActiveAbilityDock(
              ui: ui,
              isArabic: isAr,
              ctrl: ctrl,
              onShowSummary: ui.isGameOver
                  ? () => _openSummaryDialog(ui, stage, isAr, ctrl)
                  : null,
            );

            Widget boardOf(double size) => Center(
              child: BossBoardWidget(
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
                recentEvents: ui.recentEvents,
                fxRevision: ui.fxRevision,
                onSquareTap: ctrl.onSquareTapped,
                onDragMove: ctrl.onDragMove,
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
                          const SizedBox(height: 16),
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
                // The board takes whatever height the HUD and dock leave.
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
    required this.isArabic,
    required this.ctrl,
    this.onShowSummary,
  });

  final BossBattleUiState ui;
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
              onTap: ctrl.advanceWall,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AbilityMiniBtn(
              icon: Icons.arrow_downward_rounded,
              label: isArabic ? 'تراجع' : 'Retreat',
              active: false,
              enabled: canRetreat,
              onTap: ctrl.retreatWall,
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
              onTap: ctrl.toggleSummonSpear,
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
              onTap: ctrl.toggleFrostLock,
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
              onTap:
                  previewReady ? ctrl.confirmArcaneBlast : ctrl.toggleArcaneBlast,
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
              onTap: ctrl.castArcaneShield,
            ),
          ),
        ],
      );
    }

    if (s.stage == BossStageId.alienUfo) {
      final canSwap = !ui.isBotThinking &&
          !ui.isGameOver &&
          s.specialCd == 0 &&
          ui.legalActions
              .any((a) => a.action.kind == BossActionKind.warpSwap);
      final swapArmed = ui.targetingMode == BossTargetingMode.warpSwap;
      return Row(
        children: [
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.radar_rounded,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? AppColors.darkTextMuted
                        : AppColors.lightTextMuted,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'اضغط الرّاعي ثم القطعة المستهدفة (اختطاف دورين)'
                          : 'Passive: select Shepherd to morph foe (2-turn abduct)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.darkTextMuted
                            : AppColors.lightTextMuted,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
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
              onTap: ctrl.toggleWarpSwap,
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
              onTap: ctrl.toggleQueenLeap,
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
              onTap: ctrl.toggleGravityPull,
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
            onTap: ctrl.triggerHiveMarch,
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
            onTap: ctrl.toggleInstantMutate,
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
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final surface = isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final fg = active
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurface;

    return TactilePress(
      enabled: enabled,
      pressedScale: 0.94,
      child: Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Material(
        color: active ? primary : surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: active ? primary : border.withValues(alpha: 0.8),
            width: 0.75,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: active ? fg : primary,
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
