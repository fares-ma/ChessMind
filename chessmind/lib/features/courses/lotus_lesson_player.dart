import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/audio/voice_coach_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/lotus_courses_loader.dart';
import '../account/guided_coach_plan.dart';
import '../train/ai_coach_sheet.dart';
import '../train/playout_and_position_lab_screen.dart';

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
  late List<LotusCourseSnippet> _snippets;
  bool _loadingSnippets = false;
  late TutorialBoardState _boardState;
  Side _orientation = Side.white;
  Move? _lastMove;
  bool _stepCompleted = false;
  bool _waitingForOpponent = false;
  bool _wrongAttempt = false;
  bool _showHint = false;
  int? _selectedQuizIdx;
  bool _lessonCompleted = false;
  bool _isSpeaking = false;
  int _speakToken = 0;
  int _sessionToken = 0;
  late final VoiceCoachService _voiceCoach;

  @override
  void initState() {
    super.initState();
    _voiceCoach = ref.read(voiceCoachProvider);
    _snippets = widget.lesson.snippets;
    if (_snippets.isEmpty) {
      _loadingSnippets = true;
      _loadLazySnippets();
    } else {
      _initStep(0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = ref.read(settingsProvider);
      ref
          .read(soundServiceProvider)
          .playVoiceClip(
            'lesson_start',
            isArabic: s.isArabic,
            voiceEnabled: s.voiceCoachEnabled,
          )
          .ignore();
    });
  }

  Future<void> _loadLazySnippets() async {
    final loaded = await LotusCoursesDatabase.resolveLessonSnippets(widget.lesson);
    if (!mounted) return;
    setState(() {
      _snippets = loaded;
      _loadingSnippets = false;
      if (_snippets.isNotEmpty) {
        _initStep(0);
      }
    });
  }

  @override
  void dispose() {
    _voiceCoach.stop();
    super.dispose();
  }

  void _speakCurrentStep({bool force = false}) {
    final settings = ref.read(settingsProvider);
    if (!force && (!settings.voiceCoachEnabled || !settings.voiceAutoRead)) {
      return;
    }
    final text = _currentSnippet.comment(settings.isArabic).trim();
    if (text.isEmpty) return;
    final token = ++_speakToken;
    if (mounted) setState(() => _isSpeaking = true);
    _voiceCoach
        .speak(
          text,
          isArabic: settings.isArabic,
          onFinished: () {
            if (mounted && token == _speakToken) {
              setState(() => _isSpeaking = false);
            }
          },
        )
        .then((ok) {
      if (!ok && mounted && token == _speakToken) {
        setState(() => _isSpeaking = false);
      }
    });
  }

  LotusCourseSnippet get _currentSnippet => _snippets[_stepIndex];

  void _initStep(int idx) {
    _sessionToken++;
    _stepIndex = idx;
    _moveCursor = 0;
    _fourTimesCount = 0;
    _waitingForOpponent = false;
    _lastMove = null;
    _wrongAttempt = false;
    _showHint = false;
    _selectedQuizIdx = null;
    final sn = _snippets[idx];
    _boardState = TutorialBoardState.fromFen(sn.fen);
    _orientation = _boardState.sideToMove;
    _stepCompleted = !sn.isInteractive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _speakCurrentStep();
    });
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
    if (_stepCompleted || _waitingForOpponent) return;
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
    final sp = _boardState.standardPosition;
    final matchesExpected = sp != null
        ? isSameMove(sp, move.uci, expectedUci)
        : move.uci == expectedUci;
    if (!matchesExpected) {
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
      _waitingForOpponent = true;
    });

    final token = _sessionToken;
    try {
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
      } else {
        // If dataset opponent move is malformed or unreachable, finish step cleanly.
        sound.play(
          ChessSoundType.correct,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        setState(() {
          _stepCompleted = true;
          _maybeCompleteLesson();
        });
      }
    } finally {
      if (mounted && token == _sessionToken) {
        setState(() => _waitingForOpponent = false);
      }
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
    if (_stepIndex >= _snippets.length - 1 && !_lessonCompleted) {
      _lessonCompleted = true;
      ref.read(userStatsProvider.notifier).markLessonCompleted(
            widget.lesson.id,
            xpReward: widget.lesson.xpReward,
          );
      ref.read(guidedChainProgressProvider.notifier).markDone('guided_lesson');
      final settings = ref.read(settingsProvider);
      ref.read(soundServiceProvider).play(
            ChessSoundType.lessonDone,
            soundEnabled: settings.soundEnabled,
            hapticsEnabled: settings.hapticsEnabled,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    if (_loadingSnippets) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.lesson.title(isAr))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_snippets.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.lesson.title(isAr))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAr
                      ? 'تعذّر تحميل محتوى هذا الدرس حالياً.'
                      : 'Could not load steps for this lesson right now.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    setState(() => _loadingSnippets = true);
                    _loadLazySnippets();
                  },
                  child: Text(isAr ? 'إعادة المحاولة' : 'Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final sn = _currentSnippet;
    final total = _snippets.length;
    final progress = (_stepIndex + (_stepCompleted ? 1 : 0)) / math.max(1, total);

    final playerSide = (_stepCompleted ||
            _waitingForOpponent ||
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

    Widget buildBoard(double size, {bool edgeToEdge = false}) =>
        ChessBoardWrapper(
          size: size,
          edgeToEdge: edgeToEdge,
          gameData: gameData,
          orientation: _orientation,
          boardTheme: settings.boardTheme,
          pieceSet: settings.pieceSet,
          showCoordinates: settings.showCoordinates,
          shapes: _buildShapes(),
          onMove: (m, {viaDragAndDrop}) => _onUserMove(m),
        );

    final bodyText = sn.comment(isAr).trim();
    final displayText = bodyText.isNotEmpty
        ? bodyText
        : (sn.isInteractive
            ? (isAr
                ? 'أوجد النقلة الصحيحة على الرقعة لإكمال هذه الخطوة.'
                : 'Find the correct move on the board to complete this step.')
            : (isAr
                ? 'تأمّل هذا الموقف على الرقعة ثم اضغط التالي للمتابعة.'
                : 'Observe this position on the board, then tap Next to continue.'));

    Widget buildActionAndQuiz({EdgeInsetsGeometry padding = EdgeInsets.zero}) {
      final quiz = sn.quiz;
      return Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (quiz != null) ...[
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
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                if (sn.isInteractive && quiz == null && !_stepCompleted) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final curSettings = ref.read(settingsProvider);
                        ref.read(soundServiceProvider).play(
                              ChessSoundType.hint,
                              soundEnabled: curSettings.soundEnabled,
                              hapticsEnabled: curSettings.hapticsEnabled,
                            );
                        setState(() => _showHint = true);
                      },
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
                              _finishAndAdvance(context, isAr);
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
        ),
      );
    }

    Widget buildControls() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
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
                    displayText,
                    style: const TextStyle(fontSize: 14.5, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          buildActionAndQuiz(),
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
            tooltip: isAr ? 'استكمال الموقف ضد المحرك' : 'Practice in Playout',
            onPressed: _boardState.standardPosition == null
                ? null
                : () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PlayoutScreen(initialFen: _boardState.fen),
                      ),
                    );
                  },
            icon: const Icon(Icons.sports_esports_outlined),
          ),
          IconButton(
            tooltip: isAr ? 'التعليق الصوتي' : 'Voice-over',
            onPressed: () {
              final nextVoice = !settings.voiceCoachEnabled;
              ref.read(settingsProvider.notifier).setVoiceCoachEnabled(nextVoice);
              if (!nextVoice) {
                _speakToken++;
                _voiceCoach.stop();
                setState(() => _isSpeaking = false);
              } else {
                _speakCurrentStep(force: true);
              }
            },
            icon: Icon(
              _isSpeaking
                  ? Icons.stop_circle_outlined
                  : (settings.voiceCoachEnabled
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_outlined),
              color: _isSpeaking ? AppColors.coral : null,
            ),
          ),
          IconButton(
            tooltip: isAr ? 'إظهار الشرح' : 'Show explanation',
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
                .min(constraints.maxWidth, constraints.maxHeight * 0.56)
                .clamp(200.0, 520.0);
            return Column(
              children: [
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  color: _lessonCompleted
                      ? AppColors.emeraldNeon
                      : Theme.of(context).colorScheme.primary,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  _snippetTypeLabel(sn.type, isAr),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              if (sn.type == LotusSnippetType.moveFourTimes) ...[
                                const SizedBox(width: 8),
                                Chip(
                                  label: Text('$_fourTimesCount/4'),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ],
                          ),
                        ),
                        Center(
                          child: buildBoard(boardSize, edgeToEdge: true),
                        ),
                        if (_wrongAttempt && !_stepCompleted)
                          LotusFeedbackBanner(
                            isSuccess: false,
                            text: isAr
                                ? 'نقلة غير صحيحة — حاول مجدداً'
                                : 'Not quite — try again',
                          )
                        else if (_stepCompleted && sn.isInteractive)
                          LotusFeedbackBanner(
                            isSuccess: true,
                            text: isAr ? 'أحسنت!' : 'Well done',
                          ),
                        LotusExplanationBar(text: displayText),
                        buildActionAndQuiz(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  ({LotusCourseChapter chapter, LotusCourseLesson lesson})? _findNextLesson() {
    final chapterLessons = widget.chapter.allLessons;
    final curIdx = chapterLessons.indexWhere((l) => l.id == widget.lesson.id);
    if (curIdx >= 0 && curIdx + 1 < chapterLessons.length) {
      return (chapter: widget.chapter, lesson: chapterLessons[curIdx + 1]);
    }
    final db = ref.read(lotusCoursesDatabaseProvider).value;
    if (db != null) {
      final chIdx = db.chapters
          .indexWhere((c) => c.chapterId == widget.chapter.chapterId);
      if (chIdx >= 0 && chIdx + 1 < db.chapters.length) {
        final nextCh = db.chapters[chIdx + 1];
        if (nextCh.allLessons.isNotEmpty) {
          return (chapter: nextCh, lesson: nextCh.allLessons.first);
        }
      }
    }
    return null;
  }

  void _finishAndAdvance(BuildContext context, bool isAr) {
    _maybeCompleteLesson();
    final next = _findNextLesson();
    final stats = ref.read(userStatsProvider);
    final streak = stats.effectiveForgivingStreak;
    final streakLabelAr = streak == 1
        ? 'سلسلتك يوم واحد'
        : streak == 2
            ? 'سلسلتك يومان'
            : (streak >= 3 && streak <= 10
                ? 'سلسلتك $streak أيام'
                : 'سلسلتك $streak يوماً');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 6, 22, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: AppColors.emerald,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'أحسنت! اكتمل الدرس' : 'Lesson Complete!',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      Text(
                        isAr
                            ? '+${widget.lesson.xpReward} XP • $streakLabelAr'
                            : '+${widget.lesson.xpReward} XP • $streak-day streak',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(ctx).hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (next != null) ...[
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => LotusLessonPlayerPage(
                        chapter: next.chapter,
                        lesson: next.lesson,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                label: Text(
                  isAr
                      ? 'الدرس التالي: ${next.lesson.title(true)}'
                      : 'Next: ${next.lesson.title(false)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (_boardState.standardPosition != null) ...[
              OutlinedButton.icon(
                onPressed: () {
                  final fen = _boardState.fen;
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlayoutScreen(initialFen: fen),
                    ),
                  );
                },
                icon: const Icon(Icons.sports_esports_outlined, size: 18),
                label: Text(
                  isAr ? 'استكمال الموقف ضد المحرك' : 'Play out position',
                ),
              ),
              const SizedBox(height: 6),
            ],
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).pop();
              },
              child: Text(isAr ? 'العودة إلى السلم' : 'Back to Ladder'),
            ),
          ],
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
