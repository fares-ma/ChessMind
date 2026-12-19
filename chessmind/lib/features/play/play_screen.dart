import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/voice_coach_service.dart';
import '../../core/engine/chess960.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/engine/material_balance_helper.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/services/local_chess_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/chess_eval_bar.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/eco_database_loader.dart';
import '../../data/openings_data.dart';
import '../account/auto_blunder_service.dart';
import '../account/guided_coach_plan.dart';
import '../review/game_review_service.dart';
import '../review/story_review_extractor.dart';
import '../train/ai_coach_sheet.dart';
import '../train/mistake_flashcards_service.dart';
import 'play_controller.dart';
import 'shadow_self_bot_service.dart';
import '../../core/audio/app_haptics.dart';

class PlayScreen extends ConsumerStatefulWidget {
  const PlayScreen({super.key});

  @override
  ConsumerState<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends ConsumerState<PlayScreen> {
  final ScrollController _movesScroll = ScrollController();

  @override
  void dispose() {
    _movesScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      settingsProvider.select(
        (st) => (
          isArabic: st.isArabic,
          coachEgyptian: st.coachEgyptian,
          boardTheme: st.boardTheme,
          pieceSet: st.pieceSet,
          showCoordinates: st.showCoordinates,
          zenMode: st.zenMode,
          playMode: st.playMode,
          showEvalBarInPlay: st.showEvalBarInPlay,
        ),
      ),
    );
    final settings = ref.read(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final play = ref.watch(playControllerProvider);
    final ctrl = ref.read(playControllerProvider.notifier);
    final ecoDb = ref.watch(ecoDatabaseProvider).value ?? EcoDatabase.fallback;

    ref.listen<PlayState>(playControllerProvider, (prev, next) {
      if (prev != null && prev.history.length != next.history.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_movesScroll.hasClients) {
            _movesScroll.animateTo(
              _movesScroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            );
          }
        });
      }
      if (prev != null && !prev.isGameOver && next.isGameOver) {
        if (ref.read(settingsProvider).autoCoachEnabled) {
          ref.read(guidedChainProgressProvider.notifier).markDone('play_calibration');
          final finishedPgn = next.pgnString();
          if (finishedPgn.trim().isNotEmpty && next.history.length >= 6) {
            final localGame = SavedGame(
              id: 'local_${DateTime.now().millisecondsSinceEpoch}',
              title: 'Local Game',
              white: next.playerSide == Side.white ? 'You' : next.botLevel.nameEn,
              black: next.playerSide == Side.black ? 'You' : next.botLevel.nameEn,
              result: next.pgnString().contains('Result "1-0"')
                  ? '1-0'
                  : (next.pgnString().contains('Result "0-1"')
                        ? '0-1'
                        : (next.pgnString().contains('Result "1/2-1/2"')
                              ? '1/2-1/2'
                              : '*')),
              pgn: finishedPgn,
              playedAtIso: DateTime.now().toIso8601String(),
              mode: 'ai',
              moveCount: next.history.length,
            );
            final engine = ref.read(chessEngineProvider);
            final Future<List<PersonalMistakeCard>> scanFuture =
                engine.isNativeStockfish
                    ? AutoBlunderExtractor.extractDeepWithStockfish(
                        [localGame],
                        usernames: const {'You', 'أنت'},
                        engine: engine,
                        maxGames: 1,
                        maxCards: 3,
                      )
                    : AutoBlunderExtractor.extractAsync(
                        [localGame],
                        usernames: const {'You', 'أنت'},
                        maxCards: 3,
                        maxGamesToScan: 1,
                      );
            scanFuture.then((cards) {
              if (!mounted) return;
              ref
                  .read(userStatsProvider.notifier)
                  .upsertMistakeCardsBatch(cards);
            }).ignore();
          }
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showGameOverDialog(context, next, s, ctrl);
        });
      }
    });

    final displayedPos = play.displayedPosition;
    final canInteract =
        !play.isGameOver && !play.isEngineThinking && play.isViewingLive;
    final allowPremove =
        !play.isGameOver && !play.isLocalTwoPlayer && play.isViewingLive;

    final playerSide = (!canInteract && !allowPremove)
        ? PlayerSide.none
        : (play.isLocalTwoPlayer
              ? PlayerSide.both
              : (play.playerSide == Side.white
                    ? PlayerSide.white
                    : PlayerSide.black));

    final shapes = <Shape>{};
    if (play.hintMove is NormalMove && play.isViewingLive) {
      final hm = play.hintMove as NormalMove;
      shapes.add(
        Arrow(color: AppColors.emerald, orig: hm.from, dest: hm.to),
      );
    }
    final coachFb = settings.isCoachingMode ? play.coachFeedback : null;
    // Draw the "best move" coach arrow ONLY on the exact pre-mistake position
    // (`viewPly == coachFb.ply - 1`), never 2 plies late on the live board.
    if (coachFb != null &&
        coachFb.showWhyArrow &&
        coachFb.bestMoveUci != null &&
        !play.isViewingLive &&
        play.viewPly == coachFb.ply - 1) {
      final bestMove = Move.parse(coachFb.bestMoveUci!);
      if (bestMove is NormalMove) {
        shapes.add(
          Arrow(
            color: AppColors.amber.withValues(alpha: 0.92),
            orig: bestMove.from,
            dest: bestMove.to,
          ),
        );
      }
    }

    final topIsBlack = play.orientation == Side.white;
    final isAr = settings.isArabic;

    final topName = play.isLocalTwoPlayer
        ? (topIsBlack ? s.black : s.white)
        : (play.playerSide == (topIsBlack ? Side.black : Side.white)
              ? (isAr ? 'أنت' : 'You')
              : (settings.zenMode
                    ? play.botLevel.name(isAr)
                    : '${play.botLevel.name(isAr)} (${play.botLevel.elo})'));

    final bottomName = play.isLocalTwoPlayer
        ? (topIsBlack ? s.white : s.black)
        : (play.playerSide == (topIsBlack ? Side.white : Side.black)
              ? (isAr ? 'أنت' : 'You')
              : (settings.zenMode
                    ? play.botLevel.name(isAr)
                    : '${play.botLevel.name(isAr)} (${play.botLevel.elo})'));

    final topActive =
        !play.isGameOver &&
        displayedPos.turn == (topIsBlack ? Side.black : Side.white);
    final bottomActive =
        !play.isGameOver &&
        displayedPos.turn == (topIsBlack ? Side.white : Side.black);

    void openAiCoach() {
      final ev = play.isViewingLive ? play.evaluation : null;
      final evTxt = ev?.mateIn != null
          ? '#${ev!.mateIn}'
          : (ev?.centipawns != null
              ? (ev!.centipawns! / 100.0).toStringAsFixed(1)
              : null);
      String? liveBestSan;
      if (play.isViewingLive && ev?.bestMoveUci != null) {
        final parsed = Move.parse(ev!.bestMoveUci!);
        if (parsed != null) {
          final norm = parsed is NormalMove
              ? displayedPos.normalizeMove(parsed)
              : parsed;
          if (displayedPos.isLegal(norm)) {
            liveBestSan = displayedPos.makeSan(norm).$2;
          }
        }
      }
      final pvSan = (play.isViewingLive && ev != null)
          ? LocalChessCoachService.pvToSanList(displayedPos.fen, ev.pv)
          : const <String>[];
      AiCoachSheet.show(
        context,
        positionContext: AiCoachPositionContext(
          fen: displayedPos.fen,
          playedSan: play.viewPly > 0 && play.viewPly <= play.history.length
              ? play.history[play.viewPly - 1].san
              : null,
          bestMoveSan: liveBestSan,
          evaluationText: evTxt,
          pvMoves: pvSan,
          userColor: play.playerSide == Side.white ? 'white' : 'black',
          isArabic: isAr,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                isAr ? 'العب' : 'Play',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
              ),
            ),
            if (play.isChess960 && play.chess960Position != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '960 #${play.chess960Position}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 2),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .setPlayMode(settings.isCoachingMode ? 'match' : 'coaching'),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Theme.of(context).dividerColor,
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      settings.isCoachingMode
                          ? Icons.school_outlined
                          : Icons.emoji_events_outlined,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      settings.isCoachingMode
                          ? (isAr ? 'تدريب' : 'Coach')
                          : (isAr ? 'مباراة' : 'Match'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: s.newGame,
            onPressed: () => _openNewGameSheet(context, play, ctrl, s, isAr),
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
          PopupMenuButton<String>(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: isAr ? 'خيارات أخرى' : 'Other options',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (choice) {
              switch (choice) {
                case 'online':
                  context.push('/multiplayer');
                case 'boss':
                  context.push('/boss-battles');
                case 'draw':
                  final agreed = ctrl.offerDraw();
                  if (!agreed && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isAr
                              ? 'رفض البوت عرض التعادل في هذا الموقف'
                              : 'Opponent declined the draw offer',
                        ),
                      ),
                    );
                  }
                case 'rematch':
                  ctrl.rematch();
                case 'coach':
                  openAiCoach();
                case 'flip':
                  ctrl.flipBoard();
                case 'style':
                  _openBoardStyleSheet(context, isAr);
                case 'zen':
                  ref
                      .read(settingsProvider.notifier)
                      .setZenMode(!settings.zenMode);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'online',
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.public_rounded),
                  title: Text(isAr ? 'العب أونلاين' : 'Play online'),
                ),
              ),
              PopupMenuItem(
                value: 'boss',
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.shield_moon_outlined),
                  title: Text(isAr ? 'معارك الزعماء' : 'Boss Battles'),
                ),
              ),
              if (!play.isGameOver && play.history.length >= 2)
                PopupMenuItem(
                  value: 'draw',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.handshake_outlined, size: 19),
                    title: Text(isAr ? 'عرض التعادل' : 'Offer Draw'),
                  ),
                ),
              if (play.isGameOver)
                PopupMenuItem(
                  value: 'rematch',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.replay_rounded, size: 19),
                    title: Text(isAr ? 'إعادة المباراة' : 'Rematch'),
                  ),
                ),
              PopupMenuItem(
                value: 'coach',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.auto_awesome_outlined, size: 19),
                  title: Text(isAr ? 'إظهار الشرح (المدرب)' : 'Show explanation (Coach)'),
                ),
              ),
              PopupMenuItem(
                value: 'flip',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.swap_vert_rounded, size: 19),
                  title: Text(s.flip),
                ),
              ),
              PopupMenuItem(
                value: 'style',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.palette_outlined, size: 19),
                  title: Text(isAr ? 'نمط الرقعة' : 'Board style'),
                ),
              ),
              PopupMenuItem(
                value: 'zen',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    settings.zenMode
                        ? Icons.self_improvement_rounded
                        : Icons.self_improvement_outlined,
                    size: 19,
                  ),
                  title: Text(
                    isAr
                        ? (settings.zenMode ? 'إيقاف وضع زن' : 'وضع زن')
                        : (settings.zenMode ? 'Exit Zen mode' : 'Zen mode'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showEval =
                settings.isCoachingMode && settings.showEvalBarInPlay && !settings.zenMode;
            final evalReserve = showEval ? 14.0 : 0.0;
            final isSplit = ResponsiveLayout.isSplitBoard(constraints);
            final detectedOpening = play.history.isEmpty
                ? null
                : ecoDb.detect(
                    play.history.take(play.viewPly).map((m) => m.uci).toList(),
                  );

            final boardSizeRaw = ResponsiveLayout.boardSizeFor(
              constraints,
              reservedHorizontal: isSplit ? (24 + evalReserve) : evalReserve,
              reservedVertical: detectedOpening != null ? 228 : 196,
              maxPhoneSize: 540,
              maxTabletSize: 740,
            );

            Widget buildBoardArea([double? fitSize]) {
              final boardSize = fitSize ?? boardSizeRaw;
              return Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showEval) ...[
                    ChessEvalBar(
                      centipawns: play.evaluation?.centipawns,
                      mateIn: play.evaluation?.mateIn,
                      orientationWhiteBottom: play.orientation == Side.white,
                      width: 10,
                      height: boardSize,
                    ),
                    const SizedBox(width: 4),
                  ],
                  ChessBoardWrapper(
                    size: boardSize,
                    edgeToEdge: !isSplit,
                    orientation: play.orientation,
                    boardTheme: settings.boardTheme,
                    pieceSet: settings.pieceSet,
                    showCoordinates: settings.showCoordinates,
                    enablePremoves: allowPremove,
                    onPremoveChanged: ctrl.setPremove,
                    shapes: shapes,
                    onMove: (move, {viaDragAndDrop}) => ctrl.onUserMove(move),
                    gameData: GameData(
                      fen: displayedPos.fen,
                      playerSide: playerSide,
                      sideToMove: displayedPos.turn,
                      validMoves: (canInteract || allowPremove)
                          ? play.displayedValidMoves
                          : const {},
                      lastMove: play.displayedLastMove,
                      kingSquareInCheck: displayedPos.isCheck
                          ? displayedPos.board.kingOf(displayedPos.turn)
                          : null,
                    ),
                  ),
                ],
              ),
            );
            }

            final material = MaterialBalance.fromBoard(displayedPos.board);
            final topSide = topIsBlack ? Side.black : Side.white;
            final bottomSide = topIsBlack ? Side.white : Side.black;

            Widget buildTopStrip() => _PlayerStrip(
              name: topName,
              isBlackSide: topIsBlack,
              isThinking: play.isEngineThinking && topActive,
              isActive: topActive,
              showClock: play.timeControl != TimeControlOption.unlimited,
              thinkingText: s.thinking,
              capturedRoles: material.capturedBy(topSide),
              materialAdvantage: material.advantageFor(topSide),
            );

            Widget buildBottomStrip() => _PlayerStrip(
              name: bottomName,
              isBlackSide: !topIsBlack,
              isThinking: play.isEngineThinking && bottomActive,
              isActive: bottomActive,
              showClock: play.timeControl != TimeControlOption.unlimited,
              thinkingText: s.thinking,
              capturedRoles: material.capturedBy(bottomSide),
              materialAdvantage: material.advantageFor(bottomSide),
            );

            Widget? buildCoachCard() => coachFb == null
                ? null
                : _LiveCoachBanner(
                    feedback: coachFb,
                    isAr: isAr,
                    onToggleWhy: coachFb.bestMoveUci != null
                        ? ctrl.toggleShowWhyArrow
                        : null,
                  );

            Widget buildToolbar() => Row(
              children: [
                Expanded(
                  child: _ToolButton(
                    icon: Icons.lightbulb_outline_rounded,
                    label: s.hint,
                    onTap: canInteract ? ctrl.requestHint : null,
                  ),
                ),
                Expanded(
                  child: _ToolButton(
                    icon: Icons.undo_rounded,
                    label: s.undo,
                    onTap: play.history.isNotEmpty && !play.isEngineThinking
                        ? ctrl.undoMove
                        : null,
                  ),
                ),
                Expanded(
                  child: _ToolButton(
                    icon: Icons.chevron_left_rounded, // auto-mirrors in RTL
                    label: isAr ? 'السابق' : 'Prev',
                    onTap: play.viewPly > 0
                        ? () => ctrl.jumpToPly(play.viewPly - 1)
                        : null,
                  ),
                ),
                Expanded(
                  child: _ToolButton(
                    icon: Icons.chevron_right_rounded, // auto-mirrors in RTL
                    label: isAr ? 'التالي' : 'Next',
                    onTap: play.viewPly < play.history.length
                        ? () => ctrl.jumpToPly(play.viewPly + 1)
                        : null,
                  ),
                ),
                Expanded(
                  child: _ToolButton(
                    icon: play.isGameOver
                        ? Icons.analytics_outlined
                        : Icons.flag_outlined,
                    label: play.isGameOver ? s.reviewGame : s.resign,
                    onTap: play.isGameOver
                        ? () {
                            ref
                                .read(reviewControllerProvider.notifier)
                                .analyzePgn(
                                  play.pgnString(),
                                  userSide: play.playerSide,
                                );
                            context.go('/games');
                          }
                        : (play.history.isNotEmpty ? ctrl.resign : null),
                  ),
                ),
              ],
            );

            if (isSplit) {
              return Row(
                children: [
                  SizedBox(
                    width: boardSizeRaw + evalReserve + 24,
                    child: Center(child: buildBoardArea()),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        4,
                        12,
                        16,
                        12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          buildTopStrip(),
                          const SizedBox(height: 8),
                          _StatusAndOpeningBar(
                            statusText: _statusBanner(play, s),
                            detectedOpening: detectedOpening,
                            isAr: isAr,
                          ),
                          if (buildCoachCard() != null) ...[
                            const SizedBox(height: 8),
                            buildCoachCard()!,
                          ],
                          if (!settings.zenMode &&
                              (play.history.isEmpty || play.isGameOver)) ...[
                            const SizedBox(height: 8),
                            _PlayModeSwitcher(
                              isAr: isAr,
                              stars: ref.watch(
                                userStatsProvider.select(
                                  (s) => s.totalBossStars,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Theme.of(context).dividerColor,
                                ),
                              ),
                              child: play.history.isEmpty
                                  ? Center(
                                      child: Text(
                                        isAr
                                            ? 'ابدأ اللعب بتحريك قطعة'
                                            : 'Make your first move',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    )
                                  : SingleChildScrollView(
                                      controller: _movesScroll,
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: List.generate(
                                          play.history.length,
                                          (idx) {
                                            final rec = play.history[idx];
                                            final selected =
                                                play.viewPly == idx + 1;
                                            final moveNum = idx.isEven
                                                ? '${(idx ~/ 2) + 1}. '
                                                : '';
                                            return ChoiceChip(
                                              label: Text(
                                                '$moveNum${rec.san}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                              selected: selected,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onSelected: (_) =>
                                                  ctrl.jumpToPly(idx + 1),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          buildBottomStrip(),
                          const SizedBox(height: 10),
                          buildToolbar(),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            return Column(
              children: [
                if (detectedOpening != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: _OpeningPill(
                      opening: detectedOpening,
                      isAr: isAr,
                    ),
                  ),
                // Horizontal moves strip
                SizedBox(
                  height: 36,
                  child: play.history.isEmpty
                      ? Center(
                          child: Text(
                            _statusBanner(play, s),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppColors.emerald,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        )
                      : Directionality(
                          textDirection: TextDirection.ltr,
                          child: ListView.builder(
                            controller: _movesScroll,
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: play.history.length,
                            itemBuilder: (context, idx) {
                              final rec = play.history[idx];
                              final selected = play.viewPly == idx + 1;
                              final moveNum =
                                  idx.isEven ? '${(idx ~/ 2) + 1}. ' : '';
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: ChoiceChip(
                                  label: Text(
                                    '$moveNum${rec.san}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  selected: selected,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) => ctrl.jumpToPly(idx + 1),
                                ),
                              );
                            },
                          ),
                        ),
                ),
                const SizedBox(height: 6),
                if (!settings.zenMode &&
                    (play.history.isEmpty || play.isGameOver))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: _PlayModeSwitcher(
                      isAr: isAr,
                      stars: ref.watch(
                        userStatsProvider.select((s) => s.totalBossStars),
                      ),
                    ),
                  ),
                if (buildCoachCard() != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: buildCoachCard()!,
                  ),
                // Player strips hug the board cleanly without wide tablet voids.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, area) {
                      const stripReserve = 104.0;
                      final fitSize = math.max(
                        120.0,
                        math.min(
                          boardSizeRaw,
                          math.min(
                            area.maxHeight - stripReserve,
                            area.maxWidth - evalReserve,
                          ),
                        ),
                      );
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: buildTopStrip(),
                            ),
                            const SizedBox(height: 6),
                            buildBoardArea(fitSize),
                            const SizedBox(height: 6),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: buildBottomStrip(),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                // Action toolbar
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: buildToolbar(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _openBoardStyleSheet(BuildContext context, bool isAr) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final st = sheetRef.watch(settingsProvider);
          final stCtrl = sheetRef.read(settingsProvider.notifier);
          final theme = Theme.of(ctx);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr ? 'مظهر الرقعة والصوت' : 'Board Style & Sound',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isAr ? 'لون الرقعة' : 'Board Theme',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: BoardThemeOption.values.map((opt) {
                      return ChoiceChip(
                        avatar: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            gradient: LinearGradient(
                              colors: [
                                opt.scheme.lightSquare,
                                opt.scheme.darkSquare,
                              ],
                            ),
                          ),
                        ),
                        label: Text(opt.label(isAr)),
                        selected: st.boardTheme == opt,
                        onSelected: (_) => stCtrl.setBoardTheme(opt),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isAr ? 'تصميم القطع' : 'Piece Set',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: PieceSetOption.values.map((opt) {
                      return ChoiceChip(
                        label: Text(opt.label(isAr)),
                        selected: st.pieceSet == opt,
                        onSelected: (_) => stCtrl.setPieceSet(opt),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(isAr ? 'أصوات الرقعة' : 'Board Sound'),
                    value: st.soundEnabled,
                    onChanged: stCtrl.setSoundEnabled,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(isAr ? 'شريط التقييم' : 'Evaluation Bar'),
                    value: st.showEvalBarInPlay,
                    onChanged: stCtrl.setShowEvalBarInPlay,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(isAr ? 'إحداثيات الرقعة (a-h, 1-8)' : 'Board Coordinates'),
                    value: st.showCoordinates,
                    onChanged: stCtrl.setShowCoordinates,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _statusBanner(PlayState play, AppStrings s) {
    if (play.isGameOver) return _outcomeText(play, s);
    if (play.isEngineThinking) return s.thinking;
    if (play.isLocalTwoPlayer) {
      return play.position.turn == Side.white ? s.whiteTurn : s.blackTurn;
    }
    return play.position.turn == play.playerSide ? s.yourTurn : s.thinking;
  }

  String _outcomeText(PlayState play, AppStrings s) {
    if (play.ruleDrawReason == 'threefold') {
      return ref.read(settingsProvider).isArabic
          ? 'تعادل بتكرار النقلات ثلاثاً'
          : 'Draw by Threefold Repetition';
    }
    if (play.ruleDrawReason == 'fiftyMove') {
      return s.fiftyMoveDraw;
    }
    if (play.ruleDrawReason == 'timeoutVsInsufficient') {
      return ref.read(settingsProvider).isArabic
          ? 'تعادل: انتهى الوقت ولا يملك الخصم ما يكفي للكش مات'
          : 'Draw: time ran out, but the opponent cannot checkmate';
    }
    if (play.isDrawAgreed) {
      return ref.read(settingsProvider).isArabic
          ? 'تعادل بالاتفاق'
          : 'Draw by Agreement';
    }
    if (play.resignedSide != null) {
      return play.resignedSide == Side.white
          ? s.resignedBlackWins
          : s.resignedWhiteWins;
    }
    if (play.timeoutWinner != null) {
      return play.timeoutWinner == Side.white
          ? s.timeoutWhiteWins
          : s.timeoutBlackWins;
    }
    final pos = play.position;
    if (pos.isCheckmate) {
      return pos.turn == Side.black
          ? s.checkmateWhiteWins
          : s.checkmateBlackWins;
    }
    if (pos.isStalemate) return s.stalemateDraw;
    if (pos.isInsufficientMaterial) return s.insufficientMaterialDraw;
    return s.fiftyMoveDraw;
  }

  void _showGameOverDialog(
    BuildContext context,
    PlayState play,
    AppStrings s,
    PlayController ctrl,
  ) {
    final autoCoach = ref.read(settingsProvider).autoCoachEnabled;
    final isAr = ref.read(settingsProvider).isArabic;
    final report = play.instantReport;
    final userAcc = report == null
        ? null
        : (play.playerSide == Side.white
                ? report.whiteAccuracy
                : report.blackAccuracy)
            .round();
    GameHighlight? keyHighlight;
    AnalyzedMove? bestMove;
    if (report != null) {
      for (final h in report.highlights) {
        if (h.kind == GameHighlightKind.decisiveBlunder ||
            h.kind == GameHighlightKind.turningPoint) {
          keyHighlight = h;
          break;
        }
      }
      keyHighlight ??= report.highlights.isNotEmpty ? report.highlights.first : null;
      for (final m in report.moves) {
        if (m.moverSide != play.playerSide) continue;
        if (m.classification == MoveClassification.brilliant ||
            m.classification == MoveClassification.great ||
            m.classification == MoveClassification.best) {
          bestMove = m;
          if (m.classification != MoveClassification.best) break;
        }
      }
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stripBg = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.lightSurfaceElevated;
    final stripBorder = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final pgn = play.pgnString();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.emoji_events_rounded, color: AppColors.amber),
            const SizedBox(width: 8),
            Expanded(child: Text(_outcomeText(play, s))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${s.movesLabel}: ${play.history.length}'),
            if (report != null && userAcc != null) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('post_game_instant_summary_strip'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: stripBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: stripBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isAr ? 'الدقة: $userAcc%' : 'Accuracy: $userAcc%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        if (bestMove != null)
                          Text(
                            isAr
                                ? 'أفضل نقلة: \u2066${bestMove.san}\u2069'
                                : 'Best: ${bestMove.san}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.emeraldText(isDark),
                            ),
                          ),
                      ],
                    ),
                    if (keyHighlight != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${keyHighlight.title(isAr)}: ${keyHighlight.subtitle(isAr)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).hintColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              ref
                                  .read(reviewControllerProvider.notifier)
                                  .analyzePgn(
                                    pgn,
                                    initialPly: keyHighlight!.ply,
                                    userSide: play.playerSide,
                                  );
                              context.go('/games');
                            },
                            icon: const Icon(Icons.replay_rounded, size: 16),
                            label: Text(
                              isAr ? 'أعد لعب هذه اللحظة' : 'Replay Turning Point',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            key: const ValueKey('review_story_mode_btn'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 48),
                            ),
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              ref
                                  .read(reviewStoryAutoStartProvider.notifier)
                                  .request();
                              ref
                                  .read(reviewControllerProvider.notifier)
                                  .analyzePgn(
                                    pgn,
                                    userSide: play.playerSide,
                                  );
                              context.go('/games');
                            },
                            icon: const Icon(Icons.auto_stories_rounded, size: 16),
                            label: Text(
                              isAr ? 'سيرة المباراة (30 ث)' : '30s Story Review',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const ValueKey('review_story_mode_btn'),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            ref
                                .read(reviewStoryAutoStartProvider.notifier)
                                .request();
                            ref
                                .read(reviewControllerProvider.notifier)
                                .analyzePgn(
                                  pgn,
                                  userSide: play.playerSide,
                                );
                            context.go('/games');
                          },
                          icon: const Icon(Icons.auto_stories_rounded, size: 16),
                          label: Text(
                            isAr ? 'سيرة المباراة (30 ث)' : '30s Story Review',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ] else if (autoCoach) ...[
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'تم حفظ أخطاء المباراة تلقائياً في خطة تدريبك — الخطوة التالية المقرّرة هي مراجعة اللحظات الحاسمة الآن.'
                    : 'Key mistakes were saved automatically — your next assigned step is reviewing this game now.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(ctx).hintColor,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ctrl.rematch();
            },
            child: Text(isAr ? 'إعادة المباراة' : 'Rematch'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              ref
                  .read(reviewControllerProvider.notifier)
                  .analyzePgn(pgn, userSide: play.playerSide);
              context.go('/games');
            },
            icon: const Icon(Icons.analytics_outlined),
            label: Text(
              report != null
                  ? (isAr ? 'عرض التحليل الكامل' : 'View Full Review')
                  : (autoCoach
                      ? (isAr ? 'ابدأ المراجعة الآن' : 'Start Auto Review')
                      : s.reviewGame),
            ),
          ),
        ],
      ),
    );
  }

  void _openNewGameSheet(
    BuildContext context,
    PlayState current,
    PlayController ctrl,
    AppStrings s,
    bool isAr,
  ) {
    var isTwoPlayer = current.isLocalTwoPlayer;
    var selectedBot = current.botLevel;
    var sideChoice = 0; // 0: white, 1: black, 2: random
    if (current.playerSide == Side.black) sideChoice = 1;
    var tc = current.timeControl;
    var variantChoice = current.variant;
    var spNum = current.chess960Position ?? Chess960.randomNumber();

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                24 + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.newGame,
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.smart_toy_outlined),
                      label: Text(s.vsAi),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.people_outline),
                      label: Text(s.twoPlayers),
                    ),
                  ],
                  selected: {isTwoPlayer},
                  onSelectionChanged: (val) =>
                      setSheetState(() => isTwoPlayer = val.first),
                ),
                const SizedBox(height: 14),
                Text(
                  isAr ? 'نمط الشطرنج' : 'Chess Variant',
                  style: Theme.of(ctx).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<GameVariant>(
                        segments: [
                          ButtonSegment(
                            value: GameVariant.standard,
                            label: Text(GameVariant.standard.label(isAr)),
                          ),
                          ButtonSegment(
                            value: GameVariant.chess960,
                            label: Text(GameVariant.chess960.label(isAr)),
                          ),
                        ],
                        selected: {variantChoice},
                        onSelectionChanged: (val) {
                          appHaptic(ref);
                          setSheetState(() => variantChoice = val.first);
                        },
                      ),
                    ),
                    if (variantChoice == GameVariant.chess960) ...[
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: const Icon(Icons.casino_outlined, size: 16),
                        label: Text('#$spNum'),
                        onPressed: () {
                          appHaptic(ref);
                          setSheetState(() => spNum = Chess960.randomNumber());
                        },
                      ),
                    ],
                  ],
                ),
                if (!isTwoPlayer) ...[
                  const SizedBox(height: 16),
                  Text(
                    s.selectSide,
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    segments: [
                      ButtonSegment(value: 0, label: Text(s.white)),
                      ButtonSegment(value: 2, label: Text(s.random)),
                      ButtonSegment(value: 1, label: Text(s.black)),
                    ],
                    selected: {sideChoice},
                    onSelectionChanged: (val) =>
                        setSheetState(() => sideChoice = val.first),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    s.selectBot,
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: (136.0 *
                            MediaQuery.textScalerOf(ctx).scale(1.0))
                        .clamp(136.0, 210.0),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: kBotLevels.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final isShadow = idx == 0;
                        final bot = isShadow ? kShadowSelfBot : kBotLevels[idx - 1];
                        final selected = bot.id == selectedBot.id;
                        final isDarkSheet =
                            Theme.of(ctx).brightness == Brightness.dark;
                        final shadowBg = isDarkSheet
                            ? AppColors.darkSurfaceElevated
                            : AppColors.lightSurfaceElevated;
                        final shadowBorder = isDarkSheet
                            ? AppColors.darkBorder
                            : AppColors.lightBorder;
                        return InkWell(
                          key: isShadow
                              ? const ValueKey('bot_shadow_self_card')
                              : null,
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => setSheetState(() => selectedBot = bot),
                          child: Container(
                            width: 152,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: selected
                                  ? Theme.of(ctx)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.14)
                                  : (isShadow
                                      ? shadowBg
                                      : Theme.of(ctx).colorScheme.surface),
                              border: Border.all(
                                color: selected
                                    ? Theme.of(ctx).colorScheme.primary
                                    : (isShadow
                                        ? shadowBorder
                                        : Theme.of(ctx).dividerColor),
                                width: selected ? 1.8 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isShadow
                                        ? Theme.of(ctx)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.12)
                                        : AppColors.amber.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    isShadow
                                        ? (isAr ? 'مخصّص لك' : 'Shadow')
                                        : 'Elo ${bot.elo}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isShadow
                                          ? Theme.of(ctx).colorScheme.primary
                                          : AppColors.amber,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  bot.name(isAr),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  bot.desc(isAr),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(s.timeControl, style: Theme.of(ctx).textTheme.labelLarge),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: TimeControlOption.values.map((opt) {
                      final iconData = switch (opt.category) {
                        'bullet' => Icons.flash_on_rounded,
                        'blitz' => Icons.bolt_rounded,
                        'rapid' => Icons.schedule_rounded,
                        _ => Icons.all_inclusive_rounded,
                      };
                      final label = opt == TimeControlOption.unlimited
                          ? s.unlimited
                          : '${opt.categoryLabel(isAr).split(' ').first} ${AppStrings.bidiLtr(opt.labelEn)}';
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          avatar: Icon(iconData, size: 15),
                          label: Text(label),
                          selected: tc == opt,
                          onSelected: (_) => setSheetState(() => tc = opt),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    ctrl.startNewGame(
                      isLocalTwoPlayer: isTwoPlayer,
                      botLevel: selectedBot,
                      playerSide: sideChoice == 1 ? Side.black : Side.white,
                      randomSide: sideChoice == 2,
                      timeControl: tc,
                      variant: variantChoice,
                      chess960Position: variantChoice == GameVariant.chess960
                          ? spNum
                          : null,
                    );
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(s.startGame),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    context.push('/boss-battles');
                  },
                  icon: const Icon(Icons.shield_moon_rounded),
                  label: Text(
                    isAr
                        ? 'معارك الزعماء — 5 مراحل'
                        : 'Boss Battles — 5 Stages',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    context.push('/multiplayer');
                  },
                  icon: const Icon(Icons.public_rounded),
                  label: Text(
                    isAr
                        ? 'اللعب أونلاين ضد صديق أو منافس'
                        : 'Play Live Online Multiplayer',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  ),
);
  }
}

class _PlayerStrip extends StatelessWidget {
  const _PlayerStrip({
    required this.name,
    required this.isBlackSide,
    required this.isThinking,
    required this.isActive,
    required this.showClock,
    required this.thinkingText,
    this.capturedRoles = const [],
    this.materialAdvantage = 0,
  });

  final String name;
  final bool isBlackSide;
  final bool isThinking;
  final bool isActive;
  final bool showClock;
  final String thinkingText;
  final List<Role> capturedRoles;
  final int materialAdvantage;

  @override
  Widget build(BuildContext context) {
    final capGlyphs = capturedRoles
        .take(10)
        .map((r) => MaterialBalance.glyph(r, isBlackPiece: !isBlackSide))
        .join();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isActive
            ? (isDark ? AppColors.darkSurface : AppColors.lightSurface)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isActive
            ? Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                width: 0.75,
              )
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: isBlackSide ? const Color(0xFF1F2937) : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.35)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (isThinking) ...[
                      const SizedBox(width: 8),
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        thinkingText,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.emerald,
                        ),
                      ),
                    ],
                  ],
                ),
                if (capGlyphs.isNotEmpty || materialAdvantage > 0)
                  Row(
                    children: [
                      if (capGlyphs.isNotEmpty)
                        Flexible(
                          child: Text(
                            capGlyphs,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              letterSpacing: -0.5,
                              color: Theme.of(context).hintColor,
                            ),
                          ),
                        ),
                      if (materialAdvantage > 0) ...[
                        const SizedBox(width: 5),
                        Text(
                          '+$materialAdvantage',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.emeraldNeon,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
          if (showClock)
            _IsolatedClockPill(
              isBlackSide: isBlackSide,
              isActive: isActive,
            ),
        ],
      ),
    );
  }
}

/// Watches ONLY [playClockProvider] so ticking clocks never trigger board rebuilds.
class _IsolatedClockPill extends ConsumerWidget {
  const _IsolatedClockPill({
    required this.isBlackSide,
    required this.isActive,
  });

  final bool isBlackSide;
  final bool isActive;

  String _formatClock(int ms) {
    final totalSec = (ms / 1000).ceil().clamp(0, 359999);
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clockMs = ref.watch(
      playClockProvider.select(
        (c) => isBlackSide ? c.blackRemainingMs : c.whiteRemainingMs,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isActive
            ? AppColors.emerald.withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _formatClock(clockMs),
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 14,
          color: clockMs < 30000 ? AppColors.coral : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _LiveCoachBanner extends ConsumerWidget {
  const _LiveCoachBanner({
    required this.feedback,
    required this.isAr,
    this.onToggleWhy,
  });

  final LiveCoachFeedback feedback;
  final bool isAr;
  final VoidCallback? onToggleWhy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(
      settingsProvider.select(
        (st) => (locale: st.locale, coachEgyptian: st.coachEgyptian),
      ),
    );
    final coachSettings = ref.read(settingsProvider);
    final isBad = feedback.classification == 'blunder' ||
        feedback.classification == 'mistake' ||
        feedback.classification == 'inaccuracy';
    final accent = isBad ? AppColors.coral : AppColors.emerald;
    return Container(
      // Fixed minimum height (fits two lines) so the board does not jump in
      // size when a one-line tip replaces a two-line one.
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          MoveQualityBadge(classification: feedback.classification, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              feedback.messageFor(coachSettings),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: isAr ? 'استماع للشرح' : 'Listen',
            onPressed: () {
              ref.read(voiceCoachProvider).speak(
                    feedback.messageFor(ref.read(settingsProvider)),
                    isArabic: isAr,
                  );
            },
            icon: Icon(Icons.volume_up_rounded, size: 18, color: accent),
          ),
          if (onToggleWhy != null) ...[
            const SizedBox(width: 4),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: const Size(48, 48),
              ),
              onPressed: onToggleWhy,
              child: Text(
                feedback.showWhyArrow
                    ? (isAr ? 'إخفاء' : 'Hide')
                    : (isAr ? 'اعرض السبب' : 'Show Why'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: enabled
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context).disabledColor,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: enabled
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).disabledColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quiet, minimal top mode switcher on `/play`: `vs Bot` · `King's Guard` · `Online`.
class _PlayModeSwitcher extends StatelessWidget {
  const _PlayModeSwitcher({required this.isAr, required this.stars});

  final bool isAr;
  final int stars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeColor = AppColors.ensureForegroundContrast(
      theme.colorScheme.primary,
      theme.colorScheme.surface,
    );
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final hairline = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Container(
      key: const ValueKey('play_mode_switcher'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: hairline, width: 0.8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: activeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  isAr ? 'ضد البوت' : 'vs Bot',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: activeColor,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => context.push('/boss-battles'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.shield_moon_rounded,
                        size: 14,
                        color: AppColors.amber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isAr ? 'حراس الملك' : "King's Guard",
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$stars/15',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => context.push('/multiplayer'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    isAr ? 'أونلاين' : 'Online',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OpeningPill extends StatelessWidget {
  const _OpeningPill({
    required this.opening,
    required this.isAr,
  });

  final OpeningLine opening;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.7),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.menu_book_rounded, size: 13.5, color: muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              opening.name(isAr),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusAndOpeningBar extends StatelessWidget {
  const _StatusAndOpeningBar({
    required this.statusText,
    required this.detectedOpening,
    required this.isAr,
  });

  final String statusText;
  final OpeningLine? detectedOpening;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.emerald.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.emerald.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            statusText,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.emerald,
            ),
          ),
        ),
        if (detectedOpening != null)
          _OpeningPill(opening: detectedOpening!, isAr: isAr),
      ],
    );
  }
}
