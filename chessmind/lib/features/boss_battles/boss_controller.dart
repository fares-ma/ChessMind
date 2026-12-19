import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/storage/app_storage.dart';
import 'characters/boss_character.dart';
import 'engine/boss_engine_client.dart';
import 'engine/boss_engine_dart.dart';
import 'engine/boss_models.dart';
import 'review/boss_review.dart';
import 'talk/boss_facts.dart';
import 'talk/boss_lines.dart';

/// Global "Free Play" switch on the Boss map: unlocks every stage for
/// practice. Battles started while it is on award no XP, stars or unlocks.
const kBossFreePlayKey = 'boss_free_play_unlocked';

/// Consecutive rewarded losses on one stage and difficulty. Two or more turn
/// on adaptive easing: the boss does not power up in later phases.
String bossAdaptiveLossesKey(BossStageId stage, BossDifficulty diff) =>
    'boss_adapt_losses_${stage.wire}_${diff.wire}';

/// Focus meter: earned by captures, checks and the stage tactic; spent on
/// the two player abilities.
const kBossFocusMax = 4;
const kBossInsightCost = 2;
const kBossRewindCost = 3;

enum BossTargetingMode {
  none,
  queenLeap,
  frostLock,
  arcaneBlast,
  summonSpear,
  gravityPull,
  instantMutate,
  warpSwap,
  tractorBeam,
  wallMove,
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
    this.isFreePlay = false,
    this.isPractice = false,
    this.history = const [],
    this.focus = 0,
    this.tacticUses = 0,
    this.maxPhase = 1,
    this.adaptiveEased = false,
    this.introIndex = -1,
    this.lines = const [],
    this.lineSeq = 0,
    this.hint,
    this.review,
    this.threatened = const {},
    this.feedbackMessage,
    this.feedbackRevision = 0,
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

  /// Started with the Free Play switch on: practice only, no rewards.
  final bool isFreePlay;

  /// Restarted from a mistake ("retry from your mistake"): no rewards.
  final bool isPractice;

  /// Every player turn of this battle, oldest first (all difficulties).
  final List<BossMoveRecord> history;

  /// Focus meter, 0..[kBossFocusMax].
  final int focus;

  /// How often the player played this stage's tactic.
  final int tacticUses;

  /// Highest boss phase already announced (1..3).
  final int maxPhase;

  /// Adaptive difficulty: after repeated losses the boss does not power up.
  final bool adaptiveEased;

  /// Index into [introLines] while the pre-battle dialogue runs, else -1.
  final int introIndex;

  /// Latest batch of boss lines and its sequence number (the HUD queues
  /// them so each stays readable).
  final List<BossLine> lines;
  final int lineSeq;

  /// Engine suggestion shown by the Insight ability until the next move.
  final BossAction? hint;

  /// After-battle review (best / worst move, tactic use).
  final BossBattleReview? review;

  /// White pieces Black could take on its next move, as of White's turn.
  final Set<int> threatened;

  /// Transient coaching/lock feedback shown in the live contextual banner.
  final String? feedbackMessage;
  final int feedbackRevision;

  BossCharacter get character => BossCharacters.forStage(state.stage);

  /// No XP, stars, streak or unlocks for this battle.
  bool get noRewards => isFreePlay || isPractice;

  int get phase => BossFacts.phaseOf(state);

  /// The tier the bot searches at right now.
  BossDifficulty get botTier =>
      BossFacts.botTierFor(state.difficulty, phase, eased: adaptiveEased);

  List<BossLine> get introLines => isPractice
      ? const [
          BossLine(
            kind: BossLineKind.retryIntro,
            expression: BossExpression.neutral,
          ),
        ]
      : [
          const BossLine(
            kind: BossLineKind.greeting,
            expression: BossExpression.neutral,
          ),
          const BossLine(
            kind: BossLineKind.tacticIntro,
            expression: BossExpression.neutral,
          ),
          if (adaptiveEased)
            const BossLine(
              kind: BossLineKind.easedIntro,
              expression: BossExpression.neutral,
            ),
        ];

  bool get introActive => introIndex >= 0 && introIndex < introLines.length;

  bool get _playerToMove =>
      !isBotThinking && !isGameOver && state.turn == BossSide.white;

  bool get canInsight =>
      _playerToMove && focus >= kBossInsightCost && hint == null;

  /// Rewind is the paid take-back on Medium and Hard (Easy has free Undo).
  bool get canRewind =>
      _playerToMove &&
      state.difficulty != BossDifficulty.easy &&
      focus >= kBossRewindCost &&
      history.isNotEmpty;

  bool get queenLeapArmed => targetingMode == BossTargetingMode.queenLeap;

  bool get canUndo =>
      state.difficulty == BossDifficulty.easy &&
      undoStack.isNotEmpty &&
      !isBotThinking &&
      state.outcome == BossOutcome.ongoing;

  bool get isGameOver => state.outcome != BossOutcome.ongoing;

  String? combatCallout(bool isArabic) {
    for (final ev in recentEvents) {
      final text = bossEventCaption(ev.type, ev.squares.length, isArabic);
      if (text != null) return text;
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
    bool? isFreePlay,
    bool? isPractice,
    List<BossMoveRecord>? history,
    int? focus,
    int? tacticUses,
    int? maxPhase,
    bool? adaptiveEased,
    int? introIndex,
    List<BossLine>? lines,
    int? lineSeq,
    BossAction? hint,
    bool clearHint = false,
    BossBattleReview? review,
    bool clearReview = false,
    Set<int>? threatened,
    String? feedbackMessage,
    bool clearFeedback = false,
    int? feedbackRevision,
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
        isFreePlay: isFreePlay ?? this.isFreePlay,
        isPractice: isPractice ?? this.isPractice,
        history: history ?? this.history,
        focus: focus ?? this.focus,
        tacticUses: tacticUses ?? this.tacticUses,
        maxPhase: maxPhase ?? this.maxPhase,
        adaptiveEased: adaptiveEased ?? this.adaptiveEased,
        introIndex: introIndex ?? this.introIndex,
        lines: lines ?? this.lines,
        lineSeq: lineSeq ?? this.lineSeq,
        hint: clearHint ? null : (hint ?? this.hint),
        review: clearReview ? null : (review ?? this.review),
        threatened: threatened ?? this.threatened,
        feedbackMessage: clearFeedback
            ? null
            : (feedbackMessage ?? this.feedbackMessage),
        feedbackRevision: feedbackRevision ?? this.feedbackRevision,
      );
}

class BossBattleController extends Notifier<BossBattleUiState> {
  int _sessionNonce = 0;
  int? _judgingNonce;

  static final _seedRng = math.Random();

  /// Upper bound for one bot reply (search budget + isolate / FFI overhead).
  static const botReplyTimeout = Duration(seconds: 4);

  /// Pending bot-reply timeout. Kept as a field so it can be cancelled as
  /// soon as the search finishes and when the controller is disposed (a
  /// dangling `Future.timeout` timer outlived the battle screen).
  Timer? _botTimeoutTimer;
  Timer? _feedbackTimer;
  bool _disposed = false;

  Future<T?> _withBotTimeout<T>(Future<T?> search) {
    final done = Completer<T?>();
    _botTimeoutTimer?.cancel();
    _botTimeoutTimer = Timer(botReplyTimeout, () {
      if (!done.isCompleted) {
        done.completeError(TimeoutException('boss bot reply', botReplyTimeout));
      }
    });
    search.then(
      (value) {
        _botTimeoutTimer?.cancel();
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object e, StackTrace st) {
        _botTimeoutTimer?.cancel();
        if (!done.isCompleted) done.completeError(e, st);
      },
    );
    return done.future;
  }

  /// Test seam: replaces the engine search for the bot reply.
  @visibleForTesting
  static Future<BossStepResult?> Function(BossState state)?
      debugBotSearchOverride;

  @override
  BossBattleUiState build() {
    ref.onDispose(() {
      _disposed = true;
      _botTimeoutTimer?.cancel();
      _feedbackTimer?.cancel();
    });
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
    _feedbackTimer?.cancel();
    final init = BossEngineClient.initStage(stage, difficulty);
    final prefs = ref.read(sharedPreferencesProvider);
    final freePlay = prefs.getBool(kBossFreePlayKey) ?? false;
    final losses = prefs.getInt(bossAdaptiveLossesKey(stage, difficulty)) ?? 0;
    state = BossBattleUiState(
      // Fresh seed per match: the bot's tie-breaks and Easy noise vary
      // between games but stay reproducible for a given seed.
      state: init.state.copyWith(seed: _seedRng.nextInt(0x7FFFFFFF) + 1),
      legalActions: init.legalActions,
      showStalemateWarning: state.showStalemateWarning,
      isFreePlay: freePlay,
      adaptiveEased: !freePlay && losses >= 2,
      introIndex: 0,
      lineSeq: state.lineSeq + 1,
      threatened: BossFacts.threatenedWhite(init.state),
    );
    _playSound(ChessSoundType.gameStart);
  }

  /// Shows the next pre-battle line; past the last one the dialogue ends.
  void advanceIntro() {
    if (!state.introActive) return;
    final next = state.introIndex + 1;
    state = state.copyWith(
      introIndex: next >= state.introLines.length ? -1 : next,
    );
  }

  void skipIntro() {
    if (!state.introActive) return;
    state = state.copyWith(introIndex: -1);
  }

  /// Insight: shows the engine's best move for White (fixed-depth search,
  /// the same one that judges moves after the battle).
  void useInsight() {
    if (!state.canInsight) return;
    final best = BossEngineDart.analyzeBest(state.state);
    if (best == null) return;
    final act = best.$1;
    state = state.copyWith(
      focus: state.focus - kBossInsightCost,
      hint: act,
      introIndex: -1,
      lines: const [
        BossLine(kind: BossLineKind.insight, expression: BossExpression.shocked),
      ],
      lineSeq: state.lineSeq + 1,
      recentEvents: [
        BossVisualEvent(
          type: 'ui_insight',
          squares: [if (act.from >= 0) act.from, if (act.to >= 0) act.to],
        ),
      ],
      fxRevision: state.fxRevision + 1,
    );
    _playSound(ChessSoundType.hint);
  }

  /// Rewind: takes back the player's last move and the boss's reply.
  void useRewind() {
    if (!state.canRewind) return;
    _sessionNonce++;
    final rec = state.history.last;
    final hist = state.history.sublist(0, state.history.length - 1);
    final act = rec.action;
    state = state.copyWith(
      state: rec.before,
      legalActions: rec.legalBefore,
      history: hist,
      playerMovesCount: rec.playerMovesCount,
      capturesCount: rec.capturesCount,
      abilitiesUsedCount: rec.abilitiesUsedCount,
      focus: math.min(rec.focus, state.focus - kBossRewindCost),
      tacticUses: rec.tacticUses,
      lastMoveFrom: rec.lastMoveFrom,
      lastMoveTo: rec.lastMoveTo,
      clearLastMove: rec.lastMoveFrom == null || rec.lastMoveTo == null,
      clearSelection: true,
      targetingMode: BossTargetingMode.none,
      clearBlastPreview: true,
      clearHint: true,
      recentEvents: [
        BossVisualEvent(
          type: 'ui_rewind',
          squares: [
            if (act.to >= 0) act.to,
            if (act.from >= 0) act.from,
          ],
        ),
      ],
      fxRevision: state.fxRevision + 1,
      lines: const [
        BossLine(kind: BossLineKind.rewind, expression: BossExpression.angry),
      ],
      lineSeq: state.lineSeq + 1,
      threatened: BossFacts.threatenedWhite(rec.before),
    );
    _playSound(ChessSoundType.premove);
  }

  /// Restarts from the position before the worst move of the finished
  /// battle. A practice run: no rewards and no adaptive bookkeeping.
  void retryFromMistake() {
    final worst = state.review?.worst;
    if (worst == null || !state.isGameOver) return;
    _sessionNonce++;
    state = BossBattleUiState(
      state: worst.before.copyWith(seed: _seedRng.nextInt(0x7FFFFFFF) + 1),
      legalActions: worst.legalBefore,
      showStalemateWarning: state.showStalemateWarning,
      isFreePlay: state.isFreePlay,
      isPractice: true,
      adaptiveEased: state.adaptiveEased,
      history: [
        for (final r in state.history)
          if (r.ply < worst.ply) r,
      ],
      playerMovesCount: worst.playerMovesCount,
      capturesCount: worst.capturesCount,
      abilitiesUsedCount: worst.abilitiesUsedCount,
      focus: worst.focus,
      tacticUses: worst.tacticUses,
      maxPhase: BossFacts.phaseOf(worst.before),
      lastMoveFrom: worst.lastMoveFrom,
      lastMoveTo: worst.lastMoveTo,
      introIndex: 0,
      lineSeq: state.lineSeq + 1,
      fxRevision: state.fxRevision + 1,
      threatened: BossFacts.threatenedWhite(worst.before),
    );
    _playSound(ChessSoundType.gameStart);
  }

  void rematch() {
    startBattle(state.state.stage, state.state.difficulty);
  }

  void toggleStalemateWarning() {
    state = state.copyWith(showStalemateWarning: !state.showStalemateWarning);
  }

  void showFeedback(String message) {
    _feedbackTimer?.cancel();
    state = state.copyWith(
      feedbackMessage: message,
      feedbackRevision: state.feedbackRevision + 1,
    );
    _feedbackTimer = Timer(const Duration(seconds: 3), () {
      if (_disposed) return;
      state = state.copyWith(clearFeedback: true);
    });
  }

  void clearFeedback() {
    _feedbackTimer?.cancel();
    if (state.feedbackMessage != null) {
      state = state.copyWith(clearFeedback: true);
    }
  }

  ({int enemiesHit, int energyRefund}) previewBlastImpact(int centerSq) {
    final cf = centerSq % 8;
    final cr = centerSq ~/ 8;
    var enemiesHit = 0;
    var rawGain = 0;
    for (var dr = -1; dr <= 1; dr++) {
      for (var df = -1; df <= 1; df++) {
        final nf = cf + df;
        final nr = cr + dr;
        if (nf < 0 || nf >= 8 || nr < 0 || nr >= 8) continue;
        final t = state.state.board[nr * 8 + nf];
        if (t != null &&
            t.side == BossSide.black &&
            t.kind != BossPieceKind.king) {
          enemiesHit++;
          rawGain += t.kind.arcaneEnergyValue;
        }
      }
    }
    final baseAfterCost = math.max(0, state.state.arcaneEnergy - 10);
    final cappedAfter = math.min(20, baseAfterCost + rawGain);
    return (
      enemiesHit: enemiesHit,
      energyRefund: cappedAfter - baseAfterCost,
    );
  }

  void toggleTractorBeam() {
    if (state.isBotThinking ||
        state.isGameOver ||
        state.state.stage != BossStageId.alienUfo) {
      return;
    }
    final hasTargets = state.legalActions
        .any((a) => a.action.kind == BossActionKind.tractorBeam);
    if (!hasTargets) {
      _playSound(ChessSoundType.illegal);
      return;
    }
    final nextArmed = state.targetingMode != BossTargetingMode.tractorBeam;
    final ufoSq = state.state.findKind(BossSide.white, BossPieceKind.alienUfo);
    state = state.copyWith(
      targetingMode:
          nextArmed ? BossTargetingMode.tractorBeam : BossTargetingMode.none,
      selectedSquare: nextArmed ? ufoSq : null,
      clearSelection: !nextArmed,
      clearBlastPreview: true,
      clearFeedback: true,
    );
  }

  void cancelTargeting() {
    _feedbackTimer?.cancel();
    state = state.copyWith(
      targetingMode: BossTargetingMode.none,
      clearBlastPreview: true,
      clearSelection: true,
      clearFeedback: true,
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

    if (state.targetingMode == BossTargetingMode.tractorBeam) {
      final beamMatch = state.legalActions.where(
        (a) =>
            a.action.kind == BossActionKind.tractorBeam && a.action.to == sq,
      );
      if (beamMatch.isNotEmpty) {
        _executePlayerAction(beamMatch.first);
      } else {
        cancelTargeting();
      }
      return;
    }

    if (state.targetingMode == BossTargetingMode.wallMove) {
      final targetRank = sq ~/ 8;
      if (targetRank == state.state.wallRank + 1 &&
          state.legalActions
              .any((a) => a.action.kind == BossActionKind.wallAdvance)) {
        advanceWall();
        return;
      }
      if (targetRank == state.state.wallRank - 1 &&
          state.legalActions
              .any((a) => a.action.kind == BossActionKind.wallRetreat)) {
        retreatWall();
        return;
      }
      if (targetRank == state.state.wallRank) {
        cancelTargeting();
        return;
      }
      state = state.copyWith(
        targetingMode: BossTargetingMode.none,
        clearFeedback: true,
      );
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
          state = state.copyWith(
            blastPreviewCenter: sq,
            clearFeedback: true,
          );
        }
      } else {
        final abSq = state.state.findKind(BossSide.white, BossPieceKind.arcaneBoss);
        if (sq == abSq) {
          cancelTargeting();
        } else {
          _playSound(ChessSoundType.illegal);
          final isAr = ref.read(settingsProvider).isArabic;
          showFeedback(
            isAr
                ? 'اختر مربعاً مظللاً في المدى للمعاينة (أو اضغط إلغاء)'
                : 'Tap a highlighted square in range to preview 3×3 (or Cancel)',
          );
        }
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
    if (state.state.stage == BossStageId.theWall &&
        state.state.wallHp > 0 &&
        slot?.kind == BossPieceKind.wallSegment) {
      final canMoveWall = state.legalActions.any(
        (a) =>
            a.action.kind == BossActionKind.wallAdvance ||
            a.action.kind == BossActionKind.wallRetreat,
      );
      if (canMoveWall) {
        state = state.copyWith(
          targetingMode: BossTargetingMode.wallMove,
          clearSelection: true,
          clearBlastPreview: true,
          clearFeedback: true,
        );
      } else {
        _playSound(ChessSoundType.illegal);
        final isAr = ref.read(settingsProvider).isArabic;
        showFeedback(
          isAr
              ? 'الجدار محجوز — حرّك الحرس أو ادفع من الأزرار'
              : 'Bastion path is blocked — clear space or check rules',
        );
      }
      return;
    }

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
          clearFeedback: true,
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
    if (state.state.stage == BossStageId.theWall &&
        state.state.wallHp > 0 &&
        fromSq ~/ 8 == state.state.wallRank) {
      final toRank = toSq ~/ 8;
      if (toRank == state.state.wallRank + 1) {
        advanceWall();
        return;
      }
      if (toRank == state.state.wallRank - 1) {
        retreatWall();
        return;
      }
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
    final hist = List<BossMoveRecord>.from(state.history);
    final rec = hist.isNotEmpty ? hist.removeLast() : null;
    state = state.copyWith(
      history: hist,
      focus: rec?.focus,
      tacticUses: rec?.tacticUses,
      clearHint: true,
      threatened: BossFacts.threatenedWhite(snap.state),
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

    final before = state.state;
    final res = BossEngineClient.applyAction(before, legal.action);
    if (res == null) {
      _playSound(ChessSoundType.illegal);
      return;
    }

    final blackLost = (_countSidePieces(before, BossSide.black) -
            _countSidePieces(res.state, BossSide.black))
        .clamp(0, 16);
    final captureGain = blackLost > 0 ? blackLost : (legal.isCapture ? 1 : 0);
    final usedAbility = legal.action.isQueenLeap ||
        legal.action.kind != BossActionKind.move;
    final nextStack = before.difficulty == BossDifficulty.easy
        ? [...state.undoStack, snapshot]
        : const <BossUndoSnapshot>[];

    final act = legal.action;
    final victim = (act.kind == BossActionKind.move && act.to >= 0)
        ? before.board[act.to]
        : null;
    final capturedKind =
        victim != null && victim.side == BossSide.black ? victim.kind : null;

    final record = BossMoveRecord(
      ply: state.history.length + 1,
      before: before,
      legalBefore: state.legalActions,
      action: act,
      playerMovesCount: state.playerMovesCount,
      capturesCount: state.capturesCount,
      abilitiesUsedCount: state.abilitiesUsedCount,
      focus: state.focus,
      tacticUses: state.tacticUses,
      lastMoveFrom: state.lastMoveFrom,
      lastMoveTo: state.lastMoveTo,
      capturedKind: capturedKind,
    );

    final talk = _reactToPlayerMove(
      before: before,
      action: act,
      after: res.state,
      events: res.events,
      capturedKind: capturedKind,
      captureGain: captureGain,
    );

    final hasFromTo = act.from >= 0 && act.to >= 0;
    state = state.copyWith(
      state: res.state,
      legalActions: res.legalActions,
      clearSelection: true,
      targetingMode: BossTargetingMode.none,
      clearBlastPreview: true,
      lastMoveFrom: hasFromTo ? act.from : null,
      lastMoveTo: hasFromTo ? act.to : null,
      clearLastMove: !hasFromTo,
      clearFeedback: true,
      recentEvents: [
        ...res.events,
        if (talk.tacticSquares != null)
          BossVisualEvent(type: 'ui_tactic', squares: talk.tacticSquares!),
      ],
      fxRevision: state.fxRevision + 1,
      undoStack: nextStack,
      playerMovesCount: state.playerMovesCount + 1,
      capturesCount: state.capturesCount + captureGain,
      abilitiesUsedCount: state.abilitiesUsedCount + (usedAbility ? 1 : 0),
      isBotThinking: res.state.outcome == BossOutcome.ongoing,
      history: [...state.history, record],
      focus: math.min(kBossFocusMax, state.focus + talk.focusGain),
      tacticUses: state.tacticUses + (talk.tacticSquares != null ? 1 : 0),
      maxPhase: math.max(state.maxPhase, BossFacts.phaseOf(res.state)),
      introIndex: -1,
      clearHint: true,
      lines: talk.lines.isEmpty ? null : talk.lines,
      lineSeq: talk.lines.isEmpty ? null : state.lineSeq + 1,
    );

    if (res.state.outcome != BossOutcome.ongoing) {
      _finalizeMatchOutcome(res.state);
      return;
    }

    _playSoundsForEvents(res.events, isCapture: captureGain > 0);
    unawaited(_runBotReply(_sessionNonce, res.state));
  }

  /// Boss lines after the player's move, the focus it earns and the
  /// squares of the stage tactic it played (if any). Facts only.
  ({List<BossLine> lines, int focusGain, List<int>? tacticSquares})
      _reactToPlayerMove({
    required BossState before,
    required BossAction action,
    required BossState after,
    required List<BossVisualEvent> events,
    required BossPieceKind? capturedKind,
    required int captureGain,
  }) {
    final character = BossCharacters.forStage(before.stage);
    final tacticSquares =
        BossFacts.detectTactic(character.tactic, before, action, after);
    final gaveCheck = after.outcome == BossOutcome.ongoing &&
        BossEngineDart.isInCheck(after, BossSide.black);
    final lines = <BossLine>[];

    if (tacticSquares != null) {
      final named = switch (character.tactic) {
        BossTactic.fork => tacticSquares.skip(1).take(2),
        BossTactic.pin || BossTactic.skewer => tacticSquares.skip(1).take(2),
        _ => const <int>[],
      };
      lines.add(BossLine(
        kind: BossLineKind.tactic,
        expression: BossExpression.shocked,
        tactic: character.tactic,
        pieces: [
          for (final sq in named)
            if (after.board[sq] != null) after.board[sq]!.kind,
        ],
      ));
    }

    final newPhase = BossFacts.phaseOf(after);
    if (after.outcome == BossOutcome.ongoing && newPhase > state.maxPhase) {
      final base = before.difficulty;
      final stronger = BossFacts.botTierFor(base, newPhase,
              eased: state.adaptiveEased) !=
          BossFacts.botTierFor(base, state.maxPhase,
              eased: state.adaptiveEased);
      lines.add(BossLine(
        kind: BossLineKind.phase,
        expression: BossExpression.angry,
        phase: newPhase,
        stronger: stronger,
      ));
    }

    if (lines.isEmpty && after.outcome == BossOutcome.ongoing) {
      String? abilityType;
      var abilityCount = 1;
      for (final ev in events) {
        if (bossEventCaption(ev.type, ev.squares.length, false) != null) {
          abilityType = ev.type;
          abilityCount = ev.squares.length;
          break;
        }
      }
      if (gaveCheck) {
        lines.add(const BossLine(
          kind: BossLineKind.playerCheck,
          expression: BossExpression.shocked,
        ));
      } else if (capturedKind != null) {
        lines.add(BossLine(
          kind: BossLineKind.playerCapture,
          expression: BossExpression.angry,
          pieces: [capturedKind],
        ));
      } else if (abilityType != null) {
        lines.add(BossLine(
          kind: BossLineKind.ability,
          expression: BossExpression.shocked,
          eventType: abilityType,
          eventCount: abilityCount,
        ));
      }
    }

    final focusGain = (captureGain > 0 ? 1 : 0) +
        (gaveCheck ? 1 : 0) +
        (tacticSquares != null ? 2 : 0);
    return (lines: lines, focusGain: focusGain, tacticSquares: tacticSquares);
  }

  /// Boss lines after its own move: what it took, a check, or a new threat.
  List<BossLine> _reactToBotMove(
    BossState before,
    BossAction? act,
    BossState after,
    List<BossVisualEvent> events,
  ) {
    if (after.outcome != BossOutcome.ongoing) return const [];
    final types = events.map((e) => e.type).toSet();
    final victim = (act != null && act.kind == BossActionKind.move && act.to >= 0)
        ? before.board[act.to]
        : null;
    final after2 = act != null && act.to >= 0 ? after.board[act.to] : null;
    if (victim != null &&
        victim.side == BossSide.white &&
        victim.kind != BossPieceKind.wallSegment &&
        after2 != null &&
        after2.side == BossSide.black &&
        !types.contains('mothership_sacrifice')) {
      return [
        BossLine(
          kind: BossLineKind.botCapture,
          expression: BossExpression.happy,
          pieces: [victim.kind],
        ),
      ];
    }
    if (BossEngineDart.isInCheck(after, BossSide.white)) {
      return const [
        BossLine(kind: BossLineKind.botCheck, expression: BossExpression.happy),
      ];
    }
    if (types.contains('shield_break')) {
      return const [
        BossLine(kind: BossLineKind.shieldHit, expression: BossExpression.happy),
      ];
    }
    if (types.contains('wall_hit')) {
      return const [
        BossLine(kind: BossLineKind.wallHit, expression: BossExpression.happy),
      ];
    }
    for (final ev in events) {
      if (bossEventCaption(ev.type, ev.squares.length, false) != null) {
        return [
          BossLine(
            kind: BossLineKind.ability,
            expression: switch (ev.type) {
              'cow_abduct' => BossExpression.angry,
              'wall_collapse' => BossExpression.happy,
              _ => BossExpression.shocked,
            },
            eventType: ev.type,
            eventCount: ev.squares.length,
          ),
        ];
      }
    }
    final fresh = BossFacts.threatenedWhite(after)
        .difference(state.threatened)
        .toList()
      ..sort((a, b) => after.board[b]!.kind.valueCp
          .compareTo(after.board[a]!.kind.valueCp));
    if (fresh.isNotEmpty) {
      return [
        BossLine(
          kind: BossLineKind.threat,
          expression: BossExpression.happy,
          pieces: [after.board[fresh.first]!.kind],
        ),
      ];
    }
    return const [];
  }

  /// Judges the newest unjudged player move with the fixed-depth engine.
  /// Kept for synchronous flush before computing [BossBattleReview].
  void _judgePendingMoves() {
    if (!state.history.any((r) => !r.judged)) return;
    state = state.copyWith(
      history: [for (final r in state.history) r.judged ? r : r.judge()],
    );
  }

  /// Off-frame async judging scheduled after the player's move renders so UI
  /// gestures stay at 60fps. Any remaining unjudged moves are flushed
  /// synchronously in [_finalizeMatchOutcome].
  Future<void> _judgePendingMovesAsync(int nonce) async {
    if (_judgingNonce == nonce) return;
    if (!state.history.any((r) => !r.judged)) return;
    _judgingNonce = nonce;
    try {
      await Future<void>.delayed(Duration.zero);
      if (!ref.mounted || nonce != _sessionNonce) return;
      final snapshot = state.history;
      if (!snapshot.any((r) => !r.judged)) return;
      final judgedByPly = <int, BossMoveRecord>{};
      for (final r in snapshot) {
        if (r.judged) continue;
        judgedByPly[r.ply] = r.judge();
        await Future<void>.delayed(Duration.zero);
        if (!ref.mounted || nonce != _sessionNonce) return;
      }
      if (judgedByPly.isEmpty) return;
      final live = state.history;
      state = state.copyWith(
        history: [
          for (final r in live) r.judged ? r : (judgedByPly[r.ply] ?? r),
        ],
      );
    } finally {
      if (_judgingNonce == nonce) _judgingNonce = null;
    }
  }

  Future<void> _runBotReply(int nonce, BossState current) async {
    try {
      await _runBotReplyGuarded(nonce, current);
    } catch (_) {
      // Never leave the board locked on "Bot thinking...".
      if (ref.mounted && nonce == _sessionNonce && state.isBotThinking) {
        _endWithEngineError(current);
      }
    }
  }

  Future<void> _runBotReplyGuarded(int nonce, BossState current) async {
    final sw = Stopwatch()..start();
    BossStepResult? res;
    try {
      final override = debugBotSearchOverride;
      // Boss phases: the bot searches one tier stronger per phase (see
      // BossFacts.botTierFor), unless adaptive easing is on.
      final botBudgetMs = switch (state.botTier) {
        BossDifficulty.easy => 140,
        BossDifficulty.medium => 240,
        BossDifficulty.hard => 380,
      };
      final search = override != null
          ? override(current)
          : BossEngineClient.pickBestMoveAsync(
              current,
              state.botTier,
              budgetMs: botBudgetMs,
            );
      // Judge the player's move off-frame while native search runs in its isolate.
      unawaited(_judgePendingMovesAsync(nonce));
      res = await _withBotTimeout<BossStepResult>(search);
    } catch (_) {
      res = null; // FFI / isolate / JSON failure or timeout.
    }
    if (!ref.mounted || nonce != _sessionNonce) return;

    // A usable reply hands the move back to White or ends the game.
    if (res != null &&
        res.state.outcome == BossOutcome.ongoing &&
        res.state.turn != BossSide.white) {
      res = null;
    }
    res ??= _firstLegalBotReply(current);
    if (res == null) {
      _endWithEngineError(current);
      return;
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
    // Black's own move can only lose Black pieces through Cow abduction;
    // count those as kills in the summary.
    final abducted = (_countSidePieces(current, BossSide.black) -
            _countSidePieces(res.state, BossSide.black))
        .clamp(0, 16);

    final botLines = _reactToBotMove(current, act, res.state, res.events);
    state = state.copyWith(
      state: res.state,
      legalActions: res.legalActions,
      lastMoveFrom: (act != null && act.from >= 0) ? act.from : null,
      lastMoveTo: (act != null && act.to >= 0) ? act.to : null,
      clearLastMove: act == null || act.from < 0 || act.to < 0,
      recentEvents: res.events,
      fxRevision: state.fxRevision + 1,
      capturesCount: state.capturesCount + abducted,
      isBotThinking: false,
      lines: botLines.isEmpty ? null : botLines,
      lineSeq: botLines.isEmpty ? null : state.lineSeq + 1,
      threatened: BossFacts.threatenedWhite(res.state),
    );

    if (res.state.outcome != BossOutcome.ongoing) {
      _finalizeMatchOutcome(res.state);
      return;
    }
    _playSoundsForEvents(res.events, isCapture: wasCap);
  }

  /// Fallback when the engine search fails: picks the highest-scoring legal
  /// 1-ply reply using the pure-Dart rules engine instead of a blind first move.
  static BossStepResult? _firstLegalBotReply(BossState current) {
    try {
      final legal = BossEngineDart.legalActionsFast(current);
      if (legal.isEmpty) return null;
      return BossEngineDart.pickBestMove(
            current,
            BossDifficulty.easy,
            budgetMs: 45,
          ) ??
          BossEngineDart.applyAction(current, legal.first);
    } catch (_) {
      // Fall through to the error ending.
    }
    return null;
  }

  /// Last resort: no Black move could be produced. End the battle with an
  /// explanation instead of soft-locking or handing White a second move.
  void _endWithEngineError(BossState current) {
    state = state.copyWith(
      state: current.copyWith(
        outcome: BossOutcome.draw,
        outcomeReason: 'engine_error',
      ),
      legalActions: const [],
      recentEvents: const [],
      isBotThinking: false,
      rewardResult: _noRewardResult(),
    );
    _playSound(ChessSoundType.gameDraw);
  }

  BossRewardResult _noRewardResult() => BossRewardResult(
        xpAwarded: 0,
        isNewStar: false,
        unlockedNextStageId: null,
        totalStars: ref.read(userStatsProvider).totalBossStars,
      );

  /// Test seam: ends the current battle with [finalState] through the
  /// normal reward path.
  @visibleForTesting
  void debugFinishBattle(BossState finalState) {
    _sessionNonce++;
    state = state.copyWith(
      state: finalState,
      legalActions: const [],
      isBotThinking: false,
    );
    _finalizeMatchOutcome(finalState);
  }

  /// Test seam: continues the current battle from [position] (White to
  /// move), keeping the battle's flags (Free Play, adaptive easing).
  @visibleForTesting
  void debugLoadPosition(BossState position, {int focus = 0}) {
    _sessionNonce++;
    state = state.copyWith(
      state: position,
      legalActions: BossEngineDart.legalActionsDetailed(position),
      isBotThinking: false,
      focus: focus,
      maxPhase: BossFacts.phaseOf(position),
      introIndex: -1,
      threatened: BossFacts.threatenedWhite(position),
      clearSelection: true,
      clearLastMove: true,
      clearHint: true,
    );
  }

  void _finalizeMatchOutcome(BossState finalState) {
    final won = finalState.outcome == BossOutcome.whiteWin;
    final lost = finalState.outcome == BossOutcome.blackWin;
    if (won) {
      _playSound(ChessSoundType.gameWin);
    } else if (lost) {
      _playSound(ChessSoundType.gameLoss);
    } else {
      _playSound(ChessSoundType.gameDraw);
    }

    _judgePendingMoves();
    state = state.copyWith(
      review: BossBattleReview.build(state.history, state.tacticUses),
      introIndex: -1,
      clearHint: true,
      lines: [
        if (won)
          const BossLine(
            kind: BossLineKind.bossLost,
            expression: BossExpression.defeated,
          )
        else if (lost)
          const BossLine(
            kind: BossLineKind.bossWon,
            expression: BossExpression.happy,
          )
        else
          const BossLine(kind: BossLineKind.draw, expression: BossExpression.neutral),
      ],
      lineSeq: state.lineSeq + 1,
    );

    if (state.noRewards) {
      // Free Play or a retry from a mistake: no XP, stars, streak credit,
      // stage unlocks or adaptive bookkeeping.
      state = state.copyWith(rewardResult: _noRewardResult());
      return;
    }

    _recordAdaptiveResult(finalState, won: won, lost: lost);

    final reward = ref.read(userStatsProvider.notifier).recordBossBattleResult(
          stageId: finalState.stage.wire,
          difficulty: finalState.difficulty.wire,
          won: won,
          turns: state.playerMovesCount,
        );
    state = state.copyWith(rewardResult: reward);
  }

  /// Adaptive difficulty: counts consecutive losses per stage and tier. A
  /// win resets the count; a draw leaves it unchanged.
  void _recordAdaptiveResult(
    BossState finalState, {
    required bool won,
    required bool lost,
  }) {
    final prefs = ref.read(sharedPreferencesProvider);
    final key = bossAdaptiveLossesKey(finalState.stage, finalState.difficulty);
    if (won) {
      unawaited(prefs.setInt(key, 0));
    } else if (lost) {
      unawaited(prefs.setInt(key, (prefs.getInt(key) ?? 0) + 1));
    }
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
