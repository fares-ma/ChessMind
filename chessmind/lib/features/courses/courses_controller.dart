import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/courses_data.dart';

class CoursesState {
  const CoursesState({
    required this.chapter,
    required this.lesson,
    required this.stepIndex,
    required this.moveCursor,
    required this.position,
    required this.orientation,
    required this.stepCompleted,
    required this.wrongAttempt,
    required this.showHint,
    required this.lastMove,
    this.waitingForOpponent = false,
    this.lessonCompleted = false,
    this.wrongDest,
  });

  final CourseChapter chapter;
  final CourseLesson lesson;
  final int stepIndex;
  final int moveCursor;
  final Position position;
  final Side orientation;
  final bool stepCompleted;
  final bool wrongAttempt;
  final bool showHint;
  final Move? lastMove;
  final bool waitingForOpponent;
  final bool lessonCompleted;
  final Square? wrongDest;

  LessonStep get currentStep => lesson.steps[stepIndex];
  bool get isLastStep => stepIndex >= lesson.steps.length - 1;
  bool get canAdvance => stepCompleted || !currentStep.isInteractive;

  Set<Shape> get shapes {
    final result = <Shape>{};
    for (final sqName in currentStep.highlightSquares) {
      final sq = Square.parse(sqName);
      if (sq != null) {
        result.add(Circle(color: AppColors.sky, orig: sq));
      }
    }
    for (final uci in currentStep.arrows) {
      final m = Move.parse(uci);
      if (m is NormalMove) {
        result.add(Arrow(color: AppColors.amber, orig: m.from, dest: m.to));
      }
    }
    if (showHint &&
        !stepCompleted &&
        currentStep.isInteractive &&
        moveCursor < currentStep.expectedMovesUci.length) {
      final expected = canonicalDisplayNormalMove(
        position,
        Move.parse(currentStep.expectedMovesUci[moveCursor]),
      );
      if (expected != null) {
        result.add(
          Arrow(color: AppColors.emerald, orig: expected.from, dest: expected.to),
        );
      }
    }
    return result;
  }

  Map<Square, Annotation> get annotations {
    if (stepCompleted && lastMove is NormalMove) {
      return {
        landingSquareOf(position, lastMove as NormalMove): const Annotation(
          symbol: '✓',
          color: AppColors.emerald,
        ),
      };
    }
    if (wrongAttempt && wrongDest != null) {
      return {
        wrongDest!: const Annotation(symbol: '✗', color: AppColors.coral),
      };
    }
    return const {};
  }

  CoursesState copyWith({
    CourseChapter? chapter,
    CourseLesson? lesson,
    int? stepIndex,
    int? moveCursor,
    Position? position,
    Side? orientation,
    bool? stepCompleted,
    bool? wrongAttempt,
    bool? showHint,
    Move? lastMove,
    bool clearLastMove = false,
    bool? waitingForOpponent,
    bool? lessonCompleted,
    Square? wrongDest,
    bool clearWrongDest = false,
  }) => CoursesState(
    chapter: chapter ?? this.chapter,
    lesson: lesson ?? this.lesson,
    stepIndex: stepIndex ?? this.stepIndex,
    moveCursor: moveCursor ?? this.moveCursor,
    position: position ?? this.position,
    orientation: orientation ?? this.orientation,
    stepCompleted: stepCompleted ?? this.stepCompleted,
    wrongAttempt: wrongAttempt ?? this.wrongAttempt,
    showHint: showHint ?? this.showHint,
    lastMove: clearLastMove ? null : (lastMove ?? this.lastMove),
    waitingForOpponent: waitingForOpponent ?? this.waitingForOpponent,
    lessonCompleted: lessonCompleted ?? this.lessonCompleted,
    wrongDest: clearWrongDest ? null : (wrongDest ?? this.wrongDest),
  );
}

class CoursesController extends Notifier<CoursesState> {
  int _sessionToken = 0;

  static Move _norm(Position pos, Move m) =>
      m is NormalMove ? pos.normalizeMove(m) : m;

  @override
  CoursesState build() {
    final firstChapter = kCourseChapters.first;
    final firstLesson = firstChapter.lessons.first;
    return _initStep(
      chapter: firstChapter,
      lesson: firstLesson,
      stepIndex: 0,
      lessonCompleted: false,
    );
  }

  CoursesState _initStep({
    required CourseChapter chapter,
    required CourseLesson lesson,
    required int stepIndex,
    required bool lessonCompleted,
  }) {
    final step = lesson.steps[stepIndex];
    final Position pos = Chess.fromSetup(Setup.parseFen(step.fen));
    return CoursesState(
      chapter: chapter,
      lesson: lesson,
      stepIndex: stepIndex,
      moveCursor: 0,
      position: pos,
      orientation: pos.turn,
      stepCompleted: !step.isInteractive,
      wrongAttempt: false,
      showHint: false,
      lastMove: null,
      waitingForOpponent: false,
      lessonCompleted: lessonCompleted,
    );
  }

  void loadLesson(CourseChapter chapter, CourseLesson lesson) {
    _sessionToken++;
    state = _initStep(
      chapter: chapter,
      lesson: lesson,
      stepIndex: 0,
      lessonCompleted: false,
    );
  }

  void retryStep() {
    _sessionToken++;
    state = _initStep(
      chapter: state.chapter,
      lesson: state.lesson,
      stepIndex: state.stepIndex,
      lessonCompleted: state.lessonCompleted,
    );
  }

  void requestHint() {
    if (state.stepCompleted || !state.currentStep.isInteractive) return;
    state = state.copyWith(showHint: true);
  }

  void nextStep() {
    if (!state.canAdvance) return;
    if (state.isLastStep) {
      if (!state.lessonCompleted) {
        _completeCurrentLesson();
      }
      return;
    }
    _sessionToken++;
    state = _initStep(
      chapter: state.chapter,
      lesson: state.lesson,
      stepIndex: state.stepIndex + 1,
      lessonCompleted: state.lessonCompleted,
    );
  }

  Future<void> onUserMove(Move move) async {
    if (state.stepCompleted ||
        state.waitingForOpponent ||
        !state.currentStep.isInteractive) {
      return;
    }
    if (!state.position.isLegal(move)) return;
    final expectedMoves = state.currentStep.expectedMovesUci;
    if (state.moveCursor >= expectedMoves.length) return;

    final playedNorm = _norm(state.position, move);
    final nextAfterUser = state.position.playUnchecked(playedNorm);
    final expectedRaw = Move.parse(expectedMoves[state.moveCursor]);
    final expectedNorm =
        expectedRaw != null ? _norm(state.position, expectedRaw) : null;

    final isCorrect =
        (expectedNorm != null && playedNorm.uci == expectedNorm.uci) ||
        nextAfterUser.isCheckmate;

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    if (!isCorrect) {
      sound.play(
        ChessSoundType.wrong,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      state = state.copyWith(
        wrongAttempt: true,
        wrongDest: playedNorm is NormalMove ? playedNorm.to : null,
      );
      return;
    }

    _playMoveSound(state.position, nextAfterUser, playedNorm, settings);

    final nextCursor = state.moveCursor + 1;
    if (nextCursor >= expectedMoves.length) {
      sound.play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      state = state.copyWith(
        position: nextAfterUser,
        moveCursor: nextCursor,
        lastMove: playedNorm,
        stepCompleted: true,
        wrongAttempt: false,
        showHint: false,
        clearWrongDest: true,
      );
      if (state.isLastStep) {
        _completeCurrentLesson();
      }
      return;
    }

    // Opponent auto-reply after 320ms
    final token = ++_sessionToken;
    state = state.copyWith(
      position: nextAfterUser,
      moveCursor: nextCursor,
      lastMove: playedNorm,
      wrongAttempt: false,
      showHint: false,
      waitingForOpponent: true,
      clearWrongDest: true,
    );

    await Future<void>.delayed(const Duration(milliseconds: 320));
    if (token != _sessionToken) return;

    final replyUci = expectedMoves[nextCursor];
    final replyRaw = Move.parse(replyUci);
    if (replyRaw == null || !state.position.isLegal(replyRaw)) {
      state = state.copyWith(waitingForOpponent: false);
      return;
    }

    final replyNorm = _norm(state.position, replyRaw);
    final afterReply = state.position.playUnchecked(replyNorm);
    _playMoveSound(state.position, afterReply, replyNorm, settings);

    final finalCursor = nextCursor + 1;
    final done = finalCursor >= expectedMoves.length;
    state = state.copyWith(
      position: afterReply,
      moveCursor: finalCursor,
      lastMove: replyNorm,
      waitingForOpponent: false,
      stepCompleted: done,
    );

    if (done && state.isLastStep) {
      _completeCurrentLesson();
    }
  }

  void _completeCurrentLesson() {
    if (state.lessonCompleted) return;
    state = state.copyWith(lessonCompleted: true);
    final statsNotifier = ref.read(userStatsProvider.notifier);
    statsNotifier.markLessonCompleted(
      state.lesson.id,
      xpReward: state.lesson.xpReward,
    );
    if (state.chapter.isCheckpoint) {
      statsNotifier.markCheckpointCompleted(state.chapter.id);
    }
  }

  void _playMoveSound(
    Position before,
    Position after,
    Move move,
    AppSettings settings,
  ) {
    ChessSoundType type = ChessSoundType.move;
    if (after.isCheck) {
      type = ChessSoundType.check;
    } else if (move is NormalMove) {
      final piece = before.board.pieceAt(move.from);
      final isCastle =
          piece?.role == Role.king && (move.from.file - move.to.file).abs() > 1;
      final isCapture =
          before.board.pieceAt(move.to) != null ||
          (piece?.role == Role.pawn && before.epSquare == move.to);
      if (isCastle) {
        type = ChessSoundType.castle;
      } else if (isCapture) {
        type = ChessSoundType.capture;
      }
    }
    ref.read(soundServiceProvider).play(
      type,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
  }
}

final coursesControllerProvider =
    NotifierProvider<CoursesController, CoursesState>(CoursesController.new);
