import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../data/endgames_data.dart';

class EndgamesScreen extends ConsumerWidget {
  const EndgamesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final drillsList =
        ref.watch(endgamesDatabaseProvider).value ?? kEndgameDrills;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.endgamesTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 14),
            child: Chip(
              avatar: const Icon(
                Icons.verified_rounded,
                size: 16,
                color: AppColors.emerald,
              ),
              label: Text(
                '${stats.completedEndgameIds.length}/${drillsList.length}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 680;
          final horizontalPad = math.max(16.0, (constraints.maxWidth - 980) / 2);
          final contentWidth = math.min(constraints.maxWidth - 32, 980.0);
          final cardWidth = isWide ? (contentWidth - 10) / 2 : contentWidth;

          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPad > 16 ? 16 : horizontalPad,
                  8,
                  horizontalPad > 16 ? 16 : horizontalPad,
                  24,
                ),
                children: [
                  Text(
                    s.endgamesSubtitle,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...kEndgameCategories.map((cat) {
                    final drills = drillsList
                        .where((d) => d.category == cat)
                        .toList();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            s.endgameCategoryLabel(cat),
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: drills.map((drill) {
                            final done = stats.completedEndgameIds.contains(
                              drill.id,
                            );
                            return SizedBox(
                              width: cardWidth,
                              child: Card(
                                margin: EdgeInsets.zero,
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  leading: CircleAvatar(
                                    backgroundColor: done
                                        ? AppColors.emerald.withValues(
                                            alpha: 0.16,
                                          )
                                        : AppColors.amber.withValues(
                                            alpha: 0.14,
                                          ),
                                    child: Icon(
                                      done
                                          ? Icons.check_circle_rounded
                                          : Icons.flag_circle_outlined,
                                      color: done
                                          ? AppColors.emerald
                                          : AppColors.amber,
                                    ),
                                  ),
                                  title: Text(
                                    drill.title(isAr),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color:
                                                drill.goal == EndgameGoal.win
                                                    ? AppColors.emerald
                                                          .withValues(
                                                            alpha: 0.14,
                                                          )
                                                    : AppColors.sky.withValues(
                                                        alpha: 0.14,
                                                      ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            drill.goal == EndgameGoal.win
                                                ? s.goalWin
                                                : s.goalDraw,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  drill.goal == EndgameGoal.win
                                                      ? AppColors.emerald
                                                      : AppColors.sky,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '★' * drill.difficulty,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.amber,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            EndgamePlayScreen(drill: drill),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                      ],
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class EndgamePlayScreen extends ConsumerStatefulWidget {
  const EndgamePlayScreen({super.key, required this.drill});

  final EndgameDrill drill;

  @override
  ConsumerState<EndgamePlayScreen> createState() => _EndgamePlayScreenState();
}

class _EndgamePlayScreenState extends ConsumerState<EndgamePlayScreen> {
  late EndgameDrill _drill;
  late Position _position;
  Move? _lastMove;
  Move? _hintMove;
  bool _thinking = false;
  bool _showTip = false;
  String? _resultBanner;
  bool _succeeded = false;
  int _sessionToken = 0;

  @override
  void initState() {
    super.initState();
    _loadDrill(widget.drill);
  }

  void _loadDrill(EndgameDrill drill) {
    _sessionToken++;
    _drill = drill;
    _position = Chess.fromSetup(Setup.parseFen(drill.fen));
    _lastMove = null;
    _hintMove = null;
    _thinking = false;
    _resultBanner = null;
    _succeeded = false;
    if (_position.turn != _drill.playerSide) {
      _playEngineReply();
    }
  }

  Future<void> _onUserMove(Move move) async {
    if (_thinking || _resultBanner != null) return;
    if (_position.turn != _drill.playerSide || !_position.isLegal(move)) return;

    final norm = move is NormalMove ? _position.normalizeMove(move) : move;
    final nextPos = _position.playUnchecked(norm);
    setState(() {
      _position = nextPos;
      _lastMove = norm;
      _hintMove = null;
    });

    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
      nextPos.isCheck ? ChessSoundType.check : ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );

    if (_checkCompletion(nextPos)) return;
    await _playEngineReply();
  }

  Future<void> _playEngineReply() async {
    final token = _sessionToken;
    setState(() => _thinking = true);
    try {
      final engine = ref.read(chessEngineProvider);
      final bot = kBotLevels[5]; // Strong master-level opponent for endgames
      final uci = await engine.chooseBotMove(_position.fen, bot);
      if (!mounted || token != _sessionToken) return;
      if (uci != null) {
        final move = Move.parse(uci);
        if (move != null && _position.isLegal(move)) {
          final norm = move is NormalMove ? _position.normalizeMove(move) : move;
          final nextPos = _position.playUnchecked(norm);
          setState(() {
            _position = nextPos;
            _lastMove = norm;
          });
          _checkCompletion(nextPos);
        }
      }
    } finally {
      if (mounted && token == _sessionToken) {
        setState(() => _thinking = false);
      }
    }
  }

  bool _checkCompletion(Position pos) {
    if (!pos.isGameOver) return false;
    final s = AppStrings.of(ref.read(settingsProvider).isArabic);
    final outcome = pos.outcome;
    bool success = false;
    if (_drill.goal == EndgameGoal.win) {
      success = outcome?.winner == _drill.playerSide;
      _resultBanner = success ? s.drillSuccessWin : s.drillFailed;
    } else {
      success = outcome?.winner == null || outcome?.winner == _drill.playerSide;
      _resultBanner = success ? s.drillSuccessDraw : s.drillFailed;
    }
    _succeeded = success;
    if (success) {
      ref.read(userStatsProvider.notifier).markEndgameMastered(_drill.id);
      final settings = ref.read(settingsProvider);
      ref.read(soundServiceProvider).play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
    }
    setState(() {});
    return true;
  }

  Future<void> _requestHint() async {
    if (_thinking || _resultBanner != null) return;
    final token = _sessionToken;
    final engine = ref.read(chessEngineProvider);
    final eval = await engine.evaluate(
      _position.fen,
      depth: 10,
      moveTimeMs: 400,
    );
    if (!mounted || token != _sessionToken) return;
    if (eval.bestMoveUci != null) {
      final m = Move.parse(eval.bestMoveUci!);
      if (m != null) setState(() => _hintMove = m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;

    final shapes = <Shape>{};
    if (_hintMove is NormalMove) {
      final hm = _hintMove as NormalMove;
      shapes.add(Arrow(color: AppColors.emerald, orig: hm.from, dest: hm.to));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _drill.title(isAr),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isSplit = constraints.maxWidth >= 760 &&
                constraints.maxWidth > constraints.maxHeight * 0.95;

            if (isSplit) {
              final boardSize = math
                  .min(constraints.maxHeight - 24, constraints.maxWidth * 0.54)
                  .clamp(220.0, 620.0);

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: boardSize + 24,
                    child: Center(
                      child: _buildBoard(
                        settings: settings,
                        shapes: shapes,
                        boardSize: boardSize,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(4, 12, 16, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildObjectiveCard(s, isAr),
                          const SizedBox(height: 14),
                          _buildControlsRow(s),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _buildObjectiveCard(s, isAr),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, boardConstraints) {
                          final rawSize = math.min(
                            boardConstraints.maxWidth - 24,
                            boardConstraints.maxHeight - 8,
                          );
                          final boardSize = rawSize <= 140
                              ? math.max(100.0, rawSize)
                              : rawSize.clamp(140.0, 560.0);
                          return Center(
                            child: _buildBoard(
                              settings: settings,
                              shapes: shapes,
                              boardSize: boardSize,
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                      child: _buildControlsRow(s),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildObjectiveCard(AppStrings s, bool isAr) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${s.objective}: ${_drill.goalText(isAr)}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
            if (_showTip) ...[
              const SizedBox(height: 6),
              Text(
                '${s.coachingTip}: ${_drill.tipText(isAr)}',
                style: const TextStyle(
                  color: AppColors.amber,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_resultBanner != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: (_succeeded ? AppColors.emerald : AppColors.coral)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _resultBanner!,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _succeeded ? AppColors.emerald : AppColors.coral,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBoard({
    required AppSettings settings,
    required Set<Shape> shapes,
    required double boardSize,
  }) {
    return ChessBoardWrapper(
      size: boardSize,
      orientation: _drill.playerSide,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      shapes: shapes,
      onMove: (move, {viaDragAndDrop}) => _onUserMove(move),
      gameData: GameData(
        fen: _position.fen,
        playerSide: (_thinking || _resultBanner != null)
            ? PlayerSide.none
            : (_drill.playerSide == Side.white
                  ? PlayerSide.white
                  : PlayerSide.black),
        sideToMove: _position.turn,
        validMoves: makeLegalMoves(_position),
        lastMove: _lastMove,
        kingSquareInCheck: _position.isCheck
            ? _position.board.kingOf(_position.turn)
            : null,
      ),
    );
  }

  Widget _buildControlsRow(AppStrings s) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _showTip = !_showTip),
            icon: const Icon(Icons.school_outlined, size: 18),
            label: Text(
              s.coachingTip,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _requestHint,
            icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
            label: Text(
              s.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            onPressed: () {
              if (_succeeded) {
                final curIdx = kEndgameDrills.indexWhere(
                  (d) => d.id == _drill.id,
                );
                final next =
                    kEndgameDrills[(curIdx + 1) % kEndgameDrills.length];
                setState(() => _loadDrill(next));
              } else {
                setState(() => _loadDrill(_drill));
              }
            },
            icon: Icon(
              _succeeded ? Icons.arrow_forward_rounded : Icons.refresh_rounded,
              size: 18,
            ),
            label: Text(
              _succeeded ? s.nextDrill : s.restartDrill,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}
