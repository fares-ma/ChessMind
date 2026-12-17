import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/coach/coach_phrases.dart';
import '../../core/coach/graded_hints.dart';
import '../../core/coach/move_facts.dart';
import '../../core/coach/refutation.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/services/syzygy_tablebase_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/endgames_data.dart';
import '../courses/lesson_playout_logic.dart';
import '../train/playout_and_position_lab_screen.dart';
import 'endgame_mastery.dart';
import 'pro_endgame_picker_sheet.dart';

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
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      key: const ValueKey('endgames_browse_picker_btn'),
                      onPressed: () => showProEndgamePickerSheet(
                        context,
                        allDrills: drillsList,
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(
                        isAr
                            ? 'بحث واختيار من ${drillsList.length} نهاية'
                            : 'Browse & Choose (${drillsList.length})',
                      ),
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
                            '${s.endgameCategoryLabel(cat)}  '
                            '(${drills.where((d) => stats.completedEndgameIds.contains(d.id)).length}/${drills.length})',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final drill
                                in drills.where((d) => !d.isLotusPlayout))
                              SizedBox(
                                width: cardWidth,
                                child: _EndgameDrillCard(
                                  drill: drill,
                                  done: stats.completedEndgameIds
                                      .contains(drill.id),
                                  isAr: isAr,
                                  s: s,
                                  onTap: () => _openDrill(
                                    context,
                                    drill,
                                    drillsList,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        ..._buildLotusGroups(
                          context,
                          drills: drills,
                          allDrills: drillsList,
                          completed: stats.completedEndgameIds,
                          isAr: isAr,
                          s: s,
                          cardWidth: cardWidth,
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
          IconButton(
            tooltip: isAr ? 'اختر نهاية' : 'Choose Endgame',
            onPressed: () => showProEndgamePickerSheet(
              context,
              allDrills: drillsList,
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 18),
            child: Center(
              child: Text(
                '${stats.completedEndgameIds.length}/${drillsList.length}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ),
          ),
        ],
      ),
      body: body,
    );
  }
  static void _openDrill(
    BuildContext context,
    EndgameDrill drill,
    List<EndgameDrill> all,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EndgamePlayScreen(drill: drill, allDrills: all),
      ),
    );
  }

  /// Lotus endgame-course playouts of one category, grouped by their lesson
  /// (each group collapsible, with its own progress).
  List<Widget> _buildLotusGroups(
    BuildContext context, {
    required List<EndgameDrill> drills,
    required List<EndgameDrill> allDrills,
    required Set<String> completed,
    required bool isAr,
    required AppStrings s,
    required double cardWidth,
  }) {
    final groups = <String, List<EndgameDrill>>{};
    for (final d in drills.where((d) => d.isLotusPlayout)) {
      groups.putIfAbsent(d.groupId ?? d.id, () => <EndgameDrill>[]).add(d);
    }
    if (groups.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(
          isAr
              ? 'تمارين دورة النهايات (${groups.length} ${groups.length >= 3 && groups.length <= 10 ? 'دروس' : 'درسًا'})'
              : 'Endgame course playouts (${groups.length} lessons)',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).hintColor,
              ),
        ),
      ),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final entry in groups.entries)
            SizedBox(
              width: cardWidth,
              child: Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  key: PageStorageKey<String>('eg_group_${entry.key}'),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Text(
                    '${entry.value.where((d) => completed.contains(d.id)).length}/${entry.value.length}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                  title: Text(
                    entry.value.first.group(isAr),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    entry.value.first.section(isAr),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  children: [
                    for (final drill in entry.value)
                      _EndgameDrillCard(
                        drill: drill,
                        done: completed.contains(drill.id),
                        isAr: isAr,
                        s: s,
                        flat: true,
                        onTap: () => _openDrill(context, drill, allDrills),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ];
  }
}

/// One endgame drill row (goal badge, difficulty stars, done state).
class _EndgameDrillCard extends StatelessWidget {
  const _EndgameDrillCard({
    required this.drill,
    required this.done,
    required this.isAr,
    required this.s,
    required this.onTap,
    this.flat = false,
  });

  final EndgameDrill drill;
  final bool done;
  final bool isAr;
  final AppStrings s;
  final VoidCallback onTap;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkTextMuted
        : AppColors.lightTextMuted;
    final tile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Icon(
        done ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: done ? theme.colorScheme.primary : muted,
      ),
      title: Text(
        drill.title(isAr),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      // One quiet line: goal · difficulty (no coloured badges).
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          '${endgameGoalBadge(drill, isAr, s)}  ·  ${'★' * drill.difficulty}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: muted),
        ),
      ),
      trailing: const LotusChevron(),
      onTap: onTap,
    );
    if (flat) return tile;
    return Card(margin: EdgeInsets.zero, child: tile);
  }
}

/// Short goal badge: classic win/draw, or the Lotus playout goal.
String endgameGoalBadge(EndgameDrill drill, bool isAr, AppStrings s) {
  switch (drill.goalKind) {
    case 'mate':
      return isAr ? 'كش مات' : 'Checkmate';
    case 'promote':
      return isAr ? 'رقِّ البيدق' : 'Promote';
    case 'advantage':
      return isAr ? 'حافظ على التفوق' : 'Keep the edge';
    case 'hold':
      return isAr ? 'صمود / تعادل' : 'Hold / draw';
    default:
      return drill.goal == EndgameGoal.win ? s.goalWin : s.goalDraw;
  }
}

class EndgamePlayScreen extends ConsumerStatefulWidget {
  const EndgamePlayScreen({
    super.key,
    required this.drill,
    this.allDrills = kEndgameDrills,
    this.sessionQueue,
  });

  final EndgameDrill drill;
  final List<EndgameDrill> allDrills;
  final List<EndgameDrill>? sessionQueue;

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

  /// Graded hint stage for the current move: 0 none, 1 idea, 2 piece, 3 move.
  int _hintStage = 0;

  /// Engine mate distance (learner's side) behind [_hintMove], if any.
  int? _hintMate;

  /// Highest hint stage used in this attempt (stage 3 = not mastered).
  int _attemptMaxHint = 0;

  /// The learner's mistaken move (for the "show why" sentence).
  Move? _mistakeMove;

  /// Fact-based sentence for the refutation shown by "Show why".
  CoachLine? _showWhyLine;
  bool _thinking = false;
  bool _showTip = true;
  String? _resultBanner;
  bool _succeeded = false;
  bool _needsCleanReplay = false;
  int _attemptMistakes = 0;
  EndgameSessionQueue? _queue;
  int _sessionToken = 0;
  ApiSyzygyProbeResponse? _syzygyStatus;
  String _syzygyFenKey = '';
  String? _cachedEvalFen;
  EngineEvaluation? _cachedEval;

  /// Goal of a Lotus endgame-course playout (null for the classic drills).
  PlayoutGoal? _playout;

  /// Repetition keys (placement, turn, castling, ep) of every position reached
  /// in this attempt — dartchess' isGameOver does not track history.
  final List<String> _positionKeys = [];

  static String _repKey(Position pos) => pos.fen.split(' ').take(4).join(' ');

  bool _isRuleDraw(Position pos) {
    if (pos.isGameOver) return false;
    if (pos.halfmoves >= 100) return true;
    final key = _repKey(pos);
    return _positionKeys.where((k) => k == key).length >= 3;
  }

  @override
  void initState() {
    super.initState();
    final q = widget.sessionQueue;
    if (q != null && q.isNotEmpty) {
      _queue = EndgameSessionQueue(q);
    }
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
    _positionKeys
      ..clear()
      ..add(_repKey(_position));
    _posBeforeMistake = null;
    _recommendedBeforeMistake = null;
    _showWhyMovesUci = const [];
    _showWhyCursor = 0;
    _inShowWhy = false;
    _mistakeWarning = false;
    _playerMovesCount = 0;
    _lastMove = null;
    _hintMove = null;
    _hintStage = 0;
    _hintMate = null;
    _attemptMaxHint = 0;
    _attemptMistakes = 0;
    _needsCleanReplay = false;
    _mistakeMove = null;
    _showWhyLine = null;
    _thinking = false;
    _resultBanner = null;
    _succeeded = false;
    _syzygyStatus = null;
    _syzygyFenKey = '';
    _cachedEvalFen = null;
    _cachedEval = null;
    _playout = drill.isLotusPlayout &&
            _position.turn == drill.playerSide &&
            !_position.isGameOver
        ? PlayoutGoal.forPosition(_position)
        : null;
    if (!fromInit && mounted) {
      setState(() {});
    }
    if (_position.turn != _drill.playerSide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && token == _sessionToken) _playEngineReply();
      });
    } else {
      if (_position.board.pieces.length <= 7) {
        Future.microtask(() {
          if (mounted && token == _sessionToken) {
            _refreshSyzygyIfEligible(_position);
          }
        });
      }
      Future.microtask(() {
        if (mounted && token == _sessionToken) {
          _warmPreMoveEval(_position, token);
        }
      });
    }
  }

  Future<void> _warmPreMoveEval(Position pos, int token) async {
    final fen = pos.fen;
    if (_cachedEvalFen == fen && _cachedEval != null) return;
    final engine = ref.read(chessEngineProvider);
    if (!engine.isNativeStockfish) return;
    try {
      final ev = await engine.evaluateWithPriority(
        fen,
        depth: 13,
        moveTimeMs: 260,
        priority: EnginePriority.background,
      );
      if (!mounted || token != _sessionToken) return;
      if (_position.fen == fen) {
        _cachedEvalFen = fen;
        _cachedEval = ev;
      }
    } catch (_) {}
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
        raw = 1;
      case 'draw':
      case 'cursed-win':
      case 'blessed-loss':
        raw = 0;
      case 'loss':
      case 'maybe-loss':
        raw = -1;
      default:
        return null;
    }
    return sideToMove == playerSide ? raw : -raw;
  }

  /// Plain-language tablebase verdict for the player (no "Syzygy"/"DTZ"
  /// jargon on screen).
  String? _formatSyzygyLabel(bool isAr) {
    final st = _syzygyStatus;
    if (st == null || _position.board.pieces.length > 7) return null;
    final score = _syzygyWdlForPlayer(
      st.category,
      _drill.playerSide,
      _position.turn,
    );
    if (score == null) return null;
    return endgameVerdictLine(score).of(ref.read(settingsProvider));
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
      final before = _posBeforeMistake;
      final mistake = _mistakeMove;
      final fb = before != null && mistake != null
          ? analyzeWrongMove(
              before,
              mistake,
              engineReplyUci: pv.isNotEmpty ? pv.first : null,
            )
          : null;
      setState(() {
        _showWhyMovesUci = pv;
        _showWhyCursor = pv.isNotEmpty ? 1 : 0;
        _inShowWhy = pv.isNotEmpty;
        // Only a reply that is the first move shown gets a sentence.
        _showWhyLine = fb != null &&
                fb.verdict == WrongMoveVerdict.refuted &&
                pv.isNotEmpty &&
                fb.refutation!.reply.move.uci ==
                    legalNormalMove(_position, Move.parse(pv.first))?.uci
            ? fb.line
            : null;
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
      // Drop the mistaken move's position from the repetition history.
      if (_positionKeys.length > 1) _positionKeys.removeLast();
      _position = _posBeforeMistake!;
      // The recommended move is kept for the graded hint (not shown yet).
      _hintMove = _recommendedBeforeMistake;
      _hintStage = 0;
      _hintMate = null;
      _mistakeMove = null;
      _showWhyLine = null;
      _posBeforeMistake = null;
      _recommendedBeforeMistake = null;
      _inShowWhy = false;
      _showWhyMovesUci = const [];
      _showWhyCursor = 0;
      _mistakeWarning = false;
      _playerMovesCount = math.max(0, _playerMovesCount - 1);
      _lastMove = null;
      // The tablebase verdict shown was for the mistaken position.
      _syzygyStatus = null;
      _syzygyFenKey = '';
    });
    _refreshSyzygyIfEligible(_position);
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
      _positionKeys.add(_repKey(nextPos));
      _lastMove = norm;
      _hintMove = null;
      _hintStage = 0;
      _hintMate = null;
      _mistakeWarning = false;
      _playerMovesCount = nextMoves;
    });

    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
      nextPos.isCheck ? ChessSoundType.check : ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );

    if (_checkCompletion(
      nextPos,
      afterLearnerMove: true,
      learnerMoves: nextMoves,
      learnerPromoted: norm is NormalMove && norm.promotion != null,
    )) {
      return;
    }

    // Lotus Endgame Pro: Draw survival goal ("This is a draw. Try to survive 25 moves!")
    if (_playout == null &&
        _drill.goal == EndgameGoal.draw &&
        nextMoves >= _drawSurviveTargetMoves) {
      _succeeded = true;
      _resultBanner = CoachPhrases.drawSurvived(_drawSurviveTargetMoves)
          .of(settings);
      _markMasteredIfEarned(success: true);
      if (_succeeded) {
        ref.read(soundServiceProvider).play(
          ChessSoundType.correct,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
      }
      setState(() {});
      return;
    }

    // Check theoretical Syzygy tablebase WDL drop first for <= 7 pieces
    final token = _sessionToken;
    setState(() => _thinking = true);
    String? precomputedReplyUci;
    try {
      var syzygyValidatedClean = false;
      if (prevPos.board.pieces.length <= 7 &&
          nextPos.board.pieces.length <= 7) {
        final syz = ref.read(syzygyTablebaseProvider);
        final cachedBefore =
            _syzygyFenKey == prevPos.fen ? _syzygyStatus : null;
        final Future<ApiSyzygyProbeResponse?> beforeFuture = cachedBefore != null
            ? Future.value(cachedBefore)
            : syz
                .probe(prevPos.fen)
                .timeout(
                  const Duration(milliseconds: 1200),
                  onTimeout: () => null,
                );
        final Future<ApiSyzygyProbeResponse?> afterFuture = syz
            .probe(nextPos.fen)
            .timeout(
              const Duration(milliseconds: 1200),
              onTimeout: () => null,
            );
        final results = await Future.wait([beforeFuture, afterFuture]);
        final syzBefore = results[0];
        final syzAfter = results[1];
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
          if (bRank != null && aRank != null) {
            if (aRank < bRank) {
              setState(() {
                _thinking = false;
                _attemptMistakes++;
                _posBeforeMistake = prevPos;
                _mistakeMove = norm;
                _recommendedBeforeMistake = syzBefore.bestMoveUci != null
                    ? Move.parse(syzBefore.bestMoveUci!)
                    : null;
                _mistakeWarning = true;
              });
              return;
            }
            syzygyValidatedClean = true;
            precomputedReplyUci = syzAfter.bestMoveUci;
          }
        }
      }
      final engine = ref.read(chessEngineProvider);
      if (!syzygyValidatedClean && engine.isNativeStockfish) {
        final evBefore = (_cachedEvalFen == prevPos.fen && _cachedEval != null)
            ? _cachedEval!
            : await engine.evaluateWithPriority(
                prevPos.fen,
                depth: 13,
                moveTimeMs: 300,
                priority: EnginePriority.high,
              );
        final evAfter = await engine.evaluateWithPriority(
          nextPos.fen,
          depth: 13,
          moveTimeMs: 320,
          priority: EnginePriority.high,
        );
        if (!mounted || token != _sessionToken) return;
        precomputedReplyUci ??= evAfter.bestMoveUci;
        final bCp = evBefore.effectiveCentipawns();
        final aCp = evAfter.effectiveCentipawns();
        final loss = _drill.playerSide == Side.white ? (bCp - aCp) : (aCp - bCp);
        final winDrop = _drill.playerSide == Side.white
            ? (evBefore.whiteWinProbability() - evAfter.whiteWinProbability())
            : (evAfter.whiteWinProbability() - evBefore.whiteWinProbability());
        if (loss >= 200 &&
            winDrop >= 0.16 &&
            !isSameMove(prevPos, evBefore.bestMoveUci, norm.uci)) {
          setState(() {
            _thinking = false;
            _attemptMistakes++;
            _posBeforeMistake = prevPos;
            _mistakeMove = norm;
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
    await _playEngineReply(precomputedBestUci: precomputedReplyUci);
  }

  Future<void> _playEngineReply({String? precomputedBestUci}) async {
    final token = _sessionToken;
    setState(() => _thinking = true);
    try {
      final engine = ref.read(chessEngineProvider);
      final bot = kBotLevels[5]; // Strong master-level opponent for endgames
      Move? chosen;
      if (precomputedBestUci != null) {
        final parsed = Move.parse(precomputedBestUci);
        if (parsed != null && _position.isLegal(parsed)) {
          chosen = parsed is NormalMove
              ? _position.normalizeMove(parsed)
              : parsed;
        }
      }
      if (chosen == null) {
        try {
          final uci = await engine.chooseBotMove(_position.fen, bot);
          if (!mounted || token != _sessionToken) return;
          if (uci != null) {
            final parsed = Move.parse(uci);
            if (parsed != null && _position.isLegal(parsed)) {
              chosen = parsed is NormalMove
                  ? _position.normalizeMove(parsed)
                  : parsed;
            }
          }
        } catch (_) {}
      }
      // Guaranteed legal fallback so engine error/null never softlocks the board.
      chosen ??= fallbackReply(_position);
      if (chosen != null && _position.isLegal(chosen)) {
        final norm =
            chosen is NormalMove ? _position.normalizeMove(chosen) : chosen;
        final nextPos = _position.playUnchecked(norm);
        setState(() {
          _position = nextPos;
          _positionKeys.add(_repKey(nextPos));
          _lastMove = norm;
        });
        final ended = _checkCompletion(nextPos);
        if (!ended) {
          _refreshSyzygyIfEligible(nextPos);
          Future.microtask(() {
            if (mounted && token == _sessionToken) {
              _warmPreMoveEval(nextPos, token);
            }
          });
        }
      }
    } finally {
      if (mounted && token == _sessionToken) {
        setState(() => _thinking = false);
      }
    }
  }

  bool _checkCompletion(
    Position pos, {
    bool afterLearnerMove = false,
    int? learnerMoves,
    bool learnerPromoted = false,
  }) {
    final playout = _playout;
    if (playout != null) {
      final verdict = playout.judge(
        pos,
        afterLearnerMove: afterLearnerMove,
        learnerMoves: learnerMoves ?? _playerMovesCount,
        ruleDraw: _isRuleDraw(pos),
        learnerPromoted: learnerPromoted,
      );
      if (!verdict.isOver) return false;
      final success = verdict.status == PlayoutStatus.success;
      _succeeded = success;
      _resultBanner = playoutVerdictLine(verdict.reason)
          .of(ref.read(settingsProvider));
      if (success) {
        _markMasteredIfEarned(success: true);
        if (_succeeded) {
          final settings = ref.read(settingsProvider);
          ref.read(soundServiceProvider).play(
            ChessSoundType.correct,
            soundEnabled: settings.soundEnabled,
            hapticsEnabled: settings.hapticsEnabled,
          );
        }
      } else {
        _markMasteredIfEarned(success: false);
      }
      setState(() {});
      return true;
    }
    final ruleDraw = _isRuleDraw(pos);
    if (!pos.isGameOver && !ruleDraw) return false;
    final settings = ref.read(settingsProvider);
    // A repetition / 50-move draw has no winner.
    final Side? winner = ruleDraw ? null : pos.outcome?.winner;
    bool success = false;
    const failed = CoachLine(
      fusha: 'لم يكتمل الهدف — أعد المحاولة',
      egy: 'الهدف مكملش — جرّب تاني',
      en: 'Goal missed — try again',
    );
    if (_drill.goal == EndgameGoal.win) {
      success = winner == _drill.playerSide;
      _resultBanner = (success
              ? const CoachLine(
                  fusha: 'ممتاز! حققت الفوز وأتقنت النهاية!',
                  egy: 'جامد! كسبت وقفلت النهاية صح!',
                  en: 'Excellent! Endgame Won!',
                )
              : failed)
          .of(settings);
    } else {
      success = winner == null || winner == _drill.playerSide;
      _resultBanner = (success
              ? const CoachLine(
                  fusha: 'رائع! انتزعت التعادل بنجاح!',
                  egy: 'برافو! خطفت التعادل!',
                  en: 'Great defense! Draw held!',
                )
              : failed)
          .of(settings);
    }
    _succeeded = success;
    _markMasteredIfEarned(success: success);
    if (_succeeded) {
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

  static String _mistakesLabelAr(int count) {
    if (count == 1) return 'خطأ واحد';
    if (count == 2) return 'خطأين';
    if (count >= 3 && count <= 10) return '$count أخطاء';
    return '$count خطأ';
  }

  /// Records clean vs non-clean attempt in [UserStatsNotifier] and session
  /// re-queue loop; requires zero mistakes and zero shown moves for mastery.
  void _markMasteredIfEarned({required bool success}) {
    final hintClean = HintScoring.endgameCountsAsMastered(_attemptMaxHint);
    final isClean = success && _attemptMistakes == 0 && hintClean;
    ref.read(userStatsProvider.notifier).recordEndgameAttempt(
          _drill.id,
          clean: isClean,
          mistakeCount: _attemptMistakes,
        );
    final settings = ref.read(settingsProvider);
    if (isClean) {
      _needsCleanReplay = false;
      _queue?.recordDrillOutcome(_drill, clean: true);
      return;
    }
    if (!success) {
      _succeeded = false;
      _needsCleanReplay = false;
      _queue?.recordDrillOutcome(_drill, clean: false);
      return;
    }
    // Finished the position, yet had mistakes or asked the engine for the move.
    _succeeded = false;
    _needsCleanReplay = true;
    _queue?.recordDrillOutcome(_drill, clean: false);
    if (_attemptMistakes > 0) {
      final enCount =
          _attemptMistakes == 1 ? '1 mistake' : '$_attemptMistakes mistakes';
      _resultBanner = CoachLine(
        fusha:
            'أكملت الموقف مع ${_mistakesLabelAr(_attemptMistakes)} — أعد اللعب نظيفاً من البداية لتثبيت الإتقان.',
        egy:
            'خلصت الموقف بس كان فيه ${_mistakesLabelAr(_attemptMistakes)} — عيده نظيف من الأول عشان يتثبّت.',
        en:
            'Solved with $enCount — replay cleanly from the start to lock mastery.',
      ).of(settings);
    } else {
      _resultBanner = CoachPhrases.endgameSolvedWithMoveShown.of(settings);
    }
  }

  void _advanceToNextDrill() {
    if (_queue != null) {
      final nextQueued = _queue!.advance();
      if (nextQueued != null) {
        _loadDrill(nextQueued);
        return;
      }
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
        return;
      }
    }
    final pool = widget.allDrills.isNotEmpty ? widget.allDrills : kEndgameDrills;
    final curIdx = pool.indexWhere((d) => d.id == _drill.id);
    final next = pool[(curIdx + 1) % pool.length];
    _loadDrill(next);
  }

  /// Graded hint: 1 = idea, 2 = piece, 3 = move (engine / tablebase move).
  Future<void> _requestHint() async {
    if (_thinking ||
        _resultBanner != null ||
        _inShowWhy ||
        _mistakeWarning ||
        _hintStage >= kMaxHintStage ||
        _position.turn != _drill.playerSide) {
      return;
    }
    final settings = ref.read(settingsProvider);
    if (_hintMove == null) {
      final token = _sessionToken;
      final fen = _position.fen;
      setState(() => _thinking = true);
      try {
        final engine = ref.read(chessEngineProvider);
        final eval = await engine
            .evaluate(fen, depth: 10, moveTimeMs: 400)
            .timeout(const Duration(seconds: 12));
        if (!mounted || token != _sessionToken || _position.fen != fen) return;
        final m = eval.bestMoveUci == null ? null : Move.parse(eval.bestMoveUci!);
        if (m is NormalMove && _position.isLegal(_position.normalizeMove(m))) {
          final mi = eval.mateIn;
          int? mate;
          if (mi != null && mi != 0) {
            final forMover = _position.turn == Side.white ? mi : -mi;
            if (forMover > 0) mate = forMover;
          }
          _hintMove = m;
          _hintMate = mate;
        }
      } catch (_) {
        // No engine: no hint below.
      } finally {
        if (mounted && token == _sessionToken) {
          setState(() => _thinking = false);
        }
      }
      if (!mounted || token != _sessionToken) return;
      if (_hintMove == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(CoachPhrases.noHint.of(settings))),
        );
        return;
      }
    }
    ref.read(soundServiceProvider).play(
          ChessSoundType.hint,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    setState(() {
      _hintStage++;
      if (_hintStage > _attemptMaxHint) _attemptMaxHint = _hintStage;
    });
  }

  /// Text of the current hint stage (null when none is shown).
  String? _hintText(AppSettings settings) {
    final m = _hintMove;
    if (_hintStage <= 0 || m == null || _resultBanner != null) return null;
    final idea = exerciseHintIdea(
      pos: _position,
      expected: m,
      engineMateIn: _hintMate,
      fallback: CoachPhrases.ideaPlan(
        _drill.tipText(true),
        _drill.tipText(false),
      ),
    );
    final expected = m is NormalMove ? _position.normalizeMove(m) : null;
    final line = hintStageLine(
      stage: _hintStage,
      idea: idea,
      pos: _position,
      expected: expected is NormalMove ? expected : null,
    );
    return line.of(settings);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;

    final shapes = <Shape>{};
    final hm = _hintMove;
    if (hm is NormalMove && _hintStage >= 2 && !_inShowWhy && !_mistakeWarning) {
      shapes.add(
        _hintStage >= 3
            ? Arrow(color: AppColors.emerald, orig: hm.from, dest: hm.to)
            : Circle(color: AppColors.amber, orig: hm.from),
      );
    }
    if (_inShowWhy && _showWhyCursor > 0) {
      // Arrow on the last refutation move played on the board.
      final m = Move.parse(_showWhyMovesUci[_showWhyCursor - 1]);
      if (m is NormalMove) {
        shapes.add(Arrow(color: AppColors.coral, orig: m.from, dest: m.to));
      }
    }
    final hintText = _hintText(settings);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _drill.title(isAr),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        actions: [
          // Secondary actions live in one quiet "⋯" menu.
          PopupMenuButton<String>(
            key: const ValueKey('endgame_more_menu'),
            tooltip: isAr ? 'المزيد' : 'More',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (v) {
              if (v == 'tip') {
                setState(() => _showTip = !_showTip);
              } else if (v == 'playout') {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PlayoutScreen(initialFen: _position.fen),
                  ),
                );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'tip',
                child: Text(
                  _showTip
                      ? (isAr ? 'إخفاء النصيحة' : 'Hide tip')
                      : s.coachingTip,
                ),
              ),
              PopupMenuItem(
                value: 'playout',
                child: Text(
                  isAr ? 'العب الموقف حتى النهاية' : 'Play the position out',
                ),
              ),
            ],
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
                          if (hintText != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              hintText,
                              style: const TextStyle(fontSize: 13.5, height: 1.4),
                            ),
                          ],
                          const SizedBox(height: 14),
                          _buildActions(s, settings),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            final hintOrTip = hintText ??
                (_showTip ? '${s.coachingTip}: ${_drill.tipText(isAr)}' : null);
            final barText = _resultBanner != null
                ? null
                : (_inShowWhy
                    ? (_showWhyLine ?? CoachPhrases.showWhyTitle).of(settings)
                    : (_mistakeWarning
                        ? kEndgameMistakeLine.of(settings)
                        : (hintOrTip ?? _goalLine(isAr))));

            // Lotus lesson layout: board right under the app bar, one cue
            // bar beneath it, actions pinned at the bottom (no duplicated
            // title, no empty band above the board).
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: LayoutBuilder(
                  builder: (context, bc) {
                    const reserved = 176.0;
                    final rawSize =
                        math.min(bc.maxWidth, bc.maxHeight - reserved);
                    final boardSize = rawSize <= 140
                        ? math.max(100.0, rawSize)
                        : rawSize.clamp(140.0, 560.0).toDouble();
                    return Column(
                      children: [
                        _buildBoard(
                          settings: settings,
                          shapes: shapes,
                          boardSize: boardSize,
                          edgeToEdge: true,
                        ),
                        if (_resultBanner != null)
                          LotusFeedbackBanner(
                            isSuccess: _succeeded,
                            text: _resultBanner!,
                          )
                        else
                          Flexible(
                            child: SingleChildScrollView(
                              child: LotusExplanationBar(
                                key: _inShowWhy
                                    ? const ValueKey('endgame_show_why_line')
                                    : null,
                                text: barText!,
                              ),
                            ),
                          ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                          child: _buildActions(s, settings),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Goal line shown in the cue bar (plus the plain tablebase verdict).
  String _goalLine(bool isAr) {
    final syzygyText = _formatSyzygyLabel(isAr);
    var base = _drill.goal == EndgameGoal.draw
        ? (isAr
            ? 'اصمد $_drawSurviveTargetMoves نقلة ($_playerMovesCount/$_drawSurviveTargetMoves)'
            : 'Hold for $_drawSurviveTargetMoves moves ($_playerMovesCount/$_drawSurviveTargetMoves)')
        : _drill.goalText(isAr);
    if (_playout != null) {
      base =
          '${_drill.goalText(isAr)} ($_playerMovesCount/${_playout!.moveLimit})';
    }
    return syzygyText != null ? '$base\n$syzygyText' : base;
  }

  /// Side-panel card for the wide (split) layout: goal / tip / mistake line.
  Widget _buildObjectiveCard(AppStrings s, bool isAr) {
    final settings = ref.read(settingsProvider);
    final theme = Theme.of(context);
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkTextMuted
        : AppColors.lightTextMuted;
    final String? stateLine = _resultBanner ??
        (_inShowWhy
            ? (_showWhyLine ?? CoachPhrases.showWhyTitle).of(settings)
            : _mistakeWarning
                ? kEndgameMistakeLine.of(settings)
                : null);
    return LotusElevatedCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _goalLine(isAr),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
          if (_showTip) ...[
            const SizedBox(height: 6),
            Text(
              '${s.coachingTip}: ${_drill.tipText(isAr)}',
              style: TextStyle(color: muted, fontSize: 13, height: 1.4),
            ),
          ],
          if (stateLine != null) ...[
            const SizedBox(height: 10),
            Text(
              stateLine,
              key: _inShowWhy ? const ValueKey('endgame_show_why_line') : null,
              style: const TextStyle(fontSize: 13.5, height: 1.4),
            ),
          ],
        ],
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

  /// Bottom actions. Normal: hint + one primary (retry / next drill).
  /// After a wrong move: a single primary "go back and try again" with the
  /// "why" / "next move" step as a small text link.
  Widget _buildActions(AppStrings s, AppSettings settings) {
    final wrongState =
        (_mistakeWarning || _inShowWhy) && _resultBanner == null;
    if (wrongState) {
      final String? linkLabel;
      final VoidCallback? linkAction;
      if (_inShowWhy) {
        final more = _showWhyCursor < _showWhyMovesUci.length;
        linkLabel = more ? CoachPhrases.showNextMove.of(settings) : null;
        linkAction = more ? () => setState(() => _showWhyCursor++) : null;
      } else {
        linkLabel = CoachPhrases.showWhy.of(settings);
        linkAction = _thinking ? null : _startShowWhy;
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (linkLabel != null)
            Center(
              child: TextButton(
                key: const ValueKey('endgame_why_link'),
                onPressed: linkAction,
                child: Text(linkLabel),
              ),
            ),
          FilledButton.icon(
            key: const ValueKey('endgame_go_back_button'),
            onPressed: _goBackAndContinueAfterMistake,
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: Text(
              CoachPhrases.goBackAndRetry.of(settings),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    if (_needsCleanReplay && _resultBanner != null) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('endgame_next_after_mistake'),
              onPressed: _advanceToNextDrill,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(
                s.nextDrill,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('endgame_replay_clean_btn'),
              onPressed: () => _loadDrill(_drill),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                s.isArabic ? 'أعد بدون أخطاء' : 'Replay Cleanly',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey('endgame_hint_button'),
            onPressed: _hintStage >= kMaxHintStage || _resultBanner != null
                ? null
                : _requestHint,
            icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
            label: Text(
              s.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: () {
              if (_succeeded) {
                _advanceToNextDrill();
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

/// Result line for a finished Lotus playout drill (coach registers).
CoachLine playoutVerdictLine(PlayoutReason reason) => switch (reason) {
      PlayoutReason.checkmate => const CoachLine(
          fusha: 'كش مات! أحسنت التنفيذ.',
          egy: 'كش مات! تنفيذ جامد.',
          en: 'Checkmate! Well converted.',
        ),
      PlayoutReason.promoted => const CoachLine(
          fusha: 'رقّيت البيدق — المهمة أُنجزت!',
          egy: 'رقّيت العسكري — المهمة خلصت!',
          en: 'Pawn promoted — goal reached!',
        ),
      PlayoutReason.keptAdvantage => const CoachLine(
          fusha: 'حافظت على تفوقك حتى النهاية!',
          egy: 'حافظت على تفوقك للآخر!',
          en: 'You kept your advantage all the way!',
        ),
      PlayoutReason.heldPosition => const CoachLine(
          fusha: 'صمدت دون خسارة مادة!',
          egy: 'صمدت من غير ما تخسر قطع!',
          en: 'You held the position!',
        ),
      PlayoutReason.drawHeld => const CoachLine(
          fusha: 'تعادل — صمدت بنجاح!',
          egy: 'تعادل — صمدت برافو!',
          en: 'Draw — you held it!',
        ),
      PlayoutReason.gotMated => const CoachLine(
          fusha: 'تلقيت كش مات. حاول مجددًا.',
          egy: 'خدت كش مات. جرّب تاني.',
          en: 'You got mated. Try again.',
        ),
      PlayoutReason.drawn => const CoachLine(
          fusha: 'انتهت بالتعادل — كان الفوز ممكنًا. حاول مجددًا.',
          egy: 'خلصت تعادل — وكان المكسب ممكن. جرّب تاني.',
          en: 'It ended in a draw — the win was there. Try again.',
        ),
      PlayoutReason.lostMaterial => const CoachLine(
          fusha: 'خسرت مادة مهمة. حاول مجددًا.',
          egy: 'خسرت قطع مهمة. جرّب تاني.',
          en: 'You lost key material. Try again.',
        ),
      PlayoutReason.pawnsLost => const CoachLine(
          fusha: 'خسرت بيادقك. حاول مجددًا.',
          egy: 'العساكر بتوعك راحوا. جرّب تاني.',
          en: 'Your pawns are gone. Try again.',
        ),
      PlayoutReason.tooSlow => const CoachLine(
          fusha: 'استغرقت نقلات كثيرة. حاول مجددًا.',
          egy: 'خدت نقلات كتير. جرّب تاني.',
          en: 'Too many moves. Try again.',
        ),
      PlayoutReason.none => const CoachLine(fusha: '', en: ''),
    };

/// Plain-language tablebase verdict (`score` from the player's side:
/// 1 win, 0 draw, -1 loss). Replaces the old "Syzygy: … • DTZ n" label.
CoachLine endgameVerdictLine(int score) => switch (score) {
      1 => const CoachLine(
          fusha: 'هذا الوضع فوز مضمون إذا لعبت بدقة.',
          egy: 'الوضع ده مكسب مضمون لو لعبت صح.',
          en: 'This position is a sure win with accurate play.',
        ),
      0 => const CoachLine(
          fusha: 'هذا الوضع تعادل بأفضل لعب من الطرفين.',
          egy: 'الوضع ده تعادل لو الطرفين لعبوا صح.',
          en: 'With best play this position is a draw.',
        ),
      _ => const CoachLine(
          fusha: 'هذا الوضع خاسر بأفضل لعب — قاوِم قدر ما تستطيع.',
          egy: 'الوضع ده خسران بأحسن لعب — قاوم على قد ما تقدر.',
          en: 'With best play this position is lost — resist as long as you can.',
        ),
    };

/// Short one-sentence mistake line for the endgame drill (the long
/// "see why or go back…" phrase duplicated the buttons below it).
const kEndgameMistakeLine = CoachLine(
  fusha: 'نقلتك الأخيرة كانت خطأ.',
  egy: 'نقلتك اللي فاتت كانت غلط.',
  en: 'That move was a mistake.',
);

/// Bilingual (Fusha / English) result line — kept for existing callers.
String playoutVerdictText(PlayoutReason reason, bool isAr) {
  final l = playoutVerdictLine(reason);
  return isAr ? l.fusha : l.en;
}
