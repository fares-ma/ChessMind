import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/coach/coach_orchestrator.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/services/syzygy_tablebase_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/chess_eval_bar.dart';
import '../../core/widgets/responsive_layout.dart';
import 'ai_coach_sheet.dart';

enum PlayoutChallengeMode {
  freeCoach,
  playWithAdvantage,
  equalPosition,
  surviveDraw25;

  String title(bool isArabic) {
    switch (this) {
      case PlayoutChallengeMode.freeCoach:
        return isArabic ? 'حر مع المدرب' : 'Coach Free Playout';
      case PlayoutChallengeMode.playWithAdvantage:
        return isArabic ? 'اللعب بميزة (+2.5)' : 'Play with Advantage';
      case PlayoutChallengeMode.equalPosition:
        return isArabic ? 'موقف متعادل' : 'Equal Position';
      case PlayoutChallengeMode.surviveDraw25:
        return isArabic ? 'صمود 25 نقلة (تعادل)' : 'Survive 25 Moves (Draw)';
    }
  }

  String get fen {
    switch (this) {
      case PlayoutChallengeMode.freeCoach:
        return Chess.initial.fen;
      case PlayoutChallengeMode.playWithAdvantage:
        return '2r2rk1/pp2ppbp/3p2p1/3P4/4P3/2N2N2/PP3PPP/R2QR1K1 w - - 0 15';
      case PlayoutChallengeMode.equalPosition:
        return 'r1bq1rk1/pp1nbppp/2p1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 w - - 4 8';
      case PlayoutChallengeMode.surviveDraw25:
        return '8/8/4k3/4p3/8/4K3/r7/5R2 b - - 0 1';
    }
  }

  Side get playerSide =>
      this == PlayoutChallengeMode.surviveDraw25 ? Side.black : Side.white;
}

class PlayoutAdvisor {
  const PlayoutAdvisor._();

  /// Computes a 4-ply "Show Why" refutation line after a mistake.
  static Future<List<({String san, String fenAfter, Move move})>>
      computeRefutationLine(
    ChessEngineService engine,
    Position posAfterMistake, {
    int maxPlies = 4,
  }) async {
    final steps = <({String san, String fenAfter, Move move})>[];
    var cur = posAfterMistake;
    for (var i = 0; i < maxPlies && !cur.isGameOver; i++) {
      final eval = await engine.evaluate(cur.fen, depth: 3, moveTimeMs: 140);
      Move? mv;
      if (eval.bestMoveUci != null) {
        final parsed = Move.parse(eval.bestMoveUci!);
        if (parsed != null && cur.isLegal(parsed)) {
          mv = parsed is NormalMove ? cur.normalizeMove(parsed) : parsed;
        }
      }
      if (mv == null) {
        final legals = makeLegalMoves(cur);
        for (final entry in legals.entries) {
          if (entry.value.isNotEmpty) {
            final toSq = entry.value.first;
            final isPromo = cur.board.roleAt(entry.key) == Role.pawn &&
                (toSq.rank == Rank.first || toSq.rank == Rank.eighth);
            mv = NormalMove(
              from: entry.key,
              to: toSq,
              promotion: isPromo ? Role.queen : null,
            );
            break;
          }
        }
      }
      if (mv == null) break;
      final (next, san) = cur.makeSan(mv);
      cur = next;
      steps.add((san: san, fenAfter: cur.fen, move: mv));
    }
    return steps;
  }
}

/// Interactive Playout Arena + step-by-step "Show Why" refutation explorer.
class PlayoutScreen extends ConsumerStatefulWidget {
  const PlayoutScreen({super.key, this.initialFen});

  final String? initialFen;

  @override
  ConsumerState<PlayoutScreen> createState() => _PlayoutScreenState();
}

class _PlayoutScreenState extends ConsumerState<PlayoutScreen> {
  PlayoutChallengeMode _mode = PlayoutChallengeMode.freeCoach;
  late Position _pos;
  Side _playerSide = Side.white;
  Move? _lastMove;
  bool _thinking = false;
  int _userMovesCount = 0;
  String? _statusText;
  Position? _mistakePosForRefutation;
  Position? _preRefutationPos;
  Move? _preRefutationLastMove;
  List<({String san, String fenAfter, Move move})> _refutationSteps = const [];
  int _refutationStepIdx = -1;
  int _moveToken = 0;

  @override
  void initState() {
    super.initState();
    _loadMode(
      PlayoutChallengeMode.freeCoach,
      customFen: widget.initialFen,
    );
  }

  void _loadMode(PlayoutChallengeMode mode, {String? customFen}) {
    _moveToken++;
    _mode = mode;
    final fen = (customFen != null && customFen.trim().isNotEmpty)
        ? customFen.trim()
        : mode.fen;
    try {
      _pos = Chess.fromSetup(Setup.parseFen(fen));
    } catch (_) {
      _pos = Chess.initial;
    }
    _playerSide = customFen != null ? _pos.turn : mode.playerSide;
    _lastMove = null;
    _thinking = false;
    _userMovesCount = 0;
    _statusText = null;
    _mistakePosForRefutation = null;
    _preRefutationPos = null;
    _preRefutationLastMove = null;
    _refutationSteps = const [];
    _refutationStepIdx = -1;
  }

  void _returnFromRefutation() {
    final savedPos = _preRefutationPos;
    if (savedPos == null) return;
    setState(() {
      _pos = savedPos;
      _lastMove = _preRefutationLastMove;
      _preRefutationPos = null;
      _preRefutationLastMove = null;
      _refutationSteps = const [];
      _refutationStepIdx = -1;
    });
  }

  Future<void> _onUserMove(Move move) async {
    if (_thinking || _pos.isGameOver || !_pos.isLegal(move)) return;
    final token = ++_moveToken;
    final startingPos = _pos;
    final norm = move is NormalMove ? startingPos.normalizeMove(move) : move;
    setState(() => _thinking = true);

    try {
      final beforeEval = await ref.read(chessEngineProvider).evaluate(
            startingPos.fen,
            depth: 4,
            moveTimeMs: 180,
          );
      if (!mounted || token != _moveToken) return;

      final nextPos = startingPos.playUnchecked(norm);
      final settings = ref.read(settingsProvider);
      ref.read(soundServiceProvider).play(
            nextPos.isCheck ? ChessSoundType.check : ChessSoundType.move,
            soundEnabled: settings.soundEnabled,
            hapticsEnabled: settings.hapticsEnabled,
          );

      final nextCount = _userMovesCount + 1;
      final afterEval = nextPos.isGameOver
          ? null
          : await ref.read(chessEngineProvider).evaluate(
                nextPos.fen,
                depth: 6,
                moveTimeMs: 240,
              );
      if (!mounted || token != _moveToken) return;

      final sign = _playerSide == Side.white ? 1 : -1;
      final evalPlayerCp =
          afterEval != null ? afterEval.effectiveCentipawns() * sign : 0;
      final survived25 =
          _mode == PlayoutChallengeMode.surviveDraw25 &&
          nextCount >= 25 &&
          (nextPos.isGameOver ||
              (afterEval != null &&
                  evalPlayerCp > -400 &&
                  afterEval.mateIn == null));
      setState(() {
        _pos = nextPos;
        _lastMove = norm;
        _userMovesCount = nextCount;
        _preRefutationPos = null;
        _preRefutationLastMove = null;
        _refutationSteps = const [];
        _refutationStepIdx = -1;
        _thinking = !nextPos.isGameOver && !survived25;
        if (survived25 && !nextPos.isGameOver) {
          _statusText = settings.isArabic
              ? 'أحسنت! صمدت 25 نقلة كاملة ونجحت في التحدي.'
              : 'Challenge complete! You survived all 25 moves cleanly.';
        }
      });

      if (survived25) {
        ref.read(soundServiceProvider).play(
              ChessSoundType.lessonDone,
              soundEnabled: settings.soundEnabled,
              hapticsEnabled: settings.hapticsEnabled,
            );
        return;
      }

      if (nextPos.isGameOver) {
        setState(() {
          _thinking = false;
          _statusText = settings.isArabic ? 'انتهى الدور!' : 'Game Over!';
        });
        return;
      }

      final cpDrop = afterEval != null
          ? (beforeEval.effectiveCentipawns() - afterEval.effectiveCentipawns()) *
              sign
          : 0;
      final winDrop = afterEval != null
          ? (_playerSide == Side.white
              ? beforeEval.whiteWinProbability() - afterEval.whiteWinProbability()
              : afterEval.whiteWinProbability() - beforeEval.whiteWinProbability())
          : 0.0;
      if (cpDrop >= 120 &&
          winDrop >= 0.10 &&
          !isSameMove(startingPos, beforeEval.bestMoveUci, norm.uci)) {
        _mistakePosForRefutation = nextPos;
        _statusText = settings.isArabic
            ? 'نقلة غير دقيقة — اضغط «اعرض السبب».'
            : 'Slip (~${(cpDrop / 100).toStringAsFixed(1)} lost) — tap Show Why!';
      } else {
        _mistakePosForRefutation = null;
        _statusText = null;
      }

      // Engine reply: instant local Stockfish move by default; optional remote server only if enabled
      String? replyUci;
      if (settings.useCloudServer) {
        final api = ref.read(chessMindApiClientProvider);
        if (api.isConfigured) {
          final apiRes = await api.getPlayoutMove(nextPos.fen, skillLevel: 16);
          if (apiRes.success &&
              apiRes.data != null &&
              apiRes.data!.moveUci.isNotEmpty) {
            replyUci = apiRes.data!.moveUci;
          }
        }
      }
      replyUci ??= afterEval?.bestMoveUci;

      if (!mounted || token != _moveToken) return;
      Move? replyMove;
      if (replyUci != null) {
        final parsed = Move.parse(replyUci);
        if (parsed != null && _pos.isLegal(parsed)) {
          replyMove = parsed is NormalMove ? _pos.normalizeMove(parsed) : parsed;
        }
      }
      // Fallback legal reply so null/timeout never softlocks the arena.
      if (replyMove == null && !_pos.isGameOver) {
        final legals = makeLegalMoves(_pos);
        for (final entry in legals.entries) {
          if (entry.value.isNotEmpty) {
            final toSq = entry.value.first;
            final isPromo = _pos.board.roleAt(entry.key) == Role.pawn &&
                (toSq.rank == Rank.first || toSq.rank == Rank.eighth);
            replyMove = NormalMove(
              from: entry.key,
              to: toSq,
              promotion: isPromo ? Role.queen : null,
            );
            break;
          }
        }
      }
      if (replyMove != null) {
        final afterReply = _pos.playUnchecked(replyMove);
        setState(() {
          _pos = afterReply;
          _lastMove = replyMove;
          _thinking = false;
        });
        return;
      }
    } finally {
      if (mounted && token == _moveToken && _thinking) {
        setState(() => _thinking = false);
      }
    }
  }

  Future<void> _showWhyRefutation() async {
    final token = ++_moveToken;
    final savedPos = _preRefutationPos ?? _pos;
    final savedLastMove =
        _preRefutationPos != null ? _preRefutationLastMove : _lastMove;
    final targetPos = _mistakePosForRefutation ?? savedPos;
    setState(() => _thinking = true);
    final steps = await PlayoutAdvisor.computeRefutationLine(
      ref.read(chessEngineProvider),
      targetPos,
      maxPlies: 4,
    );
    if (!mounted || token != _moveToken) return;
    setState(() {
      _thinking = false;
      _refutationSteps = steps;
      _refutationStepIdx = steps.isNotEmpty ? 0 : -1;
      if (steps.isNotEmpty) {
        _preRefutationPos = savedPos;
        _preRefutationLastMove = savedLastMove;
        _pos = Chess.fromSetup(Setup.parseFen(steps.first.fenAfter));
        _lastMove = steps.first.move;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;

    final canPlay = !_thinking && !_pos.isGameOver && _pos.turn == _playerSide;
    final gd = GameData(
      playerSide: canPlay
          ? (_playerSide == Side.white ? PlayerSide.white : PlayerSide.black)
          : PlayerSide.none,
      sideToMove: _pos.turn,
      validMoves: canPlay ? makeLegalMoves(_pos) : const {},
      fen: _pos.fen,
      kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
      lastMove: _lastMove,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'ميدان الاستكمال و«اعرض السبب»' : 'Coach Playout & Show Why',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isPhonePortrait = constraints.maxWidth < 600;
            // Portrait: full width, capped so the controls stay visible.
            final boardSize = isPhonePortrait
                ? math.min(constraints.maxWidth, constraints.maxHeight * 0.62)
                : math
                    .min(constraints.maxWidth - 24, constraints.maxHeight * 0.48)
                    .clamp(200.0, 440.0);
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                isPhonePortrait ? 0 : 16,
                8,
                isPhonePortrait ? 0 : 16,
                24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isPhonePortrait ? 16 : 0,
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final m in PlayoutChallengeMode.values)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(end: 8),
                                  child: ChoiceChip(
                                    label: Text(m.title(isAr)),
                                    selected: _mode == m,
                                    onSelected: (_) => setState(() => _loadMode(m)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_mode == PlayoutChallengeMode.surviveDraw25)
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            isPhonePortrait ? 16 : 0,
                            0,
                            isPhonePortrait ? 16 : 0,
                            8,
                          ),
                          child: Chip(
                            label: Text(
                              isAr
                                  ? 'صمود: $_userMovesCount / 25 نقلة'
                                  : 'Survive: $_userMovesCount / 25 moves',
                            ),
                          ),
                        ),
                      Center(
                        child: ChessBoardWrapper(
                          size: boardSize,
                          edgeToEdge: isPhonePortrait &&
                  boardSize >= constraints.maxWidth - 1,
                          gameData: gd,
                          orientation: _playerSide,
                          boardTheme: settings.boardTheme,
                          pieceSet: settings.pieceSet,
                          showCoordinates: settings.showCoordinates,
                          onMove: (m, {viaDragAndDrop}) => _onUserMove(m),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isPhonePortrait ? 16 : 0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                      if (_statusText != null)
                        Card(
                          color: AppColors.amber.withValues(alpha: 0.14),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(_statusText!),
                          ),
                        ),
                      if (_refutationSteps.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Card(
                          color: AppColors.sky.withValues(alpha: 0.12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAr
                                      ? 'تسلسل الردّ التكتيكي (لماذا؟):'
                                      : 'Show Why Refutation Line:',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: List.generate(
                                    _refutationSteps.length,
                                    (i) => ActionChip(
                                      label: Text('${i + 1}. ${_refutationSteps[i].san}'),
                                      backgroundColor: _refutationStepIdx == i
                                          ? AppColors.emerald
                                              .withValues(alpha: 0.25)
                                          : null,
                                      onPressed: () {
                                        setState(() {
                                          _refutationStepIdx = i;
                                          _pos = Chess.fromSetup(
                                            Setup.parseFen(
                                              _refutationSteps[i].fenAfter,
                                            ),
                                          );
                                          _lastMove = _refutationSteps[i].move;
                                        });
                                      },
                                    ),
                                  ),
                                ),
                                if (_preRefutationPos != null) ...[
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: TextButton.icon(
                                      onPressed: _returnFromRefutation,
                                      icon: const Icon(
                                        Icons.undo_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        isAr
                                            ? 'العودة للوضعية الأصلية'
                                            : 'Return to Game Position',
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _showWhyRefutation,
                              icon: const Icon(Icons.psychology_alt_rounded),
                              label: Text(
                                isAr ? 'اعرض السبب' : 'Show Why',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => setState(() => _loadMode(_mode)),
                              icon: const Icon(Icons.refresh_rounded),
                              label: Text(isAr ? 'إعادة' : 'Reset'),
                            ),
                          ),
                        ],
                      ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Free FEN Position Lab (`مختبر الوضعيات`) with Eval Bar, Multi-PV,
/// Syzygy 7-piece Tablebase probe, Playout launch, and BYOK AI Coach.
class PositionAnalyzerScreen extends ConsumerStatefulWidget {
  const PositionAnalyzerScreen({super.key, this.initialFen});

  final String? initialFen;

  @override
  ConsumerState<PositionAnalyzerScreen> createState() =>
      _PositionAnalyzerScreenState();
}

class _PositionAnalyzerScreenState
    extends ConsumerState<PositionAnalyzerScreen> {
  Position _pos = Chess.initial;
  Side _orientation = Side.white;
  Move? _lastMove;
  final TextEditingController _fenCtrl = TextEditingController();
  EngineEvaluation? _eval;
  List<EnginePvLine> _lines = const [];
  ApiSyzygyProbeResponse? _syzygy;
  bool _analyzing = false;
  int _evalToken = 0;

  @override
  void initState() {
    super.initState();
    if (!_applyFenState(widget.initialFen ?? Chess.initial.fen)) {
      _applyFenState(Chess.initial.fen);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runAnalysis();
    });
  }

  @override
  void dispose() {
    _evalToken++;
    _fenCtrl.dispose();
    super.dispose();
  }

  bool _applyFenState(String raw) {
    try {
      final pos = Chess.fromSetup(Setup.parseFen(raw.trim()));
      _pos = pos;
      _fenCtrl.text = pos.fen;
      _lastMove = null;
      _syzygy = null;
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _loadFen(String raw) {
    if (!_applyFenState(raw)) return false;
    setState(() {});
    _runAnalysis();
    return true;
  }

  Future<void> _runAnalysis() async {
    final token = ++_evalToken;
    final fen = _pos.fen;
    setState(() => _analyzing = true);
    try {
      final engine = ref.read(chessEngineProvider);
      final lines = await engine.evaluateMultiPv(fen, multiPv: 3, depth: 8);
      if (!mounted || token != _evalToken) return;
      ApiSyzygyProbeResponse? syz;
      if (SyzygyTablebaseService.pieceCount(fen) <= 7) {
        syz = await ref.read(syzygyTablebaseProvider).probe(fen);
      }
      if (!mounted || token != _evalToken) return;
      setState(() {
        _lines = lines;
        _eval = lines.isNotEmpty
            ? EngineEvaluation(
                centipawns: lines.first.centipawns,
                mateIn: lines.first.mateIn,
                bestMoveUci:
                    lines.first.pv.isNotEmpty ? lines.first.pv.first : null,
                pv: lines.first.pv,
                depth: lines.first.depth,
              )
            : null;
        _syzygy = syz;
      });
    } finally {
      if (mounted && token == _evalToken) {
        setState(() => _analyzing = false);
      }
    }
  }

  void _onMove(Move move) {
    if (!_pos.isLegal(move)) return;
    final norm = move is NormalMove ? _pos.normalizeMove(move) : move;
    setState(() {
      _pos = _pos.playUnchecked(norm);
      _lastMove = norm;
      _fenCtrl.text = _pos.fen;
    });
    _runAnalysis();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;

    final gd = GameData(
      playerSide: PlayerSide.both,
      sideToMove: _pos.turn,
      validMoves: makeLegalMoves(_pos),
      fen: _pos.fen,
      kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
      lastMove: _lastMove,
    );

    final shapes = <Shape>{};
    if (_eval?.bestMoveUci != null) {
      final bm = Move.parse(_eval!.bestMoveUci!);
      if (bm is NormalMove) {
        shapes.add(Arrow(color: AppColors.emerald, orig: bm.from, dest: bm.to));
      }
    }

    Widget buildBoardPane(
      double size, {
      bool edgeToEdge = false,
      double evalWidth = 22,
      double evalGap = 8,
    }) =>
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChessEvalBar(
                centipawns: _eval?.centipawns,
                mateIn: _eval?.mateIn,
                orientationWhiteBottom: _orientation == Side.white,
                width: evalWidth,
                height: size,
              ),
              if (evalGap > 0) SizedBox(width: evalGap),
              ChessBoardWrapper(
                size: size,
                edgeToEdge: edgeToEdge,
                gameData: gd,
                orientation: _orientation,
                boardTheme: settings.boardTheme,
                pieceSet: settings.pieceSet,
                showCoordinates: settings.showCoordinates,
                shapes: shapes,
                onMove: (m, {viaDragAndDrop}) => _onMove(m),
              ),
            ],
          ),
        );

    Widget buildTelemetryPanel() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _fenCtrl,
                    decoration: const InputDecoration(
                      labelText: 'FEN',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    if (!_loadFen(_fenCtrl.text)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isAr ? 'صيغة FEN غير صالحة' : 'Invalid FEN',
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(isAr ? 'تحميل' : 'Load'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_analyzing) const LinearProgressIndicator(),
            if (_lines.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'أفضل النقلات المقترحة' : 'Top Lines (Multi-PV)',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      for (final l in _lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              '${l.rank}. [${l.scoreLabel()}] ${l.pv.take(5).join(' ')}',
                              textAlign: isAr ? TextAlign.right : TextAlign.left,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_syzygy != null) ...[
              const SizedBox(height: 8),
              Card(
                color: AppColors.emerald.withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    isAr
                        ? 'طاولة نهايات 7 قطع (Syzygy): ${_syzygy!.category} • DTZ ${_syzygy!.dtz ?? '-'} • الأفضل ${_syzygy!.bestMoveUci ?? '-'}'
                        : 'Syzygy 7-piece: ${_syzygy!.category.toUpperCase()} • DTZ ${_syzygy!.dtz ?? '-'} • Best ${_syzygy!.bestMoveUci ?? '-'}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _loadFen(Chess.initial.fen),
                  child: Text(isAr ? 'البداية' : 'Start'),
                ),
                OutlinedButton(
                  onPressed: () => _loadFen('8/8/8/8/8/4k3/4P3/4K3 w - - 0 1'),
                  child: Text(isAr ? 'Syzygy 3 قطع' : 'Syzygy 3-pc'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlayoutScreen(initialFen: _pos.fen),
                      ),
                    );
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(isAr ? 'استكمل الدور هنا' : 'Playout Here'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    AiCoachSheet.show(
                      context,
                      positionContext: AiCoachPositionContext(
                        fen: _pos.fen,
                        bestMoveSan: CoachBoardFactsBuilder.uciToSan(
                          _pos.fen,
                          _eval?.bestMoveUci,
                        ),
                        evaluationText: _lines.isNotEmpty
                            ? _lines.first.scoreLabel()
                            : null,
                        pvMoves: _eval != null
                            ? CoachBoardFactsBuilder.pvToSanList(
                                _pos.fen,
                                _eval!.pv,
                              )
                            : const [],
                        isArabic: isAr,
                      ),
                    );
                  },
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: Text(isAr ? 'اسأل AI' : 'Ask AI'),
                ),
              ],
            ),
          ],
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'تحليل الموقف' : 'Position Lab (FEN Analyzer)',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: () =>
                setState(() => _orientation = _orientation.opposite),
            icon: const Icon(Icons.swap_vert_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            if (ResponsiveLayout.isSplitBoard(c)) {
              final boardSize = math
                  .min(c.maxHeight - 28, c.maxWidth * 0.48)
                  .clamp(220.0, 560.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: boardSize + 44,
                    child: Center(child: buildBoardPane(boardSize)),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: buildTelemetryPanel(),
                    ),
                  ),
                ],
              );
            }
            final isPhonePortrait = c.maxWidth < 600;
            if (isPhonePortrait) {
              const evalWidth = 12.0;
              final boardSize = (c.maxWidth - evalWidth).clamp(180.0, 600.0);
              return SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  children: [
                    buildBoardPane(
                      boardSize,
                      edgeToEdge: true,
                      evalWidth: evalWidth,
                      evalGap: 0,
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: buildTelemetryPanel(),
                    ),
                  ],
                ),
              );
            }
            final boardSize = math
                .min(c.maxWidth - 76, c.maxHeight * 0.44)
                .clamp(180.0, 400.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Center(child: buildBoardPane(boardSize)),
                  const SizedBox(height: 12),
                  buildTelemetryPanel(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
