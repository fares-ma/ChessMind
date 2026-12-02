import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/voice_coach_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/engine/cloud_eval_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/chess_eval_bar.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/eco_database_loader.dart';
import '../../data/sample_games_data.dart';
import '../train/ai_coach_sheet.dart';
import '../train/mistake_flashcards_service.dart';
import '../train/playout_and_position_lab_screen.dart';
import 'game_review_service.dart';
import 'move_explainer_service.dart';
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
    final ok = await _voiceCoach.speak(text, isArabic: isArabic);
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
    final ecoDb = EcoDatabase.fallback;

    ref.listen<ReviewState>(reviewControllerProvider, (prev, next) {
      if (!next.isAnalyzing &&
          next.report != null &&
          !identical(prev?.report, next.report)) {
        final statsNotifier = ref.read(userStatsProvider.notifier);
        statsNotifier.recordGameReviewed();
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

      if (next.report != null &&
          !next.isAnalyzing &&
          (!identical(prev?.report, next.report) ||
              next.selectedPly != prev?.selectedPly)) {
        _loadMultiPv(next.displayedPosition, ref.read(settingsProvider));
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
    final pos = review.displayedPosition;
    final currentMove = review.currentMove;
    final openingLabel = _extractOpeningLabel(
      review.pgnInput,
      report: report,
      ecoDb: ecoDb,
      isArabic: isAr,
    );
    final mistakes = report == null ? const <AnalyzedMove>[] : _mistakeMoves(report);

    final shapes = <Shape>{};
    final annotations = <Square, Annotation>{};

    if (currentMove != null) {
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
        title: Text(
          s.navReview,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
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
      ),
      body: SafeArea(
        child: report == null && !review.isAnalyzing
            ? _EmptyReviewPrompt(
                s: s,
                isAr: isAr,
                errorKey: review.errorKey,
                masterGames: ref.watch(masterGamesDatabaseProvider).value ??
                    kSampleMasterGames,
                onAnalyzeSample: (pgn) => ctrl.analyzePgn(pgn),
                onOpenImport: () => _openImportDialog(context, review, s, isAr),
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

                  Widget buildSummaryCard(GameReviewReport r) => Card(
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
                                buildEvalChartCard(report),
                                const SizedBox(height: 8),
                              ],
                              if (currentMove != null &&
                                  currentExplanation != null) ...[
                                _CoachExplanationCard(
                                  move: currentMove,
                                  explanation: currentExplanation,
                                  s: s,
                                  isSpeaking: _isSpeaking,
                                  voiceEnabled: settings.voiceCoachEnabled,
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
                                        isAr ? 'اعرض السبب / Playout' : 'Show Why / Playout',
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
                                    FilledButton.tonalIcon(
                                      onPressed: () {
                                        final ev = review.currentEval;
                                        final evTxt = ev.mateIn != null
                                            ? '#${ev.mateIn}'
                                            : (ev.centipawns != null
                                                ? (ev.centipawns! / 100.0).toStringAsFixed(1)
                                                : null);
                                        AiCoachSheet.show(
                                          context,
                                          positionContext:
                                              AiCoachPositionContext(
                                            fen: pos.fen,
                                            playedSan: currentMove?.san,
                                            bestMoveSan: currentMove?.bestMoveUci,
                                            evaluationText: evTxt,
                                            isArabic: isAr,
                                          ),
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        isAr ? 'اسأل AI' : 'Ask AI',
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
                              ],
                              if (report != null) buildMoveChips(report),
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  return ResponsiveContentBox(
                    maxWidth: 820,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      children: [
                        if (review.isAnalyzing) ...[
                          buildProgressCard(),
                          const SizedBox(height: 10),
                        ],
                        if (report != null) ...[
                          buildSummaryCard(report),
                          const SizedBox(height: 8),
                        ],
                        Center(child: buildBoardWithEval()),
                        const SizedBox(height: 8),
                        if (currentMove != null && currentExplanation != null)
                          _CoachExplanationCard(
                            move: currentMove,
                            explanation: currentExplanation,
                            s: s,
                            isSpeaking: _isSpeaking,
                            voiceEnabled: settings.voiceCoachEnabled,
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
                        ],
                        if (report != null) ...[
                          const SizedBox(height: 8),
                          buildPlaybackRow(report),
                          const SizedBox(height: 8),
                          buildEvalChartCard(report),
                          const SizedBox(height: 8),
                          buildMoveChips(report),
                        ],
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

class _CoachExplanationCard extends StatelessWidget {
  const _CoachExplanationCard({
    required this.move,
    required this.explanation,
    required this.s,
    required this.isSpeaking,
    required this.voiceEnabled,
    required this.onToggleSpeak,
  });

  final AnalyzedMove move;
  final String explanation;
  final AppStrings s;
  final bool isSpeaking;
  final bool voiceEnabled;
  final VoidCallback onToggleSpeak;

  @override
  Widget build(BuildContext context) {
    final cls = move.classification;
    final bestSan = _computeBestSan(move);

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
                Container(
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
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: cls.color,
                    ),
                  ),
                ),
                const Spacer(),
                if (bestSan != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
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
            const SizedBox(height: 6),
            Text(
              explanation,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
            ),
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

class _EmptyReviewPrompt extends StatelessWidget {
  const _EmptyReviewPrompt({
    required this.s,
    required this.isAr,
    required this.errorKey,
    required this.masterGames,
    required this.onAnalyzeSample,
    required this.onOpenImport,
  });

  final AppStrings s;
  final bool isAr;
  final String? errorKey;
  final List<SampleMasterGame> masterGames;
  final ValueChanged<String> onAnalyzeSample;
  final VoidCallback onOpenImport;

  @override
  Widget build(BuildContext context) {
    return ResponsiveContentBox(
      maxWidth: 820,
      child: ListView(
        padding: const EdgeInsets.all(16),
      children: [
        if (errorKey != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.coral.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              s.invalidPgn,
              style: const TextStyle(
                color: AppColors.coral,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.analytics_rounded,
                  size: 40,
                  color: AppColors.emerald,
                ),
                const SizedBox(height: 10),
                Text(
                  s.navReview,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: onOpenImport,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(s.importPgn),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          s.loadSampleGame,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 10),
        ...masterGames.map(
          (g) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x26F59E0B),
                  child: Icon(Icons.auto_awesome, color: AppColors.amber),
                ),
                title: Text(
                  g.title(isAr),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(g.subtitle(isAr)),
                trailing: const Icon(Icons.play_arrow_rounded),
                onTap: () => onAnalyzeSample(g.pgn),
              ),
            ),
          ),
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
              strokeWidth: 1,
            ),
          ],
          verticalLines: [
            VerticalLine(
              x: selectedPly.toDouble(),
              color: AppColors.amber,
              strokeWidth: 2,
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
            isCurved: true,
            curveSmoothness: 0.18,
            color: AppColors.emerald,
            barWidth: 2.2,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              cutOffY: 0,
              applyCutOffY: true,
              color: Colors.white.withValues(alpha: 0.24),
            ),
            aboveBarData: BarAreaData(
              show: true,
              cutOffY: 0,
              applyCutOffY: true,
              color: Colors.black.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
