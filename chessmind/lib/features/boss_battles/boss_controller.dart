import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/storage/app_storage.dart';
import 'engine/boss_engine_client.dart';
import 'engine/boss_engine_dart.dart';
import 'engine/boss_models.dart';

enum BossTargetingMode {
  none,
  queenLeap,
  frostLock,
  arcaneBlast,
  summonSpear,
  gravityPull,
  instantMutate,
  warpSwap,
}

class BossUndoSnapshot {
  const BossUndoSnapshot({
    required this.state,
    required this.legalActions,
    required this.playerMovesCount,
    required this.capturesCount,
    required this.abilitiesUsedCount,
    this.lastMoveFrom,
    this.lastMoveTo,
  });

  final BossState state;
  final List<BossLegalAction> legalActions;
  final int playerMovesCount;
  final int capturesCount;
  final int abilitiesUsedCount;
  final int? lastMoveFrom;
  final int? lastMoveTo;
}

class BossBattleUiState {
  const BossBattleUiState({
    required this.state,
    required this.legalActions,
    this.selectedSquare,
    this.lastMoveFrom,
    this.lastMoveTo,
    this.targetingMode = BossTargetingMode.none,
    this.blastPreviewCenter,
    this.showStalemateWarning = true,
    this.isBotThinking = false,
    this.recentEvents = const [],
    this.fxRevision = 0,
    this.undoStack = const [],
    this.playerMovesCount = 0,
    this.capturesCount = 0,
    this.abilitiesUsedCount = 0,
    this.rewardResult,
  });

  final BossState state;
  final List<BossLegalAction> legalActions;
  final int? selectedSquare;
  final int? lastMoveFrom;
  final int? lastMoveTo;
  final BossTargetingMode targetingMode;
  final int? blastPreviewCenter;
  final bool showStalemateWarning;
  final bool isBotThinking;
  final List<BossVisualEvent> recentEvents;
  final int fxRevision;
  final List<BossUndoSnapshot> undoStack;
  final int playerMovesCount;
  final int capturesCount;
  final int abilitiesUsedCount;
  final BossRewardResult? rewardResult;

  bool get queenLeapArmed => targetingMode == BossTargetingMode.queenLeap;

  bool get canUndo =>
      state.difficulty == BossDifficulty.easy &&
      undoStack.isNotEmpty &&
      !isBotThinking &&
      state.outcome == BossOutcome.ongoing;

  bool get isGameOver => state.outcome != BossOutcome.ongoing;

  String? combatCallout(bool isArabic) {
    if (recentEvents.isEmpty) return null;
    for (final ev in recentEvents) {
      switch (ev.type) {
        case 'mothership_sacrifice':
          return isArabic
              ? 'إنقاذ السفينة الأم: 3 رخاخ تحرس الملك'
              : 'Mothership rescue: 3 guarding Rooks deployed';
        case 'hex_summon':
          return isArabic
              ? 'استدعاء حارس جديد إلى الميدان'
              : 'Allied guard summoned to the board';
        case 'gravity_pull':
          return isArabic
              ? 'تفعيل السحب وتجميد الهدف'
              : 'Gravity pull and frost activated';
        case 'warp_swap':
          return isArabic
              ? 'تم تبديل الموقع بنجاح'
              : 'Dimensional warp swap executed';
        case 'shield_break':
          return isArabic
              ? 'الدرع صدّ الهجوم وارتدّ المهاجم'
              : 'Shield absorbed hit and bounced attacker';
        case 'arcane_blast':
          return isArabic
              ? 'انفجار 3×3 أصاب المنطقة'
              : '3×3 Arcane Blast detonated';
        case 'frost_lock':
          return isArabic
              ? (ev.squares.length > 1
                  ? 'تجميد مزدوج (${ev.squares.length} قطع)'
                  : 'تم تجميد القطعة المستهدفة')
              : (ev.squares.length > 1
                  ? 'Twin Frost Lock (${ev.squares.length} targets)'
                  : 'Frost Lock applied');
        case 'arcane_shield':
          return isArabic ? 'درع الرون جاهز (1 HP)' : 'Rune Shield active (1 HP)';
        case 'tractor_beam':
          return isArabic
              ? 'شعاع المسخ: اختطاف خلال دورين'
              : 'Tractor Beam: abducting in 2 turns';
        case 'cow_abduct':
          return isArabic ? 'اكتمل الاختطاف من الرقعة' : 'Target abducted from the board';
        case 'alien_evolve':
          return isArabic ? 'ترقية إلى طليعة السرب' : 'Evolved into Swarm Vanguard';
        case 'lancer_promote':
          return isArabic ? 'ترقية إلى الفارس الملكي' : 'Promoted to Royal Lancer';
        case 'wall_crush':
          return isArabic ? 'سحق عند حافة الرقعة' : 'Edge crush by Juggernaut';
        case 'wall_upgrade':
          return isArabic ? 'تعزيز الحصن (+2 HP)' : 'Bastion reinforced (+2 HP)';
        case 'wall_collapse':
          return isArabic ? 'تحطّم الجدار الواقي' : 'Bastion barrier collapsed';
      }
    }
    return null;
  }

  BossBattleUiState copyWith({
    BossState? state,
    List<BossLegalAction>? legalActions,
    int? selectedSquare,
    bool clearSelection = false,
    int? lastMoveFrom,
    int? lastMoveTo,
    bool clearLastMove = false,
    BossTargetingMode? targetingMode,
    int? blastPreviewCenter,
    bool clearBlastPreview = false,
    bool? showStalemateWarning,
    bool? isBotThinking,
    List<BossVisualEvent>? recentEvents,
    int? fxRevision,
    List<BossUndoSnapshot>? undoStack,
    int? playerMovesCount,
    int? capturesCount,
    int? abilitiesUsedCount,
    BossRewardResult? rewardResult,
    bool clearReward = false,
  }) =>
      BossBattleUiState(
        state: state ?? this.state,
        legalActions: legalActions ?? this.legalActions,
        selectedSquare:
            clearSelection ? null : (selectedSquare ?? this.selectedSquare),
        lastMoveFrom:
            clearLastMove ? null : (lastMoveFrom ?? this.lastMoveFrom),
        lastMoveTo: clearLastMove ? null : (lastMoveTo ?? this.lastMoveTo),
        targetingMode: targetingMode ?? this.targetingMode,
        blastPreviewCenter: clearBlastPreview
            ? null
            : (blastPreviewCenter ?? this.blastPreviewCenter),
        showStalemateWarning: showStalemateWarning ?? this.showStalemateWarning,
        isBotThinking: isBotThinking ?? this.isBotThinking,
        recentEvents: recentEvents ?? this.recentEvents,
        fxRevision: fxRevision ?? this.fxRevision,
        undoStack: undoStack ?? this.undoStack,
        playerMovesCount: playerMovesCount ?? this.playerMovesCount,
        capturesCount: capturesCount ?? this.capturesCount,
        abilitiesUsedCount: abilitiesUsedCount ?? this.abilitiesUsedCount,
        rewardResult:
            clearReward ? null : (rewardResult ?? this.rewardResult),
      );
}

class BossBattleController extends Notifier<BossBattleUiState> {
  int _sessionNonce = 0;

  @override
  BossBattleUiState build() {
    final init = BossEngineClient.initStage(
      BossStageId.hexKing,
      BossDifficulty.easy,
    );
    return BossBattleUiState(
      state: init.state,
      legalActions: init.legalActions,
    );
  }

  void startBattle(BossStageId stage, BossDifficulty difficulty) {
    _sessionNonce++;
    final init = BossEngineClient.initStage(stage, difficulty);
    state = BossBattleUiState(
      state: init.state,
      legalActions: init.legalActions,
      showStalemateWarning: state.showStalemateWarning,
    );
    _playSound(ChessSoundType.gameStart);
  }

  void rematch() {
    startBattle(state.state.stage, state.state.difficulty);
  }

  void toggleStalemateWarning() {
    state = state.copyWith(showStalemateWarning: !state.showStalemateWarning);
  }

  void cancelTargeting() {
    state = state.copyWith(
      targetingMode: BossTargetingMode.none,
      clearBlastPreview: true,
      clearSelection: true,
    );
  }

  void toggleQueenLeap() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.hexKing ||
        state.state.queenLeapCd > 0) {
      return;
    }
    final nextArmed = state.targetingMode != BossTargetingMode.queenLeap;
    final jokerSq = state.state.findKind(BossSide.white, BossPieceKind.hexKing) ??
        state.state.findKing(BossSide.white);
    state = state.copyWith(
      targetingMode:
          nextArmed ? BossTargetingMode.queenLeap : BossTargetingMode.none,
      selectedSquare: nextArmed ? jokerSq : null,
      clearSelection: !nextArmed,
      clearBlastPreview: true,
    );
  }

  void toggleGravityPull() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.hexKing ||
        state.state.specialCd > 0) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.gravityPull);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextMode = state.targetingMode == BossTargetingMode.gravityPull
        ? BossTargetingMode.none
        : BossTargetingMode.gravityPull;
    state = state.copyWith(
      targetingMode: nextMode,
      clearSelection: true,
      clearBlastPreview: true,
    );
  }

  void toggleInstantMutate() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.alienPawn ||
        state.state.mutateCharges <= 0) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.instantMutate);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextMode = state.targetingMode == BossTargetingMode.instantMutate
        ? BossTargetingMode.none
        : BossTargetingMode.instantMutate;
    state = state.copyWith(
      targetingMode: nextMode,
      clearSelection: true,
      clearBlastPreview: true,
    );
  }

  void toggleWarpSwap() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.alienUfo ||
        state.state.specialCd > 0) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.warpSwap);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextMode = state.targetingMode == BossTargetingMode.warpSwap
        ? BossTargetingMode.none
        : BossTargetingMode.warpSwap;
    state = state.copyWith(
      targetingMode: nextMode,
      clearSelection: true,
      clearBlastPreview: true,
    );
  }

  void toggleFrostLock() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.arcaneBoss ||
        state.state.arcaneEnergy < 5) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.frostLock);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextMode = state.targetingMode == BossTargetingMode.frostLock
        ? BossTargetingMode.none
        : BossTargetingMode.frostLock;
    state = state.copyWith(
      targetingMode: nextMode,
      clearSelection: true,
      clearBlastPreview: true,
    );
  }

  void toggleArcaneBlast() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.arcaneBoss ||
        state.state.arcaneEnergy < 10) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.arcaneBlast);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextMode = state.targetingMode == BossTargetingMode.arcaneBlast
        ? BossTargetingMode.none
        : BossTargetingMode.arcaneBlast;
    state = state.copyWith(
      targetingMode: nextMode,
      clearSelection: true,
      clearBlastPreview: true,
    );
  }

  void confirmArcaneBlast() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.turn != BossSide.white) {
      return;
    }
    final center = state.blastPreviewCenter;
    if (center == null) return;
    final match = state.legalActions.where(
      (a) =>
          a.action.kind == BossActionKind.arcaneBlast && a.action.to == center,
    );
    if (match.isEmpty) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    _executePlayerAction(match.first);
  }

  void castArcaneShield() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.arcaneBoss) {
      return;
    }
    final match = state.legalActions
        .where((a) => a.action.kind == BossActionKind.arcaneShield);
    if (match.isEmpty) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    _executePlayerAction(match.first);
  }

  void _triggerWallPush(BossActionKind kind) {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.turn != BossSide.white ||
        state.state.stage != BossStageId.theWall) {
      return;
    }
    final match = state.legalActions.where((a) => a.action.kind == kind);
    if (match.isEmpty) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    _executePlayerAction(match.first);
  }

  void advanceWall() => _triggerWallPush(BossActionKind.wallAdvance);

  void retreatWall() => _triggerWallPush(BossActionKind.wallRetreat);

  void toggleSummonSpear() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.theWall ||
        state.state.wallHp <= 0) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.summonSpear);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextMode = state.targetingMode == BossTargetingMode.summonSpear
        ? BossTargetingMode.none
        : BossTargetingMode.summonSpear;
    state = state.copyWith(
      targetingMode: nextMode,
      clearSelection: true,
      clearBlastPreview: true,
    );
  }

  void onSquareTapped(int sq) {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.turn != BossSide.white) {
      return;
    }

    if (state.targetingMode == BossTargetingMode.gravityPull) {
      final pullMatch = state.legalActions.where(
        (a) =>
            a.action.kind == BossActionKind.gravityPull && a.action.to == sq,
      );
      if (pullMatch.isNotEmpty) {
        _executePlayerAction(pullMatch.first);
      } else {
        cancelTargeting();
      }
      return;
    }

    if (state.targetingMode == BossTargetingMode.instantMutate) {
      final mutMatch = state.legalActions.where(
        (a) =>
            a.action.kind == BossActionKind.instantMutate && a.action.to == sq,
      );
      if (mutMatch.isNotEmpty) {
        _executePlayerAction(mutMatch.first);
      } else {
        cancelTargeting();
      }
      return;
    }

    if (state.targetingMode == BossTargetingMode.warpSwap) {
      final swapMatch = state.legalActions.where(
        (a) => a.action.kind == BossActionKind.warpSwap && a.action.to == sq,
      );
      if (swapMatch.isNotEmpty) {
        _executePlayerAction(swapMatch.first);
      } else {
        cancelTargeting();
      }
      return;
    }

    if (state.targetingMode == BossTargetingMode.summonSpear) {
      final spearMatch = state.legalActions.where(
        (a) =>
            a.action.kind == BossActionKind.summonSpear && a.action.to == sq,
      );
      if (spearMatch.isNotEmpty) {
        _executePlayerAction(spearMatch.first);
      } else {
        cancelTargeting();
      }
      return;
    }

    if (state.targetingMode == BossTargetingMode.frostLock) {
      final frostMatch = state.legalActions.where(
        (a) => a.action.kind == BossActionKind.frostLock && a.action.to == sq,
      );
      if (frostMatch.isNotEmpty) {
        _executePlayerAction(frostMatch.first);
      } else {
        cancelTargeting();
      }
      return;
    }

    if (state.targetingMode == BossTargetingMode.arcaneBlast) {
      final blastMatch = state.legalActions.where(
        (a) =>
            a.action.kind == BossActionKind.arcaneBlast && a.action.to == sq,
      );
      if (blastMatch.isNotEmpty) {
        if (state.blastPreviewCenter == sq) {
          _executePlayerAction(blastMatch.first);
        } else {
          state = state.copyWith(blastPreviewCenter: sq);
        }
      } else {
        cancelTargeting();
      }
      return;
    }

    final sel = state.selectedSquare;
    if (sel != null) {
      final match = _findBestActionForMove(sel, sq);
      if (match != null) {
        _executePlayerAction(match);
        return;
      }
    }

    final slot = state.state.board[sq];
    if (slot != null && slot.side == BossSide.white) {
      final hasMoves = state.legalActions.any(
        (a) =>
            (a.action.kind == BossActionKind.move ||
                a.action.kind == BossActionKind.tractorBeam) &&
            a.action.from == sq,
      );
      if (hasMoves) {
        state = state.copyWith(
          selectedSquare: sq,
          targetingMode: (state.queenLeapArmed &&
                  slot.kind == BossPieceKind.hexKing)
              ? BossTargetingMode.queenLeap
              : BossTargetingMode.none,
          clearBlastPreview: true,
        );
        return;
      }
    }

    cancelTargeting();
  }

  void onDragMove(int fromSq, int toSq) {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.turn != BossSide.white) {
      return;
    }
    final match = _findBestActionForMove(fromSq, toSq);
    if (match != null) {
      _executePlayerAction(match);
    } else {
      _playSound(ChessSoundType.illegal);
    }
  }

  void triggerHiveMarch() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.turn != BossSide.white ||
        state.state.stage != BossStageId.alienPawn ||
        state.state.hiveMarchCd > 0) {
      return;
    }
    final hiveAction = state.legalActions
        .where((a) => a.action.kind == BossActionKind.hiveMarch);
    if (hiveAction.isEmpty) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    _executePlayerAction(hiveAction.first);
  }

  void undoLastTurn() {
    if (!state.canUndo) return;
    _sessionNonce++;
    final stack = List<BossUndoSnapshot>.from(state.undoStack);
    final snap = stack.removeLast();
    state = state.copyWith(
      state: snap.state,
      legalActions: snap.legalActions,
      undoStack: stack,
      playerMovesCount: snap.playerMovesCount,
      capturesCount: snap.capturesCount,
      abilitiesUsedCount: snap.abilitiesUsedCount,
      clearSelection: true,
      lastMoveFrom: snap.lastMoveFrom,
      lastMoveTo: snap.lastMoveTo,
      clearLastMove: snap.lastMoveFrom == null || snap.lastMoveTo == null,
      recentEvents: const [],
      targetingMode: BossTargetingMode.none,
      clearBlastPreview: true,
      isBotThinking: false,
      clearReward: true,
    );
  }

  BossLegalAction? _findBestActionForMove(int fromSq, int toSq) {
    final matches = state.legalActions
        .where((a) =>
            (a.action.kind == BossActionKind.move ||
                a.action.kind == BossActionKind.tractorBeam) &&
            a.action.from == fromSq &&
            a.action.to == toSq)
        .toList();
    if (matches.isEmpty) return null;
    if (state.queenLeapArmed) {
      final leap = matches.where((m) => m.action.isQueenLeap);
      if (leap.isNotEmpty) return leap.first;
      return null;
    }
    final normal = matches.where((m) => !m.action.isQueenLeap);
    return normal.isNotEmpty ? normal.first : null;
  }

  static int _countSidePieces(BossState s, BossSide side) =>
      s.board.where((slot) => slot != null && slot.side == side).length;

  void _executePlayerAction(BossLegalAction legal) {
    final snapshot = BossUndoSnapshot(
      state: state.state,
      legalActions: state.legalActions,
      playerMovesCount: state.playerMovesCount,
      capturesCount: state.capturesCount,
      abilitiesUsedCount: state.abilitiesUsedCount,
      lastMoveFrom: state.lastMoveFrom,
      lastMoveTo: state.lastMoveTo,
    );

    final res = BossEngineClient.applyAction(state.state, legal.action);
    if (res == null) {
      _playSound(ChessSoundType.illegal);
      return;
    }

    final blackLost = (_countSidePieces(state.state, BossSide.black) -
            _countSidePieces(res.state, BossSide.black))
        .clamp(0, 16);
    final captureGain = blackLost > 0 ? blackLost : (legal.isCapture ? 1 : 0);
    final usedAbility = legal.action.isQueenLeap ||
        legal.action.kind != BossActionKind.move;
    final nextStack = state.state.difficulty == BossDifficulty.easy
        ? [...state.undoStack, snapshot]
        : const <BossUndoSnapshot>[];

    final hasFromTo = legal.action.from >= 0 && legal.action.to >= 0;
    state = state.copyWith(
      state: res.state,
      legalActions: res.legalActions,
      clearSelection: true,
      targetingMode: BossTargetingMode.none,
      clearBlastPreview: true,
      lastMoveFrom: hasFromTo ? legal.action.from : null,
      lastMoveTo: hasFromTo ? legal.action.to : null,
      clearLastMove: !hasFromTo,
      recentEvents: res.events,
      fxRevision: state.fxRevision + 1,
      undoStack: nextStack,
      playerMovesCount: state.playerMovesCount + 1,
      capturesCount: state.capturesCount + captureGain,
      abilitiesUsedCount: state.abilitiesUsedCount + (usedAbility ? 1 : 0),
      isBotThinking: res.state.outcome == BossOutcome.ongoing,
    );

    if (res.state.outcome != BossOutcome.ongoing) {
      _finalizeMatchOutcome(res.state);
      return;
    }

    _playSoundsForEvents(res.events, isCapture: captureGain > 0);
    unawaited(_runBotReply(_sessionNonce, res.state));
  }

  Future<void> _runBotReply(int nonce, BossState current) async {
    final sw = Stopwatch()..start();
    var res = await BossEngineClient.pickBestMoveAsync(
      current,
      current.difficulty,
      budgetMs: 180,
    );
    if (!ref.mounted || nonce != _sessionNonce) return;

    if (res == null) {
      final fallbackLegal = BossEngineDart.legalActionsFast(current);
      if (fallbackLegal.isNotEmpty) {
        res = BossEngineClient.applyAction(current, fallbackLegal.first);
      }
    }
    if (res == null) {
      final terminal = BossEngineDart.applyAction(
        current,
        const BossAction(),
      );
      if (terminal != null) {
        res = terminal;
      } else {
        final fallbackTurn = current.copyWith(turn: BossSide.white);
        state = state.copyWith(
          state: fallbackTurn,
          legalActions: BossEngineClient.legalActions(fallbackTurn),
          isBotThinking: false,
        );
        return;
      }
    }

    final remaining = 180 - sw.elapsedMilliseconds;
    if (remaining > 0) {
      await Future<void>.delayed(Duration(milliseconds: remaining));
    }
    if (!ref.mounted || nonce != _sessionNonce) return;

    final act = res.chosenAction;
    final wasCap = act != null &&
        act.kind == BossActionKind.move &&
        act.to >= 0 &&
        current.board[act.to] != null;

    state = state.copyWith(
      state: res.state,
      legalActions: res.legalActions,
      lastMoveFrom: (act != null && act.from >= 0) ? act.from : null,
      lastMoveTo: (act != null && act.to >= 0) ? act.to : null,
      recentEvents: res.events,
      fxRevision: state.fxRevision + 1,
      isBotThinking: false,
    );

    if (res.state.outcome != BossOutcome.ongoing) {
      _finalizeMatchOutcome(res.state);
      return;
    }
    _playSoundsForEvents(res.events, isCapture: wasCap);
  }

  void _finalizeMatchOutcome(BossState finalState) {
    final won = finalState.outcome == BossOutcome.whiteWin;
    if (won) {
      _playSound(ChessSoundType.gameWin);
    } else if (finalState.outcome == BossOutcome.blackWin) {
      _playSound(ChessSoundType.gameLoss);
    } else {
      _playSound(ChessSoundType.gameDraw);
    }

    final reward = ref.read(userStatsProvider.notifier).recordBossBattleResult(
          stageId: finalState.stage.wire,
          difficulty: finalState.difficulty.wire,
          won: won,
          turns: state.playerMovesCount,
        );
    state = state.copyWith(rewardResult: reward);
  }

  void _playSoundsForEvents(
    List<BossVisualEvent> events, {
    required bool isCapture,
  }) {
    final types = events.map((e) => e.type).toSet();
    if (types.contains('mothership_sacrifice') ||
        types.contains('alien_evolve') ||
        types.contains('lancer_promote') ||
        types.contains('wall_upgrade')) {
      _playSound(ChessSoundType.bossEvolve);
    } else if (types.contains('wall_hit') || types.contains('wall_collapse')) {
      _playSound(ChessSoundType.bossWallHit);
    } else if (types.contains('wall_push') || types.contains('wall_crush')) {
      _playSound(ChessSoundType.bossWallPush);
    } else if (types.contains('arcane_blast')) {
      _playSound(ChessSoundType.bossBlast);
    } else if (types.contains('frost_lock')) {
      _playSound(ChessSoundType.bossFrost);
    } else if (types.contains('arcane_shield') ||
        types.contains('shield_break')) {
      _playSound(ChessSoundType.bossShield);
    } else if (types.contains('tractor_beam') ||
        types.contains('cow_abduct') ||
        types.contains('warp_swap')) {
      _playSound(ChessSoundType.bossBeam);
    } else if (types.contains('hex_summon') || types.contains('spear_summon')) {
      _playSound(ChessSoundType.bossSummon);
    } else if (types.contains('queen_leap') || types.contains('gravity_pull')) {
      _playSound(ChessSoundType.bossLeap);
    } else if (types.contains('alien_clone') ||
        types.contains('alien_double_spawn') ||
        types.contains('hive_march')) {
      _playSound(ChessSoundType.bossClone);
    } else if (types.contains('check')) {
      _playSound(ChessSoundType.check);
    } else if (isCapture) {
      _playSound(ChessSoundType.capture);
    } else {
      _playSound(ChessSoundType.move);
    }
  }

  void _playSound(ChessSoundType type) {
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          type,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
  }
}

final bossBattleProvider =
    NotifierProvider<BossBattleController, BossBattleUiState>(
  BossBattleController.new,
);
