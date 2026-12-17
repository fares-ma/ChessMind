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
import '../../core/engine/chess_engine_service.dart';
import '../../core/engine/cloud_eval_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/services/local_chess_coach_service.dart';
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
import '../account/player_calibration_service.dart';
import '../openings/openings_controller.dart';
import '../train/ai_coach_sheet.dart';
import '../train/mistake_flashcards_service.dart';
import '../train/playout_and_position_lab_screen.dart';
import 'game_review_service.dart';
import 'move_explainer_service.dart';
import 'online_analytics_service.dart';
import 'online_import_service.dart';
import 'mistake_review_schedule.dart';
import 'post_game_service.dart';
import 'review_confidence.dart';
import 'review_engine_lines.dart';
import 'review_narration_composer.dart';
import '../../core/audio/app_haptics.dart';

part 'review_screen_widgets.dart';

class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

typedef _MultiPvDisplayLine = ({
  int rank,
  String score,
  int? cp,
  int? mate,
  String pvText,
});

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  late final VoiceCoachService _voiceCoach;
  bool _isSpeaking = false;
  int _speakToken = 0;

  /// What the voiced review is saying right now (shown under the comment).
  String? _narrationCaption;

  String? _multiPvFen;
  bool _multiPvLoading = false;
  bool _multiPvIsCloud = false;
  int _multiPvDepth = 0;
  List<_MultiPvDisplayLine> _multiPvLines = const [];
  int _multiPvToken = 0;
  bool _showAdvancedAnalysis = false;
  bool _showAccuracyOverlay = false;
  final GlobalKey _accuracyCardKey = GlobalKey();

  Future<void> _shareAccuracyCard(
    BuildContext context,
    GameReviewReport report,
    Side side,
    bool isAr,
  ) async {
    final acc = side == Side.white ? report.whiteAccuracy : report.blackAccuracy;
    final fallback = isAr
        ? 'تحليل ChessMind • دقتي ${acc.toStringAsFixed(1)}% (${report.moves.length} نقلة)'
        : 'ChessMind Review • Accuracy ${acc.toStringAsFixed(1)}% (${report.moves.length} plies)';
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
        _loadMultiPv(review.displayedPosition, ref.read(settingsProvider));
        final cur = review.currentMove;
        if (cur != null && cur.isError) _ensureFresh(review.report!, cur);
      }
    });
  }

  @override
  void dispose() {
    _showWhyTimer?.cancel();
    _multiPvToken++;
    _voiceCoach.stop();
    super.dispose();
  }

  static String _formatUciPvToSan(
    Position startPos,
    List<String> movesUci, {
    int maxMoves = 6,
  }) {
    Position cur = startPos;
    final parts = <String>[];
    for (final raw in movesUci.take(maxMoves)) {
      final parsed = Move.parse(raw);
      if (parsed == null) break;
      final norm = parsed is NormalMove ? cur.normalizeMove(parsed) : parsed;
      if (!cur.isLegal(norm)) break;
      final moveNum = cur.fullmoves;
      final isWhite = cur.turn == Side.white;
      final (nextPos, san) = cur.makeSan(norm);
      if (isWhite) {
        parts.add('$moveNum. $san');
      } else if (parts.isEmpty) {
        parts.add('$moveNum... $san');
      } else {
        parts.add(san);
      }
      cur = nextPos;
    }
    return parts.join(' ');
  }

  Future<void> _loadMultiPv(
    Position pos,
    AppSettings settings, {
    bool force = false,
  }) async {
    final fen = pos.fen;
    if (!force &&
        _multiPvFen == fen &&
        (_multiPvLoading || _multiPvLines.isNotEmpty)) {
      return;
    }

    final token = ++_multiPvToken;
    if (mounted) {
      setState(() {
        _multiPvFen = fen;
        _multiPvLoading = true;
      });
    }

    try {
      if (settings.cloudEvalEnabled) {
        final cloud = await ref
            .read(cloudEvalServiceProvider)
            .fetchCloudEval(fen, multiPv: 3);
        if (!mounted || token != _multiPvToken) return;
        if (cloud != null && cloud.lines.isNotEmpty) {
          final formatted = cloud.lines.take(3).map((line) {
            final pvText = _formatUciPvToSan(pos, line.movesUci);
            return (
              rank: line.rank,
              score: line.scoreLabel(),
              cp: line.centipawns,
              mate: line.mateIn,
              pvText: pvText.isNotEmpty ? pvText : line.movesUci.take(4).join(' '),
            );
          }).toList(growable: false);

          setState(() {
            _multiPvLoading = false;
            _multiPvIsCloud = true;
            _multiPvDepth = cloud.depth;
            _multiPvLines = formatted;
          });
          return;
        }
      }

      final localLines = await ref
          .read(chessEngineProvider)
          .evaluateMultiPv(fen, multiPv: 3, depth: 8);
      if (!mounted || token != _multiPvToken) return;

      final formatted = localLines.take(3).map((line) {
        final pvText = _formatUciPvToSan(pos, line.pv);
        return (
          rank: line.rank,
          score: line.scoreLabel(),
          cp: line.centipawns,
          mate: line.mateIn,
          pvText: pvText.isNotEmpty ? pvText : line.pv.take(4).join(' '),
        );
      }).toList(growable: false);

      setState(() {
        _multiPvLoading = false;
        _multiPvIsCloud = false;
        _multiPvDepth = localLines.isNotEmpty ? localLines.first.depth : 8;
        _multiPvLines = formatted;
      });
    } catch (_) {
      if (!mounted || token != _multiPvToken) return;
      setState(() => _multiPvLoading = false);
    }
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
    final ecoDb = ref.watch(ecoDatabaseProvider).value ?? EcoDatabase.fallback;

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

      if (_showAdvancedAnalysis &&
          next.report != null &&
          !next.isAnalyzing &&
          (!identical(prev?.report, next.report) ||
              next.selectedPly != prev?.selectedPly)) {
        _loadMultiPv(next.displayedPosition, ref.read(settingsProvider));
      }

      if (next.selectedPly != prev?.selectedPly ||
          !identical(prev?.report, next.report)) {
        if (_inShowWhy || _showWhyLoading) {
          _exitShowWhy();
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
    final boardLastMove = _inShowWhy
        ? (showWhyLastMove ?? (_showWhyIsBest ? null : currentMove?.move))
        : currentMove?.move;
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

    if (_inShowWhy) {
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
          if (report == null)
            IconButton(
              tooltip: isAr ? 'الملف الشخصي' : 'Profile',
              onPressed: () => context.push('/account'),
              icon: const Icon(Icons.person_outline_rounded),
            )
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
                    maxTabletSize: 640,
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
                                  label: r.whiteName,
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
                                  label: r.blackName,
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
                          orientation: review.orientation,
                          boardTheme: settings.boardTheme,
                          pieceSet: settings.pieceSet,
                          showCoordinates: settings.showCoordinates,
                          shapes: shapes,
                          annotations: annotations,
                          animateMoves: _inShowWhy,
                          gameData: GameData(
                            fen: pos.fen,
                            playerSide: PlayerSide.none,
                            sideToMove: pos.turn,
                            validMoves: const {},
                            lastMove: boardLastMove,
                            kingSquareInCheck: pos.isCheck
                                ? pos.board.kingOf(pos.turn)
                                : null,
                          ),
                        ),
                      ],
                    ),
                  );

                  Widget buildPlaybackRow(GameReviewReport r) => Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton.outlined(
                          onPressed: review.selectedPly > 0
                              ? () => ctrl.selectPly(0)
                              : null,
                          icon: const Icon(Icons.first_page_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          onPressed: review.selectedPly > 0
                              ? () => ctrl.selectPly(review.selectedPly - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${review.selectedPly} / ${r.moves.length}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton.outlined(
                          onPressed: review.selectedPly < r.moves.length
                              ? () => ctrl.selectPly(review.selectedPly + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          onPressed: review.selectedPly < r.moves.length
                              ? () => ctrl.selectPly(r.moves.length)
                              : null,
                          icon: const Icon(Icons.last_page_rounded),
                        ),
                      ],
                    ),
                  );

                  Widget buildEvalChartCard(GameReviewReport r) => Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 14, 8),
                      child: SizedBox(
                        height: 110,
                        child: _EvalChart(
                          report: r,
                          selectedPly: review.selectedPly,
                          onSelectPly: ctrl.selectPly,
                        ),
                      ),
                    ),
                  );

                  Widget buildMoveChips(GameReviewReport r) => Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: r.moves.map((m) {
                      final selected = review.selectedPly == m.ply;
                      final prefix =
                          m.ply.isOdd ? '${((m.ply + 1) ~/ 2)}. ' : '';
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => ctrl.selectPly(m.ply),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? m.classification.color.withValues(alpha: 0.24)
                                : Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected
                                  ? m.classification.color
                                  : Theme.of(context).dividerColor,
                            ),
                          ),
                          child: Text(
                            m.verdictWithheld
                                ? '$prefix${m.san}'
                                : '$prefix${m.san} ${m.classification.symbol}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: m.isConfidentError
                                  ? m.classification.color
                                  : null,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );

                  Widget buildAdvancedToggleCard(Position curPos) =>
                      LotusElevatedCard(
                        onTap: () {
                          final next = !_showAdvancedAnalysis;
                          setState(() => _showAdvancedAnalysis = next);
                          if (next) {
                            _loadMultiPv(
                              curPos,
                              ref.read(settingsProvider),
                              force: true,
                            );
                          }
                        },
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        radius: 14,
                        child: Row(
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: _showAdvancedAnalysis
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).hintColor,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isAr
                                        ? 'تفاصيل متقدمة (للمتعمقين)'
                                        : 'Advanced Analysis Details',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    isAr
                                        ? 'مخطط التقييم، خطوط Stockfish، مختبر FEN، وقائمة النقلات'
                                        : 'Eval graph, Stockfish Multi-PV lines, Position Lab & move list',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context).hintColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _showAdvancedAnalysis
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 20,
                            ),
                          ],
                        ),
                      );

                  Widget buildKeyMomentsBar(GameReviewReport rep) {
                    final criticalMoves = rep.moves
                        .where((m) => m.isConfidentError)
                        .toList(growable: false);
                    if (criticalMoves.isEmpty) return const SizedBox.shrink();
                    final nextCritical = criticalMoves.firstWhere(
                      (m) => m.ply > review.selectedPly,
                      orElse: () => criticalMoves.first,
                    );
                    final isFirstBeforeAny = review.selectedPly == 0;
                    return LotusElevatedCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.flag_outlined,
                            color: Theme.of(context).hintColor,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isAr
                                  ? 'اللحظات الحاسمة: ${criticalMoves.length} أخطاء للانتباه'
                                  : 'Key Moments: ${criticalMoves.length} mistakes to review',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton.icon(
                            onPressed: () {
                              _exitShowWhy();
                              ctrl.selectPly(nextCritical.ply);
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.skip_next_rounded, size: 16),
                            label: Text(
                              isFirstBeforeAny
                                  ? (isAr ? 'أول خطأ' : 'First Mistake')
                                  : (isAr ? 'الخطأ التالي' : 'Next Mistake'),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  Widget buildLotusReviewInsightsStrip(GameReviewReport rep) {
                    final hasBadges = rep.badges.isNotEmpty;
                    final hasDev = rep.firstTheoryDeviationPly != null;
                    final hasHighlights = rep.highlights.isNotEmpty;
                    if (!hasBadges && !hasDev && !hasHighlights) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (hasBadges) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final b in rep.badges)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: Theme.of(context).dividerColor,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        b.icon,
                                        size: 14,
                                        color: Theme.of(context).hintColor,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        b.label(isAr),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (hasDev) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              _exitShowWhy();
                              ctrl.selectPly(rep.firstTheoryDeviationPly!);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Theme.of(context).dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.menu_book_rounded,
                                    size: 17,
                                    color: Theme.of(context).hintColor,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      isAr
                                          ? 'انحراف عن مسارك الافتتاحي في النقلة ${(rep.firstTheoryDeviationPly! + 1) ~/ 2}${rep.theoryDeviationExpectedSan != null ? ' (المسار: ${rep.theoryDeviationExpectedSan})' : ''}'
                                          : 'Left Your Theory on move ${(rep.firstTheoryDeviationPly! + 1) ~/ 2}${rep.firstTheoryDeviationPly!.isEven ? '...' : '.'}${rep.theoryDeviationExpectedSan != null ? ' (repertoire: ${rep.theoryDeviationExpectedSan})' : ''}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.chevron_right_rounded, // auto-mirrors in RTL
                                    size: 18,
                                    color: Theme.of(context).hintColor,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (hasHighlights)
                          SizedBox(
                            height: 68,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: rep.highlights.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                final h = rep.highlights[idx];
                                final hColor = Theme.of(context).dividerColor;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    _exitShowWhy();
                                    ctrl.selectPly(h.ply);
                                  },
                                  child: Container(
                                    width: 215,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: hColor),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                h.title(isAr),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              '${(h.ply + 1) ~/ 2}${h.moverSide == Side.white ? '.' : '...'} ${h.san}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: Theme.of(context)
                                                    .hintColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          h.subtitle(isAr),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Theme.of(context).hintColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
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

                  Widget buildPostGameEntry() => Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          key: const ValueKey('open-post-game'),
                          onPressed: () {
                            _stopSpeaking();
                            context.push('/post-game');
                          },
                          child: Text(ReviewUiText.title(reg)),
                        ),
                      );

                  Widget buildAskAiRow(Position curPos) => Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () {
                            final targetFen = currentMove?.fenBefore ?? curPos.fen;
                            final ev = currentMove != null
                                ? currentMove.evalBefore
                                : review.currentEval;
                            final evTxt = ev.mateIn != null
                                ? '#${ev.mateIn}'
                                : (ev.centipawns != null
                                    ? (ev.centipawns! / 100.0).toStringAsFixed(1)
                                    : null);
                            final pvSan = LocalChessCoachService.pvToSanList(
                              targetFen,
                              ev.pv,
                            );
                            final refSan = (currentMove != null &&
                                    currentMove.isError)
                                ? LocalChessCoachService.pvToSanList(
                                    currentMove.fenAfter,
                                    currentMove.evalAfter.pv,
                                  )
                                : const <String>[];
                            AiCoachSheet.show(
                              context,
                              positionContext: AiCoachPositionContext(
                                fen: targetFen,
                                fenAfter: currentMove?.fenAfter,
                                playedSan: currentMove?.san,
                                bestMoveSan: currentMove != null
                                    ? MoveExplainerService.bestSanOf(currentMove)
                                    : null,
                                evaluationText: evTxt,
                                pvMoves: pvSan,
                                refutationMoves: refSan,
                                userColor: currentMove?.moverSide == Side.white
                                    ? 'white'
                                    : (currentMove?.moverSide == Side.black
                                        ? 'black'
                                        : null),
                                isArabic: isAr,
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 17,
                          ),
                          label: Text(
                            isAr ? 'اسأل المدرب عن هذه النقلة' : 'Ask the coach about this move',
                          ),
                        ),
                      ),
                    ],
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
                                if (!review.isAnalyzing) ...[
                                  buildPostGameEntry(),
                                  const SizedBox(height: 8),
                                ],
                                buildKeyMomentsBar(report),
                                const SizedBox(height: 8),
                                buildLotusReviewInsightsStrip(report),
                                const SizedBox(height: 8),
                              ],
                              if (currentMove != null &&
                                  currentExplanation != null) ...[
                                buildCoachCard(currentMove, currentExplanation),
                                const SizedBox(height: 8),
                              ],
                              if (report != null && !review.isAnalyzing) ...[
                                buildAskAiRow(pos),
                                const SizedBox(height: 10),
                                buildAdvancedToggleCard(pos),
                                if (_showAdvancedAnalysis) ...[
                                  const SizedBox(height: 10),
                                  buildEvalChartCard(report),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => PlayoutScreen(
                                                initialFen: pos.fen,
                                              ),
                                            ),
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.psychology_alt_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          isAr ? 'اعرض السبب / استكمل الدور' : 'Show Why / Playout',
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  PositionAnalyzerScreen(
                                                initialFen: pos.fen,
                                              ),
                                            ),
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.biotech_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          isAr ? 'مختبر FEN' : 'Position Lab',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  _MultiPvEngineCard(
                                    s: s,
                                    isLoading: _multiPvLoading,
                                    isCloud: _multiPvIsCloud,
                                    depth: _multiPvDepth,
                                    lines: _multiPvLines,
                                    onRefresh: () => _loadMultiPv(
                                      pos,
                                      ref.read(settingsProvider),
                                      force: true,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  buildMoveChips(report),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  final portraitBoardSize = math
                      .min(constraints.maxWidth, 520.0)
                      .clamp(220.0, 520.0)
                      .toDouble();

                  Widget buildLotusPortraitHeader(GameReviewReport r) {
                    final viewingWhite = review.orientation == Side.white;
                    final opponent = viewingWhite ? r.blackName : r.whiteName;
                    final String outcomeText;
                    final Color outcomeColor;
                    if (r.result == '1-0') {
                      outcomeText = viewingWhite
                          ? (isAr ? 'فوز' : 'Won')
                          : (isAr ? 'خسارة' : 'Lost');
                      outcomeColor =
                          viewingWhite ? AppColors.emerald : AppColors.coral;
                    } else if (r.result == '0-1') {
                      outcomeText = !viewingWhite
                          ? (isAr ? 'فوز' : 'Won')
                          : (isAr ? 'خسارة' : 'Lost');
                      outcomeColor =
                          !viewingWhite ? AppColors.emerald : AppColors.coral;
                    } else {
                      outcomeText = isAr ? 'تعادل' : 'Draw';
                      outcomeColor = AppColors.amber;
                    }
                    final playerAcc =
                        viewingWhite ? r.whiteAccuracy : r.blackAccuracy;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Row(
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
                              () => _showAccuracyOverlay = !_showAccuracyOverlay,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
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
                                  orientation: review.orientation,
                                  boardTheme: settings.boardTheme,
                                  pieceSet: settings.pieceSet,
                                  showCoordinates: settings.showCoordinates,
                                  shapes: shapes,
                                  annotations: annotations,
                                  animateMoves: _inShowWhy,
                                  gameData: GameData(
                                    fen: pos.fen,
                                    playerSide: PlayerSide.none,
                                    sideToMove: pos.turn,
                                    validMoves: const {},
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
                            height: 82,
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
                              if (report != null) ...[
                                buildPlaybackRow(report),
                                const SizedBox(height: 8),
                                if (!review.isAnalyzing) ...[
                                  buildPostGameEntry(),
                                  const SizedBox(height: 8),
                                ],
                                buildKeyMomentsBar(report),
                                const SizedBox(height: 8),
                                buildLotusReviewInsightsStrip(report),
                                const SizedBox(height: 8),
                              ],
                              if (currentMove != null &&
                                  currentExplanation != null)
                                buildCoachCard(currentMove, currentExplanation),
                              if (report != null && !review.isAnalyzing) ...[
                                const SizedBox(height: 8),
                                buildAskAiRow(pos),
                                const SizedBox(height: 10),
                                buildAdvancedToggleCard(pos),
                                if (_showAdvancedAnalysis) ...[
                                  const SizedBox(height: 10),
                                  _MultiPvEngineCard(
                                    s: s,
                                    isLoading: _multiPvLoading,
                                    isCloud: _multiPvIsCloud,
                                    depth: _multiPvDepth,
                                    lines: _multiPvLines,
                                    onRefresh: () => _loadMultiPv(
                                      pos,
                                      ref.read(settingsProvider),
                                      force: true,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  buildMoveChips(report),
                                ],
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

class _CoachExplanationCard extends StatelessWidget {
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
    required this.onStartShowWhy,
    required this.onStartShowBest,
    required this.onShowWhyBack,
    required this.onShowWhyNext,
    required this.onShowWhyReplay,
    required this.onExitShowWhy,
    required this.onToggleSpeak,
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
  final VoidCallback? onStartShowWhy;
  final VoidCallback? onStartShowBest;
  final VoidCallback? onShowWhyBack;
  final VoidCallback? onShowWhyNext;
  final VoidCallback? onShowWhyReplay;
  final VoidCallback onExitShowWhy;
  final VoidCallback onToggleSpeak;

  @override
  Widget build(BuildContext context) {
    final cls = move.classification;
    // A book/best/brilliant move needs no "Best: X" alternative — showing one
    // next to a "book move" verdict reads as a contradiction.
    final bestSan = (cls == MoveClassification.book ||
            cls == MoveClassification.best ||
            cls == MoveClassification.brilliant)
        ? null
        : _computeBestSan(move);
    final isError = move.isError;
    final neutral = Theme.of(context).hintColor;
    final badgeColor = withheld ? neutral : cls.color;
    final label = s.classificationLabel(cls.key);
    Widget link(String text, VoidCallback? onTap, {Key? key}) => TextButton(
          key: key,
          onPressed: onTap,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          child: Text(text, style: const TextStyle(fontSize: 12.5)),
        );

    return Card(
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
                      color: Colors.black,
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
                      // A withheld verdict is said in the sentence below,
                      // never as a label.
                      withheld
                          ? (isAr ? AppStrings.bidiLtr(move.san) : move.san)
                          : '${isAr ? AppStrings.bidiLtr(move.san) : move.san} — $label',
                      key: const ValueKey('review-verdict-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: badgeColor,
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
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.emerald,
                      ),
                    ),
                  ),
                if (voiceEnabled)
                  IconButton(
                    tooltip: isSpeaking ? s.stopSpeaking : s.speakExplanation,
                    visualDensity: VisualDensity.compact,
                    onPressed: onToggleSpeak,
                    icon: Icon(
                      isSpeaking
                          ? Icons.stop_circle_rounded
                          : Icons.volume_up_rounded,
                      color: isSpeaking ? AppColors.coral : AppColors.emerald,
                    ),
                  ),
              ],
            ),
            if (repertoireMatch != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (repertoireMatch!.status == 'theory'
                          ? AppColors.emerald
                          : AppColors.amber)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  repertoireMatch!.status == 'theory'
                      ? (isAr
                          ? '✓ نظريتك (${repertoireMatch!.lineName ?? ''})'
                          : '✓ Your Theory (${repertoireMatch!.lineName ?? ''})')
                      : (isAr
                          ? 'لقد خرجت عمّا تعلّمته — المحفوظ كان ${repertoireMatch!.expectedSan}'
                          : 'You deviated from what you learned — saved move: ${repertoireMatch!.expectedSan}'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: repertoireMatch!.status == 'theory'
                        ? AppColors.emerald
                        : AppColors.amber,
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
            if (isSpeaking &&
                narrationCaption != null &&
                narrationCaption!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.record_voice_over_rounded,
                    size: 16,
                    color: AppColors.emerald,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      narrationCaption!,
                      key: const ValueKey('review-narration-caption'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w600,
                        color: AppColors.emerald,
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
    );
  }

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

class _MultiPvEngineCard extends StatelessWidget {
  const _MultiPvEngineCard({
    required this.s,
    required this.isLoading,
    required this.isCloud,
    required this.depth,
    required this.lines,
    required this.onRefresh,
  });

  final AppStrings s;
  final bool isLoading;
  final bool isCloud;
  final int depth;
  final List<_MultiPvDisplayLine> lines;
  final VoidCallback onRefresh;

  Color _scoreColor(_MultiPvDisplayLine line) {
    if (line.mate != null) {
      return line.mate! >= 0 ? AppColors.emerald : AppColors.coral;
    }
    final cp = line.cp ?? 0;
    if (cp >= 50) return AppColors.emerald;
    if (cp <= -50) return AppColors.coral;
    return AppColors.amber;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeColor = isCloud ? AppColors.emerald : AppColors.sky;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: (isCloud ? AppColors.emerald : theme.dividerColor).withValues(
            alpha: isCloud ? 0.45 : 0.9,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  isCloud ? Icons.cloud_done_rounded : Icons.memory_rounded,
                  size: 16,
                  color: badgeColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.topEngineLines,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (depth > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: badgeColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      isCloud
                          ? '${s.cloudEvalBadge} • ${s.depthLabel} $depth'
                          : '${s.depthLabel} $depth',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: s.analyzeNow,
                  onPressed: isLoading ? null : onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                ),
              ],
            ),
            if (isLoading) ...[
              const SizedBox(height: 6),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (lines.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (var i = 0; i < lines.length; i++) ...[
                Padding(
                  padding: EdgeInsets.only(bottom: i < lines.length - 1 ? 5 : 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: theme.dividerColor.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${lines[i].rank}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _scoreColor(lines[i]).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          lines[i].score,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: _scoreColor(lines[i]),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            lines[i].pvText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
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
              maxTabletSize: 560,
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

