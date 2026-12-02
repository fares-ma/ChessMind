import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/engine/material_balance_helper.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/chess_eval_bar.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/eco_database_loader.dart';
import '../../data/openings_data.dart';
import '../review/game_review_service.dart';
import '../train/ai_coach_sheet.dart';
import 'play_controller.dart';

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
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final play = ref.watch(playControllerProvider);
    final ctrl = ref.read(playControllerProvider.notifier);
    // Avoid eager gzip decompression on Play open; use instant curated ECO trie.
    final ecoDb = EcoDatabase.fallback;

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
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showGameOverDialog(context, next, s, ctrl);
        });
      }
    });

    final displayedPos = play.displayedPosition;
    final canInteract =
        !play.isGameOver && !play.isEngineThinking && play.isViewingLive;

    final playerSide = !canInteract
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
    if (coachFb != null &&
        coachFb.showWhyArrow &&
        coachFb.bestMoveUci != null &&
        play.isViewingLive) {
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
              : '${play.botLevel.name(isAr)} (${play.botLevel.elo})');

    final bottomName = play.isLocalTwoPlayer
        ? (topIsBlack ? s.white : s.black)
        : (play.playerSide == (topIsBlack ? Side.white : Side.black)
              ? (isAr ? 'أنت' : 'You')
              : '${play.botLevel.name(isAr)} (${play.botLevel.elo})');

    final topActive =
        !play.isGameOver &&
        displayedPos.turn == (topIsBlack ? Side.black : Side.white);
    final bottomActive =
        !play.isGameOver &&
        displayedPos.turn == (topIsBlack ? Side.white : Side.black);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.navPlay, style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .setPlayMode(settings.isCoachingMode ? 'match' : 'coaching'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (settings.isCoachingMode
                          ? AppColors.emerald
                          : AppColors.amber)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: (settings.isCoachingMode
                            ? AppColors.emerald
                            : AppColors.amber)
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      settings.isCoachingMode
                          ? Icons.school_rounded
                          : Icons.emoji_events_rounded,
                      size: 14,
                      color: settings.isCoachingMode
                          ? AppColors.emerald
                          : AppColors.amber,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      settings.isCoachingMode
                          ? (isAr ? 'تدريب' : 'Coach')
                          : (isAr ? 'مباراة' : 'Match'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: settings.isCoachingMode
                            ? AppColors.emerald
                            : AppColors.amber,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: isAr ? 'اسأل المدرب الذكي ✨' : 'Ask AI Coach',
            onPressed: () {
              final ev = play.evaluation;
              final evTxt = ev?.mateIn != null
                  ? '#${ev!.mateIn}'
                  : (ev?.centipawns != null
                      ? (ev!.centipawns! / 100.0).toStringAsFixed(1)
                      : null);
              AiCoachSheet.show(
                context,
                positionContext: AiCoachPositionContext(
                  fen: displayedPos.fen,
                  playedSan: play.history.isNotEmpty ? play.history.last.san : null,
                  bestMoveSan: play.coachFeedback?.bestMoveUci ?? ev?.bestMoveUci,
                  evaluationText: evTxt,
                  isArabic: isAr,
                ),
              );
            },
            icon: const Icon(Icons.auto_awesome_rounded, color: AppColors.iosBlue),
          ),
          IconButton(
            tooltip: s.newGame,
            onPressed: () => _openNewGameSheet(context, play, ctrl, s, isAr),
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
          IconButton(
            tooltip: s.flip,
            onPressed: ctrl.flipBoard,
            icon: const Icon(Icons.swap_vert_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showEval = settings.showEvalBarInPlay;
            final evalReserve = showEval ? 30.0 : 0.0;
            final isSplit = ResponsiveLayout.isSplitBoard(constraints);
            final detectedOpening = play.history.isEmpty
                ? null
                : ecoDb.detect(
                    play.history.take(play.viewPly).map((m) => m.uci).toList(),
                  );

            final boardSize = ResponsiveLayout.boardSizeFor(
              constraints,
              reservedHorizontal: 24 + evalReserve,
              reservedVertical: detectedOpening != null ? 256 : 224,
              maxPhoneSize: 500,
              maxTabletSize: 680,
            );

            Widget buildBoardArea() => Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showEval) ...[
                    ChessEvalBar(
                      centipawns: play.evaluation?.centipawns,
                      mateIn: play.evaluation?.mateIn,
                      orientationWhiteBottom: play.orientation == Side.white,
                      width: 22,
                      height: boardSize,
                    ),
                    const SizedBox(width: 8),
                  ],
                  ChessBoardWrapper(
                    size: boardSize,
                    orientation: play.orientation,
                    boardTheme: settings.boardTheme,
                    pieceSet: settings.pieceSet,
                    showCoordinates: settings.showCoordinates,
                    shapes: shapes,
                    onMove: (move, {viaDragAndDrop}) => ctrl.onUserMove(move),
                    gameData: GameData(
                      fen: displayedPos.fen,
                      playerSide: playerSide,
                      sideToMove: displayedPos.turn,
                      validMoves: canInteract ? play.displayedValidMoves : const {},
                      lastMove: play.displayedLastMove,
                      kingSquareInCheck: displayedPos.isCheck
                          ? displayedPos.board.kingOf(displayedPos.turn)
                          : null,
                    ),
                  ),
                ],
              ),
            );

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
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ToolButton(
                  icon: Icons.lightbulb_outline_rounded,
                  label: s.hint,
                  onTap: canInteract ? ctrl.requestHint : null,
                ),
                _ToolButton(
                  icon: Icons.undo_rounded,
                  label: s.undo,
                  onTap: play.history.isNotEmpty && !play.isEngineThinking
                      ? ctrl.undoMove
                      : null,
                ),
                _ToolButton(
                  icon: Icons.chevron_left_rounded,
                  label: '<',
                  onTap: play.viewPly > 0
                      ? () => ctrl.jumpToPly(play.viewPly - 1)
                      : null,
                ),
                _ToolButton(
                  icon: Icons.chevron_right_rounded,
                  label: '>',
                  onTap: play.viewPly < play.history.length
                      ? () => ctrl.jumpToPly(play.viewPly + 1)
                      : null,
                ),
                _ToolButton(
                  icon: play.isGameOver
                      ? Icons.analytics_outlined
                      : Icons.flag_outlined,
                  label: play.isGameOver ? s.reviewGame : s.resign,
                  onTap: play.isGameOver
                      ? () {
                          ref
                              .read(reviewControllerProvider.notifier)
                              .analyzePgn(play.pgnString());
                          context.go('/review');
                        }
                      : (play.history.isNotEmpty ? ctrl.resign : null),
                ),
              ],
            );

            if (isSplit) {
              return Row(
                children: [
                  SizedBox(
                    width: boardSize + evalReserve + 24,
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
                                        _statusBanner(play, s),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: AppColors.emerald,
                                              fontWeight: FontWeight.w600,
                                            ),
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
                      : ListView.builder(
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
                const SizedBox(height: 6),
                if (buildCoachCard() != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: buildCoachCard()!,
                  ),
                // Top Player Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: buildTopStrip(),
                ),
                const SizedBox(height: 8),
                // Board + optional Eval Bar
                Expanded(
                  child: Center(child: buildBoardArea()),
                ),
                const SizedBox(height: 8),
                // Bottom Player Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: buildBottomStrip(),
                ),
                const SizedBox(height: 8),
                // Action toolbar
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: buildToolbar(),
                ),
              ],
            );
          },
        ),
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
        content: Text('${s.movesLabel}: ${play.history.length}'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ctrl.startNewGame();
            },
            child: Text(s.playAgain),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              ref
                  .read(reviewControllerProvider.notifier)
                  .analyzePgn(play.pgnString());
              context.go('/review');
            },
            icon: const Icon(Icons.analytics_outlined),
            label: Text(s.reviewGame),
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

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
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
                    height: 120,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: kBotLevels.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final bot = kBotLevels[idx];
                        final selected = bot.id == selectedBot.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => setSheetState(() => selectedBot = bot),
                          child: Container(
                            width: 152,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: selected
                                  ? AppColors.emerald.withValues(alpha: 0.14)
                                  : Theme.of(ctx).colorScheme.surface,
                              border: Border.all(
                                color: selected
                                    ? AppColors.emerald
                                    : Theme.of(ctx).dividerColor,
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
                                    color: AppColors.amber.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Elo ${bot.elo}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.amber,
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
                Wrap(
                  spacing: 8,
                  children: TimeControlOption.values.map((opt) {
                    return ChoiceChip(
                      label: Text(
                        opt == TimeControlOption.unlimited
                            ? s.unlimited
                            : opt.labelEn,
                      ),
                      selected: tc == opt,
                      onSelected: (_) => setSheetState(() => tc = opt),
                    );
                  }).toList(),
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
                    );
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(s.startGame),
                ),
              ],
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).dividerColor,
          width: isActive ? 1.4 : 0.6,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: isBlackSide ? const Color(0xFF1F2937) : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.4)),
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

class _LiveCoachBanner extends StatelessWidget {
  const _LiveCoachBanner({
    required this.feedback,
    required this.isAr,
    this.onToggleWhy,
  });

  final LiveCoachFeedback feedback;
  final bool isAr;
  final VoidCallback? onToggleWhy;

  @override
  Widget build(BuildContext context) {
    final isBad = feedback.classification == 'blunder' ||
        feedback.classification == 'mistake' ||
        feedback.classification == 'inaccuracy';
    final accent = isBad ? AppColors.coral : AppColors.emerald;
    return Container(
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
              feedback.message(isAr),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          if (onToggleWhy != null) ...[
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onToggleWhy,
              child: Text(
                feedback.showWhyArrow
                    ? (isAr ? 'إخفاء' : 'Hide')
                    : (isAr ? 'أرِني السبب' : 'Show Why'),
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

class _OpeningPill extends StatelessWidget {
  const _OpeningPill({
    required this.opening,
    required this.isAr,
  });

  final OpeningLine opening;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.sky.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.sky.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.menu_book_rounded, size: 14, color: AppColors.sky),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${opening.eco} • ${opening.name(isAr)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.sky,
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
