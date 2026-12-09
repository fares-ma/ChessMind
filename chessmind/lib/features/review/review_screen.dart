import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/voice_coach_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/engine/cloud_eval_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/services/external_ai_coach_service.dart';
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
import '../account/player_calibration_service.dart';
import '../openings/openings_controller.dart';
import '../train/ai_coach_sheet.dart';
import '../train/mistake_flashcards_service.dart';
import '../train/playout_and_position_lab_screen.dart';
import 'game_review_service.dart';
import 'move_explainer_service.dart';
import 'online_analytics_service.dart';
import 'online_import_service.dart';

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

  // Interactive Lotus "Show why / أظهر السبب" refutation stepper state
  List<String> _showWhyMovesUci = const [];
  int _showWhyCursor = 0;
  bool _showWhyLoading = false;
  int _showWhyToken = 0;

  bool get _inShowWhy => _showWhyMovesUci.isNotEmpty;

  void _exitShowWhy() {
    if (_showWhyMovesUci.isEmpty && !_showWhyLoading) return;
    _showWhyToken++;
    setState(() {
      _showWhyMovesUci = const [];
      _showWhyCursor = 0;
      _showWhyLoading = false;
    });
  }

  Future<void> _startShowWhy(AnalyzedMove move) async {
    final token = ++_showWhyToken;
    if (move.evalAfter.pv.length >= 2) {
      setState(() {
        _showWhyMovesUci = move.evalAfter.pv.take(4).toList(growable: false);
        _showWhyCursor = 1;
        _showWhyLoading = false;
      });
      return;
    }
    setState(() => _showWhyLoading = true);
    try {
      final engine = ref.read(chessEngineProvider);
      final eval = await engine.evaluate(
        move.fenAfter,
        depth: engine.isNativeStockfish ? 10 : 2,
        moveTimeMs: engine.isNativeStockfish ? 260 : null,
      );
      if (!mounted || token != _showWhyToken) return;
      final pv = eval.pv.isNotEmpty
          ? eval.pv.take(4).toList(growable: false)
          : (eval.bestMoveUci != null ? [eval.bestMoveUci!] : const <String>[]);
      setState(() {
        _showWhyMovesUci = pv;
        _showWhyCursor = pv.isNotEmpty ? 1 : 0;
        _showWhyLoading = false;
      });
    } catch (_) {
      if (mounted && token == _showWhyToken) {
        setState(() => _showWhyLoading = false);
      }
    }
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
        if (line.movesUci[i] != prefixUci[i]) {
          matchesPrefix = false;
          break;
        }
      }
      if (!matchesPrefix) continue;
      final expectedUci = line.movesUci[move.ply - 1];
      if (expectedUci == move.uci) {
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

  static ({int? opening, int? middlegame, int? endgame}) _computePhaseAccuracies(
    GameReviewReport report,
  ) {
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

    final op = avgFor(report.moves.where((m) => m.ply <= 16));
    final mid = avgFor(report.moves.where((m) => m.ply > 16 && m.ply <= 40));
    final end = avgFor(report.moves.where((m) => m.ply > 40));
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final review = ref.read(reviewControllerProvider);
      if (review.report != null && !review.isAnalyzing) {
        _loadMultiPv(review.displayedPosition, ref.read(settingsProvider));
      }
    });
  }

  @override
  void dispose() {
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

  Future<void> _speakExplanation(
    String text, {
    required bool isArabic,
  }) async {
    final token = ++_speakToken;
    setState(() => _isSpeaking = true);
    final ok = await _voiceCoach.speak(
      text,
      isArabic: isArabic,
      onFinished: () {
        if (mounted && token == _speakToken) {
          setState(() => _isSpeaking = false);
        }
      },
    );
    if (!mounted || token != _speakToken) return;
    if (!ok) {
      setState(() => _isSpeaking = false);
    }
  }

  Future<void> _stopSpeaking() async {
    _speakToken++;
    if (mounted) {
      setState(() => _isSpeaking = false);
    }
    await _voiceCoach.stop();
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

  List<AnalyzedMove> _mistakeMoves(GameReviewReport report) {
    return report.moves
        .where(
          (m) =>
              (m.classification == MoveClassification.mistake ||
                  m.classification == MoveClassification.blunder) &&
              m.bestMoveUci != null &&
              m.bestMoveUci != m.uci,
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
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
        for (final m in _mistakeMoves(next.report!)) {
          String bestSan = m.bestMoveUci!;
          try {
            final beforePos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
            final bm = Move.parse(m.bestMoveUci!);
            if (bm != null && beforePos.isLegal(bm)) {
              bestSan = beforePos.makeSan(bm).$2;
            }
          } catch (_) {}
          final card = PersonalMistakeCard(
            id: '',
            sourceTitle: '${next.report!.whiteName} vs ${next.report!.blackName}',
            fen: m.fenBefore,
            bestMoveUci: m.bestMoveUci!,
            playedUci: m.uci,
            playedSan: m.san,
            bestSan: bestSan,
            explanationAr:
                'النقلة الأفضل كانت $bestSan بدلاً من ${m.san}',
            explanationEn:
                'Best move was $bestSan instead of ${m.san}',
            centipawnLoss: m.centipawnLoss,
            addedAtIso: nowIso,
            updatedAtIso: nowIso,
          );
          statsNotifier.upsertMistakeCard(card);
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
          );
          _speakExplanation(explanation, isArabic: curSettings.isArabic);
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

    // Advance board position when actively stepping through "Show why / أظهر السبب"
    Position pos = basePos;
    Move? showWhyLastMove;
    if (_inShowWhy && currentMove != null) {
      try {
        Position cur = Chess.fromSetup(Setup.parseFen(currentMove.fenAfter));
        for (var i = 0; i < _showWhyCursor && i < _showWhyMovesUci.length; i++) {
          final mv = Move.parse(_showWhyMovesUci[i]);
          if (mv == null) break;
          final norm = mv is NormalMove ? cur.normalizeMove(mv) : mv;
          if (!cur.isLegal(norm)) break;
          cur = cur.playUnchecked(norm);
          showWhyLastMove = norm;
        }
        pos = cur;
      } catch (_) {}
    }

    final openingLabel = _extractOpeningLabel(
      review.pgnInput,
      report: report,
      ecoDb: ecoDb,
      isArabic: isAr,
    );
    final mistakes = report == null ? const <AnalyzedMove>[] : _mistakeMoves(report);

    final shapes = <Shape>{};
    final annotations = <Square, Annotation>{};

    if (_inShowWhy && showWhyLastMove is NormalMove) {
      shapes.add(
        Arrow(
          color: AppColors.coral,
          orig: showWhyLastMove.from,
          dest: showWhyLastMove.to,
        ),
      );
    } else if (currentMove != null) {
      if (currentMove.move is NormalMove) {
        final nm = currentMove.move as NormalMove;
        annotations[nm.to] = Annotation(
          symbol: currentMove.classification.symbol,
          color: currentMove.classification.color,
        );
      }
      if (currentMove.bestMoveUci != null &&
          currentMove.bestMoveUci != currentMove.uci &&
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

    final currentExplanation = currentMove == null
        ? null
        : MoveExplainerService.explain(
            currentMove,
            isArabic: isAr,
            openingName: openingLabel,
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
          if (report != null) ...[
            IconButton(
              tooltip: isAr ? 'ملخص الدقة' : 'Accuracy summary',
              onPressed: () =>
                  setState(() => _showAccuracyOverlay = !_showAccuracyOverlay),
              icon: Icon(
                _showAccuracyOverlay
                    ? Icons.analytics_rounded
                    : Icons.analytics_outlined,
              ),
            ),
            IconButton(
              tooltip: s.importPgn,
              onPressed: () => _openImportDialog(context, review, s, isAr),
              icon: const Icon(Icons.upload_file_outlined),
            ),
            IconButton(
              tooltip: s.flip,
              onPressed: ctrl.flipBoard,
              icon: const Icon(Icons.swap_vert_rounded),
            ),
          ],
          IconButton(
            tooltip: isAr ? 'الملف الشخصي' : 'Profile',
            onPressed: () => context.push('/account'),
            icon: const Icon(Icons.person_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: report == null && !review.isAnalyzing
            ? _EmptyReviewPrompt(
                s: s,
                isAr: isAr,
                errorKey: review.errorKey,
                savedGames: ref.watch(userStatsProvider).savedGames,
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
                    final phases = _computePhaseAccuracies(r);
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
                                    color: AppColors.amber,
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
                                        const Icon(
                                          Icons.menu_book_rounded,
                                          size: 15,
                                          color: AppColors.sky,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            openingLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.sky,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  const Spacer(),
                                if (mistakes.isNotEmpty)
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.orange
                                          .withValues(alpha: 0.16),
                                      foregroundColor: AppColors.orange,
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
                                      Icons.replay_circle_filled_rounded,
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
                          animateMoves: false,
                          gameData: GameData(
                            fen: pos.fen,
                            playerSide: PlayerSide.none,
                            sideToMove: pos.turn,
                            validMoves: const {},
                            lastMove: currentMove?.move,
                            kingSquareInCheck: pos.isCheck
                                ? pos.board.kingOf(pos.turn)
                                : null,
                          ),
                        ),
                      ],
                    ),
                  );

                  Widget buildPlaybackRow(GameReviewReport r) => Row(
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
                            '$prefix${m.san} ${m.classification.symbol}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color:
                                  m.classification ==
                                              MoveClassification.mistake ||
                                          m.classification ==
                                              MoveClassification.blunder ||
                                          m.classification ==
                                              MoveClassification.inaccuracy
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
                            _loadMultiPv(curPos, settings, force: true);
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
                                  ? AppColors.emerald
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
                        .where(
                          (m) =>
                              m.classification == MoveClassification.blunder ||
                              m.classification == MoveClassification.mistake ||
                              m.classification == MoveClassification.inaccuracy,
                        )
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
                          const Icon(
                            Icons.crisis_alert_rounded,
                            color: AppColors.amber,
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
                          FilledButton.tonalIcon(
                            onPressed: () {
                              _exitShowWhy();
                              ctrl.selectPly(nextCritical.ply);
                            },
                            style: FilledButton.styleFrom(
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
                                    color: b.color.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: b.color.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(b.icon, size: 14, color: b.color),
                                      const SizedBox(width: 5),
                                      Text(
                                        b.label(isAr),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: b.color,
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
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.32),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.menu_book_rounded,
                                    size: 17,
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      isAr
                                          ? 'انحراف عن نظريتك في النقلة #${rep.firstTheoryDeviationPly}${rep.theoryDeviationExpectedSan != null ? ' (المسار: ${rep.theoryDeviationExpectedSan})' : ''}'
                                          : 'Left Your Theory on ply #${rep.firstTheoryDeviationPly}${rep.theoryDeviationExpectedSan != null ? ' (repertoire: ${rep.theoryDeviationExpectedSan})' : ''}',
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
                                    Directionality.of(context) == TextDirection.rtl
                                        ? Icons.chevron_left_rounded
                                        : Icons.chevron_right_rounded,
                                    size: 18,
                                    color: Theme.of(context).colorScheme.primary,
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
                                final hColor = switch (h.kind) {
                                  GameHighlightKind.onlyMove =>
                                    const Color(0xFF0A84FF),
                                  GameHighlightKind.checkmateFinish =>
                                    AppColors.emerald,
                                  GameHighlightKind.decisiveBlunder =>
                                    AppColors.coral,
                                  GameHighlightKind.turningPoint =>
                                    Theme.of(context).colorScheme.primary,
                                };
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
                                      color: hColor.withValues(alpha: 0.09),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: hColor.withValues(alpha: 0.30),
                                      ),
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
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: hColor,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              '#${h.ply} ${h.san}',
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

                  Widget buildAskAiRow(Position curPos) => Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () {
                            final ev = review.currentEval;
                            final evTxt = ev.mateIn != null
                                ? '#${ev.mateIn}'
                                : (ev.centipawns != null
                                    ? (ev.centipawns! / 100.0).toStringAsFixed(1)
                                    : null);
                            AiCoachSheet.show(
                              context,
                              positionContext: AiCoachPositionContext(
                                fen: curPos.fen,
                                playedSan: currentMove?.san,
                                bestMoveSan: currentMove?.bestMoveUci,
                                evaluationText: evTxt,
                                isArabic: isAr,
                              ),
                            );
                          },
                          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                          label: Text(
                            isAr ? 'اسأل المدرب الذكي عن هذه النقلة' : 'Ask AI Coach about this move',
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
                                buildKeyMomentsBar(report),
                                const SizedBox(height: 8),
                                buildLotusReviewInsightsStrip(report),
                                const SizedBox(height: 8),
                              ],
                              if (currentMove != null &&
                                  currentExplanation != null) ...[
                                _CoachExplanationCard(
                                  move: currentMove,
                                  explanation: currentExplanation,
                                  s: s,
                                  isAr: isAr,
                                  isSpeaking: _isSpeaking,
                                  voiceEnabled: settings.voiceCoachEnabled,
                                  inShowWhy: _inShowWhy,
                                  showWhyLoading: _showWhyLoading,
                                  showWhyStep: _showWhyCursor,
                                  showWhyTotal: _showWhyMovesUci.length,
                                  repertoireMatch: repertoireMatch,
                                  onStartShowWhy: () =>
                                      _startShowWhy(currentMove),
                                  onShowWhyNext: _showWhyCursor <
                                          _showWhyMovesUci.length
                                      ? () => setState(() => _showWhyCursor++)
                                      : null,
                                  onExitShowWhy: _exitShowWhy,
                                  onToggleSpeak: () {
                                    if (_isSpeaking) {
                                      _stopSpeaking();
                                    } else {
                                      _speakExplanation(
                                        currentExplanation,
                                        isArabic: isAr,
                                      );
                                    }
                                  },
                                ),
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
                                      settings,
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
                                  animateMoves: false,
                                  gameData: GameData(
                                    fen: pos.fen,
                                    playerSide: PlayerSide.none,
                                    sideToMove: pos.turn,
                                    validMoves: const {},
                                    lastMove: currentMove?.move,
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
                                buildKeyMomentsBar(report),
                                const SizedBox(height: 8),
                                buildLotusReviewInsightsStrip(report),
                                const SizedBox(height: 8),
                              ],
                              if (currentMove != null &&
                                  currentExplanation != null)
                                _CoachExplanationCard(
                                  move: currentMove,
                                  explanation: currentExplanation,
                                  s: s,
                                  isAr: isAr,
                                  isSpeaking: _isSpeaking,
                                  voiceEnabled: settings.voiceCoachEnabled,
                                  inShowWhy: _inShowWhy,
                                  showWhyLoading: _showWhyLoading,
                                  showWhyStep: _showWhyCursor,
                                  showWhyTotal: _showWhyMovesUci.length,
                                  repertoireMatch: repertoireMatch,
                                  onStartShowWhy: () =>
                                      _startShowWhy(currentMove),
                                  onShowWhyNext:
                                      _showWhyCursor < _showWhyMovesUci.length
                                          ? () =>
                                              setState(() => _showWhyCursor++)
                                          : null,
                                  onExitShowWhy: _exitShowWhy,
                                  onToggleSpeak: () {
                                    if (_isSpeaking) {
                                      _stopSpeaking();
                                    } else {
                                      _speakExplanation(
                                        currentExplanation,
                                        isArabic: isAr,
                                      );
                                    }
                                  },
                                ),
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
                                      settings,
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
    final color = pct >= 85
        ? AppColors.emerald
        : (pct >= 68 ? AppColors.amber : AppColors.coral);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.30)),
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
    required this.isSpeaking,
    required this.voiceEnabled,
    required this.inShowWhy,
    required this.showWhyLoading,
    required this.showWhyStep,
    required this.showWhyTotal,
    required this.repertoireMatch,
    required this.onStartShowWhy,
    required this.onShowWhyNext,
    required this.onExitShowWhy,
    required this.onToggleSpeak,
  });

  final AnalyzedMove move;
  final String explanation;
  final AppStrings s;
  final bool isAr;
  final bool isSpeaking;
  final bool voiceEnabled;
  final bool inShowWhy;
  final bool showWhyLoading;
  final int showWhyStep;
  final int showWhyTotal;
  final ({String status, String? lineName, String? expectedSan})? repertoireMatch;
  final VoidCallback onStartShowWhy;
  final VoidCallback? onShowWhyNext;
  final VoidCallback onExitShowWhy;
  final VoidCallback onToggleSpeak;

  @override
  Widget build(BuildContext context) {
    final cls = move.classification;
    final bestSan = _computeBestSan(move);
    final isMistakeOrBlunder = cls == MoveClassification.inaccuracy ||
        cls == MoveClassification.mistake ||
        cls == MoveClassification.blunder;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cls.color.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: cls.color,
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
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cls.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${move.san} — ${s.classificationLabel(cls.key)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: cls.color,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (bestSan != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Text(
                      '${s.bestMoveLabel}: $bestSan',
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
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
            ),
            if (isMistakeOrBlunder || inShowWhy) ...[
              const SizedBox(height: 10),
              if (inShowWhy)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (onShowWhyNext != null)
                      FilledButton.tonalIcon(
                        onPressed: onShowWhyNext,
                        icon: const Icon(Icons.skip_next_rounded, size: 17),
                        label: Text(
                          isAr
                              ? 'أظهر النقلة التالية ($showWhyStep/$showWhyTotal)'
                              : 'Show next move ($showWhyStep/$showWhyTotal)',
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: onExitShowWhy,
                      icon: const Icon(Icons.undo_rounded, size: 16),
                      label: Text(
                        isAr ? 'ارجع وأكمل.' : 'Go back and continue.',
                      ),
                    ),
                  ],
                )
              else
                FilledButton.tonalIcon(
                  onPressed: showWhyLoading ? null : onStartShowWhy,
                  icon: showWhyLoading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.visibility_outlined, size: 17),
                  label: Text(isAr ? 'أظهر السبب' : 'Show why'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static String? _computeBestSan(AnalyzedMove move) {
    final bestUci = move.bestMoveUci;
    if (bestUci == null || bestUci == move.uci) return null;
    try {
      final Position pos = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      final parsed = Move.parse(bestUci);
      if (parsed == null) return bestUci;
      final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
      if (!pos.isLegal(norm)) return bestUci;
      final (_, san) = pos.makeSan(norm);
      return san;
    } catch (_) {
      return bestUci;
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

    final isCorrect = norm.uci == m.bestMoveUci || nextPos.isCheckmate;
    final settings = ref.read(settingsProvider);

    if (isCorrect) {
      if (settings.hapticsEnabled) {
        HapticFeedback.mediumImpact();
      }
      setState(() {
        _boardFen = nextPos.fen;
        _lastMove = norm;
        _status = _RetryStatus.solved;
        _solvedCount++;
      });
    } else {
      if (settings.hapticsEnabled) {
        HapticFeedback.lightImpact();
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
    final settings = ref.watch(settingsProvider);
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
    final savedGames = ref.watch(userStatsProvider).savedGames;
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
                          decoration: InputDecoration(hintText: s.pastePgnHint),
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

/// Interactive deep analytics dashboard for imported Lichess / Chess.com games.
class OnlineAnalyticsPanel extends StatelessWidget {
  const OnlineAnalyticsPanel({
    super.key,
    required this.analytics,
    required this.isAr,
    required this.onAnalyzePgn,
  });

  final OnlineAnalyticsResult analytics;
  final bool isAr;
  final ValueChanged<String> onAnalyzePgn;

  @override
  Widget build(BuildContext context) {
    final strongest = analytics.strongestOpening;
    final weakest = analytics.weakestOpening;
    return Card(
      color: AppColors.sky.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: AppColors.sky,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isAr
                        ? 'تحليلات الأداء العميقة'
                        : 'Deep Performance Analytics',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+${analytics.expectedEloGain90Days} Elo / 90d',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    isAr
                        ? 'فوز ${analytics.recentWins} • تعادل ${analytics.recentDraws} • خسارة ${analytics.recentLosses}'
                        : 'W ${analytics.recentWins} • D ${analytics.recentDraws} • L ${analytics.recentLosses}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(
                    Icons.local_fire_department_rounded,
                    size: 15,
                    color: AppColors.amber,
                  ),
                  label: Text(
                    isAr
                        ? 'أطول سلسلة فوز: ${analytics.longestWinStreak}'
                        : 'Best Win Streak: ${analytics.longestWinStreak}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
            if (strongest != null) ...[
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'أقوى افتتاح: ${strongest.name} (${strongest.winRate}% • ${strongest.games} مباريات)'
                    : 'Strongest Opening: ${strongest.name} (${strongest.winRate}% • ${strongest.games}g)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emerald,
                ),
              ),
            ],
            if (weakest != null) ...[
              const SizedBox(height: 3),
              Text(
                isAr
                    ? 'أضعف افتتاح (أولوية تدريب): ${weakest.name} (${weakest.winRate}% • ${weakest.games} مباريات)'
                    : 'Weakest Opening (Focus): ${weakest.name} (${weakest.winRate}% • ${weakest.games}g)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.coral,
                ),
              ),
            ],
            if (analytics.rivals.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'أبرز الخصوم: ${analytics.rivals.take(3).map((r) => '${r.opponentName} (${r.wins}-${r.draws}-${r.losses})').join('، ')}'
                    : 'Top Rivals: ${analytics.rivals.take(3).map((r) => '${r.opponentName} (${r.wins}-${r.draws}-${r.losses})').join(', ')}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ],
            if (analytics.bestWins.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: analytics.bestWins.map((bw) {
                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(
                      Icons.emoji_events_rounded,
                      size: 15,
                      color: AppColors.amber,
                    ),
                    label: Text(
                      isAr
                          ? 'أفضل فوز: ${bw.opponentName} (${bw.opponentRating})'
                          : 'Best Win: ${bw.opponentName} (${bw.opponentRating})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => onAnalyzePgn(bw.pgn),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyReviewPrompt extends StatefulWidget {
  const _EmptyReviewPrompt({
    required this.s,
    required this.isAr,
    required this.errorKey,
    required this.savedGames,
    this.ecoDb,
    required this.lichessUser,
    required this.chessComUser,
    required this.isSyncing,
    required this.masterGames,
    required this.onAnalyzeSample,
    required this.onOpenImport,
    required this.onConnectAccounts,
    required this.onSyncNow,
  });

  final AppStrings s;
  final bool isAr;
  final String? errorKey;
  final List<SavedGame> savedGames;
  final EcoDatabase? ecoDb;
  final String lichessUser;
  final String chessComUser;
  final bool isSyncing;
  final List<SampleMasterGame> masterGames;
  final ValueChanged<String> onAnalyzeSample;
  final VoidCallback onOpenImport;
  final VoidCallback onConnectAccounts;
  final Future<int> Function() onSyncNow;

  @override
  State<_EmptyReviewPrompt> createState() => _EmptyReviewPromptState();
}

class _EmptyReviewPromptState extends State<_EmptyReviewPrompt> {
  String _resultFilter = 'all'; // 'all' | 'won' | 'lost' | 'draw'
  String _platformFilter = 'all'; // 'all' | 'lichess' | 'chesscom'
  String _sortBy = 'latest'; // 'latest' | 'longest'

  String _classifyOutcome(SavedGame g, Set<String> handles) {
    final res = g.result.trim();
    if (res == '1/2-1/2') return 'draw';
    if (handles.isEmpty) {
      if (res == '1-0') return 'won';
      if (res == '0-1') return 'lost';
      return 'draw';
    }
    final isW = handles.contains(g.white.trim().toLowerCase());
    final isB = handles.contains(g.black.trim().toLowerCase());
    if (isW && !isB) return res == '1-0' ? 'won' : (res == '0-1' ? 'lost' : 'draw');
    if (isB && !isW) return res == '0-1' ? 'won' : (res == '1-0' ? 'lost' : 'draw');
    return 'draw';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final isAr = widget.isAr;
    final savedGames = widget.savedGames;
    final lichessUser = widget.lichessUser;
    final chessComUser = widget.chessComUser;
    final isSyncing = widget.isSyncing;
    final masterGames = widget.masterGames;
    final errorKey = widget.errorKey;
    final onAnalyzeSample = widget.onAnalyzeSample;
    final onOpenImport = widget.onOpenImport;
    final onConnectAccounts = widget.onConnectAccounts;
    final onSyncNow = widget.onSyncNow;

    final hasConnected =
        lichessUser.trim().isNotEmpty || chessComUser.trim().isNotEmpty;
    final linkedSummary = [
      if (lichessUser.trim().isNotEmpty) 'Lichess: ${lichessUser.trim()}',
      if (chessComUser.trim().isNotEmpty) 'Chess.com: ${chessComUser.trim()}',
    ].join(' • ');

    final handles = <String>{
      if (lichessUser.trim().isNotEmpty) lichessUser.trim().toLowerCase(),
      if (chessComUser.trim().isNotEmpty) chessComUser.trim().toLowerCase(),
    };
    final filteredGames = savedGames.where((g) {
      if (_platformFilter == 'lichess' && g.mode != 'lichess') return false;
      if (_platformFilter == 'chesscom' &&
          g.mode != 'chess.com' &&
          g.mode != 'chesscom') {
        return false;
      }
      if (_resultFilter != 'all' && _classifyOutcome(g, handles) != _resultFilter) {
        return false;
      }
      return true;
    }).toList();
    if (_sortBy == 'longest') {
      filteredGames.sort((a, b) => b.moveCount.compareTo(a.moveCount));
    }

    // Local Overall Analysis (Rivals & Best Wins computed offline via Rust/Dart)
    OnlineBatchAnalytics? batchAnalytics;
    final primaryHandle = lichessUser.trim().isNotEmpty
        ? lichessUser.trim()
        : chessComUser.trim();
    if (primaryHandle.isNotEmpty && savedGames.isNotEmpty) {
      final allLinkedLower = <String>{
        if (lichessUser.trim().isNotEmpty) lichessUser.trim().toLowerCase(),
        if (chessComUser.trim().isNotEmpty) chessComUser.trim().toLowerCase(),
      };
      final mapped = savedGames.take(60).map((g) {
        final opMatch = RegExp(r'\[Opening\s+"([^"]+)"\]').firstMatch(g.pgn);
        final wElo = int.tryParse(
          RegExp(r'\[WhiteElo\s+"(\d+)"\]').firstMatch(g.pgn)?.group(1) ?? '',
        );
        final bElo = int.tryParse(
          RegExp(r'\[BlackElo\s+"(\d+)"\]').firstMatch(g.pgn)?.group(1) ?? '',
        );
        final normWhite = allLinkedLower.contains(g.white.trim().toLowerCase())
            ? primaryHandle
            : g.white;
        final normBlack = allLinkedLower.contains(g.black.trim().toLowerCase())
            ? primaryHandle
            : g.black;
        return OnlineImportedGame(
          id: g.id,
          source: g.mode,
          white: normWhite,
          black: normBlack,
          whiteRating: wElo,
          blackRating: bElo,
          result: g.result,
          timeClass: 'rapid',
          openingName: opMatch?.group(1),
          playedAtIso: g.playedAtIso,
          pgn: g.pgn,
          moveCount: g.moveCount,
        );
      }).toList(growable: false);
      batchAnalytics = OnlineAnalyticsService.analyzeImportedGames(
        mapped,
        username: primaryHandle,
      );
    }

    return WideReadingColumn(
      maxWidth: 760,
      horizontalPadding: 20,
      child: RefreshIndicator(
        onRefresh: () async {
          await onSyncNow();
        },
        child: ListView(
          padding: const EdgeInsets.only(top: 10, bottom: 36),
          children: [
            if (errorKey != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.coral.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  s.invalidPgn,
                  style: const TextStyle(
                    color: AppColors.coral,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],

            if (!hasConnected)
              LotusFocusCard(
                eyebrow: isAr ? 'مزامنة تلقائية' : 'AUTO SYNC',
                title: isAr
                    ? 'اربط حساب Lichess أو Chess.com'
                    : 'Connect Lichess or Chess.com',
                subtitle: isAr
                    ? 'سجّل الدخول مباشرة لجلب آخر 50 مباراة وتحليل أخطائك بضغطة واحدة.'
                    : 'Sign in directly to pull your last 50 games and review mistakes in one tap.',
                ctaLabel: isAr
                    ? 'تسجيل الدخول وربط الحساب'
                    : 'Sign In & Connect Account',
                icon: Icons.login_rounded,
                onPressed: onConnectAccounts,
              )
            else
              LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: AppColors.emerald,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            linkedSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isSyncing
                                ? (isAr
                                    ? 'جارٍ تحديث مبارياتك تلقائياً...'
                                    : 'Auto-syncing your latest games...')
                                : (isAr
                                    ? 'المزامنة التلقائية مفعّلة عند فتح التطبيق ✓'
                                    : 'Auto-sync active on app launch ✓'),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).hintColor,
                                  fontSize: 11.5,
                                ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: isAr ? 'تحديث الآن' : 'Refresh now',
                      onPressed: isSyncing ? null : () => onSyncNow(),
                      icon: isSyncing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 19),
                    ),
                    IconButton(
                      tooltip: isAr ? 'إدارة الحسابات' : 'Manage Accounts',
                      onPressed: onConnectAccounts,
                      icon: const Icon(Icons.tune_rounded, size: 19),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onOpenImport,
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: Text(s.importPgn),
            ),

            // Lotus Smart Summary Card computed from synced Chess.com / Lichess games
            Builder(
              builder: (context) {
                final summary = PlayerCalibrationService.analyzeSavedGames(
                  savedGames,
                  usernames: {lichessUser, chessComUser},
                );
                if (summary == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _SyncedGamesInsightCard(
                    summary: summary,
                    isAr: isAr,
                    onTrainOpenings: () => context.push('/openings'),
                    onDrillMistakes: () => context.push('/flashcards'),
                  ),
                );
              },
            ),

            Builder(
              builder: (context) {
                final openingSummary = LocalOpeningStatsHelper.summarize(
                  savedGames,
                  ecoDb: widget.ecoDb,
                  userHandles: {lichessUser, chessComUser},
                );
                if (openingSummary == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: LotusElevatedCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isAr
                              ? 'أقوى وأضعف افتتاحياتك (${openingSummary.totalGamesAnalyzed} مباراة)'
                              : 'Your Openings Performance (${openingSummary.totalGamesAnalyzed} games)',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _LocalOpeningStatTile(
                                label: isAr ? 'الأقوى' : 'Strongest',
                                opening: openingSummary.strongest.name,
                                detail:
                                    '${openingSummary.strongest.winRatePct.round()}% (${openingSummary.strongest.games})',
                                color: AppColors.emerald,
                              ),
                            ),
                            if (openingSummary.weakest != null) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _LocalOpeningStatTile(
                                  label: isAr ? 'تحتاج تحسين' : 'Needs Work',
                                  opening: openingSummary.weakest!.name,
                                  detail:
                                      '${openingSummary.weakest!.winRatePct.round()}% (${openingSummary.weakest!.games})',
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            if (batchAnalytics != null &&
                (batchAnalytics.bestWins.isNotEmpty ||
                    batchAnalytics.rivals.isNotEmpty ||
                    batchAnalytics.longestWinStreak >= 2)) ...[
              const SizedBox(height: 14),
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isAr ? 'تحليل المباراة وأبرز الأرقام' : 'Overall Game Analysis',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${batchAnalytics.wins} ${isAr ? 'فوز' : 'W'} • ${batchAnalytics.draws} ${isAr ? 'تعادل' : 'D'} • ${batchAnalytics.losses} ${isAr ? 'خسارة' : 'L'} (${batchAnalytics.winRatePct.round()}%)',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (batchAnalytics.longestWinStreak >= 2)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${isAr ? 'أطول سلسلة انتصارات' : 'Longest Win Streak'}: ${batchAnalytics.longestWinStreak}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                    if (batchAnalytics.bestWins.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${isAr ? 'أفضل الانتصارات' : 'Best Wins'}: ${batchAnalytics.bestWins.first['opponent']} (${batchAnalytics.bestWins.first['opponent_elo']})',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.emerald,
                        ),
                      ),
                    ],
                    if (batchAnalytics.rivals.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${isAr ? 'منافسوك' : 'Your Rivals'}: ${batchAnalytics.rivals.take(2).map((r) => '${r['opponent']} (${r['wins']}W-${r['losses']}L)').join(' • ')}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            if (savedGames.isNotEmpty) ...[
              const SizedBox(height: 20),
              LotusSectionHeader(
                title: isAr
                    ? 'مبارياتك (${filteredGames.length}/${savedGames.length})'
                    : 'Your Games (${filteredGames.length}/${savedGames.length})',
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    for (final item in [
                      ('all', isAr ? 'الكل' : 'All'),
                      ('won', isAr ? 'فوز' : 'Won'),
                      ('lost', isAr ? 'خسارة' : 'Lost'),
                      ('draw', isAr ? 'تعادل' : 'Draw'),
                    ])
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                          selected: _resultFilter == item.$1,
                          onSelected: (_) =>
                              setState(() => _resultFilter = item.$1),
                        ),
                      ),
                    const SizedBox(width: 4),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        _platformFilter == 'all'
                            ? (isAr ? 'المنصة: الكل' : 'Platform: All')
                            : (_platformFilter == 'lichess'
                                ? 'Lichess'
                                : 'Chess.com'),
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _platformFilter != 'all',
                      onSelected: (_) => setState(() {
                        _platformFilter = switch (_platformFilter) {
                          'all' => 'lichess',
                          'lichess' => 'chesscom',
                          _ => 'all',
                        };
                      }),
                    ),
                    const SizedBox(width: 4),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        _sortBy == 'latest'
                            ? (isAr ? 'فرز: الأحدث' : 'Sort: Latest')
                            : (isAr ? 'فرز: الأطول' : 'Sort: Longest'),
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _sortBy != 'latest',
                      onSelected: (_) => setState(
                        () => _sortBy = _sortBy == 'latest' ? 'longest' : 'latest',
                      ),
                    ),
                  ],
                ),
              ),
              if (filteredGames.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    isAr
                        ? 'لا توجد مباريات مطابقة لهذا الفلتر بعد'
                        : 'No games for this filter yet',
                    style: TextStyle(color: Theme.of(context).hintColor),
                  ),
                )
              else
                LotusGroupedList(
                  children: filteredGames.take(50).map((g) {
                    final isChessCom =
                        g.mode == 'chess.com' || g.mode == 'chesscom';
                    return LotusListRow(
                      icon: g.mode == 'lichess'
                          ? Icons.public_rounded
                          : (isChessCom
                              ? Icons.grid_view_rounded
                              : Icons.sports_esports_outlined),
                      title: g.title,
                      subtitle: '${g.result} • ${g.moveCount} ${s.movesLabel}',
                      trailingText: isAr ? 'تحليل' : 'Review',
                      onTap: () => onAnalyzeSample(g.pgn),
                    );
                  }).toList(),
                ),
            ],

            const SizedBox(height: 24),
            LotusSectionHeader(title: s.loadSampleGame),
            LotusGroupedList(
              children: masterGames.take(10).map((g) {
                return LotusListRow(
                  icon: Icons.history_edu_outlined,
                  title: g.title(isAr),
                  subtitle: g.subtitle(isAr),
                  onTap: () => onAnalyzeSample(g.pgn),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncedGamesInsightCard extends StatelessWidget {
  const _SyncedGamesInsightCard({
    required this.summary,
    required this.isAr,
    required this.onTrainOpenings,
    required this.onDrillMistakes,
  });

  final SyncedGamesSummary summary;
  final bool isAr;
  final VoidCallback onTrainOpenings;
  final VoidCallback onDrillMistakes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final total = math.max(1, summary.totalGames);
    final winFlex = math.max(0, (summary.wins * 100 / total).round());
    final drawFlex = math.max(0, (summary.draws * 100 / total).round());
    final lossFlex = math.max(0, 100 - winFlex - drawFlex);

    return LotusElevatedCard(
      padding: const EdgeInsets.all(16),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.insights_rounded,
                size: 18,
                color: AppColors.emerald,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'ملخّص أدائك (${summary.totalGames} مباراة)'
                      : 'Performance Summary (${summary.totalGames} games)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isAr ? 'فوز ${summary.winRate}%' : '${summary.winRate}% Win',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // W / D / L sleek proportion bar
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 6,
              child: Row(
                children: [
                  if (winFlex > 0)
                    Expanded(
                      flex: winFlex,
                      child: Container(color: AppColors.emerald),
                    ),
                  if (drawFlex > 0)
                    Expanded(
                      flex: drawFlex,
                      child: Container(
                        color: muted.withValues(alpha: 0.45),
                      ),
                    ),
                  if (lossFlex > 0)
                    Expanded(
                      flex: lossFlex,
                      child: Container(
                        color: AppColors.coral.withValues(alpha: 0.75),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isAr
                ? '${summary.wins} فوز • ${summary.draws} تعادل • ${summary.losses} خسارة  |  الأبيض ${summary.whiteWinRate}% • الأسود ${summary.blackWinRate}%'
                : '${summary.wins}W • ${summary.draws}D • ${summary.losses}L  |  White ${summary.whiteWinRate}% • Black ${summary.blackWinRate}%',
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted,
              fontSize: 11.5,
            ),
          ),
          if (summary.strongestOpening != null ||
              summary.weakestOpening != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
          ],
          if (summary.strongestOpening != null)
            Row(
              children: [
                const Icon(
                  Icons.trending_up_rounded,
                  size: 16,
                  color: AppColors.emerald,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    isAr
                        ? 'أقوى افتتاح: ${summary.strongestOpening!.name} (${summary.strongestOpening!.winRate}% • ${summary.strongestOpening!.games})'
                        : 'Strongest: ${summary.strongestOpening!.name} (${summary.strongestOpening!.winRate}% • ${summary.strongestOpening!.games}g)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          if (summary.weakestOpening != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.trending_down_rounded,
                  size: 16,
                  color: AppColors.amber,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    isAr
                        ? 'يحتاج تدريب: ${summary.weakestOpening!.name} (${summary.weakestOpening!.winRate}% • ${summary.weakestOpening!.games})'
                        : 'Focus area: ${summary.weakestOpening!.name} (${summary.weakestOpening!.winRate}% • ${summary.weakestOpening!.games}g)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onTrainOpenings,
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: Text(
                    isAr ? 'الافتتاحيات' : 'Openings',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onDrillMistakes,
                  icon: const Icon(Icons.style_outlined, size: 16),
                  label: Text(
                    isAr ? 'أخطائي' : 'Mistakes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AccuracyPill extends StatelessWidget {
  const _AccuracyPill({
    required this.label,
    required this.accuracy,
    required this.isWhite,
  });

  final String label;
  final double accuracy;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: isWhite ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Colors.grey.withValues(alpha: 0.45)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              Text(
                '${accuracy.toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.emerald,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LotusAccuracyPopupCard extends StatelessWidget {
  const _LotusAccuracyPopupCard({
    required this.report,
    required this.side,
    required this.maxWidth,
    required this.isAr,
    this.onShare,
    this.onShareWebLink,
  });

  final GameReviewReport report;
  final Side side;
  final double maxWidth;
  final bool isAr;
  final VoidCallback? onShare;
  final VoidCallback? onShareWebLink;

  static const _orderedClasses = <MoveClassification>[
    MoveClassification.book,
    MoveClassification.brilliant,
    MoveClassification.best,
    MoveClassification.good,
    MoveClassification.inaccuracy,
    MoveClassification.mistake,
    MoveClassification.blunder,
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final acc = side == Side.white ? report.whiteAccuracy : report.blackAccuracy;
    final cardBg = isDark ? AppColors.darkSurface : Colors.white;
    final headerBg = isDark
        ? AppColors.lotusExplanationBarDark
        : AppColors.lotusExplanationBarLight;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: maxWidth,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.22),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              color: headerBg,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Column(
                children: [
                  Text(
                    '${acc.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkText : AppColors.lightText,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    isAr
                        ? 'دقتك • الأداء التقديري ${report.performanceEloFor(side)} Elo'
                        : 'Your Accuracy • Est. ${report.performanceEloFor(side)} Elo',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _orderedClasses.length; i++) ...[
                    if (i == 4) const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3.5),
                      child: Row(
                        children: [
                          LotusMoveClassCircle(
                            classification: _orderedClasses[i],
                            size: 21,
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${report.countFor(side, _orderedClasses[i])}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: _orderedClasses[i].color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _orderedClasses[i].lotusLabel(isAr),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (onShare != null) ...[
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: onShare,
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: Text(
                        isAr ? 'مشاركة بطاقة الدقة' : 'Share Accuracy Card',
                      ),
                    ),
                  ],
                  if (onShareWebLink != null)
                    TextButton.icon(
                      onPressed: onShareWebLink,
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: Text(
                        isAr ? 'رابط ويب تفاعلي' : 'Share Web Link',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EvalChart extends StatelessWidget {
  const _EvalChart({
    required this.report,
    required this.selectedPly,
    required this.onSelectPly,
  });

  final GameReviewReport report;
  final int selectedPly;
  final ValueChanged<int> onSelectPly;

  double _toChartY(EngineEvaluation ev) {
    final pawns = ev.effectiveCentipawns() / 100.0;
    return pawns.clamp(-6.0, 6.0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spots = <FlSpot>[
      FlSpot(0, _toChartY(report.initialEval)),
      ...report.moves.map(
        (m) => FlSpot(m.ply.toDouble(), _toChartY(m.evalAfter)),
      ),
    ];

    return RepaintBoundary(
      child: LineChart(
        LineChartData(
        minX: 0,
        maxX: report.moves.length.toDouble(),
        minY: -6.2,
        maxY: 6.2,
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: 0,
              color: Colors.grey.withValues(alpha: 0.35),
              strokeWidth: 0.9,
            ),
          ],
          verticalLines: [
            VerticalLine(
              x: selectedPly.toDouble(),
              color: Colors.grey.withValues(alpha: 0.55),
              strokeWidth: 1.2,
            ),
          ],
        ),
        lineTouchData: LineTouchData(
          handleBuiltInTouches: true,
          touchCallback: (event, response) {
            final spot = response?.lineBarSpots?.firstOrNull;
            if (spot != null) {
              onSelectPly(spot.x.round());
            }
          },
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: Theme.of(context).colorScheme.primary,
            barWidth: 1.6,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              cutOffY: 0,
              applyCutOffY: true,
              color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.48),
            ),
            aboveBarData: BarAreaData(
              show: true,
              cutOffY: 0,
              applyCutOffY: true,
              color: const Color(0xFF0A1219).withValues(alpha: isDark ? 0.85 : 0.94),
            ),
          ),
        ],
      ),
      ),
    );
  }
}


class _LocalOpeningStatTile extends StatelessWidget {
  const _LocalOpeningStatTile({
    required this.label,
    required this.opening,
    required this.detail,
    required this.color,
  });

  final String label;
  final String opening;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            opening,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
