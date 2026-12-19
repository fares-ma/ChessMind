import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/audio/voice_coach_service.dart';
import '../../core/coach/coach_phrases.dart';
import '../../core/coach/graded_hints.dart';
import '../../core/coach/inline_what_if_controller.dart';
import '../../core/coach/refutation.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/lotus_courses_loader.dart';
import '../account/guided_coach_plan.dart';
import 'lesson_exercise_logic.dart';
import 'lesson_playout_logic.dart';
import 'lesson_snippet_rules.dart';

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
  List<SnippetSpec> _specs = const [];
  bool _loadingSnippets = false;
  late ExerciseBoard _ex;
  late TutorialBoardState _boardState;
  Side _orientation = Side.white;

  /// Whether the current step needs (and can accept) a learner action.
  bool _interactive = false;

  /// Green-arrow answers for `move_to_play` / `key_position`.
  List<NormalMove> _answerMoves = const [];

  /// `key_position`: answer arrows are hidden until solved or "Show".
  bool _revealAnswer = false;

  /// `move_to_square` route drill state.
  MoveToSquareTask? _mts;
  Square? _mtsPiece;
  int _mtsMovesUsed = 0;

  /// Custom coach line for the "wrong" banner (null = generic message).
  CoachLine? _wrongLine;

  /// Wrong-move explanation: the board shows the learner's move and the
  /// opponent's refutation; "Try again" restores [_wrongBefore].
  ExerciseBoard? _wrongBefore;
  Move? _wrongLastMoveBefore;
  int _wrongToken = 0;
  Move? _lastMove;
  bool _stepCompleted = false;
  bool _waitingForOpponent = false;
  bool _wrongAttempt = false;
  /// Graded hint stage of the current step: 0 none, 1 idea, 2 piece, 3 move.
  int _hintStage = 0;

  /// Highest hint stage used per exercise step (lesson XP grading).
  final Map<int, int> _stepHintStages = {};

  /// Exercise steps whose hints count for scoring.
  final Set<int> _scoredSteps = {};

  /// XP granted when this lesson was completed in this session.
  int? _lessonXpAwarded;
  int? _selectedQuizIdx;
  bool _lessonCompleted = false;

  /// The lesson was already finished before this session (replay: no XP).
  bool _wasCompletedBefore = false;

  /// `playable_exercise`: play the position out against the engine.
  PlayoutGoal? _playout;
  int _playoutMoves = 0;
  bool _engineThinking = false;
  WhatIfState? _whatIf;
  int _whatIfToken = 0;

  void _resetWhatIf() {
    _whatIfToken++;
    _whatIf = null;
  }

  Future<void> _onWhatIfMove(Move move) async {
    final stdPos = _boardState.standardPosition;
    if (stdPos == null) return;
    final basePos =
        _whatIf?.active == true ? _whatIf!.currentPosition : stdPos;
    if (!basePos.isLegal(move)) return;
    final anchorFen =
        _whatIf?.active == true ? _whatIf!.anchorFen : stdPos.fen;
    final prevBranch =
        _whatIf?.active == true ? _whatIf!.branchMoves : const <Move>[];
    final token = ++_whatIfToken;
    final after = basePos.playUnchecked(move);
    setState(() {
      _whatIf = WhatIfState(
        active: true,
        anchorFen: anchorFen,
        currentPosition: after,
        branchMoves: [...prevBranch, move],
        lastMove: move,
        thinking: true,
      );
    });
    final res = await InlineWhatIfService.evaluateUserBranch(
      currentPos: basePos,
      anchorFen: anchorFen,
      previousBranch: prevBranch,
      userMove: move,
      engine: ref.read(chessEngineProvider),
    );
    if (!mounted || token != _whatIfToken) return;
    setState(() => _whatIf = res);
  }
  PlayoutVerdict? _playoutFailure;
  PlayoutReason? _playoutSuccess;
  bool _hintLoading = false;
  final List<String> _playoutKeys = [];
  NormalMove? _engineHint;

  /// Engine mate distance (side to move) behind [_engineHint], if any.
  int? _engineHintMate;

  bool _isSpeaking = false;
  bool _lessonMuted = false;
  int _speakToken = 0;
  bool _firstNarration = true;
  int _sessionToken = 0;
  late final VoiceCoachService _voiceCoach;

  @override
  void initState() {
    super.initState();
    _voiceCoach = ref.read(voiceCoachProvider);
    // Greeting cue first (registered before the first step's narration
    // callback): the first narration waits for it to finish instead of
    // cutting it off (CuePolicy.waitForCue in _speakCurrentStep).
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
    final initSettings = ref.read(settingsProvider);
    _lessonMuted =
        !(initSettings.voiceCoachEnabled && initSettings.voiceAutoRead);
    _wasCompletedBefore = ref
        .read(userStatsProvider)
        .completedLessonIds
        .contains(widget.lesson.id);
    _setSnippets(widget.lesson.snippets);
    if (_snippets.isEmpty) {
      _loadingSnippets = true;
      _loadLazySnippets();
    } else {
      _initStep(0);
    }
  }

  Future<void> _loadLazySnippets() async {
    final loaded = await LotusCoursesDatabase.resolveLessonSnippets(widget.lesson);
    if (!mounted) return;
    setState(() {
      _setSnippets(loaded);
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
    if (!force &&
        (_lessonMuted ||
            !settings.voiceCoachEnabled ||
            !settings.voiceAutoRead)) {
      return;
    }
    // Read exactly what the explanation bar shows (incl. the fallback /
    // goal text of steps without a comment).
    final text = _displayText(settings.isArabic).trim();
    if (text.isEmpty) return;
    final token = ++_speakToken;
    if (mounted) setState(() => _isSpeaking = true);
    final cuePolicy =
        _firstNarration ? CuePolicy.waitForCue : CuePolicy.interrupt;
    _firstNarration = false;
    _voiceCoach
        .speak(
          text,
          isArabic: settings.isArabic,
          cuePolicy: cuePolicy,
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

  /// Text of the explanation bar for the current step.
  String _displayText(bool isAr) {
    final playout = _playout;
    if (playout != null) return _playoutGoalText(playout, isAr);
    final bodyText = _currentSnippet.comment(isAr).trim();
    if (bodyText.isNotEmpty) return bodyText;
    if (_isKeyPositionExercise) {
      return isAr
          ? 'موقف مفتاحي: أوجد أفضل نقلة. اضغط «إظهار» إن احتجت المساعدة.'
          : 'Key position: find the best move. Tap Show if you get stuck.';
    }
    final mts = _mts;
    if (_interactive && mts != null) {
      final n = mts.minMoves ?? 0;
      final ar = n == 1
          ? 'بنقلة واحدة'
          : (n == 2 ? 'بنقلتين' : 'خلال $n نقلات');
      return isAr
          ? 'أوصل قطعتك إلى المربع المحدّد بالدائرة $ar.'
          : 'Bring your piece to the circled square in $n ${n == 1 ? 'move' : 'moves'}.';
    }
    if (_interactive && _currentSnippet.type == LotusSnippetType.moveFourTimes) {
      return isAr
          ? 'حرّك قطعتك أربع مرات إلى أي مربعات تريدها.'
          : 'Move your piece four times, anywhere you like.';
    }
    if (_interactive && _answerMoves.isNotEmpty) {
      return isAr
          ? 'العب النقلة التي يشير إليها السهم الأخضر.'
          : 'Play the move shown by the green arrow.';
    }
    if (_interactive) {
      return isAr
          ? 'أوجد النقلة الصحيحة على الرقعة لإكمال هذه الخطوة.'
          : 'Find the correct move on the board to complete this step.';
    }
    return isAr
        ? 'تأمّل هذا الموقف على الرقعة ثم اضغط التالي للمتابعة.'
        : 'Observe this position on the board, then tap Next to continue.';
  }

  static String _playoutGoalText(PlayoutGoal g, bool isAr) {
    final n = g.moveLimit;
    switch (g.kind) {
      case PlayoutGoalKind.mate:
        return isAr
            ? 'العب الموقف حتى النهاية ضد المحرك: أجبر ملكه على كش مات خلال $n نقلة.'
            : "Play it out against the engine: checkmate its king within $n moves.";
      case PlayoutGoalKind.promote:
        return isAr
            ? 'العب الموقف ضد المحرك: رقِّ أحد بيادقك إلى وزير (أو اكسب بكش مات) خلال $n نقلة.'
            : 'Play it out against the engine: promote a pawn (or deliver mate) within $n moves.';
      case PlayoutGoalKind.advantage:
        return isAr
            ? 'أنت متقدّم في القطع. حافظ على تفوّقك $n نقلة دون أن تخسر قطعاً، أو اكسب بكش مات.'
            : 'You are ahead in material. Keep your lead for $n moves without dropping pieces, or deliver mate.';
      case PlayoutGoalKind.hold:
        return isAr
            ? 'دافع بدقّة: اصمد $n نقلة دون خسارة مادية. التعادل يُعدّ نجاحاً.'
            : 'Defend accurately: hold for $n moves without losing material. A draw counts as a success.';
    }
  }

  static CoachLine _playoutReasonLine(PlayoutReason r) => switch (r) {
        PlayoutReason.checkmate => CoachPhrases.playoutCheckmate,
        PlayoutReason.promoted => CoachPhrases.playoutPromoted,
        PlayoutReason.keptAdvantage => CoachPhrases.playoutKeptAdvantage,
        PlayoutReason.heldPosition => CoachPhrases.playoutHeld,
        PlayoutReason.drawHeld => CoachPhrases.playoutDrawHeld,
        PlayoutReason.gotMated => CoachPhrases.playoutGotMated,
        PlayoutReason.drawn => CoachPhrases.playoutDrawn,
        PlayoutReason.lostMaterial => CoachPhrases.playoutLostMaterial,
        PlayoutReason.pawnsLost => CoachPhrases.playoutPawnsLost,
        PlayoutReason.tooSlow => CoachPhrases.playoutTooSlow,
        PlayoutReason.none => const CoachLine(fusha: '', en: ''),
      };

  void _setSnippets(List<LotusCourseSnippet> snippets) {
    _snippets = snippets;
    _specs = [for (final s in snippets) snippetSpecOf(s)];
    // Fixed orientation for the whole lesson (the learner's side) instead of
    // flipping with the side to move on every snippet.
    _orientation = lessonOrientation(_specs);
  }

  void _setBoard(ExerciseBoard board) {
    _ex = board;
    _boardState = TutorialBoardState(
      fen: board.fen,
      sideToMove: board.turn,
      validMoves: board.moves,
      standardPosition: board.position,
      isTutorialKingless: board.isTutorial,
    );
  }

  void _initStep(int idx) {
    _sessionToken++;
    _stepIndex = idx;
    _moveCursor = 0;
    _fourTimesCount = 0;
    _waitingForOpponent = false;
    _lastMove = null;
    _wrongAttempt = false;
    _resetWhatIf();
    _wrongLine = null;
    _wrongBefore = null;
    _wrongLastMoveBefore = null;
    _wrongReply = null;
    _wrongToken++;
    _hintStage = 0;
    _revealAnswer = false;
    _selectedQuizIdx = null;
    _mts = null;
    _mtsPiece = null;
    _mtsMovesUsed = 0;
    _answerMoves = const [];
    _playout = null;
    _playoutMoves = 0;
    _engineThinking = false;
    _playoutFailure = null;
    _playoutSuccess = null;
    _hintLoading = false;
    _playoutKeys.clear();
    _engineHint = null;
    _engineHintMate = null;
    final sn = _snippets[idx];
    final spec = _specs[idx];
    _setBoard(ExerciseBoard.fromFen(sn.fen));
    // Safety valve: a step the learner cannot finish (bad data) is shown as
    // a passive slide instead of softlocking the lesson.
    _interactive = snippetIsInteractive(spec) && snippetIsCompletable(spec);
    final startPos = _ex.position;
    if (_interactive &&
        sn.type == LotusSnippetType.playableExercise &&
        sn.movesUci.isEmpty &&
        startPos != null &&
        !startPos.isGameOver) {
      _playout = PlayoutGoal.forPosition(startPos);
      _playoutKeys.add(repetitionKey(startPos));
    }
    if (_interactive && sn.movesUci.isEmpty) {
      if (sn.type == LotusSnippetType.moveToSquare) {
        final task = MoveToSquareTask.fromSnippet(sn.fen, sn.circles);
        if (task.targets.isNotEmpty) {
          _mts = task;
          _mtsPiece = task.pieceSquare;
        }
      } else if (sn.type == LotusSnippetType.moveToPlay ||
          sn.type == LotusSnippetType.keyPosition) {
        _answerMoves = legalAnswerMoves(spec);
      }
    }
    _stepCompleted = !_interactive;
    if (_hintsAvailable) _scoredSteps.add(idx);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _speakCurrentStep();
    });
  }

  /// Graded hints apply to steps with something to find (not quizzes, not
  /// "move four times", not move_to_play whose green arrow already shows it).
  bool get _hintsAvailable {
    if (!_interactive) return false;
    final sn = _currentSnippet;
    if (sn.quiz != null) return false;
    if (sn.type == LotusSnippetType.moveFourTimes) return false;
    if (sn.type == LotusSnippetType.moveToPlay &&
        sn.movesUci.isEmpty &&
        _answerMoves.isNotEmpty) {
      return false;
    }
    return true;
  }

  bool get _isKeyPositionExercise =>
      _currentSnippet.type == LotusSnippetType.keyPosition &&
      _interactive &&
      _currentSnippet.movesUci.isEmpty;

  /// Next move to suggest for the hint, depending on the exercise type.
  NormalMove? _hintMove() {
    if (_playout != null) return _engineHint;
    final sn = _currentSnippet;
    if (_moveCursor < sn.movesUci.length) {
      final exp = Move.parse(sn.movesUci[_moveCursor]);
      return exp is NormalMove ? exp : null;
    }
    final mts = _mts;
    if (mts != null) {
      final route = MoveToSquareTask.shortestRoute(_ex, _mtsPiece, mts.targets);
      return (route == null || route.isEmpty) ? null : route.first;
    }
    return _answerMoves.isEmpty ? null : _answerMoves.first;
  }

  Set<Shape> _buildShapes() {
    final sn = _currentSnippet;
    final res = <Shape>{};
    if (_wrongBefore != null) {
      // Wrong-move explanation: only the refutation arrow is meaningful.
      final r = _wrongReply;
      return {
        if (r != null) Arrow(color: AppColors.coral, orig: r.from, dest: r.to),
      };
    }
    // Key positions are "find the move" exercises: the arrows (and circles,
    // which mark the piece/target) are the answer key, so keep them hidden
    // until the learner solves it or taps "Show".
    if (_isKeyPositionExercise && !_stepCompleted && !_revealAnswer) {
      final exp = _hintStage >= 2 ? _hintMove() : null;
      if (exp != null) res.add(Circle(color: AppColors.amber, orig: exp.from));
      return res;
    }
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
      // Once the learner has moved, an arrow whose start square is now empty
      // is stale (it still pointed at the move just played).
      if (m is NormalMove &&
          _lastMove != null &&
          _ex.board.pieceAt(m.from) == null) {
        continue;
      }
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
    if (_hintStage >= 2 && !_stepCompleted && !_isKeyPositionExercise) {
      final exp = _hintMove();
      if (exp != null) {
        res.add(
          _hintStage >= 3
              ? Arrow(color: AppColors.emeraldNeon, orig: exp.from, dest: exp.to)
              : Circle(color: AppColors.amber, orig: exp.from),
        );
      }
    }
    return res;
  }

  /// The opponent's refutation currently shown on the board.
  NormalMove? _wrongReply;

  /// Text of the current graded hint stage (null when none is shown).
  String? _hintText(AppSettings settings) {
    if (_hintStage <= 0 || _stepCompleted || _wrongBefore != null) return null;
    final exp = _hintMove();
    final pos = _ex.position;
    final mts = _mts;
    HintIdea idea;
    if (mts != null) {
      final route = MoveToSquareTask.shortestRoute(_ex, _mtsPiece, mts.targets);
      idea = route == null || route.isEmpty
          ? const HintIdea(HintIdeaKind.neutral, CoachPhrases.ideaNeutral)
          : HintIdea(HintIdeaKind.route, CoachPhrases.ideaRoute(route.length));
    } else {
      idea = exerciseHintIdea(
        pos: pos,
        expected: exp,
        engineMateIn: _engineHintMate,
      );
    }
    if (exp == null) return idea.line.of(settings);
    if (pos == null) {
      // Tutorial (kingless) board: no SAN, but the piece and squares are facts.
      if (_hintStage == 1) return idea.line.of(settings);
      final role = _ex.board.roleAt(exp.from);
      if (_hintStage == 2) {
        return role == null
            ? idea.line.of(settings)
            : CoachPhrases.hintPiece(role).of(settings);
      }
      return CoachPhrases.hintMove('${exp.from.name}-${exp.to.name}')
          .of(settings);
    }
    return hintStageLine(
      stage: _hintStage,
      idea: idea,
      pos: pos,
      expected: exp,
    ).of(settings);
  }

  void _playSound(ChessSoundType type) {
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          type,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
  }

  void _markWrong([CoachLine? line]) {
    _playSound(ChessSoundType.wrong);
    setState(() {
      _wrongAttempt = true;
      _wrongLine = line;
    });
  }

  /// Shows why [move] fails: the learner's move, then the opponent's
  /// refutation (verified facts / engine reply), then "Try again".
  Future<void> _explainWrongMove(NormalMove move) async {
    final pos = _ex.position;
    if (pos == null) {
      _markWrong();
      return;
    }
    final before = _ex;
    final afterBoard = _ex.play(move);
    final token = ++_wrongToken;
    _playSound(ChessSoundType.wrong);
    setState(() {
      _wrongBefore = before;
      _wrongLastMoveBefore = _lastMove;
      _setBoard(afterBoard);
      _lastMove = move;
      _wrongReply = null;
      _wrongAttempt = true;
      _wrongLine = CoachPhrases.checkingReply;
      _hintStage = 0;
    });
    final started = DateTime.now();
    String? replyUci;
    int? moverScore;
    final afterPos = afterBoard.position;
    if (afterPos != null && !afterPos.isGameOver) {
      try {
        final engine = ref.read(chessEngineProvider);
        final ev = await engine
            .evaluate(
              afterPos.fen,
              depth: engine.isNativeStockfish ? 12 : 8,
              moveTimeMs: engine.isNativeStockfish ? 350 : 600,
            )
            .timeout(const Duration(seconds: 6));
        replyUci = ev.bestMoveUci ?? (ev.pv.isNotEmpty ? ev.pv.first : null);
        moverScore = moverScoreFromWhiteView(
          mover: pos.turn,
          centipawns: ev.centipawns,
          mateIn: ev.mateIn,
        );
      } catch (_) {
        // No engine: verified facts only.
      }
    }
    final fb = analyzeWrongMove(
      pos,
      move,
      engineReplyUci: replyUci,
      moverScoreCp: moverScore,
    );
    final elapsed = DateTime.now().difference(started);
    const minShow = Duration(milliseconds: 450);
    if (elapsed < minShow) await Future<void>.delayed(minShow - elapsed);
    if (!mounted || token != _wrongToken || _wrongBefore == null) return;
    final reply = fb.refutation?.reply;
    if (reply != null) {
      _playSound(
        reply.isCapture
            ? ChessSoundType.capture
            : (reply.givesCheck ? ChessSoundType.check : ChessSoundType.move),
      );
    }
    setState(() {
      _wrongLine = fb.line;
      if (reply != null) {
        _setBoard(afterBoard.play(reply.move));
        _lastMove = reply.move;
        _wrongReply = reply.move;
      }
    });
  }

  /// Leaves the wrong-move explanation and restores the position.
  void _retryAfterWrong() {
    final before = _wrongBefore;
    if (before == null) return;
    _wrongToken++;
    setState(() {
      _setBoard(before);
      _lastMove = _wrongLastMoveBefore;
      _wrongBefore = null;
      _wrongLastMoveBefore = null;
      _wrongReply = null;
      _wrongAttempt = false;
      _wrongLine = null;
    });
  }

  /// Graded hint button: idea → piece → move.
  Future<void> _onHintPressed() async {
    if (_stepCompleted || _hintStage >= kMaxHintStage) return;
    if (_wrongBefore != null) _retryAfterWrong();
    if (_playout != null && _engineHint == null) {
      await _requestPlayoutHint();
      if (!mounted || _engineHint == null) return;
    }
    if (_hintMove() == null && _mts == null) {
      _markWrong(CoachPhrases.noHint);
      return;
    }
    _playSound(ChessSoundType.hint);
    setState(() {
      _hintStage++;
      final prev = _stepHintStages[_stepIndex] ?? 0;
      if (_hintStage > prev) _stepHintStages[_stepIndex] = _hintStage;
      if (_isKeyPositionExercise && _hintStage >= kMaxHintStage) {
        _revealAnswer = true;
      }
      if (_wrongAttempt && _wrongBefore == null) {
        _wrongAttempt = false;
        _wrongLine = null;
      }
    });
  }

  void _completeWith(ExerciseBoard next, NormalMove move) {
    _playSound(ChessSoundType.correct);
    setState(() {
      _setBoard(next);
      _lastMove = move;
      _wrongAttempt = false;
      _revealAnswer = true;
      _stepCompleted = true;
      _maybeCompleteLesson();
    });
  }

  /// chessground reports a pawn move to the last rank without a promotion
  /// role; use the expected move's role if it matches, otherwise a queen.
  NormalMove _withPromotion(NormalMove move) {
    if (move.promotion != null) return move;
    final piece = _ex.board.pieceAt(move.from);
    if (piece == null || piece.role != Role.pawn) return move;
    final lastRank = piece.color == Side.white ? Rank.eighth : Rank.first;
    if (move.to.rank != lastRank) return move;
    if (_ex.isTutorial) return move; // tutorial boards auto-queen
    final sn = _currentSnippet;
    final expected = <NormalMove>[
      if (_moveCursor < sn.movesUci.length)
        if (Move.parse(sn.movesUci[_moveCursor]) case final NormalMove m) m,
      ..._answerMoves,
    ];
    for (final e in expected) {
      if (e.from == move.from && e.to == move.to && e.promotion != null) {
        return NormalMove(from: move.from, to: move.to, promotion: e.promotion);
      }
    }
    return NormalMove(from: move.from, to: move.to, promotion: Role.queen);
  }

  void _onMoveToSquare(NormalMove move, MoveToSquareTask task) {
    if (task.pieceSquare != null && move.from != _mtsPiece) {
      _markWrong(CoachPhrases.moveHighlightedPiece);
      return;
    }
    final next = _ex.play(move, keepTurn: true);
    if (task.targets.contains(move.to)) {
      _completeWith(next, move);
      return;
    }
    final used = _mtsMovesUsed + 1;
    final nextPiece = _mtsPiece == null ? null : move.to;
    final route = MoveToSquareTask.shortestRoute(next, nextPiece, task.targets);
    final fits = route != null && used + route.length <= task.budget;
    if (fits) {
      _playSound(ChessSoundType.move);
      setState(() {
        _setBoard(next);
        _lastMove = move;
        _mtsPiece = nextPiece;
        _mtsMovesUsed = used;
        _wrongAttempt = false;
        _hintStage = 0;
      });
      return;
    }
    // Wandered off: show the move briefly, then restart the drill.
    _playSound(ChessSoundType.wrong);
    setState(() {
      _setBoard(next);
      _lastMove = move;
      _wrongAttempt = true;
      _wrongLine = CoachPhrases.tooManyMoves;
      _waitingForOpponent = true;
    });
    final token = _sessionToken;
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (!mounted || token != _sessionToken) return;
      setState(() {
        _setBoard(ExerciseBoard.fromFen(_currentSnippet.fen));
        _lastMove = null;
        _mtsPiece = task.pieceSquare;
        _mtsMovesUsed = 0;
        _waitingForOpponent = false;
      });
    });
  }

  /// Valid moves offered on the board for the current step.
  ValidMoves _boardValidMoves() {
    final mts = _mts;
    if (mts != null && mts.pieceSquare != null) {
      return MoveToSquareTask.pieceMoves(_ex, _mtsPiece);
    }
    return _boardState.validMoves;
  }

  Future<void> _onUserMove(Move rawMove) async {
    if (_stepCompleted ||
        _waitingForOpponent ||
        !_interactive ||
        _playoutFailure != null ||
        _wrongBefore != null) {
      return;
    }
    final sn = _currentSnippet;
    if (sn.type == LotusSnippetType.lesson && sn.quiz != null) return;
    if (rawMove is! NormalMove) return;
    final move = _withPromotion(rawMove);
    if (!_ex.isLegal(move)) return;

    if (_playout != null) {
      await _onPlayoutMove(move);
      return;
    }

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    if (sn.type == LotusSnippetType.moveFourTimes) {
      // Single-piece drill: the same side keeps moving.
      final nextBoard = _ex.play(move, keepTurn: true);
      final nextCount = _fourTimesCount + 1;
      final done = nextCount >= 4;
      sound.play(
        done ? ChessSoundType.correct : ChessSoundType.move,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {
        _setBoard(nextBoard);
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

    final mts = _mts;
    if (mts != null) {
      _onMoveToSquare(move, mts);
      return;
    }

    final expectedList = sn.movesUci;

    // move_to_play / key_position: only the green-arrow move(s) count.
    if (expectedList.isEmpty && _answerMoves.isNotEmpty) {
      final sp = _ex.position;
      final ok = _answerMoves.any(
        (a) => sameFromTo(a, move) || (sp != null && isSameMove(sp, move.uci, a.uci)),
      );
      if (!ok) {
        if (sn.type == LotusSnippetType.keyPosition && _ex.position != null) {
          await _explainWrongMove(move);
          return;
        }
        _markWrong(
          sn.type == LotusSnippetType.keyPosition
              ? CoachPhrases.notKeyMove
              : CoachPhrases.playArrowMove,
        );
        return;
      }
      _completeWith(_ex.play(move), move);
      return;
    }

    // Playable exercise / data without an answer key: any legal move.
    if (expectedList.isEmpty) {
      _completeWith(_ex.play(move), move);
      return;
    }

    final expectedUci = expectedList[_moveCursor.clamp(0, expectedList.length - 1)];
    final sp = _ex.position;
    final expectedMove = Move.parse(expectedUci);
    final playedNext = _ex.play(move);
    final isAltMate = playedNext.position?.isCheckmate == true;
    final matchesExpected = isAltMate ||
        (sp != null
            ? isSameMove(sp, move.uci, expectedUci)
            : (expectedMove is NormalMove && sameFromTo(expectedMove, move)));
    if (!matchesExpected) {
      if (sp != null) {
        await _explainWrongMove(move);
      } else {
        _markWrong();
      }
      return;
    }

    var nextBoard = playedNext;
    var nextCursor = isAltMate ? expectedList.length : _moveCursor + 1;
    var lastMv = move;

    if (nextCursor >= expectedList.length) {
      sound.play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {
        _setBoard(nextBoard);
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
      _setBoard(nextBoard);
      _lastMove = lastMv;
      _moveCursor = nextCursor;
      _wrongAttempt = false;
      _hintStage = 0;
      _waitingForOpponent = true;
    });

    final token = _sessionToken;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (!mounted || token != _sessionToken) return;

      final oppMove = Move.parse(expectedList[nextCursor]);
      if (oppMove is NormalMove && nextBoard.isLegal(oppMove)) {
        nextBoard = nextBoard.play(oppMove);
        nextCursor++;
        lastMv = oppMove;
        final done = nextCursor >= expectedList.length;
        sound.play(
          done ? ChessSoundType.correct : ChessSoundType.move,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        setState(() {
          _setBoard(nextBoard);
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

  /// `playable_exercise`: the learner's move, then the engine's reply, until
  /// the goal (mate / promotion / kept lead / hold) is reached or missed.
  Future<void> _onPlayoutMove(NormalMove move) async {
    final goal = _playout;
    final pos = _ex.position;
    if (goal == null || pos == null || _playoutFailure != null) return;
    final next = _ex.play(move);
    final nextPos = next.position;
    if (nextPos == null) return;
    final moves = _playoutMoves + 1;
    _playoutKeys.add(repetitionKey(nextPos));
    final safePromotion = move.promotion != null &&
        nextPos.board.attacksTo(move.to, nextPos.turn).isEmpty;
    final verdict = goal.judge(
      nextPos,
      afterLearnerMove: true,
      learnerMoves: moves,
      ruleDraw: isRuleDraw(nextPos, _playoutKeys),
      learnerPromoted: safePromotion,
    );
    if (verdict.status != PlayoutStatus.success) {
      _playSound(nextPos.isCheck ? ChessSoundType.check : ChessSoundType.move);
    }
    setState(() {
      _setBoard(next);
      _lastMove = move;
      _playoutMoves = moves;
      _wrongAttempt = false;
      _hintStage = 0;
      _engineHint = null;
      _engineHintMate = null;
    });
    if (_applyPlayoutVerdict(verdict)) return;
    await _playEngineReply();
  }

  Future<void> _playEngineReply() async {
    final goal = _playout;
    final pos = _ex.position;
    if (goal == null || pos == null) return;
    final token = _sessionToken;
    setState(() {
      _engineThinking = true;
      _waitingForOpponent = true;
    });
    NormalMove? reply;
    try {
      final engine = ref.read(chessEngineProvider);
      final uci = await engine
          .chooseBotMove(pos.fen, kBotLevels[4])
          .timeout(const Duration(seconds: 12));
      final parsed = uci == null ? null : Move.parse(uci);
      if (parsed is NormalMove) {
        final norm = pos.normalizeMove(parsed);
        if (norm is NormalMove && pos.isLegal(norm)) reply = norm;
      }
    } catch (_) {
      // Engine unavailable / timed out: fall back below.
    }
    if (!mounted || token != _sessionToken) return;
    // Without an engine the exercise must stay playable (never softlock).
    reply ??= fallbackReply(pos);
    if (reply == null) {
      setState(() {
        _engineThinking = false;
        _waitingForOpponent = false;
      });
      return;
    }
    final next = _ex.play(reply);
    final nextPos = next.position;
    if (nextPos != null) _playoutKeys.add(repetitionKey(nextPos));
    final verdict = nextPos == null
        ? PlayoutVerdict.ongoing
        : goal.judge(
            nextPos,
            afterLearnerMove: false,
            learnerMoves: _playoutMoves,
            ruleDraw: isRuleDraw(nextPos, _playoutKeys),
          );
    if (verdict.status == PlayoutStatus.ongoing) {
      _playSound(
        (nextPos?.isCheck ?? false) ? ChessSoundType.check : ChessSoundType.move,
      );
    }
    setState(() {
      _setBoard(next);
      _lastMove = reply;
      _engineThinking = false;
      _waitingForOpponent = false;
    });
    _applyPlayoutVerdict(verdict);
  }

  /// Applies a finished verdict; returns true when the attempt is over.
  bool _applyPlayoutVerdict(PlayoutVerdict verdict) {
    if (!verdict.isOver) return false;
    if (verdict.status == PlayoutStatus.success) {
      _playSound(ChessSoundType.correct);
      setState(() {
        _playoutFailure = null;
        _wrongAttempt = false;
        _stepCompleted = true;
        _playoutSuccess = verdict.reason;
        _maybeCompleteLesson();
      });
    } else {
      _playSound(ChessSoundType.wrong);
      setState(() {
        _playoutFailure = verdict;
        _wrongAttempt = true;
      });
    }
    return true;
  }

  /// Restarts the current `playable_exercise` from its start position.
  void _retryPlayout() {
    setState(() => _initStep(_stepIndex));
  }

  Future<void> _requestPlayoutHint() async {
    final pos = _ex.position;
    if (pos == null || _engineThinking || _hintLoading) return;
    final token = _sessionToken;
    final fen = pos.fen;
    setState(() => _hintLoading = true);
    NormalMove? hint;
    int? mate;
    try {
      final eval = await ref
          .read(chessEngineProvider)
          .evaluate(fen, depth: 10, moveTimeMs: 400)
          .timeout(const Duration(seconds: 12));
      final m = eval.bestMoveUci == null ? null : Move.parse(eval.bestMoveUci!);
      if (m is NormalMove && pos.isLegal(pos.normalizeMove(m))) hint = m;
      // Engine mate score, converted to the side to move (positive = mates).
      final mi = eval.mateIn;
      if (mi != null && mi != 0) {
        final forMover = pos.turn == Side.white ? mi : -mi;
        if (forMover > 0) mate = forMover;
      }
    } catch (_) {
      // No engine: no hint.
    }
    if (!mounted || token != _sessionToken) return;
    if (_ex.fen != fen) {
      setState(() => _hintLoading = false);
      return;
    }
    setState(() {
      _hintLoading = false;
      _engineHint = hint;
      _engineHintMate = mate;
    });
    if (hint == null) _markWrong(CoachPhrases.noHint);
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
      _wrongLine = isCorrect ? null : CoachPhrases.quizWrong;
      if (isCorrect) {
        _stepCompleted = true;
        _maybeCompleteLesson();
      }
    });
  }

  /// Lesson XP graded by the hints used in its exercises (see
  /// [HintScoring.lessonXp]); granted once per lesson by the store.
  int get _gradedLessonXp => HintScoring.lessonXp(
        widget.lesson.xpReward,
        [for (final i in _scoredSteps) _stepHintStages[i] ?? 0],
      );

  void _maybeCompleteLesson() {
    if (_stepIndex >= _snippets.length - 1 && !_lessonCompleted) {
      _lessonCompleted = true;
      final xp = _gradedLessonXp;
      _lessonXpAwarded = _wasCompletedBefore ? 0 : xp;
      ref.read(userStatsProvider.notifier).markLessonCompleted(
            widget.lesson.id,
            xpReward: xp,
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

    final canWhatIf = _boardState.standardPosition != null &&
        !_waitingForOpponent &&
        !_engineThinking &&
        _wrongBefore == null &&
        _playoutFailure == null &&
        (_stepCompleted || (!_interactive && sn.quiz == null));
    final activeWhatIf = canWhatIf && _whatIf?.active == true ? _whatIf : null;
    final shownPos = activeWhatIf?.currentPosition ?? _boardState.standardPosition;

    final playerSide = canWhatIf
        ? PlayerSide.both
        : ((_stepCompleted ||
                _waitingForOpponent ||
                _playoutFailure != null ||
                _wrongBefore != null ||
                (sn.type == LotusSnippetType.lesson && sn.quiz != null) ||
                !_interactive)
            ? PlayerSide.none
            : (_boardState.sideToMove == Side.white
                ? PlayerSide.white
                : PlayerSide.black));

    final gameData = GameData(
      playerSide: playerSide,
      sideToMove: activeWhatIf?.currentPosition.turn ?? _boardState.sideToMove,
      validMoves: activeWhatIf != null
          ? makeLegalMoves(activeWhatIf.currentPosition)
          : (playerSide == PlayerSide.none
              ? const {}
              : (canWhatIf && shownPos != null
                  ? makeLegalMoves(shownPos)
                  : _boardValidMoves())),
      fen: activeWhatIf?.currentPosition.fen ?? _boardState.fen,
      kingSquareInCheck: (shownPos?.isCheck ?? false)
          ? shownPos!.board.kingOf(shownPos.turn)
          : null,
      lastMove: activeWhatIf?.lastMove ?? _lastMove,
    );

    final shapes = activeWhatIf != null
        ? <Shape>{
            if (activeWhatIf.engineReplyMove is NormalMove)
              Arrow(
                color: AppColors.emerald.withValues(alpha: 0.78),
                orig: (activeWhatIf.engineReplyMove! as NormalMove).from,
                dest: (activeWhatIf.engineReplyMove! as NormalMove).to,
              ),
          }
        : _buildShapes();

    Widget buildBoard(double size, {bool edgeToEdge = false}) =>
        ChessBoardWrapper(
          size: size,
          edgeToEdge: edgeToEdge,
          gameData: gameData,
          orientation: _orientation,
          boardTheme: settings.boardTheme,
          pieceSet: settings.pieceSet,
          showCoordinates: settings.showCoordinates,
          // Lesson steps are position jumps, not game moves: animating them
          // left the step's pieces unpainted (empty board on web).
          animateMoves: true,
          shapes: shapes,
          onMove: (m, {viaDragAndDrop}) {
            if (canWhatIf) {
              _onWhatIfMove(m);
            } else {
              _onUserMove(m);
            }
          },
        );

    // A graded hint replaces the explanation line (no extra banner).
    final displayText = _hintText(settings) ?? _displayText(isAr);
    // The lesson keeps one orientation; when the side to move is the one at
    // the top (e.g. a Black puzzle in a White lesson), say so explicitly.
    final sideHint = _interactive &&
            sn.quiz == null &&
            !_stepCompleted &&
            !_ex.isTutorial &&
            _ex.turn != _orientation
        ? (_ex.turn == Side.white
            ? (isAr ? 'دور الأبيض' : 'White to move')
            : (isAr ? 'دور الأسود' : 'Black to move'))
        : null;
    final playout = _playout;
    final failure = _playoutFailure;

    // Shared success / mistake banner (both layouts).
    Widget? buildFeedback() {
      if (activeWhatIf != null) {
        final verdict = activeWhatIf.verdict(isAr) ??
            (isAr ? 'جاري تحليل النقلة...' : 'Evaluating branch...');
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _LessonFeedbackBanner(isSuccess: true, text: verdict),
            const SizedBox(height: 6),
            WhatIfReturnPill(
              isArabic: isAr,
              compact: true,
              onPressed: () => setState(_resetWhatIf),
            ),
          ],
        );
      }
      if (_wrongAttempt && !_stepCompleted) {
        final text = failure != null
            ? _playoutReasonLine(failure.reason).of(settings)
            : (_wrongLine ?? CoachPhrases.notQuite).of(settings);
        return _LessonFeedbackBanner(isSuccess: false, text: text);
      }
      if (_stepCompleted && _interactive) {
        final reason = _playoutSuccess;
        return _LessonFeedbackBanner(
          isSuccess: true,
          text: reason != null
              ? _playoutReasonLine(reason).of(settings)
              : CoachPhrases.wellDone.of(settings),
        );
      }
      return null;
    }

    // Move counter + engine status of a `playable_exercise`.
    Widget? buildPlayoutStatus() {
      if (playout == null) return null;
      final muted = Theme.of(context).hintColor;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.flag_outlined, size: 16, color: muted),
            const SizedBox(width: 6),
            Text(
              isAr
                  ? 'النقلة ${math.min(_playoutMoves, playout.moveLimit)}/${playout.moveLimit}'
                  : 'Move ${math.min(_playoutMoves, playout.moveLimit)}/${playout.moveLimit}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
            if (_engineThinking || _hintLoading) ...[
              const SizedBox(width: 12),
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 6),
              Text(
                _hintLoading
                    ? CoachPhrases.findingHint.of(settings)
                    : CoachPhrases.engineThinking.of(settings),
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
            ],
          ],
        ),
      );
    }

    Widget buildQuizOptions({EdgeInsetsGeometry padding = EdgeInsets.zero}) {
      final quiz = sn.quiz;
      if (quiz == null) return const SizedBox.shrink();
      return Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...[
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
                      child: Row(
                        children: [
                          if (isSelected || (_stepCompleted && isRight)) ...[
                            Icon(
                              isRight
                                  ? Icons.check_circle_rounded
                                  : Icons.cancel_rounded,
                              size: 18,
                              color: isRight
                                  ? AppColors.emerald
                                  : AppColors.coral,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              opt,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      );
    }

    Widget buildActionRow({EdgeInsetsGeometry padding = EdgeInsets.zero}) {
      final showNext = !_interactive || _stepCompleted;
      final hasRetryFailure = failure != null;
      final hasRetryWrong = !hasRetryFailure && _wrongBefore != null && !_stepCompleted;
      final hasHint = !hasRetryFailure && !hasRetryWrong && _hintsAvailable && !_stepCompleted;
      if (!showNext && !hasRetryFailure && !hasRetryWrong && !hasHint) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: padding,
        child: Row(
          children: [
            if (hasRetryFailure) ...[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _retryPlayout,
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(CoachPhrases.tryAgain.of(settings)),
                ),
              ),
              if (showNext) const SizedBox(width: 8),
            ] else if (hasRetryWrong) ...[
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const ValueKey('lesson_wrong_retry'),
                  onPressed: _retryAfterWrong,
                  icon: const Icon(Icons.undo_rounded),
                  label: Text(CoachPhrases.tryAgain.of(settings)),
                ),
              ),
              if (showNext) const SizedBox(width: 8),
            ] else if (hasHint) ...[
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('lesson_hint_button'),
                  onPressed: (_hintLoading ||
                          _engineThinking ||
                          _hintStage >= kMaxHintStage)
                      ? null
                      : _onHintPressed,
                  icon: const Icon(Icons.lightbulb_outline_rounded),
                  label: Text(s.hint),
                ),
              ),
              if (showNext) const SizedBox(width: 8),
            ],
            if (showNext)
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
      );
    }

    Widget buildControls() {
      final feedback = buildFeedback();
      final status = buildPlayoutStatus();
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
                  if (sideHint != null ||
                      sn.type == LotusSnippetType.moveFourTimes) ...[
                    Row(
                      children: [
                        if (sideHint != null) ...[
                          Icon(
                            _stepCompleted
                                ? Icons.check_circle_rounded
                                : (_wrongAttempt
                                    ? Icons.error_outline_rounded
                                    : Icons.psychology_rounded),
                            color: _stepCompleted
                                ? AppColors.emerald
                                : (_wrongAttempt ? AppColors.coral : AppColors.sky),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            sideHint,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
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
                  ],
                  Text(
                    displayText,
                    style: const TextStyle(fontSize: 14.5, height: 1.45),
                  ),
                  ?status,
                ],
              ),
            ),
          ),
          if (feedback != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: feedback,
            ),
          ],
          const SizedBox(height: 12),
          buildQuizOptions(),
          const SizedBox(height: 6),
          buildActionRow(),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(
          widget.lesson.title(isAr),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        actions: [
          IconButton(
            key: const ValueKey('lesson_narration_toggle'),
            tooltip: isAr ? 'قراءة الدرس صوتياً' : 'Lesson narration',
            onPressed: () {
              // Toggle narration locally for this lesson only; never mutate
              // global voiceCoachEnabled / voiceAutoRead preferences.
              if (!_lessonMuted) {
                _speakToken++;
                _voiceCoach.stop();
                setState(() {
                  _lessonMuted = true;
                  _isSpeaking = false;
                });
              } else {
                setState(() => _lessonMuted = false);
                _speakCurrentStep(force: true);
              }
            },
            icon: Icon(
              !_lessonMuted
                  ? Icons.volume_up_rounded
                  : Icons.volume_off_outlined,
              color: _isSpeaking
                  ? AppColors.emeraldText(
                      Theme.of(context).brightness == Brightness.dark,
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 4),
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
                    width: boardSize + 36,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Center(child: buildBoard(boardSize)),
                    ),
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

            final viewport = MediaQuery.sizeOf(context);
            final isPortrait = viewport.height >= viewport.width;
            final maxCap = isPortrait
                ? constraints.maxWidth
                : (constraints.maxWidth >= 600 ? 740.0 : 520.0);
            final boardSize = math
                .min(
                  constraints.maxWidth,
                  (constraints.maxHeight - 210).clamp(200.0, maxCap),
                )
                .clamp(200.0, maxCap)
                .toDouble();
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
                  child: LayoutBuilder(
                    builder: (context, innerConstraints) =>
                        SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: innerConstraints.maxHeight - 8,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (sideHint != null ||
                                sn.type == LotusSnippetType.moveFourTimes)
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 12, 16, 10),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (sideHint != null)
                                      Flexible(
                                        child: Text(
                                          sideHint,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    if (sn.type ==
                                        LotusSnippetType.moveFourTimes) ...[
                                      if (sideHint != null)
                                        const SizedBox(width: 8),
                                      Chip(
                                        label: Text('$_fourTimesCount/4'),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            else
                              const SizedBox(height: 8),
                            Center(
                              child: buildBoard(
                                boardSize,
                                edgeToEdge:
                                    boardSize >= constraints.maxWidth - 2,
                              ),
                            ),
                            LotusFixedCueSlot(
                              baseHeight: 62.0,
                              maxHeight: 112.0,
                              child: Column(
                                key: ValueKey(
                                  'lesson_cue_${_stepIndex}_${_stepCompleted}_${_wrongAttempt}_${displayText.hashCode}',
                                ),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ?buildFeedback(),
                                  LotusExplanationBar(text: displayText),
                                ],
                              ),
                            ),
                            ?buildPlayoutStatus(),
                            buildQuizOptions(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 14, 16, 0),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Pinned so "Next" is always reachable without scrolling
                // (quiz options + banner used to push it off-screen).
                buildActionRow(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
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
                        _wasCompletedBefore
                            ? (isAr
                                ? 'مراجعة لدرس منجَز (بلا XP) • $streakLabelAr'
                                : 'Review of a finished lesson (no XP) • $streak-day streak')
                            : (isAr
                                ? '+${_lessonXpAwarded ?? _gradedLessonXp} XP • $streakLabelAr'
                                : '+${_lessonXpAwarded ?? _gradedLessonXp} XP • $streak-day streak'),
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
}

/// Success / mistake banner of the lesson player. The success green is dark
/// enough for white text (WCAG AA), unlike the lighter shared banner.
class _LessonFeedbackBanner extends StatelessWidget {
  const _LessonFeedbackBanner({required this.isSuccess, required this.text});

  final bool isSuccess;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = isSuccess
        ? const [Color(0xFF15803D), Color(0xFF166534)]
        : const [Color(0xFFDC2626), Color(0xFFB91C1C)];
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 50),
        decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSuccess ? Icons.check_rounded : Icons.close_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
