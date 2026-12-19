import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../data/courses_data.dart';
import 'courses_controller.dart';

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
