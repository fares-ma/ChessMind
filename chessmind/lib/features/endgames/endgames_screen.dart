import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/services/syzygy_tablebase_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/endgames_data.dart';
import '../train/playout_and_position_lab_screen.dart';

class EndgamesScreen extends ConsumerWidget {
  const EndgamesScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final drillsList =
        ref.watch(endgamesDatabaseProvider).value ?? kEndgameDrills;

    final body = LayoutBuilder(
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
                                  trailing: const LotusChevron(),
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => EndgamePlayScreen(
                                          drill: drill,
                                          allDrills: drillsList,
                                        ),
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
      );
    if (embedded) return body;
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
      body: body,
    );
  }
}

class EndgamePlayScreen extends ConsumerStatefulWidget {
  const EndgamePlayScreen({
    super.key,
    required this.drill,
    this.allDrills = kEndgameDrills,
  });

  final EndgameDrill drill;
  final List<EndgameDrill> allDrills;

  @override
  ConsumerState<EndgamePlayScreen> createState() => _EndgamePlayScreenState();
}

class _EndgamePlayScreenState extends ConsumerState<EndgamePlayScreen> {
  late EndgameDrill _drill;
  late Position _position;
  Position? _posBeforeMistake;
  Move? _recommendedBeforeMistake;
  List<String> _showWhyMovesUci = const [];
  int _showWhyCursor = 0;
  bool _inShowWhy = false;
  bool _mistakeWarning = false;
  int _playerMovesCount = 0;
  static const int _drawSurviveTargetMoves = 25;
  Move? _lastMove;
  Move? _hintMove;
  bool _thinking = false;
  bool _showTip = false;
  String? _resultBanner;
  bool _succeeded = false;
  int _sessionToken = 0;
  ApiSyzygyProbeResponse? _syzygyStatus;
  String _syzygyFenKey = '';

  @override
  void initState() {
    super.initState();
    _loadDrill(widget.drill, fromInit: true);
  }

  void _loadDrill(EndgameDrill drill, {bool fromInit = false}) {
    final token = ++_sessionToken;
    _drill = drill;
    try {
      _position = Chess.fromSetup(Setup.parseFen(drill.fen));
    } catch (_) {
      _position = Chess.initial;
    }
    _posBeforeMistake = null;
    _recommendedBeforeMistake = null;
    _showWhyMovesUci = const [];
    _showWhyCursor = 0;
    _inShowWhy = false;
    _mistakeWarning = false;
    _playerMovesCount = 0;
    _lastMove = null;
    _hintMove = null;
    _thinking = false;
    _resultBanner = null;
    _succeeded = false;
    _syzygyStatus = null;
    _syzygyFenKey = '';
    if (!fromInit && mounted) {
      setState(() {});
    }
    if (_position.turn != _drill.playerSide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && token == _sessionToken) _playEngineReply();
      });
    } else if (_position.board.pieces.length <= 7) {
      Future.microtask(() {
        if (mounted && token == _sessionToken) {
          _refreshSyzygyIfEligible(_position);
        }
      });
    }
  }

  Future<void> _refreshSyzygyIfEligible(Position pos) async {
    if (pos.board.pieces.length > 7) {
      if (_syzygyStatus != null && mounted) {
        setState(() {
          _syzygyStatus = null;
          _syzygyFenKey = '';
        });
      }
      return;
    }
    final fen = pos.fen;
    if (_syzygyFenKey == fen) return;
    _syzygyFenKey = fen;
    final token = _sessionToken;
    final res = await ref.read(syzygyTablebaseProvider).probe(fen);
    if (!mounted || token != _sessionToken || _syzygyFenKey != fen) return;
    setState(() => _syzygyStatus = res);
  }

  static int? _syzygyWdlForPlayer(
    String category,
    Side playerSide,
    Side sideToMove,
  ) {
    final int raw;
    switch (category) {
      case 'win':
      case 'maybe-win':
      case 'cursed-win':
        raw = 1;
      case 'draw':
        raw = 0;
      case 'loss':
      case 'maybe-loss':
      case 'blessed-loss':
        raw = -1;
      default:
        return null;
    }
    return sideToMove == playerSide ? raw : -raw;
  }

  String? _formatSyzygyLabel(bool isAr) {
    final st = _syzygyStatus;
    if (st == null || _position.board.pieces.length > 7) return null;
    final score = _syzygyWdlForPlayer(
      st.category,
      _drill.playerSide,
      _position.turn,
    );
    if (score == null) return null;
    final statusWord = switch (score) {
      1 => isAr ? 'فوز نظري' : 'Theoretical Win',
      0 => isAr ? 'تعادل نظري' : 'Theoretical Draw',
      _ => isAr ? 'خسارة نظري' : 'Theoretical Loss',
    };
    final dtzPart = st.dtz != null ? ' • DTZ ${st.dtz!.abs()}' : '';
    return 'Syzygy: $statusWord$dtzPart';
  }

  Position get _displayedPosition {
    if (!_inShowWhy || _showWhyMovesUci.isEmpty) return _position;
    Position cur = _position;
    for (var i = 0; i < _showWhyCursor && i < _showWhyMovesUci.length; i++) {
      final m = Move.parse(_showWhyMovesUci[i]);
      if (m == null) break;
      final norm = m is NormalMove ? cur.normalizeMove(m) : m;
      if (!cur.isLegal(norm)) break;
      cur = cur.playUnchecked(norm);
    }
    return cur;
  }

  Future<void> _startShowWhy() async {
    if (_thinking) return;
    final token = _sessionToken;
    setState(() => _thinking = true);
    try {
      final engine = ref.read(chessEngineProvider);
      final eval = await engine.evaluate(
        _position.fen,
        depth: engine.isNativeStockfish ? 10 : 2,
        moveTimeMs: engine.isNativeStockfish ? 260 : null,
      );
      if (!mounted || token != _sessionToken) return;
      final pv = eval.pv.isNotEmpty
          ? eval.pv.take(4).toList(growable: false)
          : (eval.bestMoveUci != null ? [eval.bestMoveUci!] : const <String>[]);
      setState(() {
        _showWhyMovesUci = pv;
        _showWhyCursor = pv.isNotEmpty ? 1 : 0;
        _inShowWhy = pv.isNotEmpty;
      });
    } finally {
      if (mounted && token == _sessionToken) {
        setState(() => _thinking = false);
      }
    }
  }

  void _goBackAndContinueAfterMistake() {
    if (_posBeforeMistake == null) {
      setState(() {
        _inShowWhy = false;
        _mistakeWarning = false;
      });
      return;
    }
    setState(() {
      _position = _posBeforeMistake!;
      _hintMove = _recommendedBeforeMistake;
      _posBeforeMistake = null;
      _recommendedBeforeMistake = null;
      _inShowWhy = false;
      _showWhyMovesUci = const [];
      _showWhyCursor = 0;
      _mistakeWarning = false;
      _playerMovesCount = math.max(0, _playerMovesCount - 1);
      _lastMove = null;
    });
  }

  Future<void> _onUserMove(Move move) async {
    if (_thinking || _resultBanner != null || _inShowWhy) return;
    if (_position.turn != _drill.playerSide || !_position.isLegal(move)) return;

    final prevPos = _position;
    final norm = move is NormalMove ? _position.normalizeMove(move) : move;
    final nextPos = _position.playUnchecked(norm);
    final nextMoves = _playerMovesCount + 1;

    setState(() {
      _position = nextPos;
      _lastMove = norm;
      _hintMove = null;
      _mistakeWarning = false;
      _playerMovesCount = nextMoves;
    });

    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
      nextPos.isCheck ? ChessSoundType.check : ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );

    if (_checkCompletion(nextPos)) return;

    // Lotus Endgame Pro: Draw survival goal ("This is a draw. Try to survive 25 moves!")
    if (_drill.goal == EndgameGoal.draw && nextMoves >= _drawSurviveTargetMoves) {
      final isAr = settings.isArabic;
      _succeeded = true;
      _resultBanner = isAr
          ? 'رائع! صمدت $_drawSurviveTargetMoves نقلة وانتزعت التعادل!'
          : 'Well done! Survived $_drawSurviveTargetMoves moves to hold the draw!';
      ref.read(userStatsProvider.notifier).markEndgameMastered(_drill.id);
      ref.read(soundServiceProvider).play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      setState(() {});
      return;
    }

    // Check theoretical Syzygy tablebase WDL drop first for <= 7 pieces
    final token = _sessionToken;
    setState(() => _thinking = true);
    try {
      if (prevPos.board.pieces.length <= 7 &&
          nextPos.board.pieces.length <= 7) {
        final syz = ref.read(syzygyTablebaseProvider);
        final syzBefore = await syz.probe(prevPos.fen);
        final syzAfter = await syz.probe(nextPos.fen);
        if (!mounted || token != _sessionToken) return;
        if (syzAfter != null) {
          setState(() {
            _syzygyStatus = syzAfter;
            _syzygyFenKey = nextPos.fen;
          });
        }
        if (syzBefore != null && syzAfter != null) {
          final bRank = _syzygyWdlForPlayer(
            syzBefore.category,
            _drill.playerSide,
            prevPos.turn,
          );
          final aRank = _syzygyWdlForPlayer(
            syzAfter.category,
            _drill.playerSide,
            nextPos.turn,
          );
          if (bRank != null && aRank != null && aRank < bRank) {
            setState(() {
              _thinking = false;
              _posBeforeMistake = prevPos;
              _recommendedBeforeMistake = syzBefore.bestMoveUci != null
                  ? Move.parse(syzBefore.bestMoveUci!)
                  : null;
              _mistakeWarning = true;
            });
            return;
          }
        }
      }
      final engine = ref.read(chessEngineProvider);
      if (engine.isNativeStockfish) {
        final evBefore = await engine.evaluate(
          prevPos.fen,
          depth: 8,
          moveTimeMs: 120,
        );
        final evAfter = await engine.evaluate(
          nextPos.fen,
          depth: 8,
          moveTimeMs: 120,
        );
        if (!mounted || token != _sessionToken) return;
        final bCp = evBefore.effectiveCentipawns();
        final aCp = evAfter.effectiveCentipawns();
        final loss = _drill.playerSide == Side.white ? (bCp - aCp) : (aCp - bCp);
        if (loss >= 220 && !isSameMove(prevPos, evBefore.bestMoveUci, norm.uci)) {
          setState(() {
            _thinking = false;
            _posBeforeMistake = prevPos;
            _recommendedBeforeMistake = evBefore.bestMoveUci != null
                ? Move.parse(evBefore.bestMoveUci!)
                : null;
            _mistakeWarning = true;
          });
          return;
        }
      }
    } catch (_) {
      if (mounted && token == _sessionToken) {
        setState(() => _thinking = false);
      }
    }

    if (!mounted || token != _sessionToken) return;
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
          if (!nextPos.isGameOver) {
            _refreshSyzygyIfEligible(nextPos);
          }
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
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ChessSoundType.hint,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    final token = _sessionToken;
    final fen = _position.fen;
    final engine = ref.read(chessEngineProvider);
    final eval = await engine.evaluate(
      fen,
      depth: 10,
      moveTimeMs: 400,
    );
    if (!mounted || token != _sessionToken || _position.fen != fen) return;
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
        actions: [
          IconButton(
            tooltip: isAr ? 'استكمال الموقف + السبب' : 'Playout & Show Why',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlayoutScreen(initialFen: _position.fen),
                ),
              );
            },
            icon: const Icon(Icons.psychology_alt_outlined),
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

            final syzygyText = _formatSyzygyLabel(isAr);
            final baseGoalHeader = _drill.goal == EndgameGoal.draw
                ? (isAr
                    ? 'الوضع تعادل. حاول الصمود لـ $_drawSurviveTargetMoves نقلة! ($_playerMovesCount/$_drawSurviveTargetMoves)'
                    : 'This is a draw. Try to survive $_drawSurviveTargetMoves moves! ($_playerMovesCount/$_drawSurviveTargetMoves)')
                : '${isAr ? 'العب من أجل الفوز!' : 'Play to win!'} • ${_drill.goalText(isAr)}';
            final goalHeader = syzygyText != null
                ? '$baseGoalHeader • $syzygyText'
                : baseGoalHeader;

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                      child: Text(
                        _drill.title(isAr),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, boardConstraints) {
                          final rawSize = math.min(
                            boardConstraints.maxWidth,
                            boardConstraints.maxHeight,
                          );
                          final boardSize = rawSize <= 140
                              ? math.max(100.0, rawSize)
                              : rawSize.clamp(140.0, 560.0);
                          return Align(
                            alignment: Alignment.bottomCenter,
                            child: _buildBoard(
                              settings: settings,
                              shapes: shapes,
                              boardSize: boardSize,
                              edgeToEdge: true,
                            ),
                          );
                        },
                      ),
                    ),
                    if (_resultBanner != null)
                      LotusFeedbackBanner(
                        isSuccess: _succeeded,
                        text: _resultBanner!,
                      )
                    else
                      LotusExplanationBar(
                        text: _showTip
                            ? '${s.coachingTip}: ${_drill.tipText(isAr)}'
                            : goalHeader,
                      ),
                    if (_inShowWhy || (_mistakeWarning && _resultBanner == null))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        child: _buildObjectiveCard(s, isAr),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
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
    final syzygyText = _formatSyzygyLabel(isAr);
    final baseGoalHeader = _drill.goal == EndgameGoal.draw
        ? (isAr
            ? 'الوضع تعادل. حاول الصمود لـ $_drawSurviveTargetMoves نقلة! ($_playerMovesCount/$_drawSurviveTargetMoves)'
            : 'This is a draw. Try to survive $_drawSurviveTargetMoves moves! ($_playerMovesCount/$_drawSurviveTargetMoves)')
        : '${isAr ? 'العب من أجل الفوز!' : 'Play to win!'} • ${_drill.goalText(isAr)}';
    final goalHeader =
        syzygyText != null ? '$baseGoalHeader\n$syzygyText' : baseGoalHeader;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              goalHeader,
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
            if (_mistakeWarning && !_inShowWhy && _resultBanner == null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.orange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.orange.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isAr
                          ? 'نقلتك الأخيرة كانت خطأ. يمكنك رؤية السبب أو الرجوع ولعب النقلة الموصى بها.'
                          : 'Your last move was a mistake. See why or go back and play the recommended move.',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.orange,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _startShowWhy,
                          icon: const Icon(Icons.visibility_outlined, size: 16),
                          label: Text(isAr ? 'أظهر السبب' : 'Show why'),
                        ),
                        FilledButton.icon(
                          onPressed: _goBackAndContinueAfterMistake,
                          icon: const Icon(Icons.undo_rounded, size: 16),
                          label: Text(
                            isAr ? 'ارجع وأكمل اللعب.' : 'Go back and continue playing.',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (_inShowWhy) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.coral.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.coral.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isAr
                          ? 'أظهر السبب ($_showWhyCursor/${_showWhyMovesUci.length}) — شاهد كيف يعاقب المحرك الخطأ'
                          : 'Show why ($_showWhyCursor/${_showWhyMovesUci.length}) — click through to understand the mistake',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.coral,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (_showWhyCursor < _showWhyMovesUci.length)
                          FilledButton.tonalIcon(
                            onPressed: () =>
                                setState(() => _showWhyCursor++),
                            icon: const Icon(Icons.skip_next_rounded, size: 16),
                            label: Text(
                              isAr ? 'أظهر النقلة التالية' : 'Show next move',
                            ),
                          ),
                        FilledButton.icon(
                          onPressed: _goBackAndContinueAfterMistake,
                          icon: const Icon(Icons.undo_rounded, size: 16),
                          label: Text(
                            isAr ? 'ارجع وأكمل اللعب.' : 'Go back and continue playing.',
                          ),
                        ),
                      ],
                    ),
                  ],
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
    bool edgeToEdge = false,
  }) {
    final pos = _displayedPosition;
    return ChessBoardWrapper(
      size: boardSize,
      edgeToEdge: edgeToEdge,
      orientation: _drill.playerSide,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      shapes: shapes,
      onMove: (move, {viaDragAndDrop}) => _onUserMove(move),
      gameData: GameData(
        fen: pos.fen,
        playerSide: (_thinking || _resultBanner != null || _inShowWhy || _mistakeWarning)
            ? PlayerSide.none
            : (_drill.playerSide == Side.white
                  ? PlayerSide.white
                  : PlayerSide.black),
        sideToMove: pos.turn,
        validMoves: makeLegalMoves(pos),
        lastMove: _inShowWhy ? null : _lastMove,
        kingSquareInCheck: pos.isCheck
            ? pos.board.kingOf(pos.turn)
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
                final pool = widget.allDrills.isNotEmpty
                    ? widget.allDrills
                    : kEndgameDrills;
                final curIdx = pool.indexWhere((d) => d.id == _drill.id);
                final next = pool[(curIdx + 1) % pool.length];
                _loadDrill(next);
              } else {
                _loadDrill(_drill);
              }
            },
            icon: Icon(
              _succeeded ? Icons.arrow_forward_rounded : Icons.refresh_rounded,
              size: 18,
            ),
            label: Text(
              _succeeded ? s.nextDrill : (s.isArabic ? 'إعادة' : 'Retry'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}
