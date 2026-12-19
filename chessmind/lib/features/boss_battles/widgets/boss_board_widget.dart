import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart' as dc;
import 'package:flutter/material.dart';

import '../../../core/motion/app_motion.dart';
import '../../../core/theme/app_theme.dart';
import '../boss_catalog.dart';
import '../boss_controller.dart';
import '../engine/boss_engine_dart.dart';
import '../engine/boss_models.dart';
import 'boss_piece_art.dart';

/// Dedicated Boss Battles board widget (ADR-0007):
/// - Reuses ChessMind `BoardThemeOption`, `PieceSetOption`, coordinates, and `reduceVisualEffects`.
/// - Supports custom Boss piece SVGs, Queen Leap, Frost Lock, 3×3 Arcane Blast preview,
///   Tractor Beam reticles, Frozen ice overlays, Cow countdown badges, and Shield aura.
class BossBoardWidget extends StatefulWidget {
  const BossBoardWidget({
    super.key,
    required this.size,
    required this.state,
    required this.legalActions,
    required this.boardTheme,
    required this.pieceSet,
    this.selectedSquare,
    this.lastMoveFrom,
    this.lastMoveTo,
    this.queenLeapArmed = false,
    this.targetingMode = BossTargetingMode.none,
    this.blastPreviewCenter,
    this.showCoordinates = true,
    this.showPossibleMoves = true,
    this.colorBlindMode = false,
    this.showStalemateWarning = true,
    this.reduceVisualEffects = false,
    this.fastMoves = false,
    this.recentEvents = const [],
    this.fxRevision = 0,
    this.hint,
    required this.onSquareTap,
    required this.onDragMove,
  });

  final double size;
  final BossState state;
  final List<BossLegalAction> legalActions;
  final BoardThemeOption boardTheme;
  final PieceSetOption pieceSet;
  final int? selectedSquare;
  final int? lastMoveFrom;
  final int? lastMoveTo;
  final bool queenLeapArmed;
  final BossTargetingMode targetingMode;
  final int? blastPreviewCenter;
  final bool showCoordinates;
  final bool showPossibleMoves;
  final bool colorBlindMode;
  final bool showStalemateWarning;
  final bool reduceVisualEffects;
  final bool fastMoves;
  final List<BossVisualEvent> recentEvents;
  final int fxRevision;

  /// Insight suggestion: drawn as an arrow (or a ring for an ability
  /// target) until the next move.
  final BossAction? hint;
  final ValueChanged<int> onSquareTap;
  final void Function(int fromSq, int toSq) onDragMove;

  @override
  State<BossBoardWidget> createState() => _BossBoardWidgetState();
}

class _BossBoardWidgetState extends State<BossBoardWidget>
    with TickerProviderStateMixin {
  late final AnimationController _fxController;
  late final AnimationController _moveController;
  int? _draggingFrom;
  int? _animFromSq;
  int? _animToSq;
  BossSlot? _animSlot;

  @override
  void initState() {
    super.initState();
    _fxController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _moveController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.fastMoves ? 45 : 140),
    );
  }

  @override
  void didUpdateWidget(covariant BossBoardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fastMoves != widget.fastMoves) {
      _moveController.duration =
          Duration(milliseconds: widget.fastMoves ? 45 : 140);
    }
    final reduce = AppMotion.reduce(
      context,
      settingReduce: widget.reduceVisualEffects,
    );
    if (widget.state != oldWidget.state && _draggingFrom != null) {
      _draggingFrom = null;
    }
    final moveChanged = widget.lastMoveFrom != null &&
        widget.lastMoveTo != null &&
        (widget.lastMoveFrom != oldWidget.lastMoveFrom ||
            widget.lastMoveTo != oldWidget.lastMoveTo ||
            widget.state != oldWidget.state);
    if (moveChanged && !reduce) {
      final destSlot = widget.state.board[widget.lastMoveTo!];
      if (destSlot != null && destSlot.kind != BossPieceKind.wallSegment) {
        _animFromSq = widget.lastMoveFrom;
        _animToSq = widget.lastMoveTo;
        _animSlot = destSlot;
        _moveController.forward(from: 0);
      } else {
        _animSlot = null;
      }
    } else if (reduce) {
      _animSlot = null;
      _moveController.value = 1;
    }
    if (widget.fxRevision != oldWidget.fxRevision &&
        widget.recentEvents.isNotEmpty &&
        !reduce) {
      _fxController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fxController.dispose();
    _moveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sqSize = widget.size / 8.0;
    final stageMeta = BossCatalog.byId(widget.state.stage);
    final stageAccent = stageMeta.accentColor;
    final primary = Theme.of(context).colorScheme.primary;
    final scheme = widget.colorBlindMode
        ? cg.ChessboardColorScheme.blue
        : widget.boardTheme.scheme;
    final activeFrom = _draggingFrom ?? widget.selectedSquare;
    final effectiveMode = widget.targetingMode != BossTargetingMode.none
        ? widget.targetingMode
        : (widget.queenLeapArmed
            ? BossTargetingMode.queenLeap
            : BossTargetingMode.none);

    final destMap = <int, BossLegalAction>{};
    if (effectiveMode == BossTargetingMode.frostLock) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.frostLock) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.arcaneBlast) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.arcaneBlast) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.summonSpear) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.summonSpear) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.gravityPull) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.gravityPull) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.instantMutate) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.instantMutate) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.warpSwap) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.warpSwap) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.tractorBeam) {
      for (final la in widget.legalActions) {
        if (la.action.kind == BossActionKind.tractorBeam) {
          destMap[la.action.to] = la;
        }
      }
    } else if (effectiveMode == BossTargetingMode.wallMove) {
      final canAdv = widget.legalActions
          .any((a) => a.action.kind == BossActionKind.wallAdvance);
      final canRet = widget.legalActions
          .any((a) => a.action.kind == BossActionKind.wallRetreat);
      if (canAdv && widget.state.wallRank < 7) {
        final advAction = widget.legalActions
            .firstWhere((a) => a.action.kind == BossActionKind.wallAdvance);
        final r = widget.state.wallRank + 1;
        for (var f = 0; f < 8; f++) {
          destMap[r * 8 + f] = advAction;
        }
      }
      if (canRet && widget.state.wallRank > 0) {
        final retAction = widget.legalActions
            .firstWhere((a) => a.action.kind == BossActionKind.wallRetreat);
        final r = widget.state.wallRank - 1;
        for (var f = 0; f < 8; f++) {
          destMap[r * 8 + f] = retAction;
        }
      }
    } else if (activeFrom != null) {
      for (final la in widget.legalActions) {
        if ((la.action.kind == BossActionKind.move ||
                la.action.kind == BossActionKind.tractorBeam) &&
            la.action.from == activeFrom) {
          if (la.action.isQueenLeap &&
              effectiveMode != BossTargetingMode.queenLeap) {
            continue;
          }
          if (effectiveMode == BossTargetingMode.queenLeap &&
              !la.action.isQueenLeap) {
            continue;
          }
          destMap[la.action.to] = la;
        }
      }
    }

    final blastFootprint = <int>{};
    if (effectiveMode == BossTargetingMode.arcaneBlast &&
        widget.blastPreviewCenter != null) {
      final cf = widget.blastPreviewCenter! % 8;
      final cr = widget.blastPreviewCenter! ~/ 8;
      for (var dr = -1; dr <= 1; dr++) {
        for (var df = -1; df <= 1; df++) {
          final nf = cf + df;
          final nr = cr + dr;
          if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
            blastFootprint.add(nr * 8 + nf);
          }
        }
      }
    }

    final whiteCheckSq = _isSideInCheck(BossSide.white)
        ? widget.state.findKing(BossSide.white)
        : null;
    final blackCheckSq = _isSideInCheck(BossSide.black)
        ? widget.state.findKing(BossSide.black)
        : null;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _fxController,
        builder: (context, child) {
          var shakeX = 0.0;
          var shakeY = 0.0;
          if (!widget.reduceVisualEffects &&
              _fxController.isAnimating &&
              _hasDramaticEvent()) {
            final decay = 1.0 - _fxController.value;
            final angle = _fxController.value * math.pi * 8;
            shakeX = math.sin(angle) * 4.5 * decay;
            shakeY = math.cos(angle * 1.3) * 3.5 * decay;
          }
          return Transform.translate(
            offset: Offset(shakeX, shakeY),
            child: child,
          );
        },
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: Stack(
                children: [
                  Column(
                    children: [
                      for (var visualRow = 0; visualRow < 8; visualRow++)
                        Row(
                          textDirection: TextDirection.ltr,
                          children: [
                            for (var file = 0; file < 8; file++)
                              _buildSquare(
                                rank: 7 - visualRow,
                                file: file,
                                sqSize: sqSize,
                                scheme: scheme,
                                primary: primary,
                                stageAccent: stageAccent,
                                activeFrom: activeFrom,
                                effectiveMode: effectiveMode,
                                inBlastFootprint: blastFootprint
                                    .contains((7 - visualRow) * 8 + file),
                                isBlastCenter: ((7 - visualRow) * 8 + file) ==
                                    widget.blastPreviewCenter,
                                destAction: destMap[(7 - visualRow) * 8 + file],
                                isCheckSquare: ((7 - visualRow) * 8 + file) ==
                                        whiteCheckSq ||
                                    ((7 - visualRow) * 8 + file) == blackCheckSq,
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (widget.state.stage == BossStageId.theWall &&
                      widget.state.wallHp > 0 &&
                      widget.state.wallRank >= 0)
                    _UnifiedWallBarrier(
                      boardSize: widget.size,
                      sqSize: sqSize,
                      wallRank: widget.state.wallRank,
                      wallHp: widget.state.wallHp,
                      upgraded: widget.state.wallT5Applied,
                      primary: stageAccent,
                      reduceVisualEffects: widget.reduceVisualEffects,
                    ),
                  if (widget.hint != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey<BossAction>(widget.hint!),
                          tween: Tween(begin: 0, end: 1),
                          duration: widget.reduceVisualEffects
                              ? Duration.zero
                              : const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          builder: (context, t, _) => CustomPaint(
                            painter: _HintArrowPainter(
                              from: widget.hint!.from,
                              to: widget.hint!.to,
                              sqSize: sqSize,
                              t: t,
                              color: primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!widget.reduceVisualEffects &&
                      _animSlot != null &&
                      _animFromSq != null &&
                      _animToSq != null)
                    IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _moveController,
                        builder: (context, _) {
                          if (!_moveController.isAnimating ||
                              _moveController.value >= 1.0) {
                            return const SizedBox.shrink();
                          }
                          final t = Curves.easeOutCubic
                              .transform(_moveController.value);
                          final fromF = _animFromSq! % 8;
                          final fromR = 7 - (_animFromSq! ~/ 8);
                          final toF = _animToSq! % 8;
                          final toR = 7 - (_animToSq! ~/ 8);
                          final dist = math.max(
                            (toF - fromF).abs(),
                            (toR - fromR).abs(),
                          );
                          final curX = (fromF + (toF - fromF) * t) * sqSize;
                          final curY = (fromR + (toR - fromR) * t) * sqSize;
                          final settleScale = dist >= 2 && t > 0.72
                              ? 1.0 + math.sin((t - 0.72) / 0.28 * math.pi) * 0.08
                              : 1.0;

                          Widget pieceAt(double x, double y, double opacity, double sc) =>
                              Positioned(
                                left: x,
                                top: y,
                                width: sqSize,
                                height: sqSize,
                                child: Opacity(
                                  opacity: opacity,
                                  child: Transform.scale(
                                    scale: sc,
                                    child: Center(
                                      child: _PieceGraphic(
                                        slot: _animSlot!,
                                        pieceSet: widget.pieceSet,
                                        size: sqSize * 0.88,
                                      ),
                                    ),
                                  ),
                                ),
                              );

                          return Stack(
                            children: [
                              if (dist >= 3) ...[
                                pieceAt(
                                  (fromF + (toF - fromF) * math.max(0.0, t - 0.20)) *
                                      sqSize,
                                  (fromR + (toR - fromR) * math.max(0.0, t - 0.20)) *
                                      sqSize,
                                  0.14 * (1 - t),
                                  0.94,
                                ),
                                pieceAt(
                                  (fromF + (toF - fromF) * math.max(0.0, t - 0.10)) *
                                      sqSize,
                                  (fromR + (toR - fromR) * math.max(0.0, t - 0.10)) *
                                      sqSize,
                                  0.24 * (1 - t),
                                  0.97,
                                ),
                              ],
                              pieceAt(curX, curY, 1.0, settleScale),
                            ],
                          );
                        },
                      ),
                    ),
                  if (!widget.reduceVisualEffects && widget.recentEvents.isNotEmpty)
                    IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _fxController,
                        builder: (context, _) {
                          if (!_fxController.isAnimating &&
                              _fxController.value == 0) {
                            return const SizedBox.shrink();
                          }
                          final t = _fxController.value;
                          if (t >= 1.0) return const SizedBox.shrink();
                          return Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _BossVfxPainter(
                                    events: widget.recentEvents,
                                    sqSize: sqSize,
                                    t: t,
                                    primary: stageAccent,
                                  ),
                                ),
                              ),
                              for (final ev in widget.recentEvents)
                                ...ev.squares.map(
                                  (sq) => _buildEventFx(ev, sq, sqSize, t, stageAccent),
                                ),
                            ],
                          );
                        },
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

  bool _hasDramaticEvent() => widget.recentEvents.any(
        (e) =>
            e.type == 'queen_leap' ||
            e.type == 'hex_summon' ||
            e.type == 'alien_evolve' ||
            e.type == 'hive_march' ||
            e.type == 'arcane_blast' ||
            e.type == 'shield_break' ||
            e.type == 'mothership_sacrifice' ||
            e.type == 'wall_crush' ||
            e.type == 'wall_collapse' ||
            e.type == 'lancer_promote',
      );

  // Derived from the board itself (not from 'check' events), so the glow
  // survives Undo and any state restore.
  bool _isSideInCheck(BossSide side) =>
      BossEngineDart.isInCheck(widget.state, side);

  static bool _isChampionPiece(BossSlot slot) =>
      slot.side == BossSide.white &&
      (slot.kind == BossPieceKind.hexKing ||
          slot.kind == BossPieceKind.alienPawn ||
          slot.kind == BossPieceKind.alienBeast ||
          slot.kind == BossPieceKind.arcaneBoss ||
          slot.kind == BossPieceKind.alienUfo ||
          slot.kind == BossPieceKind.royalLancer);

  Widget _buildSquare({
    required int rank,
    required int file,
    required double sqSize,
    required cg.ChessboardColorScheme scheme,
    required Color primary,
    required Color stageAccent,
    required int? activeFrom,
    required BossTargetingMode effectiveMode,
    required bool inBlastFootprint,
    required bool isBlastCenter,
    required BossLegalAction? destAction,
    required bool isCheckSquare,
  }) {
    final sq = rank * 8 + file;
    final isLight = (rank + file).isOdd;
    var bg = isLight ? scheme.lightSquare : scheme.darkSquare;
    final isLastMove = sq == widget.lastMoveFrom || sq == widget.lastMoveTo;
    final isSelected = sq == activeFrom;

    if (inBlastFootprint) {
      bg = Color.alphaBlend(
        AppColors.coral.withValues(alpha: isBlastCenter ? 0.50 : 0.24),
        bg,
      );
    } else if (isSelected) {
      bg = Color.alphaBlend(stageAccent.withValues(alpha: 0.34), bg);
    } else if (isLastMove) {
      bg = Color.alphaBlend(AppColors.amber.withValues(alpha: 0.26), bg);
    }

    final slot = widget.state.board[sq];
    final isWallCell = slot?.kind == BossPieceKind.wallSegment;
    final visibleSlot = isWallCell ? null : slot;
    final canMovePiece = visibleSlot != null &&
        visibleSlot.side == BossSide.white &&
        widget.state.turn == BossSide.white &&
        widget.state.outcome == BossOutcome.ongoing &&
        (effectiveMode == BossTargetingMode.none ||
            (effectiveMode == BossTargetingMode.queenLeap &&
                visibleSlot.kind == BossPieceKind.hexKing));
    final canDragWall = isWallCell &&
        widget.state.stage == BossStageId.theWall &&
        widget.state.wallHp > 0 &&
        widget.state.turn == BossSide.white &&
        widget.state.outcome == BossOutcome.ongoing &&
        effectiveMode == BossTargetingMode.none;

    final isQueenLeapTarget = destAction?.action.isQueenLeap ?? false;
    final isFrostTarget =
        destAction?.action.kind == BossActionKind.frostLock;
    final isBlastTarget =
        destAction?.action.kind == BossActionKind.arcaneBlast;
    final isTractorTarget =
        destAction?.action.kind == BossActionKind.tractorBeam;
    final isSummonTarget =
        destAction?.action.kind == BossActionKind.summonSpear;
    final isPullTarget =
        destAction?.action.kind == BossActionKind.gravityPull;
    final isMutateTarget =
        destAction?.action.kind == BossActionKind.instantMutate;
    final isSwapTarget =
        destAction?.action.kind == BossActionKind.warpSwap;
    final isWallAdvanceTarget =
        destAction?.action.kind == BossActionKind.wallAdvance;
    final isWallRetreatTarget =
        destAction?.action.kind == BossActionKind.wallRetreat;
    final isHexTwoStep = destAction != null &&
        !isQueenLeapTarget &&
        widget.state.board[activeFrom ?? 0]?.kind == BossPieceKind.hexKing &&
        (((destAction.action.to % 8) - (destAction.action.from % 8)).abs() >
                1 ||
            ((destAction.action.to ~/ 8) - (destAction.action.from ~/ 8))
                    .abs() >
                1);
    final warnStalemate =
        widget.showStalemateWarning && (destAction?.causesStalemate ?? false);

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        if (details.data == sq) return false;
        if (widget.state.stage == BossStageId.theWall &&
            widget.state.wallHp > 0 &&
            details.data ~/ 8 == widget.state.wallRank) {
          final targetRank = sq ~/ 8;
          if (targetRank == widget.state.wallRank + 1 &&
              widget.legalActions
                  .any((a) => a.action.kind == BossActionKind.wallAdvance)) {
            return true;
          }
          if (targetRank == widget.state.wallRank - 1 &&
              widget.legalActions
                  .any((a) => a.action.kind == BossActionKind.wallRetreat)) {
            return true;
          }
          return false;
        }
        return widget.legalActions.any(
          (a) =>
              (a.action.kind == BossActionKind.move ||
                  a.action.kind == BossActionKind.tractorBeam) &&
              (!a.action.isQueenLeap ||
                  effectiveMode == BossTargetingMode.queenLeap) &&
              (effectiveMode != BossTargetingMode.queenLeap ||
                  a.action.isQueenLeap) &&
              a.action.from == details.data &&
              a.action.to == sq,
        );
      },
      onAcceptWithDetails: (details) {
        setState(() => _draggingFrom = null);
        widget.onDragMove(details.data, sq);
      },
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        final isChampion = visibleSlot != null && _isChampionPiece(visibleSlot);
        final shieldVal = visibleSlot != null
            ? (visibleSlot.shieldHp > 0
                ? visibleSlot.shieldHp
                : (visibleSlot.kind == BossPieceKind.arcaneBoss
                    ? widget.state.arcaneShieldHp
                    : 0))
            : 0;

        Widget squareBody = Container(
          width: sqSize,
          height: sqSize,
          decoration: BoxDecoration(
            color: isHovered
                ? Color.alphaBlend(stageAccent.withValues(alpha: 0.34), bg)
                : bg,
            border: isQueenLeapTarget
                ? Border.all(
                    color: stageAccent.withValues(alpha: 0.88),
                    width: 1.8,
                  )
                : isBlastCenter
                    ? Border.all(color: AppColors.coral, width: 2.0)
                    : null,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (isCheckSquare)
                Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        AppColors.coral.withValues(alpha: 0.78),
                        AppColors.coral.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              if (visibleSlot != null && visibleSlot.isFrozen)
                Container(
                  color: const Color(0x4038BDF8),
                ),
              if (isChampion)
                Center(
                  child: Container(
                    width: sqSize * 0.84,
                    height: sqSize * 0.84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.transparent,
                      border: Border.all(
                        color: stageAccent.withValues(alpha: 0.55),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              if (shieldVal > 0)
                Center(
                  child: Container(
                    width: sqSize * 0.90,
                    height: sqSize * 0.90,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(sqSize * 0.20),
                      border: Border.all(
                        color: stageAccent.withValues(alpha: 0.60),
                        width: 1.25,
                      ),
                    ),
                  ),
                ),
              if (widget.showCoordinates && file == 0)
                Positioned(
                  top: 2,
                  left: 3,
                  child: Text(
                    '${rank + 1}',
                    style: TextStyle(
                      fontSize: sqSize * 0.21,
                      fontWeight: FontWeight.w700,
                      color: isLight ? scheme.darkSquare : scheme.lightSquare,
                    ),
                  ),
                ),
              if (widget.showCoordinates && rank == 0)
                Positioned(
                  bottom: 1,
                  right: 3,
                  child: Text(
                    String.fromCharCode('a'.codeUnitAt(0) + file),
                    style: TextStyle(
                      fontSize: sqSize * 0.21,
                      fontWeight: FontWeight.w700,
                      color: isLight ? scheme.darkSquare : scheme.lightSquare,
                    ),
                  ),
                ),
              if (visibleSlot != null)
                AnimatedBuilder(
                  animation: _moveController,
                  builder: (context, child) {
                    final hideWhileGliding = !widget.reduceVisualEffects &&
                        _moveController.isAnimating &&
                        _moveController.value < 1.0 &&
                        sq == _animToSq &&
                        _animSlot != null;
                    return hideWhileGliding
                        ? const SizedBox.shrink()
                        : child!;
                  },
                  child: Center(
                    child: canMovePiece
                        ? Draggable<int>(
                            data: sq,
                            onDragStarted: () =>
                                setState(() => _draggingFrom = sq),
                            onDragEnd: (_) =>
                                setState(() => _draggingFrom = null),
                            onDraggableCanceled: (_, _) =>
                                setState(() => _draggingFrom = null),
                            feedback: SizedBox(
                              width: sqSize * 1.15,
                              height: sqSize * 1.15,
                              child: _PieceGraphic(
                                slot: visibleSlot,
                                pieceSet: widget.pieceSet,
                                size: sqSize * 1.15,
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.25,
                              child: _PieceGraphic(
                                slot: visibleSlot,
                                pieceSet: widget.pieceSet,
                                size: sqSize * 0.88,
                              ),
                            ),
                            child: _PieceGraphic(
                              slot: visibleSlot,
                              pieceSet: widget.pieceSet,
                              size: sqSize * 0.88,
                            ),
                          )
                        : _PieceGraphic(
                            slot: visibleSlot,
                            pieceSet: widget.pieceSet,
                            size: sqSize * 0.88,
                          ),
                  ),
                ),
              if (visibleSlot != null && visibleSlot.isFrozen)
                Positioned(
                  bottom: 2,
                  left: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xEB0369A1),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                        width: 0.7,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.ac_unit_rounded,
                          size: math.max(10, sqSize * 0.20),
                          color: Colors.white,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${visibleSlot.frozenTurns}',
                          style: TextStyle(
                            fontSize: math.max(10, sqSize * 0.20),
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (visibleSlot != null && visibleSlot.kind == BossPieceKind.cow)
                Positioned(
                  bottom: 2,
                  left: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4.5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: widget.state.isUfoAlive
                          ? const Color(0xEB1C1917)
                          : const Color(0xEB4B5563),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.65),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.hourglass_bottom_rounded,
                          size: math.max(9, sqSize * 0.18),
                          color: const Color(0xFFFDE68A),
                        ),
                        const SizedBox(width: 1.5),
                        Text(
                          widget.state.isUfoAlive
                              ? '${visibleSlot.cowTurns}'
                              : '∞',
                          style: TextStyle(
                            fontSize: math.max(10, sqSize * 0.20),
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (shieldVal > 0)
                Positioned(
                  top: 2,
                  right: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4.5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xEB141110),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: stageAccent.withValues(alpha: 0.75),
                        width: 0.85,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shield_rounded,
                          size: math.max(9, sqSize * 0.16),
                          color: stageAccent,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '$shieldVal',
                          style: TextStyle(
                            fontSize: math.max(9.5, sqSize * 0.18),
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFFAF4E8),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (destAction != null &&
                  (widget.showPossibleMoves ||
                      effectiveMode != BossTargetingMode.none))
                Center(
                  child: _DestinationIndicator(
                    sqSize: sqSize,
                    isCapture: destAction.isCapture ||
                        isFrostTarget ||
                        isTractorTarget ||
                        isPullTarget,
                    isSpecial: isQueenLeapTarget ||
                        isHexTwoStep ||
                        isFrostTarget ||
                        isBlastTarget ||
                        isTractorTarget ||
                        isSummonTarget ||
                        isPullTarget ||
                        isMutateTarget ||
                        isSwapTarget ||
                        isWallAdvanceTarget ||
                        isWallRetreatTarget,
                    badgeIcon: isFrostTarget
                        ? Icons.ac_unit_rounded
                        : isBlastTarget
                            ? Icons.flare_rounded
                            : isTractorTarget
                                ? Icons.radar_rounded
                                : isPullTarget
                                    ? Icons.compress_rounded
                                    : isSwapTarget
                                        ? Icons.swap_calls_rounded
                                        : isSummonTarget
                                            ? Icons.add_moderator_rounded
                                            : isMutateTarget
                                                ? Icons.auto_awesome_rounded
                                                : isWallAdvanceTarget
                                                    ? Icons.arrow_upward_rounded
                                                    : isWallRetreatTarget
                                                        ? Icons
                                                            .arrow_downward_rounded
                                                        : null,
                    customColor: isFrostTarget
                        ? const Color(0xFF38BDF8)
                        : isBlastTarget
                            ? AppColors.coral
                            : isTractorTarget
                                ? const Color(0xFFF59E0B)
                                : (isQueenLeapTarget ||
                                        isMutateTarget ||
                                        isSummonTarget ||
                                        isPullTarget ||
                                        isSwapTarget ||
                                        isWallAdvanceTarget ||
                                        isWallRetreatTarget ||
                                        isHexTwoStep)
                                    ? stageAccent
                                    : null,
                    warnStalemate: warnStalemate,
                  ),
                ),
            ],
          ),
        );

        if (canDragWall) {
          squareBody = Draggable<int>(
            data: sq,
            onDragStarted: () => setState(() => _draggingFrom = sq),
            onDragEnd: (_) => setState(() => _draggingFrom = null),
            onDraggableCanceled: (_, _) => setState(() => _draggingFrom = null),
            feedback: Container(
              width: sqSize * 0.9,
              height: sqSize * 0.9,
              decoration: BoxDecoration(
                color: stageAccent.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: stageAccent, width: 1.5),
              ),
              child: Icon(
                Icons.swap_vert_rounded,
                color: Colors.white,
                size: sqSize * 0.5,
              ),
            ),
            child: squareBody,
          );
        }

        return Semantics(
          button: true,
          selected: isSelected,
          label: _squareSemanticLabel(sq, slot),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onSquareTap(sq),
            child: squareBody,
          ),
        );
      },
    );
  }

  String _squareSemanticLabel(int sq, BossSlot? slot) {
    final isAr = Directionality.maybeOf(context) == TextDirection.rtl;
    final name =
        '${String.fromCharCode('a'.codeUnitAt(0) + sq % 8)}${sq ~/ 8 + 1}';
    if (slot == null) return name;
    final side = slot.side == BossSide.white
        ? (isAr ? 'أبيض' : 'white')
        : (isAr ? 'أسود' : 'black');
    final parts = <String>[
      '$name: $side ${BossCatalog.pieceName(slot.kind, isAr)}',
      if (slot.isFrozen)
        isAr ? 'مجمّد ${slot.frozenTurns}' : 'frozen ${slot.frozenTurns}',
      if (slot.shieldHp > 0)
        isAr ? 'درع ${slot.shieldHp}' : 'shield ${slot.shieldHp}',
    ];
    return parts.join(isAr ? '، ' : ', ');
  }

  Widget _buildEventFx(
    BossVisualEvent ev,
    int sq,
    double sqSize,
    double t,
    Color primary,
  ) {
    final file = sq % 8;
    final visualRow = 7 - (sq ~/ 8);
    final color = switch (ev.type) {
      'frost_lock' || 'arcane_shield' => const Color(0xFF38BDF8),
      'shield_break' => const Color(0xFFF59E0B),
      'ui_rewind' => AppColors.lightTextMuted,
      'hex_summon' || 'alien_evolve' || 'summon_spear' || 'lancer_promote' =>
        const Color(0xFF10B981),
      'arcane_blast' ||
      'capture' ||
      'wall_hit' ||
      'wall_crush' ||
      'wall_collapse' =>
        AppColors.coral,
      _ => primary,
    };
    final scale = 0.60 + t * 0.75;
    final opacity = (1.0 - t).clamp(0.0, 1.0);
    return Positioned(
      left: file * sqSize,
      top: visualRow * sqSize,
      width: sqSize,
      height: sqSize,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          child: Container(
            decoration: BoxDecoration(
              shape: ev.type == 'arcane_shield'
                  ? BoxShape.rectangle
                  : BoxShape.circle,
              borderRadius: ev.type == 'arcane_shield'
                  ? BorderRadius.circular(sqSize * 0.22)
                  : null,
              border: Border.all(
                color: color,
                width: ev.type == 'shield_break' ? 3.0 : 2.4,
              ),
              color: color.withValues(alpha: 0.14),
            ),
          ),
        ),
      ),
    );
  }
}

class _DestinationIndicator extends StatelessWidget {
  const _DestinationIndicator({
    required this.sqSize,
    required this.isCapture,
    required this.isSpecial,
    required this.warnStalemate,
    this.badgeIcon,
    this.customColor,
  });

  final double sqSize;
  final bool isCapture;
  final bool isSpecial;
  final bool warnStalemate;
  final IconData? badgeIcon;
  final Color? customColor;

  @override
  Widget build(BuildContext context) {
    final color = warnStalemate
        ? AppColors.amber
        : (customColor ??
            (isSpecial
                ? Theme.of(context).colorScheme.primary
                : Colors.black.withValues(alpha: 0.24)));

    if (badgeIcon != null) {
      return Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: sqSize * 0.86,
            height: sqSize * 0.86,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(sqSize * 0.22),
              border: Border.all(
                color: color.withValues(alpha: 0.92),
                width: math.max(1.8, sqSize * 0.06),
              ),
              color: color.withValues(alpha: 0.14),
            ),
          ),
          Container(
            padding: EdgeInsets.all(sqSize * 0.07),
            decoration: BoxDecoration(
              color: const Color(0xCC141110),
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 1.1),
            ),
            child: Icon(
              badgeIcon,
              size: math.max(12, sqSize * 0.28),
              color: Colors.white,
            ),
          ),
          if (warnStalemate) _StalemateBadge(sqSize: sqSize),
        ],
      );
    }

    if (isCapture) {
      return Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: sqSize * 0.88,
            height: sqSize * 0.88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: color.withValues(alpha: isSpecial ? 0.88 : 0.42),
                width: sqSize * 0.085,
              ),
            ),
          ),
          if (warnStalemate) _StalemateBadge(sqSize: sqSize),
        ],
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: sqSize * (isSpecial ? 0.34 : 0.28),
          height: sqSize * (isSpecial ? 0.34 : 0.28),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSpecial ? color.withValues(alpha: 0.85) : color,
          ),
        ),
        if (warnStalemate) _StalemateBadge(sqSize: sqSize),
      ],
    );
  }
}

class _StalemateBadge extends StatelessWidget {
  const _StalemateBadge({required this.sqSize});

  final double sqSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFEAB308),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '½',
        style: TextStyle(
          fontSize: math.max(11, sqSize * 0.24),
          fontWeight: FontWeight.w900,
          color: Colors.black,
        ),
      ),
    );
  }
}

class _PieceGraphic extends StatelessWidget {
  const _PieceGraphic({
    required this.slot,
    required this.pieceSet,
    required this.size,
  });

  final BossSlot slot;
  final PieceSetOption pieceSet;
  final double size;

  @override
  Widget build(BuildContext context) {
    final customAsset = BossCatalog.assetForPiece(slot.kind);
    if (customAsset != null) {
      return BossPieceArt(
        assetPath: customAsset,
        size: size,
        fallback: _FallbackPieceGlyph(slot: slot, size: size),
      );
    }

    final cgKind = _toChessgroundKind(slot);
    final provider = cgKind != null ? pieceSet.pieceSet.assets[cgKind] : null;
    if (provider != null) {
      return Image(
        image: provider,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _FallbackPieceGlyph(slot: slot, size: size),
      );
    }
    return _FallbackPieceGlyph(slot: slot, size: size);
  }

  dc.PieceKind? _toChessgroundKind(BossSlot s) {
    if (s.side == BossSide.white) {
      return switch (s.kind) {
        BossPieceKind.king => dc.PieceKind.whiteKing,
        BossPieceKind.queen => dc.PieceKind.whiteQueen,
        BossPieceKind.rook => dc.PieceKind.whiteRook,
        BossPieceKind.bishop => dc.PieceKind.whiteBishop,
        BossPieceKind.knight => dc.PieceKind.whiteKnight,
        BossPieceKind.pawn => dc.PieceKind.whitePawn,
        _ => null,
      };
    }
    return switch (s.kind) {
      BossPieceKind.king => dc.PieceKind.blackKing,
      BossPieceKind.queen => dc.PieceKind.blackQueen,
      BossPieceKind.rook => dc.PieceKind.blackRook,
      BossPieceKind.bishop => dc.PieceKind.blackBishop,
      BossPieceKind.knight => dc.PieceKind.blackKnight,
      BossPieceKind.pawn => dc.PieceKind.blackPawn,
      _ => null,
    };
  }
}

class _FallbackPieceGlyph extends StatelessWidget {
  const _FallbackPieceGlyph({required this.slot, required this.size});

  final BossSlot slot;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isWhite = slot.side == BossSide.white;
    final icon = switch (slot.kind) {
      BossPieceKind.alienUfo => Icons.blur_circular_rounded,
      BossPieceKind.cow => Icons.lock_rounded,
      BossPieceKind.wallSegment => Icons.shield_rounded,
      BossPieceKind.arcaneBoss => Icons.auto_awesome_rounded,
      _ => null,
    };
    if (icon != null) {
      return Container(
        width: size * 0.82,
        height: size * 0.82,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isWhite ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937),
          border: Border.all(
            color: isWhite ? const Color(0xFF1F2937) : const Color(0xFFF3F4F6),
            width: 1.5,
          ),
        ),
        child: Icon(
          icon,
          size: size * 0.48,
          color: isWhite ? const Color(0xFF111827) : Colors.white,
        ),
      );
    }

    final glyph = switch (slot.kind) {
      BossPieceKind.king || BossPieceKind.hexKing => '♔',
      BossPieceKind.queen ||
      BossPieceKind.hexQueen ||
      BossPieceKind.alienBeast =>
        '♕',
      BossPieceKind.rook || BossPieceKind.hexRook => '♖',
      BossPieceKind.bishop || BossPieceKind.hexBishop => '♗',
      BossPieceKind.knight ||
      BossPieceKind.hexKnight ||
      BossPieceKind.spearKnight ||
      BossPieceKind.royalLancer =>
        '♘',
      BossPieceKind.pawn || BossPieceKind.alienPawn => '♙',
      _ => '♔',
    };
    return SizedBox(
      width: size * 0.86,
      height: size * 0.86,
      child: Center(
        child: Text(
          glyph,
          style: TextStyle(
            fontSize: size * 0.56,
            color: isWhite ? Colors.white : const Color(0xFF111827),
            shadows: [
              Shadow(
                color: isWhite ? Colors.black87 : Colors.white70,
                blurRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnifiedWallBarrier extends StatelessWidget {
  const _UnifiedWallBarrier({
    required this.boardSize,
    required this.sqSize,
    required this.wallRank,
    required this.wallHp,
    required this.upgraded,
    required this.primary,
    required this.reduceVisualEffects,
  });

  final double boardSize;
  final double sqSize;
  final int wallRank;
  final int wallHp;
  final bool upgraded;
  final Color primary;
  final bool reduceVisualEffects;

  @override
  Widget build(BuildContext context) {
    final top = (7 - wallRank) * sqSize;
    final wallAccent =
        primary.computeLuminance() < 0.25 ? const Color(0xFFE11D48) : primary;
    final hpDenom = upgraded ? 8.0 : 6.0;
    return AnimatedPositioned(
      duration: reduceVisualEffects
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: 0,
      top: top,
      width: boardSize,
      height: sqSize,
      child: IgnorePointer(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            boxShadow: reduceVisualEffects
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x48000000),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _FortressWallPainter(
                      accent: wallAccent,
                      upgraded: upgraded,
                      wallHp: wallHp,
                    ),
                  ),
                ),
                if (wallHp <= 4)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _WallCrackPainter(severity: 5 - wallHp),
                    ),
                  ),
                Positioned(
                  bottom: 3,
                  left: 12,
                  right: 12,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: (wallHp / hpDenom).clamp(0.0, 1.0),
                      minHeight: 3.5,
                      backgroundColor: const Color(0xB30F172A),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        wallHp <= 2 ? AppColors.coral : wallAccent,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 3,
                  right: 6,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xF0111827),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: wallAccent.withValues(alpha: 0.75),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shield_rounded,
                          size: math.max(10, sqSize * 0.21),
                          color: wallAccent,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '$wallHp HP',
                          style: TextStyle(
                            fontSize: math.max(10, sqSize * 0.21),
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: 0.2,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FortressWallPainter extends CustomPainter {
  const _FortressWallPainter({
    required this.accent,
    required this.upgraded,
    required this.wallHp,
  });

  final Color accent;
  final bool upgraded;
  final int wallHp;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF333945), Color(0xFF1B1F27)],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Top crenellated parapet strip
    final parapetPaint = Paint()..color = const Color(0xFF475060);
    final merlonW = size.width / 16.0;
    for (var i = 0; i < 16; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(i * merlonW + 2, 0, merlonW - 3, size.height * 0.22),
        parapetPaint,
      );
    }

    // Steel armor band & masonry joints
    final bandY = size.height * 0.44;
    final bandPaint = Paint()
      ..color = accent.withValues(alpha: upgraded ? 0.72 : 0.42);
    canvas.drawRect(
      Rect.fromLTWH(0, bandY, size.width, size.height * 0.16),
      bandPaint,
    );

    final jointPaint = Paint()
      ..color = const Color(0x660B0E14)
      ..strokeWidth = 1.2;
    final rivetPaint = Paint()..color = const Color(0xFFD6DCE5);
    final segW = size.width / 8.0;
    for (var f = 1; f < 8; f++) {
      final x = f * segW;
      canvas.drawLine(
        Offset(x, size.height * 0.22),
        Offset(x, size.height * 0.85),
        jointPaint,
      );
    }
    for (var f = 0; f < 8; f++) {
      final cx = (f + 0.5) * segW;
      canvas.drawCircle(Offset(cx, bandY + size.height * 0.08), 1.7, rivetPaint);
    }

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = upgraded ? 2.0 : 1.3
      ..color = upgraded
          ? accent.withValues(alpha: 0.92)
          : const Color(0xFF64748B);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.8), const Radius.circular(9)),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _FortressWallPainter old) =>
      old.accent != accent || old.upgraded != upgraded || old.wallHp != wallHp;
}

class _BossVfxPainter extends CustomPainter {
  const _BossVfxPainter({
    required this.events,
    required this.sqSize,
    required this.t,
    required this.primary,
  });

  final List<BossVisualEvent> events;
  final double sqSize;
  final double t;
  final Color primary;

  Offset _centerOf(int sq) {
    final f = sq % 8;
    final vr = 7 - (sq ~/ 8);
    return Offset((f + 0.5) * sqSize, (vr + 0.5) * sqSize);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = (1.0 - t).clamp(0.0, 1.0);
    for (final ev in events) {
      if (ev.type == 'ui_tactic' && ev.squares.length >= 2) {
        final from = _centerOf(ev.squares.first);
        final line = Paint()
          ..color = primary.withValues(alpha: alpha * 0.9)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        final grow = math.min(1.0, t * 2.2);
        for (final sq in ev.squares.skip(1)) {
          final to = _centerOf(sq);
          canvas.drawLine(from, Offset.lerp(from, to, grow)!, line);
        }
        continue;
      }
      if (ev.type == 'ui_rewind' && ev.squares.length >= 2) {
        final p1 = _centerOf(ev.squares[0]);
        final p2 = _centerOf(ev.squares[1]);
        final line = Paint()
          ..color = AppColors.lightTextMuted.withValues(alpha: alpha * 0.8)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(p1, Offset.lerp(p1, p2, math.min(1.0, t * 1.8))!, line);
        continue;
      }
      if ((ev.type == 'tractor_beam' ||
              ev.type == 'gravity_pull' ||
              ev.type == 'warp_swap' ||
              ev.type == 'queen_leap') &&
          ev.squares.length >= 2) {
        final p1 = _centerOf(ev.squares[0]);
        final p2 = _centerOf(ev.squares[1]);
        final beamColor = ev.type == 'tractor_beam'
            ? const Color(0xFFF59E0B)
            : primary;
        final halo = Paint()
          ..color = beamColor.withValues(alpha: alpha * 0.28)
          ..strokeWidth = 8.5
          ..strokeCap = StrokeCap.round;
        final core = Paint()
          ..color = beamColor.withValues(alpha: alpha * 0.92)
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round;
        final tip = Offset.lerp(p1, p2, math.min(1.0, t * 1.7))!;
        canvas.drawLine(p1, tip, halo);
        canvas.drawLine(p1, tip, core);
        final pulseCenter = Offset.lerp(p1, p2, t)!;
        canvas.drawCircle(
          pulseCenter,
          sqSize * 0.16,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = Colors.white.withValues(alpha: alpha * 0.85),
        );
      } else if (ev.type == 'frost_lock' && ev.squares.isNotEmpty) {
        final icePaint = Paint()
          ..color = const Color(0xFF38BDF8).withValues(alpha: alpha * 0.9)
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        for (final sq in ev.squares) {
          final c = _centerOf(sq);
          final r = sqSize * (0.22 + 0.22 * t);
          for (var a = 0; a < 3; a++) {
            final ang = a * math.pi / 3;
            final dx = math.cos(ang) * r;
            final dy = math.sin(ang) * r;
            canvas.drawLine(c - Offset(dx, dy), c + Offset(dx, dy), icePaint);
          }
        }
      } else if (ev.type == 'arcane_blast' && ev.squares.isNotEmpty) {
        final center = ev.squares.first;
        final cf = center % 8;
        final cr = 7 - (center ~/ 8);
        final rect = Rect.fromLTWH(
          (cf - 1) * sqSize,
          (cr - 1) * sqSize,
          sqSize * 3,
          sqSize * 3,
        );
        final centerPt = _centerOf(center);
        final fill = Paint()
          ..color = AppColors.coral.withValues(alpha: alpha * 0.24);
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..color = AppColors.coral.withValues(alpha: alpha * 0.85);
        canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(10)), fill);
        canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(10)), stroke);
        // Expanding shockwave + radial shards
        canvas.drawCircle(
          centerPt,
          sqSize * (0.3 + t * 1.35),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..color = const Color(0xFFA78BFA).withValues(alpha: alpha * 0.85),
        );
        final sparkPaint = Paint()
          ..color = const Color(0xFFFDE68A).withValues(alpha: alpha * 0.9)
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 8; i++) {
          final ang = i * math.pi / 4;
          final r1 = sqSize * (0.2 + t * 0.8);
          final r2 = sqSize * (0.42 + t * 1.15);
          canvas.drawLine(
            centerPt + Offset(math.cos(ang) * r1, math.sin(ang) * r1),
            centerPt + Offset(math.cos(ang) * r2, math.sin(ang) * r2),
            sparkPaint,
          );
        }
      } else if ((ev.type == 'wall_hit' ||
              ev.type == 'wall_crush' ||
              ev.type == 'wall_collapse') &&
          ev.squares.isNotEmpty) {
        final c = _centerOf(ev.squares.first);
        canvas.drawCircle(
          c,
          sqSize * (0.25 + 0.55 * t),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8
            ..color = AppColors.coral.withValues(alpha: alpha * 0.88),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BossVfxPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.events != events ||
      oldDelegate.primary != primary;
}

class _WallCrackPainter extends CustomPainter {
  const _WallCrackPainter({required this.severity});

  final int severity;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xCCEF4444)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final cracks = math.min(6, severity * 2);
    for (var i = 0; i < cracks; i++) {
      final x = size.width * ((i + 1) / (cracks + 1));
      final path = Path()
        ..moveTo(x, 2)
        ..lineTo(x - 6, size.height * 0.45)
        ..lineTo(x + 5, size.height * 0.72)
        ..lineTo(x - 3, size.height - 4);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _WallCrackPainter oldDelegate) =>
      oldDelegate.severity != severity;
}

/// Insight arrow from [from] to [to] (board squares), drawn up to [t].
/// Abilities without a moving piece ([from] < 0) get a ring on [to].
class _HintArrowPainter extends CustomPainter {
  const _HintArrowPainter({
    required this.from,
    required this.to,
    required this.sqSize,
    required this.t,
    required this.color,
  });

  final int from;
  final int to;
  final double sqSize;
  final double t;
  final Color color;

  Offset _centerOf(int sq) =>
      Offset((sq % 8 + 0.5) * sqSize, (7 - sq ~/ 8 + 0.5) * sqSize);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..strokeWidth = math.max(3.0, sqSize * 0.12)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (to < 0) return;
    final end = _centerOf(to);
    if (from < 0 || from == to) {
      canvas.drawCircle(end, sqSize * 0.42 * (0.6 + 0.4 * t), paint);
      return;
    }
    final start = _centerOf(from);
    final dir = end - start;
    final len = dir.distance;
    if (len == 0) return;
    final unit = dir / len;
    final head = sqSize * 0.32;
    final tip = start + unit * (len * t);
    final shaftEnd = tip - unit * (head * 0.6);
    canvas.drawLine(start, t < 1 ? tip : shaftEnd, paint);
    if (t >= 0.98) {
      final normal = Offset(-unit.dy, unit.dx);
      final base = end - unit * head;
      final arrow = Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo((base + normal * head * 0.6).dx, (base + normal * head * 0.6).dy)
        ..lineTo((base - normal * head * 0.6).dx, (base - normal * head * 0.6).dy)
        ..close();
      canvas.drawPath(arrow, Paint()..color = color.withValues(alpha: 0.85));
    }
  }

  @override
  bool shouldRepaint(covariant _HintArrowPainter old) =>
      old.t != t || old.from != from || old.to != to || old.color != color;
}
