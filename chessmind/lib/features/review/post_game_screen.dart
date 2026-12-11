import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/coach/coach_text.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import 'game_review_service.dart';
import 'mistake_review_schedule.dart';
import 'mistake_why_service.dart';
import 'move_explainer_service.dart';
import 'post_game_service.dart';
import 'review_confidence.dart';
import 'review_engine_lines.dart';

/// "After the game" (بعد الماتش): the player's top mistakes of the reviewed
/// game with an evidence-based explanation, "Show me why", an instant
/// "Try again" exercise feeding the spaced mistake cards, the recurring
/// mistake pattern across reviewed games and a suggested plan.
class PostGameScreen extends ConsumerStatefulWidget {
  const PostGameScreen({super.key});

  @override
  ConsumerState<PostGameScreen> createState() => _PostGameScreenState();
}

class _PostGameScreenState extends ConsumerState<PostGameScreen> {
  Side? _chosenSide;
  GameReviewReport? _linesFor;
  final Map<int, FreshLines> _lines = {};
  final Set<int> _loading = {};
  final Set<String> _recorded = {};
  bool _tagsMerged = false;

  void _ensureLines(GameReviewReport report, List<AnalyzedMove> top) {
    if (!identical(_linesFor, report)) {
      _linesFor = report;
      _lines.clear();
      _loading.clear();
      _tagsMerged = false;
    }
    for (final m in top) {
      if (_lines.containsKey(m.ply) || _loading.contains(m.ply)) continue;
      _loading.add(m.ply);
      ReviewEngineLines.fetchWith(ref, m).then((fresh) {
        if (!mounted || !identical(_linesFor, report)) return;
        setState(() {
          _lines[m.ply] = fresh;
          _loading.remove(m.ply);
        });
        _maybeMergeTags(report, top);
      });
    }
  }

  /// Deeper lines can prove forks / mates the review's short lines could
  /// not: merge them into this game's stored pattern record.
  void _maybeMergeTags(GameReviewReport report, List<AnalyzedMove> top) {
    if (_tagsMerged || _loading.isNotEmpty) return;
    final side = PostGameService.resolveUserSide(report, ref.read(settingsProvider));
    if (side == null) return;
    _tagsMerged = true;
    final extra = <int, ({List<String>? punish, List<String>? best})>{
      for (final m in top)
        m.ply: (
          punish: ReviewEngineLines.punishPv(m, _lines[m.ply]),
          best: ReviewEngineLines.bestPv(m, _lines[m.ply]),
        ),
    };
    final tags = PostGameService.tagsOfGame(report, side, extraLines: extra);
    ref
        .read(mistakePatternStoreProvider.notifier)
        .mergeTags(PostGameService.gameKey(report), tags);
  }

  MistakeSchedule? _record(GameReviewReport report, AnalyzedMove m, {required bool clean}) =>
      PostGameService.recordTryAgain(
        ref.read,
        report: report,
        move: m,
        clean: clean,
        recorded: _recorded,
        punishPv: ReviewEngineLines.punishPv(m, _lines[m.ply]),
        bestPv: ReviewEngineLines.bestPv(m, _lines[m.ply]),
      );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final reg = coachRegisterOf(settings);
    final review = ref.watch(reviewControllerProvider);
    final report = review.report;
    final isAr = settings.isArabic;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ReviewUiText.title(reg),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: report == null || review.isAnalyzing
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(ReviewUiText.noReport(reg), textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => context.go('/games'),
                        child: Text(ReviewUiText.openGames(reg)),
                      ),
                    ],
                  ),
                ),
              )
            : _buildBody(context, report, reg, isAr, review.orientation),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    GameReviewReport report,
    CoachRegister reg,
    bool isAr,
    Side orientation,
  ) {
    final settings = ref.watch(settingsProvider);
    final resolved = PostGameService.resolveUserSide(report, settings);
    final side = resolved ?? _chosenSide ?? orientation;
    final top = PostGameService.topMistakes(report, side);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ensureLines(report, top);
    });
    final records = ref.watch(mistakePatternStoreProvider);
    final pattern = MistakePatternDetector.detect(records);

    // This game's own most frequent tag (used only when no pattern yet).
    MistakeTag? gameTag;
    if (pattern == null) {
      final tags = PostGameService.tagsOfGame(
        report,
        side,
        extraLines: {
          for (final m in top)
            m.ply: (
              punish: ReviewEngineLines.punishPv(m, _lines[m.ply]),
              best: ReviewEngineLines.bestPv(m, _lines[m.ply]),
            ),
        },
      );
      var best = 0;
      for (final e in tags.entries) {
        if (e.value > best ||
            (e.value == best && gameTag != null && e.key.priority < gameTag.priority)) {
          best = e.value;
          gameTag = e.key;
        }
      }
    }
    final planTag = pattern?.tag ?? gameTag;

    final muted = Theme.of(context).hintColor;
    final sectionStyle = Theme.of(context)
        .textTheme
        .titleSmall
        ?.copyWith(fontWeight: FontWeight.w800);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            if (resolved == null) ...[
              Text(ReviewUiText.whichSide(reg), style: TextStyle(color: muted)),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _chosenSide = Side.white),
                    child: Text(
                      ReviewUiText.white(reg),
                      style: TextStyle(
                        fontWeight: side == Side.white ? FontWeight.w800 : FontWeight.w400,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _chosenSide = Side.black),
                    child: Text(
                      ReviewUiText.black(reg),
                      style: TextStyle(
                        fontWeight: side == Side.black ? FontWeight.w800 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Text(ReviewUiText.topTitle(top.length, reg), style: sectionStyle),
            const SizedBox(height: 8),
            if (top.isEmpty) Text(ReviewUiText.noMistakes(reg)),
            for (final m in top) ...[
              _PostGameMistakeCard(
                key: ValueKey('pg-${m.ply}-${identical(_linesFor, report)}'),
                move: m,
                fresh: _lines[m.ply],
                reg: reg,
                onResult: (clean) => _record(report, m, clean: clean),
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 4),
            Text(ReviewUiText.patternTitle(reg), style: sectionStyle),
            const SizedBox(height: 4),
            if (pattern != null)
              Text(
                PostGameText.patternSentence(pattern, reg),
                key: const ValueKey('post-game-pattern'),
                style: const TextStyle(height: 1.4),
              )
            else if (records.length < MistakePatternDetector.kMinGames)
              Text(
                PostGameText.notEnoughGames(records.length, reg),
                key: const ValueKey('post-game-pattern-min'),
                style: TextStyle(height: 1.4, color: muted),
              )
            else
              Text(
                PostGameText.noRepeatedPattern(
                  math.min(records.length, MistakePatternDetector.kWindowGames),
                  reg,
                ),
                style: TextStyle(height: 1.4, color: muted),
              ),
            if (planTag != null) ...[
              const SizedBox(height: 16),
              Text(ReviewUiText.planTitle(reg), style: sectionStyle),
              const SizedBox(height: 4),
              Text(
                pattern != null
                    ? PostGameText.planPuzzles(planTag, reg)
                    : '${ReviewUiText.thisGameOnly(reg)} ${PostGameText.planPuzzles(planTag, reg)}',
                key: const ValueKey('post-game-plan-puzzles'),
                style: const TextStyle(height: 1.4),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => context.push('/puzzles/theme/${planTag.puzzleTheme}'),
                  child: Text(ReviewUiText.openPuzzles(reg)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _CardMode { view, tryAgain, solved, revealed }

/// One post-game mistake: board, explanation, one action ("Try again").
class _PostGameMistakeCard extends ConsumerStatefulWidget {
  const _PostGameMistakeCard({
    super.key,
    required this.move,
    required this.fresh,
    required this.reg,
    required this.onResult,
  });

  final AnalyzedMove move;
  final FreshLines? fresh;
  final CoachRegister reg;
  final MistakeSchedule? Function(bool clean) onResult;

  @override
  ConsumerState<_PostGameMistakeCard> createState() => _PostGameMistakeCardState();
}

class _PostGameMistakeCardState extends ConsumerState<_PostGameMistakeCard> {
  _CardMode _mode = _CardMode.view;
  String? _boardFen;
  Move? _lastMove;
  int _wrongs = 0;
  String? _feedback;
  MistakeSchedule? _schedule;

  AnalyzedMove get m => widget.move;

  void _startTry() {
    setState(() {
      _mode = _CardMode.tryAgain;
      _boardFen = m.fenBefore;
      _lastMove = null;
      _feedback = null;
    });
  }

  void _onTryMove(Move move, {bool? viaDragAndDrop}) {
    if (_mode != _CardMode.tryAgain) return;
    final pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
    final norm = move is NormalMove ? pos.normalizeMove(move) : move;
    if (!pos.isLegal(norm)) return;
    final next = pos.playUnchecked(norm);
    if (PostGameService.isAcceptedAnswer(m, norm.uci)) {
      final sched = widget.onResult(_wrongs == 0);
      setState(() {
        _mode = _CardMode.solved;
        _boardFen = next.fen;
        _lastMove = norm;
        _schedule = sched;
        _feedback = ReviewUiText.solved(pos.makeSan(norm).$2, widget.reg);
      });
      return;
    }
    final same = isSameMove(pos, m.uci, norm.uci);
    setState(() {
      _wrongs++;
      _boardFen = next.fen;
      _lastMove = norm;
      _feedback = same ? ReviewUiText.sameAsGame(widget.reg) : ReviewUiText.wrong(widget.reg);
    });
    Future.delayed(const Duration(milliseconds: 650), () {
      if (!mounted || _mode != _CardMode.tryAgain) return;
      setState(() {
        _boardFen = m.fenBefore;
        _lastMove = null;
      });
    });
  }

  void _reveal() {
    final best = m.bestMoveUci;
    if (best == null) return;
    final pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
    final parsed = Move.parse(best);
    if (parsed == null) return;
    final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
    if (!pos.isLegal(norm)) return;
    final sched = widget.onResult(false);
    setState(() {
      _mode = _CardMode.revealed;
      _boardFen = pos.playUnchecked(norm).fen;
      _lastMove = norm;
      _schedule = sched;
      _feedback = ReviewUiText.revealed(pos.makeSan(norm).$2, widget.reg);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final reg = widget.reg;
    final conf = ReviewEngineLines.confidence(m, widget.fresh);
    final confident = conf == VerdictConfidence.confident;
    final explanation = MoveExplainerService.explain(
      m,
      isArabic: reg != CoachRegister.english,
      register: reg,
      confidence: conf,
      punishPv: ReviewEngineLines.punishPv(m, widget.fresh),
      bestPv: ReviewEngineLines.bestPv(m, widget.fresh),
    );
    final muted = Theme.of(context).hintColor;

    Position pos;
    Move? last;
    final shapes = <Shape>{};
    final interactive = _mode == _CardMode.tryAgain;
    if (_mode == _CardMode.view) {
      pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
      if (m.move is NormalMove) {
        final nm = m.move as NormalMove;
        shapes.add(Arrow(color: AppColors.coral, orig: nm.from, dest: nm.to));
      }
    } else {
      pos = Chess.fromSetup(Setup.parseFen(_boardFen ?? m.fenBefore));
      last = _lastMove;
    }

    return LayoutBuilder(builder: (context, c) {
      final boardSize = math.min(c.maxWidth, 360.0).clamp(200.0, 360.0).toDouble();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ReviewUiText.moveLabel(m, reg),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Center(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ChessBoardWrapper(
                size: boardSize,
                orientation: m.moverSide,
                boardTheme: settings.boardTheme,
                pieceSet: settings.pieceSet,
                showCoordinates: settings.showCoordinates,
                shapes: shapes,
                onMove: interactive ? _onTryMove : null,
                gameData: GameData(
                  fen: pos.fen,
                  playerSide: interactive
                      ? (m.moverSide == Side.white ? PlayerSide.white : PlayerSide.black)
                      : PlayerSide.none,
                  sideToMove: pos.turn,
                  validMoves: interactive ? makeLegalMoves(pos) : const {},
                  lastMove: last,
                  kingSquareInCheck: pos.isCheck ? pos.board.kingOf(pos.turn) : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            explanation,
            key: ValueKey('pg-explain-${m.ply}'),
            style: const TextStyle(height: 1.45),
          ),
          if (_mode == _CardMode.view && confident)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: ValueKey('pg-try-${m.ply}'),
                onPressed: _startTry,
                child: Text(ReviewUiText.tryAgain(reg)),
              ),
            ),
          if (_mode == _CardMode.tryAgain) ...[
            const SizedBox(height: 4),
            Text(_feedback ?? ReviewUiText.findBetter(m.san, reg)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _reveal,
                child: Text(ReviewUiText.reveal(reg)),
              ),
            ),
          ],
          if (_mode == _CardMode.solved || _mode == _CardMode.revealed) ...[
            const SizedBox(height: 4),
            Text(
              _feedback ?? '',
              key: ValueKey('pg-feedback-${m.ply}'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              ReviewUiText.scheduled(_schedule?.dueDay, reg),
              key: ValueKey('pg-schedule-${m.ply}'),
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ],
        ],
      );
    });
  }
}
