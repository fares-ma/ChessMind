import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/session_summary_dialog.dart';
import '../../data/lotus_courses_loader.dart';
import '../train/ai_coach_sheet.dart';

/// Interactive Lotus Lesson Player supporting all 7 snippet types:
/// `lesson` (with optional MCQ quiz), `key_position`, `playable_exercise`,
/// `puzzle`, `move_to_play`, `move_to_square`, and `move_four_times`.
class LotusLessonPlayerPage extends ConsumerStatefulWidget {
  const LotusLessonPlayerPage({
    super.key,
    required this.chapter,
    required this.lesson,
  });

  final LotusCourseChapter chapter;
  final LotusCourseLesson lesson;

  @override
  ConsumerState<LotusLessonPlayerPage> createState() =>
      _LotusLessonPlayerPageState();
}

class _LotusLessonPlayerPageState extends ConsumerState<LotusLessonPlayerPage> {
  int _stepIndex = 0;
  int _moveCursor = 0;
  int _fourTimesCount = 0;
  late TutorialBoardState _boardState;
  Side _orientation = Side.white;
  Move? _lastMove;
  bool _stepCompleted = false;
  bool _wrongAttempt = false;
  bool _showHint = false;
  int? _selectedQuizIdx;
  bool _lessonCompleted = false;
  int _sessionToken = 0;

  @override
  void initState() {
    super.initState();
    _initStep(0);
  }

  LotusCourseSnippet get _currentSnippet => widget.lesson.snippets[_stepIndex];

  void _initStep(int idx) {
    _sessionToken++;
    _stepIndex = idx;
    _moveCursor = 0;
    _fourTimesCount = 0;
    _lastMove = null;
    _wrongAttempt = false;
    _showHint = false;
    _selectedQuizIdx = null;
    final sn = widget.lesson.snippets[idx];
    _boardState = TutorialBoardState.fromFen(sn.fen);
    _orientation = _boardState.sideToMove;
    _stepCompleted = !sn.isInteractive;
  }

  Set<Shape> _buildShapes() {
    final sn = _currentSnippet;
    final res = <Shape>{};
    for (final e in sn.circles.entries) {
      final sq = Square.parse(e.key);
      if (sq != null) {
        res.add(
          Circle(color: LotusCoursesDatabase.shapeColor(e.value), orig: sq),
        );
      }
    }
    for (final e in sn.arrows.entries) {
      final m = Move.parse(e.key);
      if (m is NormalMove) {
        res.add(
          Arrow(
            color: LotusCoursesDatabase.shapeColor(e.value),
            orig: m.from,
            dest: m.to,
          ),
        );
      }
    }
    if (_showHint &&
        !_stepCompleted &&
        _moveCursor < sn.movesUci.length) {
      final exp = Move.parse(sn.movesUci[_moveCursor]);
      if (exp is NormalMove) {
        res.add(
          Arrow(color: AppColors.emeraldNeon, orig: exp.from, dest: exp.to),
        );
      }
    }
    return res;
  }

  Future<void> _onUserMove(Move move) async {
    if (_stepCompleted) return;
    final sn = _currentSnippet;
    if (sn.type == LotusSnippetType.lesson && sn.quiz != null) return;
    if (!_boardState.isLegalMove(move)) return;

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    if (sn.type == LotusSnippetType.moveFourTimes) {
      final nextBoard = _boardState.playMove(
        move,
        keepSideIfOpponentHasNoPieces: true,
      );
      final nextCount = _fourTimesCount + 1;
      final done = nextCount >= 4;
      sound.play(
        done ? ChessSoundType.correct : ChessSoundType.move,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {
        _boardState = nextBoard;
        _lastMove = move;
        _fourTimesCount = nextCount;
        _wrongAttempt = false;
        if (done) {
          _stepCompleted = true;
          _maybeCompleteLesson();
        }
      });
      return;
    }

    if (sn.type == LotusSnippetType.moveToSquare && sn.movesUci.isEmpty) {
      final nm = move as NormalMove;
      final destName = nm.to.name;
      if (sn.circles.containsKey(destName)) {
        final nextBoard = _boardState.playMove(move);
        sound.play(
          ChessSoundType.correct,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        setState(() {
          _boardState = nextBoard;
          _lastMove = move;
          _wrongAttempt = false;
          _stepCompleted = true;
          _maybeCompleteLesson();
        });
      } else {
        sound.play(
          ChessSoundType.wrong,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        setState(() => _wrongAttempt = true);
      }
      return;
    }

    // Playable exercise / puzzle / key_position / move_to_play
    final expectedList = sn.movesUci;
    if (expectedList.isEmpty) {
      final nextBoard = _boardState.playMove(move);
      sound.play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {
        _boardState = nextBoard;
        _lastMove = move;
        _stepCompleted = true;
        _wrongAttempt = false;
        _maybeCompleteLesson();
      });
      return;
    }

    final expectedUci = expectedList[_moveCursor.clamp(0, expectedList.length - 1)];
    if (move.uci != expectedUci) {
      sound.play(
        ChessSoundType.wrong,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() => _wrongAttempt = true);
      return;
    }

    var nextBoard = _boardState.playMove(move);
    var nextCursor = _moveCursor + 1;
    var lastMv = move;

    if (nextCursor >= expectedList.length) {
      sound.play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {
        _boardState = nextBoard;
        _lastMove = lastMv;
        _moveCursor = nextCursor;
        _wrongAttempt = false;
        _stepCompleted = true;
        _maybeCompleteLesson();
      });
      return;
    }

    sound.play(
      ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    setState(() {
      _boardState = nextBoard;
      _lastMove = lastMv;
      _moveCursor = nextCursor;
      _wrongAttempt = false;
    });

    final token = _sessionToken;
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (!mounted || token != _sessionToken) return;

    final oppMove = Move.parse(expectedList[nextCursor]);
    if (oppMove != null && nextBoard.isLegalMove(oppMove)) {
      nextBoard = nextBoard.playMove(oppMove);
      nextCursor++;
      lastMv = oppMove;
      final done = nextCursor >= expectedList.length;
      sound.play(
        done ? ChessSoundType.correct : ChessSoundType.move,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {
        _boardState = nextBoard;
        _lastMove = lastMv;
        _moveCursor = nextCursor;
        if (done) {
          _stepCompleted = true;
          _maybeCompleteLesson();
        }
      });
    }
  }

  void _onSelectQuizOption(int idx) {
    final quiz = _currentSnippet.quiz;
    if (quiz == null || _stepCompleted) return;
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    final isCorrect = idx >= 0 &&
        idx < quiz.optionsEn.length &&
        idx == quiz.correctOptionIndex;

    sound.play(
      isCorrect ? ChessSoundType.correct : ChessSoundType.wrong,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    setState(() {
      _selectedQuizIdx = idx;
      _wrongAttempt = !isCorrect;
      if (isCorrect) {
        _stepCompleted = true;
        _maybeCompleteLesson();
      }
    });
  }

  void _maybeCompleteLesson() {
    if (_stepIndex >= widget.lesson.snippets.length - 1 && !_lessonCompleted) {
      _lessonCompleted = true;
      ref.read(userStatsProvider.notifier).markLessonCompleted(
            widget.lesson.id,
            xpReward: widget.lesson.xpReward,
          );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        SessionSummaryDialog.show(
          context,
          ref,
          titleAr: 'أحسنت! اكتمل الدرس بنجاح',
          titleEn: 'Lesson Completed!',
          xpEarned: widget.lesson.xpReward,
          subtitleAr: widget.lesson.title(true),
          subtitleEn: widget.lesson.title(false),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final sn = _currentSnippet;
    final total = widget.lesson.snippets.length;
    final progress = (_stepIndex + (_stepCompleted ? 1 : 0)) / math.max(1, total);

    final playerSide = (_stepCompleted ||
            (sn.type == LotusSnippetType.lesson && sn.quiz != null) ||
            !sn.isInteractive)
        ? PlayerSide.none
        : (_boardState.sideToMove == Side.white
            ? PlayerSide.white
            : PlayerSide.black);

    final gameData = GameData(
      playerSide: playerSide,
      sideToMove: _boardState.sideToMove,
      validMoves:
          playerSide == PlayerSide.none ? const {} : _boardState.validMoves,
      fen: _boardState.fen,
      kingSquareInCheck: (_boardState.standardPosition?.isCheck ?? false)
          ? _boardState.standardPosition!.board.kingOf(_boardState.sideToMove)
          : null,
      lastMove: _lastMove,
    );

    Widget buildBoard(double size) => ChessBoardWrapper(
          size: size,
          gameData: gameData,
          orientation: _orientation,
          boardTheme: settings.boardTheme,
          pieceSet: settings.pieceSet,
          showCoordinates: settings.showCoordinates,
          shapes: _buildShapes(),
          onMove: (m, {viaDragAndDrop}) => _onUserMove(m),
        );

    Widget buildControls() {
      final quiz = sn.quiz;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              color: _lessonCompleted ? AppColors.emeraldNeon : AppColors.emerald,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: _stepCompleted
                    ? AppColors.emerald
                    : (_wrongAttempt ? AppColors.coral : AppColors.sky)
                        .withValues(alpha: 0.6),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _stepCompleted
                            ? Icons.check_circle_rounded
                            : (_wrongAttempt
                                ? Icons.error_outline_rounded
                                : Icons.psychology_rounded),
                        color: _stepCompleted
                            ? AppColors.emerald
                            : (_wrongAttempt ? AppColors.coral : AppColors.sky),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _snippetTypeLabel(sn.type, isAr),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                      if (sn.type == LotusSnippetType.moveFourTimes) ...[
                        const Spacer(),
                        Chip(
                          label: Text('$_fourTimesCount/4'),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    sn.comment(isAr),
                    style: const TextStyle(fontSize: 14.5, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
          if (quiz != null) ...[
            const SizedBox(height: 12),
            ...List.generate(quiz.options(isAr).length, (idx) {
              final opt = quiz.options(isAr)[idx];
              final isSelected = _selectedQuizIdx == idx;
              final isRight = idx == quiz.correctOptionIndex;
              Color border = Theme.of(context).dividerColor;
              Color bg = Theme.of(context).colorScheme.surface;
              if (isSelected) {
                border = isRight ? AppColors.emerald : AppColors.coral;
                bg = border.withValues(alpha: 0.14);
              } else if (_stepCompleted && isRight) {
                border = AppColors.emerald;
                bg = AppColors.emerald.withValues(alpha: 0.12);
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _onSelectQuizOption(idx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: border, width: 1.4),
                    ),
                    child: Text(
                      opt,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (sn.isInteractive && quiz == null && !_stepCompleted) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _showHint = true),
                    icon: const Icon(Icons.lightbulb_outline_rounded),
                    label: Text(s.hint),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: !_stepCompleted
                      ? null
                      : () {
                          if (_stepIndex < total - 1) {
                            setState(() => _initStep(_stepIndex + 1));
                          } else {
                            _maybeCompleteLesson();
                            Navigator.of(context).pop();
                          }
                        },
                  icon: Icon(
                    _stepIndex < total - 1
                        ? Icons.arrow_forward_rounded
                        : Icons.done_all_rounded,
                  ),
                  label: Text(
                    _stepIndex < total - 1
                        ? (isAr ? 'التالي' : 'Next')
                        : (isAr ? 'إنهاء الدرس' : 'Finish Lesson'),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.lesson.title(isAr),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'اسأل المدرب الذكي ✨' : 'Ask AI Coach',
            onPressed: () {
              AiCoachSheet.show(
                context,
                positionContext: AiCoachPositionContext(
                  fen: _boardState.fen,
                  bestMoveSan: sn.movesUci.isNotEmpty ? sn.movesUci.first : null,
                  isArabic: isAr,
                ),
              );
            },
            icon: const Icon(Icons.auto_awesome_rounded, color: AppColors.iosBlue),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Center(
              child: Chip(
                label: Text('${_stepIndex + 1}/$total'),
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
                  .min(constraints.maxHeight - 24, constraints.maxWidth * 0.52)
                  .clamp(220.0, 620.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: boardSize + 24,
                    child: Center(child: buildBoard(boardSize)),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: buildControls(),
                    ),
                  ),
                ],
              );
            }

            final boardSize = math
                .min(constraints.maxWidth - 24, constraints.maxHeight * 0.48)
                .clamp(200.0, 440.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              child: Column(
                children: [
                  Center(child: buildBoard(boardSize)),
                  const SizedBox(height: 12),
                  buildControls(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String _snippetTypeLabel(LotusSnippetType type, bool isAr) {
    switch (type) {
      case LotusSnippetType.lesson:
        return isAr ? 'شرح تفاعلي' : 'Lesson';
      case LotusSnippetType.keyPosition:
        return isAr ? 'موقف مفتاحي' : 'Key Position';
      case LotusSnippetType.playableExercise:
        return isAr ? 'تمرين عملي' : 'Playable Exercise';
      case LotusSnippetType.puzzle:
        return isAr ? 'لغز تطبيقي' : 'Puzzle';
      case LotusSnippetType.moveToPlay:
        return isAr ? 'نفّذ النقلة' : 'Move to Play';
      case LotusSnippetType.moveToSquare:
        return isAr ? 'انتقل إلى المربع' : 'Move to Square';
      case LotusSnippetType.moveFourTimes:
        return isAr ? 'حرّك القطعة 4 مرات' : 'Move 4 Times';
    }
  }
}
