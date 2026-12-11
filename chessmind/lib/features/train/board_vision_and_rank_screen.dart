import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../data/openings_data.dart';

/// 30-second Board Vision square-recognition drill + Blindfold mode.
class BoardVisionScreen extends ConsumerStatefulWidget {
  const BoardVisionScreen({super.key});

  @override
  ConsumerState<BoardVisionScreen> createState() => _BoardVisionScreenState();
}

class _BoardVisionScreenState extends ConsumerState<BoardVisionScreen> {
  final math.Random _rng = math.Random();
  Timer? _timer;
  bool _active = false;
  int _secondsLeft = 30;
  int _score = 0;
  int _attempts = 0;
  Side _orientation = Side.white;
  Square _target = Square.e4;
  String? _feedback;
  bool _hidePieces = false;

  @override
  void initState() {
    super.initState();
    _hidePieces = ref.read(settingsProvider).blindfoldTrainingEnabled;
    _pickNextSquare();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _pickNextSquare() {
    _target = Square( _rng.nextInt(64) );
  }

  void _startRound() {
    _timer?.cancel();
    setState(() {
      _active = true;
      _secondsLeft = 30;
      _score = 0;
      _attempts = 0;
      _feedback = null;
      _pickNextSquare();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        t.cancel();
        setState(() {
          _active = false;
          _secondsLeft = 0;
        });
        ref.read(userStatsProvider.notifier).recordBoardVisionScore(_score);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  void _onTapSquare(Square sq) {
    if (!_active) return;
    final ok = sq == _target;
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ok ? ChessSoundType.correct : ChessSoundType.wrong,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    setState(() {
      _attempts++;
      if (ok) _score++;
      _feedback = ok
          ? '✓ ${_target.name}'
          : '✗ ${sq.name} (${_target.name})';
      _pickNextSquare();
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final fen = _hidePieces ? '8/8/8/8/8/8/8/8 w - - 0 1' : Chess.initial.fen;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'رؤية الرقعة + الوضع الأعمى' : 'Board Vision & Blindfold',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: () => setState(() => _orientation = _orientation.opposite),
            icon: const Icon(Icons.swap_vert_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final isPhonePortrait = c.maxWidth < 600;
            // Portrait: full width, capped so the controls stay visible.
            final boardSize = isPhonePortrait
                ? math.min(c.maxWidth, c.maxHeight * 0.62)
                : math
                    .min(c.maxWidth - 24, c.maxHeight * 0.48)
                    .clamp(200.0, 420.0);
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: isPhonePortrait ? 0 : 16,
                vertical: 12,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isPhonePortrait ? 16 : 0,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _HudStat(
                              label: isAr ? 'الوقت' : 'Time',
                              value: isAr ? '$_secondsLeft ث' : '${_secondsLeft}s',
                              color: AppColors.sky,
                            ),
                            _HudStat(
                              label: isAr ? 'النقاط' : 'Score',
                              value: '$_score/$_attempts',
                              color: AppColors.emerald,
                            ),
                            _HudStat(
                              label: isAr ? 'الأفضل' : 'Best',
                              value: '${stats.bestVisionScore}',
                              color: AppColors.amber,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: Text(
                          _target.name.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            color: AppColors.emeraldNeon,
                          ),
                        ),
                      ),
                      if (_feedback != null)
                        Center(
                          child: Text(
                            _feedback!,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Center(
                        child: SizedBox(
                          width: boardSize,
                          height: boardSize,
                          child: Stack(
                            children: [
                              ChessBoardWrapper(
                                size: boardSize,
                                edgeToEdge: isPhonePortrait && boardSize >= c.maxWidth - 1,
                                gameData: GameData(
                                  playerSide: PlayerSide.none,
                                  sideToMove: Side.white,
                                  validMoves: const {},
                                  fen: fen,
                                ),
                                orientation: _orientation,
                                boardTheme: settings.boardTheme,
                                pieceSet: settings.pieceSet,
                                showCoordinates: false,
                              ),
                              Positioned.fill(
                                child: Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: GridView.builder(
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 8,
                                    ),
                                    itemCount: 64,
                                    itemBuilder: (_, idx) {
                                      final row = idx ~/ 8;
                                      final col = idx % 8;
                                      final rankIdx = _orientation == Side.white
                                          ? 7 - row
                                          : row;
                                      final fileIdx = _orientation == Side.white
                                          ? col
                                          : 7 - col;
                                      final sq = Square.fromCoords(
                                        File(fileIdx),
                                        Rank(rankIdx),
                                      );
                                      return GestureDetector(
                                        key: ValueKey('board_vision_${sq.name}'),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _onTapSquare(sq),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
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
                            SwitchListTile(
                              title: Text(
                                isAr
                                    ? 'وضع اللعب الأعمى (إخفاء القطع)'
                                    : 'Blindfold Mode (Hide Pieces)',
                              ),
                              value: _hidePieces,
                              onChanged: (v) {
                                setState(() => _hidePieces = v);
                                ref
                                    .read(settingsProvider.notifier)
                                    .setBlindfoldTrainingEnabled(v);
                              },
                            ),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: _startRound,
                              icon: const Icon(Icons.timer_rounded),
                              label: Text(
                                _active
                                    ? (isAr ? 'إعادة الجولة' : 'Restart 30s')
                                    : (isAr
                                        ? 'ابدأ تحدي 30 ثانية'
                                        : 'Start 30s Drill'),
                              ),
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

class _HudStat extends StatelessWidget {
  const _HudStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
        Text(label, style: TextStyle(color: Theme.of(context).hintColor)),
      ],
    );
  }
}

class RankTestCard {
  const RankTestCard({
    required this.titleAr,
    required this.titleEn,
    required this.fen,
    required this.expectedUci,
    required this.playerSide,
    required this.hintAr,
    required this.hintEn,
  });

  final String titleAr;
  final String titleEn;
  final String fen;
  final String expectedUci;
  final Side playerSide;
  final String hintAr;
  final String hintEn;
}

/// Builds a 10-position Rank Test deck from the opening repertoire catalog.
/// Lines are shuffled ([random]) so the test is not the same memorisable
/// sequence every time; pass a seeded [random] for deterministic tests.
List<RankTestCard> buildRankTestDeck({
  int maxPositions = 10,
  math.Random? random,
}) {
  final cards = <RankTestCard>[];
  final lines = List.of(kOpeningLines)..shuffle(random ?? math.Random());
  for (final line in lines) {
    if (cards.length >= maxPositions) break;
    Position pos = Chess.initial;
    String? targetFen;
    String? targetUci;
    for (var i = 0; i < line.movesUci.length; i++) {
      final uci = line.movesUci[i];
      final mv = Move.parse(uci);
      if (mv == null || !pos.isLegal(mv)) break;
      if (pos.turn == line.side && i >= 2) {
        targetFen = pos.fen;
        targetUci = uci;
      }
      pos = pos.playUnchecked(mv is NormalMove ? pos.normalizeMove(mv) : mv);
    }
    if (targetFen != null && targetUci != null) {
      cards.add(
        RankTestCard(
          titleAr: line.nameAr,
          titleEn: line.nameEn,
          fen: targetFen,
          expectedUci: targetUci,
          playerSide: line.side,
          hintAr: line.ideaAr,
          hintEn: line.ideaEn,
        ),
      );
    }
  }
  return cards;
}

/// Rank Test Screen (`اختبار الرتبة`).
class RankTestScreen extends ConsumerStatefulWidget {
  const RankTestScreen({super.key});

  @override
  ConsumerState<RankTestScreen> createState() => _RankTestScreenState();
}

class _RankTestScreenState extends ConsumerState<RankTestScreen> {
  late final List<RankTestCard> _deck;
  int _idx = 0;
  int _correct = 0;
  bool _answered = false;
  bool _lastOk = false;
  late Position _pos;
  Move? _lastMove;

  @override
  void initState() {
    super.initState();
    _deck = buildRankTestDeck();
    _load(0);
  }

  void _load(int i) {
    _idx = i;
    _answered = false;
    _lastMove = null;
    try {
      _pos = Chess.fromSetup(Setup.parseFen(_deck[i].fen));
    } catch (_) {
      _pos = Chess.initial;
    }
  }

  /// SAN of the card's expected move (shown after a miss).
  static String? _bookMoveSan(RankTestCard card) {
    try {
      final pos = Chess.fromSetup(Setup.parseFen(card.fen));
      final mv = Move.parse(card.expectedUci);
      if (mv == null) return null;
      final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
      if (!pos.isLegal(norm)) return null;
      return pos.makeSan(norm).$2;
    } catch (_) {
      return null;
    }
  }

  void _onMove(Move m) {
    if (_answered || !_pos.isLegal(m)) return;
    final norm = m is NormalMove ? _pos.normalizeMove(m) : m;
    final card = _deck[_idx];
    final ok = isSameMove(_pos, norm.uci, card.expectedUci);
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ok ? ChessSoundType.correct : ChessSoundType.wrong,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    setState(() {
      _pos = _pos.playUnchecked(norm);
      _lastMove = norm;
      _answered = true;
      _lastOk = ok;
      if (ok) _correct++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final card = _deck[_idx];

    final gd = GameData(
      playerSide: _answered
          ? PlayerSide.none
          : (card.playerSide == Side.white
              ? PlayerSide.white
              : PlayerSide.black),
      sideToMove: _pos.turn,
      validMoves: _answered ? const {} : makeLegalMoves(_pos),
      fen: _pos.fen,
      kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
      lastMove: _lastMove,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'اختبار الرتبة' : 'Rank Test Exam',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final isPhonePortrait = c.maxWidth < 600;
            // Portrait: full width, capped so the controls stay visible.
            final boardSize = isPhonePortrait
                ? math.min(c.maxWidth, c.maxHeight * 0.62)
                : math
                    .min(c.maxWidth - 24, c.maxHeight * 0.48)
                    .clamp(200.0, 420.0);
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: isPhonePortrait ? 0 : 16,
                vertical: 12,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isPhonePortrait ? 16 : 0,
                        ),
                        child: Text(
                          '${_idx + 1}/${_deck.length} • ${isAr ? card.titleAr : card.titleEn}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: ChessBoardWrapper(
                          size: boardSize,
                          edgeToEdge: isPhonePortrait && boardSize >= c.maxWidth - 1,
                          gameData: gd,
                          orientation: card.playerSide,
                          boardTheme: settings.boardTheme,
                          pieceSet: settings.pieceSet,
                          showCoordinates: settings.showCoordinates,
                          onMove: (m, {viaDragAndDrop}) => _onMove(m),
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
                      if (_answered)
                        Card(
                          color: (_lastOk ? AppColors.emerald : AppColors.coral)
                              .withValues(alpha: 0.14),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  _lastOk
                                      ? Icons.check_circle_rounded
                                      : Icons.cancel_rounded,
                                  color: _lastOk
                                      ? AppColors.emerald
                                      : AppColors.coral,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _lastOk
                                            ? (isAr ? 'إجابة صحيحة!' : 'Correct!')
                                            : (isAr
                                                ? 'إجابة غير دقيقة'
                                                : 'Not quite'),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: _lastOk
                                              ? AppColors.emerald
                                              : AppColors.coral,
                                        ),
                                      ),
                                      if (!_lastOk &&
                                          _bookMoveSan(card) != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          isAr
                                              ? 'نقلة الخطة: ${_bookMoveSan(card)}'
                                              : 'Book move: ${_bookMoveSan(card)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 2),
                                      Text(isAr ? card.hintAr : card.hintEn),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: !_answered
                            ? null
                            : () {
                                if (_idx < _deck.length - 1) {
                                  setState(() => _load(_idx + 1));
                                } else {
                                  final passed =
                                      _correct >= (_deck.length * 0.7).ceil();
                                  if (passed) {
                                    ref
                                        .read(userStatsProvider.notifier)
                                        .recordRankTestPassed();
                                  }
                                  showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text(
                                        passed
                                            ? (isAr
                                                ? 'اجتزت اختبار الرتبة!'
                                                : 'Rank Test Passed!')
                                            : (isAr
                                                ? 'حاول مجدداً'
                                                : 'Keep Practicing'),
                                      ),
                                      content: Text(
                                        '$_correct / ${_deck.length}',
                                      ),
                                      actions: [
                                        FilledButton(
                                          onPressed: () {
                                            Navigator.of(ctx).pop();
                                            if (context.canPop()) {
                                              context.pop();
                                            } else {
                                              context.go('/train');
                                            }
                                          },
                                          child: Text(
                                            isAr ? 'حسناً' : 'OK',
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                              },
                        child: Text(
                          _idx < _deck.length - 1
                              ? (isAr ? 'التالي' : 'Next')
                              : (isAr ? 'إنهاء الاختبار' : 'Complete Exam'),
                        ),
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
