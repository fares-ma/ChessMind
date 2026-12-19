import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/review_voice/narration_script.dart';
import '../../core/audio/review_voice/review_voice_pack.dart';
import '../../core/audio/voice_coach_service.dart';
import '../../core/coach/coach_text.dart';
import '../../core/coach/impulse_detector_service.dart';
import '../../core/coach/inline_what_if_controller.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/router/shell_nav_state.dart';
import '../../core/services/share_card_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/chess_eval_bar.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/eco_database_loader.dart';
import '../../data/openings_data.dart';
import '../../data/sample_games_data.dart';
import '../account/chess_accounts_service.dart';
import '../account/connect_accounts_sheet.dart';
import '../account/guided_coach_plan.dart';
import '../openings/openings_controller.dart';
import '../train/mistake_flashcards_service.dart';
import 'game_review_service.dart';
import 'move_explainer_service.dart';
import 'online_import_service.dart';
import 'mistake_review_schedule.dart';
import 'post_game_service.dart';
import 'review_confidence.dart';
import 'review_engine_lines.dart';
import 'review_narration_composer.dart';
import 'story_review_extractor.dart';
import '../../core/audio/app_haptics.dart';

part 'review_screen_widgets.dart';

class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  late final VoiceCoachService _voiceCoach;
  bool _isSpeaking = false;
  int _speakToken = 0;

  /// What the voiced review is saying right now (shown under the comment).
  String? _narrationCaption;

  bool _showAccuracyOverlay = false;
  final GlobalKey _accuracyCardKey = GlobalKey();
  ShellNavHiddenNotifier? _shellNavNotifier;
  bool _reportedHidden = false;

  void _syncShellNav(bool shouldHide) {
    if (_reportedHidden == shouldHide) return;
    _reportedHidden = shouldHide;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _shellNavNotifier?.setHidden(shouldHide, branch: 3);
    });
  }

  static String _displayPlayerName(String raw, bool isAr) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '?' || trimmed == '-') {
      return isAr ? 'الخصم' : 'Opponent';
    }
    return trimmed;
  }

  Future<void> _shareAccuracyCard(
    BuildContext context,
    GameReviewReport report,
    Side side,
    bool isAr,
  ) async {
    final acc = side == Side.white ? report.whiteAccuracy : report.blackAccuracy;
    final fallback = isAr
        ? 'تحليل ChessMind • دقتي ${acc.toStringAsFixed(1)}% (${report.moves.length} نقلة)'
        : 'ChessMind Review • Accuracy ${acc.toStringAsFixed(1)}% (${report.moves.length} moves)';
    final outcome = await ShareCardService.shareWidgetAsPng(
      boundaryKey: _accuracyCardKey,
      fileName: 'chessmind_game_highlight.png',
      fallbackText: fallback,
    );
    if (!context.mounted) return;
    final msg = switch (outcome) {
      ShareCardOutcome.sharedNative =>
        isAr ? 'تمت مشاركة بطاقة الدقة!' : 'Accuracy card shared!',
      ShareCardOutcome.copiedFallback =>
        isAr ? 'تم نسخ ملخص الدقة للحافظة' : 'Accuracy summary copied to clipboard',
      ShareCardOutcome.failed =>
        isAr ? 'تعذرت المشاركة' : 'Could not share',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _shareWebGameLink(
    BuildContext context,
    GameReviewReport report,
    String pgn,
    bool isAr,
  ) async {
    final res = await ref.read(chessMindApiClientProvider).shareGame(
          title: '${report.whiteName} vs ${report.blackName}',
          white: report.whiteName,
          black: report.blackName,
          result: report.result,
          pgn: pgn,
          whiteAccuracy: report.whiteAccuracy,
          blackAccuracy: report.blackAccuracy,
        );
    if (!context.mounted) return;
    if (res.success && res.data != null && res.data!.url.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: res.data!.url));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم نسخ رابط المباراة التفاعلي: ${res.data!.url}'
                : 'Interactive link copied: ${res.data!.url}',
          ),
        ),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: pgn));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isAr
              ? 'تعذر رفع الرابط (أوفلاين) — تم نسخ PGN للحافظة'
              : 'Offline fallback: PGN copied to clipboard',
        ),
      ),
    );
  }

  // "Show me why" (the opponent's punishing engine line after the move) and
  // "Show the better move" (the engine's line instead), played on the board.
  List<String> _showWhyMovesUci = const [];
  String? _showWhyStartFen;
  bool _showWhyIsBest = false;
  int _showWhyCursor = 0;
  bool _showWhyLoading = false;
  int _showWhyToken = 0;
  Timer? _showWhyTimer;

  // Fresh engine lines (deeper PV + verdict re-check) per ply of the report.
  GameReviewReport? _freshFor;
  final Map<int, FreshLines> _fresh = {};
  final Map<int, Future<FreshLines>> _freshPending = {};

  // Package 4.1: Inline "What if?" sandbox directly on the Review board.
  WhatIfState? _whatIf;
  int _whatIfToken = 0;

  // Package 4.2: In-place interactive 30-Second Story Review.
  bool _storyMode = false;
  List<StoryMoment> _storyMoments = const [];
  int _storyIndex = 0;
  int _storySolvedCount = 0;
  bool _storyMomentSolved = false;
  bool _storyCompleted = false;
  bool _storyShowHint = false;
  String? _storyFeedback;
  Move? _storyLastMove;
  Timer? _storyAdvanceTimer;

  void _resetWhatIf({bool notify = true}) {
    _whatIfToken++;
    if (_whatIf == null) return;
    if (notify && mounted) {
      setState(() => _whatIf = null);
    } else {
      _whatIf = null;
    }
  }

  Future<void> _onReviewWhatIfMove(Position anchorPos, Move move) async {
    final basePos =
        _whatIf?.active == true ? _whatIf!.currentPosition : anchorPos;
    if (!basePos.isLegal(move)) return;
    final anchorFen =
        _whatIf?.active == true ? _whatIf!.anchorFen : anchorPos.fen;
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

  void _enterStoryMode(GameReviewReport report, Side userSide) {
    _exitShowWhy();
    _resetWhatIf(notify: false);
    _storyAdvanceTimer?.cancel();
    final moments = StoryReviewExtractor.extract(report, userSide: userSide);
    if (moments.isEmpty) return;
    setState(() {
      _storyMode = true;
      _storyMoments = moments;
      _storyIndex = 0;
      _storySolvedCount = 0;
      _storyMomentSolved = false;
      _storyCompleted = false;
      _storyShowHint = false;
      _storyFeedback = null;
      _storyLastMove = null;
    });
  }

  void _exitStoryMode() {
    _storyAdvanceTimer?.cancel();
    if (!_storyMode) return;
    setState(() {
      _storyMode = false;
      _storyMoments = const [];
      _storyIndex = 0;
      _storyMomentSolved = false;
      _storyCompleted = false;
      _storyShowHint = false;
      _storyFeedback = null;
      _storyLastMove = null;
    });
  }

  void _advanceStoryMoment({bool skipped = false}) {
    _storyAdvanceTimer?.cancel();
    if (!_storyMode) return;
    final nextIdx = _storyIndex + 1;
    if (nextIdx >= _storyMoments.length) {
      setState(() {
        _storyCompleted = true;
        _storyShowHint = false;
        _storyFeedback = null;
      });
      return;
    }
    setState(() {
      _storyIndex = nextIdx;
      _storyMomentSolved = false;
      _storyShowHint = false;
      _storyFeedback = skipped ? null : _storyFeedback;
      _storyLastMove = null;
    });
  }

  void _onStoryBoardMove(Move move, bool isAr) {
    if (!_storyMode || _storyCompleted || _storyMoments.isEmpty) return;
    final moment = _storyMoments[_storyIndex];
    Position pos;
    try {
      pos = Position.setupPosition(Rule.chess, Setup.parseFen(moment.fenBefore));
    } catch (_) {
      return;
    }
    if (!pos.isLegal(move)) return;
    final expected = Move.parse(moment.bestMoveUci);
    final isCorrect = (expected != null && move.uci == expected.uci) ||
        pos.playUnchecked(move).isCheckmate;
    if (isCorrect) {
      setState(() {
        _storyLastMove = move;
        if (!_storyMomentSolved) {
          _storyMomentSolved = true;
          _storySolvedCount++;
        }
        _storyFeedback = moment.explain(isAr);
      });
      _storyAdvanceTimer?.cancel();
      _storyAdvanceTimer = Timer(const Duration(milliseconds: 1100), () {
        if (mounted && _storyMode && !_storyCompleted) {
          _advanceStoryMoment();
        }
      });
    } else {
      setState(() {
        _storyFeedback = isAr
            ? 'ليست الأقوى هنا — جرّب نقلة أخرى أو استخدم التلميح.'
            : 'Not the strongest here — try another move or tap Hint.';
      });
    }
  }

  bool get _inShowWhy => _showWhyStartFen != null;

  void _exitShowWhy() {
    _showWhyTimer?.cancel();
    if (_showWhyStartFen == null && !_showWhyLoading) return;
    _showWhyToken++;
    setState(() {
      _showWhyMovesUci = const [];
      _showWhyStartFen = null;
      _showWhyCursor = 0;
      _showWhyLoading = false;
    });
  }

  FreshLines? _freshOf(GameReviewReport? report, AnalyzedMove m) =>
      report != null && identical(_freshFor, report) ? _fresh[m.ply] : null;

  /// Fetches (once) the fresh engine lines of a judged move.
  Future<FreshLines?> _ensureFresh(GameReviewReport report, AnalyzedMove m) {
    if (!identical(_freshFor, report)) {
      _freshFor = report;
      _fresh.clear();
      _freshPending.clear();
    }
    final have = _fresh[m.ply];
    if (have != null) return Future.value(have);
    final pending = _freshPending[m.ply];
    if (pending != null) return pending;
    final fut = ReviewEngineLines.fetchWith(ref, m);
    _freshPending[m.ply] = fut;
    fut.then((res) {
      if (!identical(_freshFor, report)) return;
      _fresh[m.ply] = res;
      if (mounted) setState(() {});
    });
    return fut;
  }

  /// Verdict confidence of [m] after the fresh re-check (when loaded).
  VerdictConfidence _confidenceOf(GameReviewReport? report, AnalyzedMove m) =>
      ReviewEngineLines.confidence(m, _freshOf(report, m));

  Future<void> _startShowWhy(
    GameReviewReport report,
    AnalyzedMove move, {
    bool best = false,
  }) async {
    _showWhyTimer?.cancel();
    final token = ++_showWhyToken;
    final startFen = best ? move.fenBefore : move.fenAfter;
    List<String> line() {
      final fresh = _freshOf(report, move);
      final pv = best
          ? ReviewEngineLines.bestPv(move, fresh)
          : ReviewEngineLines.punishPv(move, fresh);
      return ReviewEngineLines.playable(startFen, pv);
    }

    var moves = line();
    if (moves.length < 2) {
      setState(() => _showWhyLoading = true);
      try {
        await _ensureFresh(report, move).timeout(const Duration(seconds: 12));
      } catch (_) {}
      if (!mounted || token != _showWhyToken) return;
      moves = line();
    }
    setState(() {
      _showWhyLoading = false;
      _showWhyIsBest = best;
      _showWhyStartFen = startFen;
      _showWhyMovesUci = moves;
      _showWhyCursor = 0;
    });
    if (moves.isEmpty) return;
    // Animate the line ply by ply; the user can then step back and forth.
    _showWhyTimer = Timer.periodic(const Duration(milliseconds: 900), (t) {
      if (!mounted ||
          token != _showWhyToken ||
          _showWhyCursor >= _showWhyMovesUci.length) {
        t.cancel();
        return;
      }
      setState(() => _showWhyCursor++);
    });
  }

  void _stepShowWhy(int delta) {
    _showWhyTimer?.cancel();
    setState(() {
      _showWhyCursor =
          (_showWhyCursor + delta).clamp(0, _showWhyMovesUci.length);
    });
  }

  /// Checks whether the game followed or deviated from any line in the player's
  /// learned opening repertoire ("Your Theory" / "You deviated from what you learned").
  ({String status, String? lineName, String? expectedSan})? _checkRepertoireDeviation(
    GameReviewReport report,
    AnalyzedMove move,
    List<OpeningLine> repertoire,
    bool isAr,
  ) {
    if (repertoire.isEmpty || move.ply > 16) return null;
    final prefixUci = report.moves
        .take(move.ply - 1)
        .map((m) => m.uci)
        .toList(growable: false);
    for (final line in repertoire) {
      if (line.movesUci.length < move.ply) continue;
      var matchesPrefix = true;
      for (var i = 0; i < prefixUci.length; i++) {
        final stepPos = Chess.fromSetup(Setup.parseFen(report.moves[i].fenBefore));
        if (!isSameMove(stepPos, line.movesUci[i], prefixUci[i])) {
          matchesPrefix = false;
          break;
        }
      }
      if (!matchesPrefix) continue;
      final expectedUci = line.movesUci[move.ply - 1];
      final movePos = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      if (isSameMove(movePos, expectedUci, move.uci)) {
        return (status: 'theory', lineName: line.name(isAr), expectedSan: move.san);
      }
      if (move.moverSide == line.side) {
        String expSan = expectedUci;
        try {
          final p = Chess.fromSetup(Setup.parseFen(move.fenBefore));
          final m = Move.parse(expectedUci);
          if (m != null && p.isLegal(m)) {
            expSan = p.makeSan(m).$2;
          }
        } catch (_) {}
        return (status: 'deviated', lineName: line.name(isAr), expectedSan: expSan);
      }
    }
    return null;
  }

  /// Phase accuracies for ONE side (previously both players' moves were mixed
  /// into a single number). Uses the server's per-side values when present.
  static ({int? opening, int? middlegame, int? endgame}) _computePhaseAccuracies(
    GameReviewReport report,
    Side side,
  ) {
    final isWhite = side == Side.white;
    final srvOp =
        isWhite ? report.whiteOpeningAccuracy : report.blackOpeningAccuracy;
    final srvMid = isWhite
        ? report.whiteMiddlegameAccuracy
        : report.blackMiddlegameAccuracy;
    final srvEnd =
        isWhite ? report.whiteEndgameAccuracy : report.blackEndgameAccuracy;
    if (srvOp != null || srvMid != null || srvEnd != null) {
      return (
        opening: srvOp?.round(),
        middlegame: srvMid?.round(),
        endgame: srvEnd?.round(),
      );
    }
    final sideMoves = report.moves.where((m) => m.moverSide == side);
    double? avgFor(Iterable<AnalyzedMove> moves) {
      final list = moves.toList(growable: false);
      if (list.isEmpty) return null;
      var sum = 0.0;
      for (final m in list) {
        final loss = m.centipawnLoss.clamp(0, 600);
        sum += (100.0 * math.exp(-0.0038 * loss)).clamp(0.0, 100.0);
      }
      return sum / list.length;
    }

    final op = avgFor(sideMoves.where((m) => m.ply <= 16));
    final mid = avgFor(sideMoves.where((m) => m.ply > 16 && m.ply <= 40));
    final end = avgFor(sideMoves.where((m) => m.ply > 40));
    return (
      opening: op?.round(),
      middlegame: mid?.round(),
      endgame: end?.round(),
    );
  }

  @override
  void initState() {
    super.initState();
    _voiceCoach = ref.read(voiceCoachProvider);
    // Warm all review voice indexes so the first narration starts at once.
    ReviewVoicePack.load('en').ignore();
    ReviewVoicePack.load('ar').ignore();
    ReviewVoicePack.load('ar_eg').ignore();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final review = ref.read(reviewControllerProvider);
      if (review.report != null && !review.isAnalyzing) {
        final cur = review.currentMove;
        if (cur != null && cur.isError) _ensureFresh(review.report!, cur);
      }
    });
  }

  @override
  void dispose() {
    _showWhyTimer?.cancel();
    _storyAdvanceTimer?.cancel();
    _voiceCoach.stop();
    if (_reportedHidden) {
      final notifier = _shellNavNotifier;
      Future.microtask(() => notifier?.setHidden(false, branch: 3));
    }
    super.dispose();
  }

  Future<void> _stopSpeaking() async {
    _speakToken++;
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _narrationCaption = null;
      });
    }
    await _voiceCoach.stop();
  }

  /// Builds the voiced-review script of the move at [ply] (1-based).
  Future<NarrationScript?> _narrationFor(
    GameReviewReport report,
    int ply, {
    required bool isArabic,
  }) async {
    if (ply <= 0 || ply > report.moves.length) return null;
    final egyptian = isArabic && ref.read(settingsProvider).coachEgyptian;
    final pack = isArabic
        ? (egyptian
            ? (await ReviewVoicePack.load('ar_eg') ??
                await ReviewVoicePack.load('ar'))
            : await ReviewVoicePack.load('ar'))
        : await ReviewVoicePack.load('en');
    if (pack == null) return null;
    final move = report.moves[ply - 1];
    return ReviewNarrationComposer.compose(
      move,
      previous: ply >= 2 ? report.moves[ply - 2] : null,
      isArabic: isArabic,
      coachEgyptian: egyptian,
      has: pack.has,
      confidence: _confidenceOf(report, move),
    );
  }

  /// Voiced game review: the coach speaks the move with the offline phrase
  /// pack (seamless clips); falls back to TTS of [fallbackText].
  Future<void> _speakMove(
    GameReviewReport report,
    int ply, {
    required bool isArabic,
    required String fallbackText,
  }) async {
    final token = ++_speakToken;
    setState(() {
      _isSpeaking = true;
      _narrationCaption = null;
    });
    // A verdict is only spoken after the engine re-check of the move.
    if (ply >= 1 && ply <= report.moves.length) {
      final move = report.moves[ply - 1];
      if (move.isError && !move.verdictWithheld) {
        try {
          await _ensureFresh(report, move).timeout(const Duration(seconds: 8));
        } catch (_) {}
        if (!mounted || token != _speakToken) return;
      }
    }
    final script = await _narrationFor(report, ply, isArabic: isArabic);
    if (!mounted || token != _speakToken) return;
    void done() {
      if (mounted && token == _speakToken) {
        setState(() {
          _isSpeaking = false;
          _narrationCaption = null;
        });
      }
    }

    bool ok;
    if (script != null && script.voicedLines.isNotEmpty) {
      setState(() => _narrationCaption = script.voicedText);
      ok = await _voiceCoach.speakNarration(script, onFinished: done);
    } else {
      ok = await _voiceCoach.speak(fallbackText, isArabic: isArabic, onFinished: done);
    }
    if (!mounted || token != _speakToken) return;
    if (!ok) {
      done();
      return;
    }
    // Warm the next move's clips so stepping forward speaks instantly.
    final next = await _narrationFor(report, ply + 1, isArabic: isArabic);
    if (next != null && mounted && token == _speakToken) {
      _voiceCoach.prefetchNarration(next).ignore();
    }
  }

  String? _extractOpeningLabel(
    String pgn, {
    GameReviewReport? report,
    required EcoDatabase ecoDb,
    required bool isArabic,
  }) {
    final openingMatch = RegExp(r'\[Opening\s+"([^"]*)"\]').firstMatch(pgn);
    final opening = openingMatch?.group(1)?.trim();
    final ecoMatch = RegExp(r'\[ECO\s+"([^"]*)"\]').firstMatch(pgn);
    final eco = ecoMatch?.group(1)?.trim();

    if (opening != null && opening.isNotEmpty && opening != '?') {
      if (eco != null && eco.isNotEmpty && eco != '?') {
        return '$eco — $opening';
      }
      return opening;
    }
    if (report != null && report.moves.isNotEmpty) {
      final detected = ecoDb.detect(
        report.moves.take(24).map((m) => m.uci).toList(),
      );
      if (detected != null) {
        return '${detected.eco} — ${detected.name(isArabic)}';
      }
    }
    if (eco != null && eco.isNotEmpty && eco != '?') {
      return eco;
    }
    return null;
  }

  static bool _isDifferentBestMove(AnalyzedMove m) {
    final best = m.bestMoveUci;
    if (best == null) return false;
    try {
      final pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
      return !isSameMove(pos, best, m.uci);
    } catch (_) {
      return best != m.uci;
    }
  }

  List<AnalyzedMove> _mistakeMoves(GameReviewReport report) {
    return report.moves
        .where(
          (m) =>
              (m.classification == MoveClassification.mistake ||
                  m.classification == MoveClassification.blunder) &&
              m.isConfidentError &&
              _isDifferentBestMove(m),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      settingsProvider.select(
        (st) => (
          isArabic: st.isArabic,
          lichessUsername: st.lichessUsername,
          chessComUsername: st.chessComUsername,
          boardTheme: st.boardTheme,
          pieceSet: st.pieceSet,
          showCoordinates: st.showCoordinates,
          voiceCoachEnabled: st.voiceCoachEnabled,
          coachEgyptian: st.coachEgyptian,
        ),
      ),
    );
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    final review = ref.watch(reviewControllerProvider);
    final ctrl = ref.read(reviewControllerProvider.notifier);
    _shellNavNotifier = ref.read(shellNavHiddenProvider.notifier);
    _syncShellNav(review.report != null || review.isAnalyzing);
    final ecoDb = ref.watch(ecoDatabaseProvider).value ?? EcoDatabase.fallback;

    if (review.report != null &&
        !review.isAnalyzing &&
        ref.watch(reviewStoryAutoStartProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(reviewStoryAutoStartProvider.notifier).consume()) {
          final rep = ref.read(reviewControllerProvider).report;
          if (rep != null) {
            final side = PostGameService.resolveUserSide(
                  rep,
                  ref.read(settingsProvider),
                ) ??
                review.orientation;
            _enterStoryMode(rep, side);
          }
        }
      });
    }

    ref.listen<ReviewState>(reviewControllerProvider, (prev, next) {
      if (!next.isAnalyzing &&
          next.report != null &&
          !identical(prev?.report, next.report)) {
        final statsNotifier = ref.read(userStatsProvider.notifier);
        statsNotifier.recordGameReviewed();
        final curSettings = ref.read(settingsProvider);
        final avgAcc =
            (next.report!.whiteAccuracy + next.report!.blackAccuracy) / 2.0;
        ref
            .read(soundServiceProvider)
            .playVoiceClip(
              avgAcc >= 80.0 ? 'review_great' : 'review_improve',
              isArabic: curSettings.isArabic,
              voiceEnabled: curSettings.voiceCoachEnabled,
            )
            .ignore();
        final nowIso = DateTime.now().toUtc().toIso8601String();
        final rep = next.report!;
        final userSide = PostGameService.resolveUserSide(rep, curSettings);
        final arReg = curSettings.coachEgyptian
            ? CoachRegister.egyptian
            : CoachRegister.fusha;
        final existingCards = ref.read(userStatsProvider).mistakeCards;
        final newCards = <PersonalMistakeCard>[];
        for (final m in _mistakeMoves(rep)) {
          if (userSide != null && m.moverSide != userSide) continue;
          final bestSan = MoveExplainerService.bestSanOf(m) ?? m.bestMoveUci!;
          final card = PersonalMistakeCard(
            id: '',
            sourceTitle: '${rep.whiteName} vs ${rep.blackName}',
            fen: m.fenBefore,
            bestMoveUci: m.bestMoveUci!,
            playedUci: m.uci,
            playedSan: m.san,
            bestSan: bestSan,
            explanationAr: MoveExplainerService.explainError(m, arReg),
            explanationEn:
                MoveExplainerService.explainError(m, CoachRegister.english),
            centipawnLoss: m.centipawnLoss,
            addedAtIso: nowIso,
            updatedAtIso: nowIso,
          );
          // Re-reviewing a game must not reset a card's progress (nor
          // re-open its "never reviewed" XP).
          final existing = existingCards[card.canonicalKey];
          if (existing != null && !existing.deleted) continue;
          newCards.add(card);
        }
        statsNotifier.upsertMistakeCardsBatch(newCards);
        // Mistake-pattern statistics: only the player's own games.
        if (userSide != null) {
          ref.read(mistakePatternStoreProvider.notifier).upsert(
                GamePatternRecord(
                  gameKey: PostGameService.gameKey(rep),
                  dayIso: MistakeReviewScheduler.dayKey(DateTime.now()),
                  errors: rep.moves
                      .where((m) => m.moverSide == userSide && m.isConfidentError)
                      .length,
                  tags: PostGameService.tagsOfGame(rep, userSide),
                ),
              );
        }
      }

      if (next.selectedPly != prev?.selectedPly ||
          !identical(prev?.report, next.report)) {
        if (_inShowWhy || _showWhyLoading) {
          _exitShowWhy();
        }
        if (_whatIf != null) {
          _resetWhatIf(notify: true);
        }
        if (!identical(prev?.report, next.report) && _storyMode) {
          _exitStoryMode();
        }
        final cur = next.currentMove;
        if (next.report != null && !next.isAnalyzing && cur != null && cur.isError) {
          _ensureFresh(next.report!, cur);
        }
      }

      if (!identical(prev?.report, next.report)) {
        setState(() => _showAccuracyOverlay = next.report != null);
      } else if (next.selectedPly != prev?.selectedPly && _showAccuracyOverlay) {
        setState(() => _showAccuracyOverlay = false);
      }

      if (next.selectedPly != prev?.selectedPly) {
        final curSettings = ref.read(settingsProvider);
        final move = next.currentMove;
        if (move != null &&
            curSettings.voiceCoachEnabled &&
            curSettings.voiceAutoRead) {
          final curEcoDb =
              ref.read(ecoDatabaseProvider).value ?? EcoDatabase.fallback;
          final openingName = _extractOpeningLabel(
            next.pgnInput,
            report: next.report,
            ecoDb: curEcoDb,
            isArabic: curSettings.isArabic,
          );
          final explanation = MoveExplainerService.explain(
            move,
            isArabic: curSettings.isArabic,
            openingName: openingName,
            register: coachRegisterOf(curSettings),
            confidence: _confidenceOf(next.report, move),
            punishPv: ReviewEngineLines.punishPv(move, _freshOf(next.report, move)),
            bestPv: ReviewEngineLines.bestPv(move, _freshOf(next.report, move)),
          );
          _speakMove(
            next.report!,
            next.selectedPly,
            isArabic: curSettings.isArabic,
            fallbackText: explanation,
          );
        } else if (_isSpeaking) {
          _stopSpeaking();
        }
      }
    });

    final report = review.report;
    final basePos = review.displayedPosition;
    final currentMove = review.currentMove;
    final repertoireLines = ref.watch(
      openingsControllerProvider.select((o) => o.repertoireLines),
    );
    final repertoireMatch = (report != null && currentMove != null)
        ? _checkRepertoireDeviation(report, currentMove, repertoireLines, isAr)
        : null;

    // Board position while "Show me why" / "Show the better move" plays.
    Position pos = basePos;
    Move? showWhyLastMove;
    List<String> showWhySans = const [];
    if (_inShowWhy && currentMove != null) {
      try {
        final at = ReviewEngineLines.positionAt(
          _showWhyStartFen!,
          _showWhyMovesUci,
          _showWhyCursor,
        );
        pos = at.pos;
        showWhyLastMove = at.last;
        showWhySans = at.sans;
      } catch (_) {}
    }
    final anchorPos = pos;
    final activeStoryMoment = _storyMode &&
            !_storyCompleted &&
            _storyMoments.isNotEmpty &&
            _storyIndex < _storyMoments.length
        ? _storyMoments[_storyIndex]
        : null;
    Position? storyPos;
    if (activeStoryMoment != null) {
      try {
        storyPos = Position.setupPosition(
          Rule.chess,
          Setup.parseFen(activeStoryMoment.fenBefore),
        );
        pos = storyPos;
      } catch (_) {}
    }
    final canWhatIf = report != null && !_inShowWhy && !_storyMode;
    final activeWhatIf = canWhatIf && _whatIf?.active == true ? _whatIf : null;
    if (activeWhatIf != null) {
      pos = activeWhatIf.currentPosition;
    }
    final boardLastMove = activeStoryMoment != null
        ? _storyLastMove
        : (activeWhatIf != null
            ? activeWhatIf.lastMove
            : (_inShowWhy
                ? (showWhyLastMove ?? (_showWhyIsBest ? null : currentMove?.move))
                : currentMove?.move));
    final impulseInsight = report == null || !review.pgnInput.contains('%clk')
        ? null
        : ImpulseDetectorService.analyzeReport(
            report,
            pgn: review.pgnInput,
            userSide: PostGameService.resolveUserSide(
                  report,
                  ref.read(settingsProvider),
                ) ??
                review.orientation,
          );
    final reg = !settings.isArabic
        ? CoachRegister.english
        : (settings.coachEgyptian
            ? CoachRegister.egyptian
            : CoachRegister.fusha);
    final currentConfidence = currentMove == null
        ? VerdictConfidence.confident
        : _confidenceOf(report, currentMove);
    final currentWithheld = currentMove != null &&
        ReviewConfidence.isJudgement(currentMove.classification) &&
        currentConfidence != VerdictConfidence.confident;

    final openingLabel = _extractOpeningLabel(
      review.pgnInput,
      report: report,
      ecoDb: ecoDb,
      isArabic: isAr,
    );
    final mistakes = report == null ? const <AnalyzedMove>[] : _mistakeMoves(report);

    final shapes = <Shape>{};
    final annotations = <Square, Annotation>{};

    if (activeStoryMoment != null) {
      if (_storyShowHint) {
        final expected = Move.parse(activeStoryMoment.bestMoveUci);
        if (expected is NormalMove) {
          shapes.add(
            Arrow(color: AppColors.emerald, orig: expected.from, dest: expected.to),
          );
        }
      }
    } else if (activeWhatIf != null) {
      if (activeWhatIf.engineReplyMove is NormalMove) {
        final rm = activeWhatIf.engineReplyMove! as NormalMove;
        shapes.add(
          Arrow(
            color: AppColors.emerald.withValues(alpha: 0.78),
            orig: rm.from,
            dest: rm.to,
          ),
        );
      }
    } else if (_inShowWhy) {
      if (showWhyLastMove is NormalMove) {
        shapes.add(
          Arrow(
            color: _showWhyIsBest ? AppColors.emerald : AppColors.coral,
            orig: showWhyLastMove.from,
            dest: showWhyLastMove.to,
          ),
        );
      }
    } else if (currentMove != null) {
      if (currentMove.move is NormalMove) {
        final nm = currentMove.move as NormalMove;
        // A withheld verdict gets no symbol at all (wording only).
        if (!currentWithheld) {
          annotations[nm.to] = Annotation(
            symbol: currentMove.classification.symbol,
            color: currentMove.classification.color,
          );
        }
      }
      if (_isDifferentBestMove(currentMove) &&
          (currentMove.classification == MoveClassification.inaccuracy ||
              currentMove.classification == MoveClassification.mistake ||
              currentMove.classification == MoveClassification.blunder)) {
        final best = Move.parse(currentMove.bestMoveUci!);
        if (best is NormalMove) {
          shapes.add(
            Arrow(color: AppColors.emerald, orig: best.from, dest: best.to),
          );
        }
      }
    }

    final currentFresh = currentMove == null ? null : _freshOf(report, currentMove);
    final currentExplanation = currentMove == null
        ? null
        : MoveExplainerService.explain(
            currentMove,
            isArabic: isAr,
            openingName: openingLabel,
            register: reg,
            confidence: currentConfidence,
            punishPv: ReviewEngineLines.punishPv(currentMove, currentFresh),
            bestPv: ReviewEngineLines.bestPv(currentMove, currentFresh),
          );


    return Scaffold(
      appBar: AppBar(
        leading: (report != null || review.isAnalyzing)
            ? IconButton(
                tooltip: isAr ? 'العودة للمباريات' : 'Back to Games',
                onPressed: () {
                  _exitShowWhy();
                  ctrl.clearReport();
                },
                icon: const Icon(Icons.arrow_back_rounded),
              )
            : null,
        title: Text(
          isAr ? 'مباريات' : 'Games',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
        actions: [
          if (report != null)
            IconButton(
              tooltip: s.flip,
              onPressed: ctrl.flipBoard,
              icon: const Icon(Icons.swap_vert_rounded),
            ),
          if (report == null) ...[
            IconButton(
              key: const ValueKey('games_import_pgn_btn'),
              tooltip: s.importPgn,
              onPressed: () => _openImportDialog(context, review, s, isAr),
              icon: const Icon(Icons.add_rounded),
            ),
            IconButton(
              tooltip: isAr ? 'الملف الشخصي' : 'Profile',
              onPressed: () => context.push('/account'),
              icon: const Icon(Icons.person_outline_rounded),
            ),
          ]
          else
            // Secondary actions in one quiet "⋯" menu.
            PopupMenuButton<String>(
              key: const ValueKey('review_more_menu'),
              tooltip: isAr ? 'المزيد' : 'More',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (v) {
                switch (v) {
                  case 'accuracy':
                    setState(
                      () => _showAccuracyOverlay = !_showAccuracyOverlay,
                    );
                  case 'import':
                    _openImportDialog(context, review, s, isAr);
                  case 'profile':
                    context.push('/account');
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'accuracy',
                  child: Text(isAr ? 'ملخص الدقة' : 'Accuracy summary'),
                ),
                PopupMenuItem(value: 'import', child: Text(s.importPgn)),
                PopupMenuItem(
                  value: 'profile',
                  child: Text(isAr ? 'الملف الشخصي' : 'Profile'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: report == null && !review.isAnalyzing
            ? _EmptyReviewPrompt(
                s: s,
                isAr: isAr,
                errorKey: review.errorKey,
                savedGames: ref.watch(
                  userStatsProvider.select((st) => st.savedGames),
                ),
                ecoDb: ref.watch(ecoDatabaseProvider).value,
                lichessUser: settings.lichessUsername,
                chessComUser: settings.chessComUsername,
                isSyncing: ref.watch(accountSyncProvider).isSyncing,
                syncError: ref.watch(accountSyncProvider).errorMessage,
                masterGames: ref.watch(masterGamesDatabaseProvider).value ??
                    kSampleMasterGames,
                onAnalyzeSample: (pgn) => ctrl.analyzePgn(pgn),
                onOpenImport: () => _openImportDialog(context, review, s, isAr),
                onConnectAccounts: () => ConnectAccountsSheet.show(context),
                onSyncNow: () =>
                    ref.read(accountSyncProvider.notifier).syncNow(maxGames: 50),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final isSplit = ResponsiveLayout.isSplitBoard(constraints);
                  final rawBoardSize = ResponsiveLayout.boardSizeFor(
                    constraints,
                    reservedHorizontal: 54,
                    reservedVertical: 310,
                    maxPhoneSize: 480,
                    maxTabletSize: 720,
                  );
                  final boardSize = isSplit && report != null
                      ? math
                          .min(rawBoardSize, constraints.maxHeight - 88)
                          .clamp(200.0, 640.0)
                          .toDouble()
                      : rawBoardSize;

                  Widget buildProgressCard() => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${s.analyzingPly}: ${review.analyzedCount}/${review.totalPlies}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: ctrl.cancelAnalysis,
                                child: Text(s.cancel),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: review.totalPlies > 0
                                ? review.analyzedCount / review.totalPlies
                                : null,
                          ),
                        ],
                      ),
                    ),
                  );

                  Widget buildSummaryCard(GameReviewReport r) {
                    final phases =
                        _computePhaseAccuracies(r, review.orientation);
                    return Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _AccuracyPill(
                                  label: _displayPlayerName(r.whiteName, isAr),
                                  accuracy: r.whiteAccuracy,
                                  isWhite: true,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Text(
                                  r.result,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _AccuracyPill(
                                  label: _displayPlayerName(r.blackName, isAr),
                                  accuracy: r.blackAccuracy,
                                  isWhite: false,
                                ),
                              ),
                            ],
                          ),
                          if (phases.opening != null ||
                              phases.middlegame != null ||
                              phases.endgame != null) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (phases.opening != null)
                                  Expanded(
                                    child: _PhaseAccuracyChip(
                                      label: isAr ? 'الافتتاحية' : 'Opening',
                                      pct: phases.opening!,
                                    ),
                                  ),
                                if (phases.middlegame != null) ...[
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: _PhaseAccuracyChip(
                                      label: isAr ? 'وسط اللعب' : 'Middlegame',
                                      pct: phases.middlegame!,
                                    ),
                                  ),
                                ],
                                if (phases.endgame != null) ...[
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: _PhaseAccuracyChip(
                                      label: isAr ? 'نهاية اللعب' : 'Endgame',
                                      pct: phases.endgame!,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                          if (openingLabel != null ||
                              mistakes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (openingLabel != null)
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.menu_book_rounded,
                                          size: 15,
                                          color: Theme.of(context).hintColor,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            openingLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context).hintColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  const Spacer(),
                                if (mistakes.isNotEmpty)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () => _openRetryMistakes(
                                      context,
                                      mistakes,
                                      openingLabel,
                                    ),
                                    icon: const Icon(
                                      Icons.replay_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      '${s.retryMistakes} (${mistakes.length})',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          if (r.moves.length >= 6) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilledButton.tonalIcon(
                                  key: const ValueKey('review_story_mode_btn'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                  ),
                                  onPressed: () {
                                    if (_storyMode) {
                                      _exitStoryMode();
                                    } else {
                                      final side =
                                          PostGameService.resolveUserSide(
                                                r,
                                                ref.read(settingsProvider),
                                              ) ??
                                              review.orientation;
                                      _enterStoryMode(r, side);
                                    }
                                  },
                                  icon: Icon(
                                    _storyMode
                                        ? Icons.close_rounded
                                        : Icons.auto_stories_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _storyMode
                                        ? (isAr ? 'العودة للمراجعة' : 'Exit Story')
                                        : (isAr
                                            ? 'سيرة المباراة (30 ث)'
                                            : '30s Story Review'),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (impulseInsight != null &&
                              impulseInsight.totalErrors > 0) ...[
                            const SizedBox(height: 8),
                            Container(
                              key: const ValueKey('impulse_insight_strip'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppColors.darkSurfaceElevated
                                    : AppColors.lightSurfaceElevated,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? AppColors.darkBorder
                                      : AppColors.lightBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.speed_rounded,
                                    size: 15,
                                    color: impulseInsight.kind ==
                                            ErrorCauseKind.impulse
                                        ? AppColors.amber
                                        : Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      impulseInsight.summary(isAr),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                  }

                  Widget buildBoardWithEval() => Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ChessEvalBar(
                          centipawns: review.currentEval.centipawns,
                          mateIn: review.currentEval.mateIn,
                          orientationWhiteBottom:
                              review.orientation == Side.white,
                          width: 22,
                          height: boardSize,
                        ),
                        const SizedBox(width: 8),
                        ChessBoardWrapper(
                          size: boardSize,
                          orientation: activeStoryMoment?.playerSide ??
                              review.orientation,
                          boardTheme: settings.boardTheme,
                          pieceSet: settings.pieceSet,
                          showCoordinates: settings.showCoordinates,
                          shapes: shapes,
                          annotations:
                              (activeWhatIf != null || activeStoryMoment != null)
                                  ? const {}
                                  : annotations,
                          animateMoves: _inShowWhy,
                          onMove: (m, {viaDragAndDrop}) {
                            if (activeStoryMoment != null) {
                              _onStoryBoardMove(m, isAr);
                            } else if (canWhatIf) {
                              _onReviewWhatIfMove(anchorPos, m);
                            }
                          },
                          gameData: GameData(
                            fen: pos.fen,
                            playerSide: activeStoryMoment != null
                                ? (activeStoryMoment.playerSide == Side.white
                                    ? PlayerSide.white
                                    : PlayerSide.black)
                                : (canWhatIf
                                    ? PlayerSide.both
                                    : PlayerSide.none),
                            sideToMove: pos.turn,
                            validMoves: (activeStoryMoment != null || canWhatIf)
                                ? makeLegalMoves(pos)
                                : const {},
                            lastMove: boardLastMove,
                            kingSquareInCheck: pos.isCheck
                                ? pos.board.kingOf(pos.turn)
                                : null,
                          ),
                        ),
                      ],
                    ),
                  );

                  Widget buildPlaybackRow(GameReviewReport r) {
                    final nextMistake = mistakes.isEmpty
                        ? null
                        : mistakes.firstWhere(
                            (m) => m.ply > review.selectedPly,
                            orElse: () => mistakes.first,
                          );
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton.outlined(
                          tooltip: isAr ? 'أول نقلة' : 'First move',
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: review.selectedPly > 0
                              ? () => ctrl.selectPly(0)
                              : null,
                          icon: const Icon(Icons.first_page_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          tooltip: isAr ? 'النقلة السابقة' : 'Previous move',
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: review.selectedPly > 0
                              ? () => ctrl.selectPly(review.selectedPly - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        const SizedBox(width: 8),
                        if (nextMistake != null)
                          Flexible(
                            child: FilledButton.tonal(
                              key: const ValueKey('review_next_mistake_btn'),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: () {
                                _exitShowWhy();
                                ctrl.selectPly(nextMistake.ply);
                              },
                              child: Text(
                                isAr ? 'الخطأ التالي' : 'Next Mistake',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                '${review.selectedPly} / ${r.moves.length}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: isAr ? 'النقلة التالية' : 'Next move',
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: review.selectedPly < r.moves.length
                              ? () => ctrl.selectPly(review.selectedPly + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          tooltip: isAr ? 'آخر نقلة' : 'Last move',
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: review.selectedPly < r.moves.length
                              ? () => ctrl.selectPly(r.moves.length)
                              : null,
                          icon: const Icon(Icons.last_page_rounded),
                        ),
                      ],
                    );
                  }

                  Widget buildStoryCard() {
                    final isDarkCard =
                        Theme.of(context).brightness == Brightness.dark;
                    final bg = isDarkCard
                        ? AppColors.darkSurface
                        : AppColors.lightSurface;
                    final border = isDarkCard
                        ? AppColors.darkBorder
                        : AppColors.lightBorder;
                    if (_storyCompleted) {
                      return Container(
                        key: const ValueKey('story_completed_banner'),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              isAr
                                  ? 'أتممت سيرة المباراة · $_storySolvedCount / ${_storyMoments.length}'
                                  : 'Story complete · $_storySolvedCount / ${_storyMoments.length}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            FilledButton(
                              onPressed: _exitStoryMode,
                              child: Text(
                                isAr ? 'العودة للمراجعة' : 'Return to Review',
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    final moment = activeStoryMoment;
                    if (moment == null) return const SizedBox.shrink();
                    return Container(
                      key: const ValueKey('story_mode_card'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${_storyIndex + 1} / ${_storyMoments.length} · ${moment.kindLabel(isAr)}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              for (var i = 0; i < _storyMoments.length; i++)
                                Container(
                                  width: 7,
                                  height: 7,
                                  margin:
                                      const EdgeInsetsDirectional.only(start: 4),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: i == _storyIndex
                                        ? Theme.of(context).colorScheme.primary
                                        : border,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _storyFeedback ?? moment.prompt(isAr),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: () =>
                                    setState(() => _storyShowHint = true),
                                icon: const Icon(
                                  Icons.lightbulb_outline_rounded,
                                  size: 16,
                                ),
                                label: Text(isAr ? 'تلميح' : 'Hint'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _advanceStoryMoment(skipped: true),
                                child: Text(isAr ? 'تخطي' : 'Skip'),
                              ),
                              TextButton(
                                onPressed: _exitStoryMode,
                                child: Text(
                                  isAr ? 'العودة للمراجعة' : 'Exit',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }

                  Widget buildCoachCard(
                    AnalyzedMove move,
                    String explanation,
                  ) =>
                      _CoachExplanationCard(
                        move: move,
                        explanation: explanation,
                        s: s,
                        isAr: isAr,
                        reg: reg,
                        withheld: currentWithheld,
                        isSpeaking: _isSpeaking,
                        narrationCaption: _narrationCaption,
                        voiceEnabled: settings.voiceCoachEnabled,
                        inShowWhy: _inShowWhy,
                        showWhyIsBest: _showWhyIsBest,
                        showWhyLoading: _showWhyLoading,
                        showWhyStep: _showWhyCursor,
                        showWhySans: showWhySans,
                        hasBestMove: _isDifferentBestMove(move),
                        repertoireMatch: repertoireMatch,
                        whatIfState: activeWhatIf,
                        onExitWhatIf: () => _resetWhatIf(notify: true),
                        onStartShowWhy: report == null
                            ? null
                            : () => _startShowWhy(report, move),
                        onStartShowBest: report == null
                            ? null
                            : () => _startShowWhy(report, move, best: true),
                        onShowWhyBack: _showWhyCursor > 0
                            ? () => _stepShowWhy(-1)
                            : null,
                        onShowWhyNext:
                            _showWhyCursor < _showWhyMovesUci.length
                                ? () => _stepShowWhy(1)
                                : null,
                        onShowWhyReplay: report == null
                            ? null
                            : () => _startShowWhy(
                                  report,
                                  move,
                                  best: _showWhyIsBest,
                                ),
                        onStepPrev: review.selectedPly > 0
                            ? () => ctrl.selectPly(review.selectedPly - 1)
                            : null,
                        onStepNext: report != null &&
                                review.selectedPly < report.moves.length
                            ? () => ctrl.selectPly(review.selectedPly + 1)
                            : null,
                        onExitShowWhy: _exitShowWhy,
                        onToggleSpeak: () {
                          if (_isSpeaking) {
                            _stopSpeaking();
                          } else {
                            _speakMove(
                              review.report!,
                              review.selectedPly,
                              isArabic: isAr,
                              fallbackText: explanation,
                            );
                          }
                        },
                      );

                  if (isSplit) {
                    return Row(
                      children: [
                        SizedBox(
                          width: boardSize + 54,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                buildBoardWithEval(),
                                if (report != null) ...[
                                  const SizedBox(height: 10),
                                  buildPlaybackRow(report),
                                ],
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              4,
                              8,
                              16,
                              20,
                            ),
                            children: [
                              if (review.isAnalyzing) ...[
                                buildProgressCard(),
                                const SizedBox(height: 10),
                              ],
                              if (report != null) ...[
                                buildSummaryCard(report),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 56,
                                  child: _EvalChart(
                                    report: report,
                                    selectedPly: review.selectedPly,
                                    onSelectPly: (ply) {
                                      if (_showAccuracyOverlay) {
                                        setState(
                                          () => _showAccuracyOverlay = false,
                                        );
                                      }
                                      ctrl.selectPly(ply);
                                    },
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (_storyMode)
                                buildStoryCard()
                              else if (currentMove != null &&
                                  currentExplanation != null)
                                buildCoachCard(currentMove, currentExplanation)
                              else if (activeWhatIf != null)
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppColors.darkSurface
                                        : AppColors.lightSurface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? AppColors.darkBorder
                                          : AppColors.lightBorder,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        activeWhatIf.verdict(isAr) ??
                                            (isAr
                                                ? 'جاري تحليل النقلة...'
                                                : 'Evaluating branch...'),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      WhatIfReturnPill(
                                        isArabic: isAr,
                                        onPressed: () =>
                                            _resetWhatIf(notify: true),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  final maxByHeight =
                      (constraints.maxHeight - 270.0).clamp(240.0, 762.0);
                  final portraitBoardSize = math
                      .min(constraints.maxWidth - 38.0, maxByHeight)
                      .clamp(220.0, 762.0)
                      .toDouble();

                  Widget buildLotusPortraitHeader(GameReviewReport r) {
                    final viewingWhite = review.orientation == Side.white;
                    final opponent = _displayPlayerName(
                      viewingWhite ? r.blackName : r.whiteName,
                      isAr,
                    );
                    final String outcomeText;
                    final Color outcomeColor;
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;
                    if (r.result == '1-0') {
                      outcomeText = viewingWhite
                          ? (isAr ? 'فوز' : 'Won')
                          : (isAr ? 'خسارة' : 'Lost');
                      outcomeColor = viewingWhite
                          ? AppColors.emeraldText(isDark)
                          : AppColors.coralText(isDark);
                    } else if (r.result == '0-1') {
                      outcomeText = !viewingWhite
                          ? (isAr ? 'فوز' : 'Won')
                          : (isAr ? 'خسارة' : 'Lost');
                      outcomeColor = !viewingWhite
                          ? AppColors.emeraldText(isDark)
                          : AppColors.coralText(isDark);
                    } else {
                      outcomeText = isAr ? 'تعادل' : 'Draw';
                      outcomeColor = AppColors.amberText(isDark);
                    }
                    final playerAcc =
                        viewingWhite ? r.whiteAccuracy : r.blackAccuracy;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  isAr ? 'ضد $opponent' : 'vs. $opponent',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => setState(
                                  () => _showAccuracyOverlay =
                                      !_showAccuracyOverlay,
                                ),
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(minHeight: 40),
                                  child: Container(
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: outcomeColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '$outcomeText • ${playerAcc.toStringAsFixed(0)}%',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: outcomeColor,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (mistakes.isNotEmpty || r.moves.length >= 6) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (mistakes.isNotEmpty)
                                  FilledButton.tonalIcon(
                                    key: const ValueKey(
                                      'review_retry_mistakes_portrait_btn',
                                    ),
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size(0, 48),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                    ),
                                    onPressed: () => _openRetryMistakes(
                                      context,
                                      mistakes,
                                      openingLabel,
                                    ),
                                    icon: const Icon(
                                      Icons.replay_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      '${s.retryMistakes} (${mistakes.length})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                if (r.moves.length >= 6)
                                  FilledButton.tonalIcon(
                                    key: const ValueKey('review_story_mode_btn'),
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size(0, 48),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                    ),
                                    onPressed: () {
                                      if (_storyMode) {
                                        _exitStoryMode();
                                      } else {
                                        final side =
                                            PostGameService.resolveUserSide(
                                                  r,
                                                  ref.read(settingsProvider),
                                                ) ??
                                                review.orientation;
                                        _enterStoryMode(r, side);
                                      }
                                    },
                                    icon: Icon(
                                      _storyMode
                                          ? Icons.close_rounded
                                          : Icons.auto_stories_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _storyMode
                                          ? (isAr
                                              ? 'العودة للمراجعة'
                                              : 'Exit Story')
                                          : (isAr
                                              ? 'سيرة المباراة (30 ث)'
                                              : '30s Story Review'),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          if (impulseInsight != null &&
                              impulseInsight.totalErrors > 0) ...[
                            const SizedBox(height: 6),
                            Container(
                              key: const ValueKey('impulse_insight_strip'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppColors.darkSurfaceElevated
                                    : AppColors.lightSurfaceElevated,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? AppColors.darkBorder
                                      : AppColors.lightBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.speed_rounded,
                                    size: 15,
                                    color: impulseInsight.kind ==
                                            ErrorCauseKind.impulse
                                        ? AppColors.amber
                                        : Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      impulseInsight.summary(isAr),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ResponsiveContentBox(
                    maxWidth: 820,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 20),
                      children: [
                        if (review.isAnalyzing)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                            child: buildProgressCard(),
                          ),
                        if (report != null) buildLotusPortraitHeader(report),
                        Center(
                          child: SizedBox(
                            width: portraitBoardSize,
                            height: portraitBoardSize,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                ChessBoardWrapper(
                                  size: portraitBoardSize,
                                  edgeToEdge: true,
                                  orientation: activeStoryMoment?.playerSide ??
                                      review.orientation,
                                  boardTheme: settings.boardTheme,
                                  pieceSet: settings.pieceSet,
                                  showCoordinates: settings.showCoordinates,
                                  shapes: shapes,
                                  annotations: (activeWhatIf != null ||
                                          activeStoryMoment != null)
                                      ? const {}
                                      : annotations,
                                  animateMoves: _inShowWhy,
                                  onMove: (m, {viaDragAndDrop}) {
                                    if (activeStoryMoment != null) {
                                      _onStoryBoardMove(m, isAr);
                                    } else if (canWhatIf) {
                                      _onReviewWhatIfMove(anchorPos, m);
                                    }
                                  },
                                  gameData: GameData(
                                    fen: pos.fen,
                                    playerSide: activeStoryMoment != null
                                        ? (activeStoryMoment.playerSide ==
                                                Side.white
                                            ? PlayerSide.white
                                            : PlayerSide.black)
                                        : (canWhatIf
                                            ? PlayerSide.both
                                            : PlayerSide.none),
                                    sideToMove: pos.turn,
                                    validMoves: (activeStoryMoment != null ||
                                            canWhatIf)
                                        ? makeLegalMoves(pos)
                                        : const {},
                                    lastMove: boardLastMove,
                                    kingSquareInCheck: pos.isCheck
                                        ? pos.board.kingOf(pos.turn)
                                        : null,
                                  ),
                                ),
                                if (report != null && _showAccuracyOverlay)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => setState(
                                        () => _showAccuracyOverlay = false,
                                      ),
                                      child: Container(
                                        color: Colors.black
                                            .withValues(alpha: 0.14),
                                        alignment: Alignment.center,
                                        child: GestureDetector(
                                          onTap: () => setState(
                                            () => _showAccuracyOverlay = false,
                                          ),
                                          child: RepaintBoundary(
                                            key: _accuracyCardKey,
                                            child: _LotusAccuracyPopupCard(
                                              report: report,
                                              side: review.orientation,
                                              maxWidth: math.min(
                                                portraitBoardSize - 36,
                                                290.0,
                                              ),
                                              isAr: isAr,
                                              onShare: () => _shareAccuracyCard(
                                                context,
                                                report,
                                                review.orientation,
                                                isAr,
                                              ),
                                              onShareWebLink: () => _shareWebGameLink(
                                                context,
                                                report,
                                                review.pgnInput,
                                                isAr,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (report != null)
                          SizedBox(
                            height: 48,
                            child: _EvalChart(
                              report: report,
                              selectedPly: review.selectedPly,
                              onSelectPly: (ply) {
                                if (_showAccuracyOverlay) {
                                  setState(() => _showAccuracyOverlay = false);
                                }
                                ctrl.selectPly(ply);
                              },
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_storyMode)
                                buildStoryCard()
                              else ...[
                                if (report != null) ...[
                                  buildPlaybackRow(report),
                                  const SizedBox(height: 10),
                                ],
                                if (currentMove != null &&
                                    currentExplanation != null)
                                  buildCoachCard(currentMove, currentExplanation)
                                else if (activeWhatIf != null)
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? AppColors.darkSurface
                                          : AppColors.lightSurface,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? AppColors.darkBorder
                                            : AppColors.lightBorder,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          activeWhatIf.verdict(isAr) ??
                                              (isAr
                                                  ? 'جاري تحليل النقلة...'
                                                  : 'Evaluating branch...'),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        WhatIfReturnPill(
                                          isArabic: isAr,
                                          onPressed: () =>
                                              _resetWhatIf(notify: true),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  void _openRetryMistakes(
    BuildContext context,
    List<AnalyzedMove> mistakes,
    String? openingName,
  ) {
    _stopSpeaking();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _RetryMistakesSheet(
          mistakes: mistakes,
          openingName: openingName,
        ),
      ),
    );
  }

  void _openImportDialog(
    BuildContext context,
    ReviewState review,
    AppStrings s,
    bool isAr,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _ImportGameBottomSheet(
        initialPgn: review.pgnInput,
        s: s,
        isAr: isAr,
      ),
    );
  }
}

class _PhaseAccuracyChip extends StatelessWidget {
  const _PhaseAccuracyChip({required this.label, required this.pct});

  final String label;
  final int pct;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).hintColor,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$pct%',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _CoachExplanationCard extends StatefulWidget {
  const _CoachExplanationCard({
    required this.move,
    required this.explanation,
    required this.s,
    required this.isAr,
    required this.reg,
    required this.withheld,
    required this.isSpeaking,
    this.narrationCaption,
    required this.voiceEnabled,
    required this.inShowWhy,
    required this.showWhyIsBest,
    required this.showWhyLoading,
    required this.showWhyStep,
    required this.showWhySans,
    required this.hasBestMove,
    required this.repertoireMatch,
    this.whatIfState,
    this.onExitWhatIf,
    required this.onStartShowWhy,
    required this.onStartShowBest,
    required this.onShowWhyBack,
    required this.onShowWhyNext,
    required this.onShowWhyReplay,
    required this.onExitShowWhy,
    required this.onToggleSpeak,
    this.onStepPrev,
    this.onStepNext,
  });

  final AnalyzedMove move;
  final String explanation;
  final AppStrings s;
  final bool isAr;
  final CoachRegister reg;

  /// The engine is not sure of the verdict: it is only worded in the text.
  final bool withheld;
  final bool isSpeaking;

  /// Caption of the voiced review line being spoken (null when silent).
  final String? narrationCaption;
  final bool voiceEnabled;
  final bool inShowWhy;
  final bool showWhyIsBest;
  final bool showWhyLoading;
  final int showWhyStep;
  final List<String> showWhySans;
  final bool hasBestMove;
  final ({String status, String? lineName, String? expectedSan})? repertoireMatch;
  final WhatIfState? whatIfState;
  final VoidCallback? onExitWhatIf;
  final VoidCallback? onStartShowWhy;
  final VoidCallback? onStartShowBest;
  final VoidCallback? onShowWhyBack;
  final VoidCallback? onShowWhyNext;
  final VoidCallback? onShowWhyReplay;
  final VoidCallback onExitShowWhy;
  final VoidCallback onToggleSpeak;
  final VoidCallback? onStepPrev;
  final VoidCallback? onStepNext;

  @override
  State<_CoachExplanationCard> createState() => _CoachExplanationCardState();

  static String? _computeBestSan(AnalyzedMove move) {
    final bestUci = move.bestMoveUci;
    if (bestUci == null) return null;
    try {
      final Position pos = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      if (isSameMove(pos, bestUci, move.uci)) return null;
      final parsed = Move.parse(bestUci);
      if (parsed == null) return bestUci;
      final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
      if (!pos.isLegal(norm)) return bestUci;
      final (_, san) = pos.makeSan(norm);
      return san;
    } catch (_) {
      return bestUci == move.uci ? null : bestUci;
    }
  }
}

class _CoachExplanationCardState extends State<_CoachExplanationCard> {
  double _dragAccumDx = 0.0;

  @override
  Widget build(BuildContext context) {
    final move = widget.move;
    final explanation = widget.explanation;
    final s = widget.s;
    final isAr = widget.isAr;
    final reg = widget.reg;
    final withheld = widget.withheld;
    final isSpeaking = widget.isSpeaking;
    final narrationCaption = widget.narrationCaption;
    final inShowWhy = widget.inShowWhy;
    final showWhyLoading = widget.showWhyLoading;
    final showWhyStep = widget.showWhyStep;
    final showWhySans = widget.showWhySans;
    final hasBestMove = widget.hasBestMove;
    final repertoireMatch = widget.repertoireMatch;
    final onStartShowWhy = widget.onStartShowWhy;
    final onStartShowBest = widget.onStartShowBest;
    final onShowWhyBack = widget.onShowWhyBack;
    final onShowWhyNext = widget.onShowWhyNext;
    final onExitShowWhy = widget.onExitShowWhy;
    final onToggleSpeak = widget.onToggleSpeak;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cls = move.classification;
    final bestSan = (cls == MoveClassification.book ||
            cls == MoveClassification.best ||
            cls == MoveClassification.great ||
            cls == MoveClassification.brilliant)
        ? null
        : _CoachExplanationCard._computeBestSan(move);
    final isError = move.isError;
    final neutral = Theme.of(context).hintColor;
    final badgeColor = withheld ? neutral : cls.color;
    final verdictTextColor = withheld ? neutral : cls.textColor(isDark);
    final label = s.classificationLabel(cls.key);
    final normCaption = (narrationCaption ?? '').trim();
    final normExp = explanation.trim();
    final showNarrationCaption = isSpeaking &&
        normCaption.isNotEmpty &&
        normCaption != normExp &&
        !normExp.contains(normCaption);

    Widget link(String text, VoidCallback? onTap, {Key? key}) => TextButton(
          key: key,
          onPressed: onTap,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: const Size(48, 48),
          ),
          child: Text(text, style: const TextStyle(fontSize: 12.5)),
        );

    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return GestureDetector(
      key: const ValueKey('review_coach_swipe_card'),
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _dragAccumDx = 0.0,
      onHorizontalDragUpdate: (details) {
        _dragAccumDx += details.delta.dx;
        const threshold = 36.0;
        if (_dragAccumDx.abs() >= threshold) {
          final draggedRight = _dragAccumDx > 0;
          _dragAccumDx = 0.0;
          // In RTL swiping right advances to next move; in LTR swiping left advances.
          final stepForward = isRtl ? draggedRight : !draggedRight;
          if (stepForward) {
            if (widget.onStepNext != null) {
              appHapticFromContext(context, AppHapticKind.selection);
              widget.onStepNext!();
            }
          } else {
            if (widget.onStepPrev != null) {
              appHapticFromContext(context, AppHapticKind.selection);
              widget.onStepPrev!();
            }
          }
        }
      },
      onHorizontalDragEnd: (_) => _dragAccumDx = 0.0,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: badgeColor.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!withheld) ...[
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: badgeColor,
                    child: Text(
                      cls.symbol,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Container(
                      padding: withheld
                          ? EdgeInsets.zero
                          : const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                      decoration: withheld
                          ? null
                          : BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                      child: Text(
                        withheld
                            ? (isAr ? AppStrings.bidiLtr(move.san) : move.san)
                            : '${isAr ? AppStrings.bidiLtr(move.san) : move.san} — $label',
                        key: const ValueKey('review-verdict-label'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: verdictTextColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (bestSan != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: Text(
                        '${s.bestMoveLabel}: ${isAr ? AppStrings.bidiLtr(bestSan) : bestSan}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.emeraldText(isDark),
                        ),
                      ),
                    ),
                  IconButton(
                    key: const ValueKey('review_speak_on_demand_btn'),
                    tooltip: isSpeaking ? s.stopSpeaking : s.speakExplanation,
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: onToggleSpeak,
                    icon: Icon(
                      isSpeaking
                          ? Icons.stop_circle_rounded
                          : Icons.volume_up_rounded,
                      color: isSpeaking
                          ? AppColors.coralText(isDark)
                          : AppColors.emeraldText(isDark),
                    ),
                  ),
                ],
              ),
              if (widget.whatIfState != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.lightSurfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark
                          ? AppColors.darkBorder
                          : AppColors.lightBorder,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.whatIfState!.verdict(isAr) ??
                            (isAr
                                ? 'جاري تحليل النقلة...'
                                : 'Evaluating branch...'),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (widget.onExitWhatIf != null) ...[
                        const SizedBox(height: 6),
                        WhatIfReturnPill(
                          isArabic: isAr,
                          compact: true,
                          onPressed: widget.onExitWhatIf!,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (repertoireMatch != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: (repertoireMatch.status == 'theory'
                            ? AppColors.emerald
                            : AppColors.amber)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    repertoireMatch.status == 'theory'
                        ? (isAr
                            ? '✓ نظريتك (${repertoireMatch.lineName ?? ''})'
                            : '✓ Your Theory (${repertoireMatch.lineName ?? ''})')
                        : (isAr
                            ? 'لقد خرجت عمّا تعلّمته — المحفوظ كان ${repertoireMatch.expectedSan}'
                            : 'You deviated from what you learned — saved move: ${repertoireMatch.expectedSan}'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: repertoireMatch.status == 'theory'
                          ? AppColors.emeraldText(isDark)
                          : AppColors.amberText(isDark),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                explanation,
                key: const ValueKey('review-explanation'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
              ),
              if (showNarrationCaption) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.record_voice_over_rounded,
                      size: 16,
                      color: AppColors.emeraldText(isDark),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        normCaption,
                        key: const ValueKey('review-narration-caption'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          color: AppColors.emeraldText(isDark),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            if (inShowWhy) ...[
              const SizedBox(height: 6),
              Text(
                showWhySans.isEmpty
                    ? ReviewUiText.noLine(reg)
                    : ReviewUiText.lineCaption(showWhySans, showWhyStep, reg),
                key: const ValueKey('review-show-why-line'),
                style: TextStyle(fontSize: 12.5, color: neutral),
              ),
              Wrap(
                children: [
                  link(ReviewUiText.back(reg), onShowWhyBack),
                  link(ReviewUiText.next(reg), onShowWhyNext),
                  link(ReviewUiText.done(reg), onExitShowWhy),
                ],
              ),
            ] else if (isError && hasBestMove) ...[
              const SizedBox(height: 2),
              Wrap(
                children: [
                  if (!withheld)
                    link(
                      ReviewUiText.showWhy(reg),
                      showWhyLoading ? null : onStartShowWhy,
                      key: const ValueKey('review-show-why'),
                    ),
                  link(
                    ReviewUiText.showBetter(reg),
                    showWhyLoading ? null : onStartShowBest,
                    key: const ValueKey('review-show-better'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }
}

enum _RetryStatus { prompt, wrong, solved, revealed }

class _RetryMistakesSheet extends ConsumerStatefulWidget {
  const _RetryMistakesSheet({
    required this.mistakes,
    this.openingName,
  });

  final List<AnalyzedMove> mistakes;
  final String? openingName;

  @override
  ConsumerState<_RetryMistakesSheet> createState() =>
      _RetryMistakesSheetState();
}

class _RetryMistakesSheetState extends ConsumerState<_RetryMistakesSheet> {
  int _index = 0;
  int _attemptToken = 0;
  bool _showHint = false;
  int _solvedCount = 0;
  _RetryStatus _status = _RetryStatus.prompt;
  late String _boardFen;
  Move? _lastMove;

  AnalyzedMove get _current => widget.mistakes[_index];

  @override
  void initState() {
    super.initState();
    _loadCurrentPosition();
  }

  void _loadCurrentPosition() {
    _attemptToken++;
    _boardFen = _current.fenBefore;
    _lastMove = null;
    _showHint = false;
    _status = _RetryStatus.prompt;
  }

  void _onUserMove(Move move, {bool? viaDragAndDrop}) {
    if (_status == _RetryStatus.solved || _status == _RetryStatus.revealed) {
      return;
    }

    final m = _current;
    final Position posBefore = Chess.fromSetup(Setup.parseFen(m.fenBefore));
    final norm = move is NormalMove ? posBefore.normalizeMove(move) : move;
    final Position nextPos = posBefore.playUnchecked(norm);

    final isCorrect =
        isSameMove(posBefore, norm.uci, m.bestMoveUci) || nextPos.isCheckmate;
    final settings = ref.read(settingsProvider);

    if (isCorrect) {
      if (settings.hapticsEnabled) {
        appHaptic(ref, AppHapticKind.medium);
      }
      setState(() {
        _boardFen = nextPos.fen;
        _lastMove = norm;
        _status = _RetryStatus.solved;
        _solvedCount++;
      });
    } else {
      if (settings.hapticsEnabled) {
        appHaptic(ref, AppHapticKind.light);
      }
      final token = ++_attemptToken;
      final curIdx = _index;
      setState(() {
        _boardFen = nextPos.fen;
        _lastMove = norm;
        _status = _RetryStatus.wrong;
      });
      Future.delayed(const Duration(milliseconds: 520), () {
        if (!mounted || token != _attemptToken || curIdx != _index) return;
        setState(() {
          _boardFen = m.fenBefore;
          _lastMove = null;
        });
      });
    }
  }

  void _revealSolution() {
    ++_attemptToken;
    final m = _current;
    final bestUci = m.bestMoveUci;
    if (bestUci == null) return;
    final Position posBefore = Chess.fromSetup(Setup.parseFen(m.fenBefore));
    final parsed = Move.parse(bestUci);
    if (parsed == null) return;
    final norm = parsed is NormalMove ? posBefore.normalizeMove(parsed) : parsed;
    if (!posBefore.isLegal(norm)) return;
    final nextPos = posBefore.playUnchecked(norm);
    setState(() {
      _boardFen = nextPos.fen;
      _lastMove = norm;
      _showHint = true;
      _status = _RetryStatus.revealed;
    });
  }

  void _nextMistake() {
    if (_index + 1 >= widget.mistakes.length) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _index++;
      _loadCurrentPosition();
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      settingsProvider.select(
        (st) => (
          isArabic: st.isArabic,
          boardTheme: st.boardTheme,
          pieceSet: st.pieceSet,
          showCoordinates: st.showCoordinates,
        ),
      ),
    );
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    final m = _current;
    final total = widget.mistakes.length;

    final Position displayPos = Chess.fromSetup(Setup.parseFen(_boardFen));
    final canMove =
        _status == _RetryStatus.prompt || _status == _RetryStatus.wrong;

    final shapes = <Shape>{};
    if (_showHint && m.bestMoveUci != null) {
      final best = Move.parse(m.bestMoveUci!);
      if (best is NormalMove) {
        shapes.add(
          Arrow(color: AppColors.emerald, orig: best.from, dest: best.to),
        );
      }
    }

    final bestSan = _CoachExplanationCard._computeBestSan(m) ?? m.bestMoveUci;
    final isLast = _index + 1 >= total;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.retryMistakes,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_index + 1} / $total',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.emerald,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isSplit = ResponsiveLayout.isSplitBoard(constraints);
            final boardSize = ResponsiveLayout.boardSizeFor(
              constraints,
              reservedHorizontal: 28,
              reservedVertical: 290,
              maxPhoneSize: 420,
              maxTabletSize: 640,
            );

            Widget buildBoard() => ChessBoardWrapper(
              size: boardSize,
              orientation: m.moverSide,
              boardTheme: settings.boardTheme,
              pieceSet: settings.pieceSet,
              showCoordinates: settings.showCoordinates,
              shapes: shapes,
              onMove: _onUserMove,
              gameData: GameData(
                fen: _boardFen,
                playerSide: !canMove
                    ? PlayerSide.none
                    : (m.moverSide == Side.white
                          ? PlayerSide.white
                          : PlayerSide.black),
                sideToMove: displayPos.turn,
                validMoves: canMove ? makeLegalMoves(displayPos) : const {},
                lastMove: _lastMove,
                kingSquareInCheck: displayPos.isCheck
                    ? displayPos.board.kingOf(displayPos.turn)
                    : null,
              ),
            );

            Widget buildPromptCard() => Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MoveQualityBadge(
                          classification: m.classification.key,
                          size: 26,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'لعبت ${m.san} (${s.classificationLabel(m.classification.key)})'
                                : 'You played ${m.san} (${s.classificationLabel(m.classification.key)})',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: m.classification.color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      m.moverSide == Side.white
                          ? s.findBestMoveWhite
                          : s.findBestMoveBlack,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            );

            Widget buildActions() => Row(
              children: [
                if (_status == _RetryStatus.prompt ||
                    _status == _RetryStatus.wrong) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _showHint = true),
                      icon: const Icon(Icons.lightbulb_outline_rounded),
                      label: Text(s.hint),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _revealSolution,
                      icon: const Icon(Icons.visibility_outlined),
                      label: Text(s.showSolution),
                    ),
                  ),
                ] else
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _nextMistake,
                      icon: Icon(
                        isLast
                            ? Icons.done_all_rounded
                            : Icons.arrow_forward_rounded,
                      ),
                      label: Text(isLast ? s.confirm : s.nextStep),
                    ),
                  ),
              ],
            );

            if (isSplit) {
              return Row(
                children: [
                  SizedBox(
                    width: boardSize + 28,
                    child: Center(child: buildBoard()),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        4,
                        12,
                        16,
                        20,
                      ),
                      children: [
                        LinearProgressIndicator(
                          value: (_index +
                                  (_status == _RetryStatus.solved ? 1 : 0)) /
                              total,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        const SizedBox(height: 12),
                        buildPromptCard(),
                        const SizedBox(height: 12),
                        if (_status == _RetryStatus.wrong)
                          _StatusPill(
                            color: AppColors.coral,
                            icon: Icons.close_rounded,
                            text: s.wrongMove,
                          ),
                        if (_status == _RetryStatus.solved)
                          _StatusPill(
                            color: AppColors.emerald,
                            icon: Icons.check_circle_rounded,
                            text: isLast && _solvedCount == total
                                ? s.retryMistakesDone
                                : '${s.puzzleSolved} ($bestSan)',
                          ),
                        if (_status == _RetryStatus.revealed)
                          _StatusPill(
                            color: AppColors.sky,
                            icon: Icons.lightbulb_rounded,
                            text: '${s.bestMoveLabel}: $bestSan',
                          ),
                        const SizedBox(height: 12),
                        buildActions(),
                      ],
                    ),
                  ),
                ],
              );
            }

            return ResponsiveContentBox(
              maxWidth: 760,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                children: [
                  LinearProgressIndicator(
                    value: (_index + (_status == _RetryStatus.solved ? 1 : 0)) /
                        total,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const SizedBox(height: 10),
                  buildPromptCard(),
                  const SizedBox(height: 12),
                  Center(child: buildBoard()),
                  const SizedBox(height: 12),
                  if (_status == _RetryStatus.wrong)
                    _StatusPill(
                      color: AppColors.coral,
                      icon: Icons.close_rounded,
                      text: s.wrongMove,
                    ),
                  if (_status == _RetryStatus.solved)
                    _StatusPill(
                      color: AppColors.emerald,
                      icon: Icons.check_circle_rounded,
                      text: isLast && _solvedCount == total
                          ? s.retryMistakesDone
                          : '${s.puzzleSolved} ($bestSan)',
                    ),
                  if (_status == _RetryStatus.revealed)
                    _StatusPill(
                      color: AppColors.sky,
                      icon: Icons.lightbulb_rounded,
                      text: '${s.bestMoveLabel}: $bestSan',
                    ),
                  const SizedBox(height: 12),
                  buildActions(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontWeight: FontWeight.w700, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportGameBottomSheet extends ConsumerStatefulWidget {
  const _ImportGameBottomSheet({
    required this.initialPgn,
    required this.s,
    required this.isAr,
  });

  final String initialPgn;
  final AppStrings s;
  final bool isAr;

  @override
  ConsumerState<_ImportGameBottomSheet> createState() =>
      _ImportGameBottomSheetState();
}

class _ImportGameBottomSheetState
    extends ConsumerState<_ImportGameBottomSheet> {
  late final TextEditingController _pgnCtrl;
  late final TextEditingController _lichessCtrl;
  late final TextEditingController _chessComCtrl;

  bool _loadingLichess = false;
  bool _loadingChessCom = false;
  String? _lichessError;
  String? _chessComError;
  List<OnlineImportedGame>? _lichessGames;
  List<OnlineImportedGame>? _chessComGames;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _pgnCtrl = TextEditingController(text: widget.initialPgn);
    _lichessCtrl = TextEditingController(text: settings.lichessUsername);
    _chessComCtrl = TextEditingController(text: settings.chessComUsername);
  }

  @override
  void dispose() {
    _pgnCtrl.dispose();
    _lichessCtrl.dispose();
    _chessComCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchLichess() async {
    final user = _lichessCtrl.text.trim();
    if (user.isEmpty) return;
    ref.read(settingsProvider.notifier).setLichessUsername(user);
    setState(() {
      _loadingLichess = true;
      _lichessError = null;
    });
    try {
      final games = await ref
          .read(onlineImportServiceProvider)
          .fetchLichessGames(user);
      if (!mounted) return;
      setState(() {
        _loadingLichess = false;
        _lichessGames = games;
        if (games.isEmpty) {
          _lichessError = widget.s.noOnlineGamesFound;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingLichess = false;
        _lichessError = widget.s.onlineImportError;
      });
    }
  }

  Future<void> _fetchChessCom() async {
    final user = _chessComCtrl.text.trim();
    if (user.isEmpty) return;
    ref.read(settingsProvider.notifier).setChessComUsername(user);
    setState(() {
      _loadingChessCom = true;
      _chessComError = null;
    });
    try {
      final games = await ref
          .read(onlineImportServiceProvider)
          .fetchChessComGames(user);
      if (!mounted) return;
      setState(() {
        _loadingChessCom = false;
        _chessComGames = games;
        if (games.isEmpty) {
          _chessComError = widget.s.noOnlineGamesFound;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingChessCom = false;
        _chessComError = widget.s.onlineImportError;
      });
    }
  }

  void _analyzeAndClose(String pgn, {OnlineImportedGame? onlineGame}) {
    if (onlineGame != null) {
      ref.read(userStatsProvider.notifier).saveGame(onlineGame.toSavedGame());
    }
    Navigator.of(context).pop();
    ref.read(reviewControllerProvider.notifier).analyzePgn(pgn);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final isAr = widget.isAr;
    final savedGames = ref.watch(
      userStatsProvider.select((st) => st.savedGames),
    );
    final masterGames =
        ref.watch(masterGamesDatabaseProvider).value ?? kSampleMasterGames;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final height =
        (MediaQuery.of(context).size.height * 0.78).clamp(380.0, 660.0);

    return DefaultTabController(
      length: 3,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset + 12),
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.importPgn,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 10),
              TabBar(
                tabs: [
                  Tab(text: s.pgnPasteTab),
                  Tab(text: s.lichessTab),
                  Tab(text: s.chessComTab),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: TabBarView(
                  children: [
                    // Tab 1: Paste PGN + Classic + Saved
                    ListView(
                      children: [
                        TextField(
                          controller: _pgnCtrl,
                          maxLines: 5,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          decoration: InputDecoration(
                            hintText: s.pastePgnHint,
                            hintTextDirection: TextDirection.ltr,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => _analyzeAndClose(_pgnCtrl.text),
                          icon: const Icon(Icons.analytics_outlined),
                          label: Text(s.analyzeNow),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          s.loadSampleGame,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 6),
                        ...masterGames.map(
                          (g) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.history_edu_rounded,
                              color: AppColors.amber,
                            ),
                            title: Text(g.title(isAr)),
                            subtitle: Text(g.subtitle(isAr)),
                            onTap: () => _analyzeAndClose(g.pgn),
                          ),
                        ),
                        if (savedGames.isNotEmpty) ...[
                          const Divider(),
                          Text(
                            s.loadSavedGame,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          ...savedGames.take(6).map(
                            (g) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.sports_esports_outlined,
                              ),
                              title: Text('${g.title} (${g.result})'),
                              subtitle: Text('${g.moveCount} ${s.movesLabel}'),
                              onTap: () => _analyzeAndClose(g.pgn),
                            ),
                          ),
                        ],
                      ],
                    ),
                    // Tab 2: Lichess
                    _OnlineProviderTab(
                      controller: _lichessCtrl,
                      isAr: isAr,
                      hintLabel: s.usernameHint,
                      fetchLabel: s.fetchGames,
                      fetchingLabel: s.fetchingGames,
                      analyzeLabel: s.analyzeThisGame,
                      movesLabel: s.movesLabel,
                      isLoading: _loadingLichess,
                      errorText: _lichessError,
                      games: _lichessGames,
                      onFetch: _fetchLichess,
                      onSelectGame: (g) => _analyzeAndClose(g.pgn, onlineGame: g),
                      onAnalyzePgn: _analyzeAndClose,
                    ),
                    // Tab 3: Chess.com
                    _OnlineProviderTab(
                      controller: _chessComCtrl,
                      isAr: isAr,
                      hintLabel: s.usernameHint,
                      fetchLabel: s.fetchGames,
                      fetchingLabel: s.fetchingGames,
                      analyzeLabel: s.analyzeThisGame,
                      movesLabel: s.movesLabel,
                      isLoading: _loadingChessCom,
                      errorText: _chessComError,
                      games: _chessComGames,
                      onFetch: _fetchChessCom,
                      onSelectGame: (g) => _analyzeAndClose(g.pgn, onlineGame: g),
                      onAnalyzePgn: _analyzeAndClose,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnlineProviderTab extends StatelessWidget {
  const _OnlineProviderTab({
    required this.controller,
    required this.isAr,
    required this.hintLabel,
    required this.fetchLabel,
    required this.fetchingLabel,
    required this.analyzeLabel,
    required this.movesLabel,
    required this.isLoading,
    required this.errorText,
    required this.games,
    required this.onFetch,
    required this.onSelectGame,
    required this.onAnalyzePgn,
  });

  final TextEditingController controller;
  final bool isAr;
  final String hintLabel;
  final String fetchLabel;
  final String fetchingLabel;
  final String analyzeLabel;
  final String movesLabel;
  final bool isLoading;
  final String? errorText;
  final List<OnlineImportedGame>? games;
  final VoidCallback onFetch;
  final ValueChanged<OnlineImportedGame> onSelectGame;
  final ValueChanged<String> onAnalyzePgn;

  @override
  Widget build(BuildContext context) {
    final analytics = (games != null && games!.isNotEmpty && !isLoading)
        ? OnlineAnalyticsExtension.analyzeGames(
            games!,
            username: controller.text.trim(),
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => onFetch(),
                decoration: InputDecoration(
                  hintText: hintLabel,
                  prefixIcon: const Icon(Icons.person_search_rounded),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: isLoading ? null : onFetch,
              child: Text(fetchLabel),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (isLoading) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            fetchingLabel,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
        if (errorText != null && !isLoading)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.coral.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              errorText!,
              style: const TextStyle(
                color: AppColors.coral,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (games != null && games!.isNotEmpty && !isLoading)
          Expanded(
            child: ListView(
              children: [
                if (analytics != null) ...[
                  OnlineAnalyticsPanel(
                    analytics: analytics,
                    isAr: isAr,
                    onAnalyzePgn: onAnalyzePgn,
                  ),
                  const SizedBox(height: 10),
                ],
                for (var i = 0; i < games!.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Builder(
                    builder: (_) {
                      final g = games![i];
                      final wElo =
                          g.whiteRating != null ? ' (${g.whiteRating})' : '';
                      final bElo =
                          g.blackRating != null ? ' (${g.blackRating})' : '';
                      final subtitleParts = <String>[
                        g.timeClass.toUpperCase(),
                        if (g.moveCount > 0) '${g.moveCount} $movesLabel',
                        if (g.openingName != null) g.openingName!,
                      ];
                      return Card(
                        child: ListTile(
                          title: Text(
                            '${g.white}$wElo vs ${g.black}$bElo',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            subtitleParts.join(' • '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                g.result,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.amber,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                analyzeLabel,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.emerald,
                                ),
                              ),
                            ],
                          ),
                          onTap: () => onSelectGame(g),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

