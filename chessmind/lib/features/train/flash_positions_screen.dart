import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/session_summary_dialog.dart';
import '../../data/puzzles_data.dart';
import '../../data/puzzles_database_loader.dart';

/// Rapid Pattern-Recognition Flash Positions Drill (Harvested from MAUI `FlashPositionsPage`).
/// Presents 8 crisp tactical positions with an optional 10-second blitz countdown
/// to train instant tactical intuition.
class FlashPositionsScreen extends ConsumerStatefulWidget {
  const FlashPositionsScreen({super.key});

  @override
  ConsumerState<FlashPositionsScreen> createState() => _FlashPositionsScreenState();
}

class _FlashPositionsScreenState extends ConsumerState<FlashPositionsScreen> {
  static const int _sessionSize = 8;
  static const int _secondsPerCard = 12;

  List<ChessPuzzle> _deck = const [];
  int _index = 0;
  int _correct = 0;
  int _secondsLeft = _secondsPerCard;
  bool _loading = true;
  int _deckToken = 0;
  bool _answered = false;
  bool _lastWasCorrect = false;
  Position _pos = Chess.initial;
  Side _orientation = Side.white;
  Move? _lastMove;
  Move? _expectedMove;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startNewDeck();
    });
  }

  @override
  void dispose() {
    _deckToken++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _startNewDeck() async {
    _timer?.cancel();
    final token = ++_deckToken;
    setState(() => _loading = true);
    List<ChessPuzzle> pool = const [];
    try {
      final stats = ref.read(userStatsProvider);
      final targetElo = stats.effectiveElo;
      final db = ref.read(puzzlesDatabaseProvider).value ?? PuzzlesDatabase.fallback;
      pool = await db.queryAsync(
        minElo: (targetElo - 250).clamp(400, 2400),
        maxElo: (targetElo + 250).clamp(800, 2800),
      );
    } catch (_) {
      pool = const [];
    }
    if (!mounted || token != _deckToken) return;
    final source = pool.length >= _sessionSize ? List<ChessPuzzle>.from(pool) : List<ChessPuzzle>.from(kChessPuzzles);
    source.shuffle(math.Random());
    _deck = source.take(_sessionSize).toList(growable: false);
    _index = 0;
    _correct = 0;
    if (mounted) {
      setState(() => _loading = false);
      _loadCard(0);
      final settings = ref.read(settingsProvider);
      ref.read(soundServiceProvider).playVoiceClip(
            'flash_go',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          );
    }
  }

  void _loadCard(int idx) {
    _timer?.cancel();
    final puzzle = _deck[idx];
    Position pos;
    try {
      pos = Chess.fromSetup(Setup.parseFen(puzzle.fen));
    } catch (_) {
      pos = Chess.initial;
    }
    Move? oppLast;
    if (puzzle.movesUci.length >= 2) {
      final setupMv = Move.parse(puzzle.movesUci.first);
      if (setupMv != null && pos.isLegal(setupMv)) {
        pos = pos.play(setupMv);
        oppLast = setupMv;
      }
    }
    final expectedUci = puzzle.movesUci.length >= 2
        ? puzzle.movesUci[1]
        : (puzzle.movesUci.isNotEmpty ? puzzle.movesUci.first : '');
    setState(() {
      _index = idx;
      _pos = pos;
      _orientation = pos.turn;
      _lastMove = oppLast;
      _expectedMove = Move.parse(expectedUci);
      _answered = false;
      _lastWasCorrect = false;
      _secondsLeft = _secondsPerCard;
    });

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _answered) return;
      if (_secondsLeft <= 1) {
        _timer?.cancel();
        _finishCard(correct: false);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  void _onUserMove(Move move) {
    if (_answered || !_pos.isLegal(move)) return;
    _timer?.cancel();
    final norm = move is NormalMove ? _pos.normalizeMove(move) : move;
    final nextPos = _pos.playUnchecked(norm);
    final ok = nextPos.isCheckmate ||
        (_expectedMove != null &&
            isSameMove(_pos, norm.uci, _expectedMove!.uci));
    if (ok) {
      setState(() {
        _pos = nextPos;
        _lastMove = norm;
      });
    }
    _finishCard(correct: ok);
  }

  Future<void> _finishCard({required bool correct}) async {
    final token = _deckToken;
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    sound.play(
      correct ? ChessSoundType.correct : ChessSoundType.wrong,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    setState(() {
      _answered = true;
      _lastWasCorrect = correct;
      if (correct) _correct++;
    });

    // A miss shows the green answer arrow: leave time to actually see it.
    await Future<void>.delayed(Duration(milliseconds: correct ? 950 : 2200));
    if (!mounted || token != _deckToken) return;
    if (_index + 1 < _deck.length) {
      _loadCard(_index + 1);
    } else {
      // recordFlashReview awards `xpReward` only on success (otherwise a
      // flat 3 XP); the summary must show what was actually credited.
      final success = _correct >= (_deck.length ~/ 2);
      final xp = success ? 15 + _correct * 10 : 3;
      ref.read(userStatsProvider.notifier).recordFlashReview(
            success: success,
            xpReward: xp,
          );
      await SessionSummaryDialog.show(
        context,
        ref,
        titleAr: 'اكتملت جولة المواقف السريعة!',
        titleEn: 'Flash Positions Complete!',
        xpEarned: xp,
        correctCount: _correct,
        totalCount: _deck.length,
        subtitleAr: 'أصبت $_correct من ${_deck.length} مواقف تكتيكية سريعة',
        subtitleEn: 'Spotted $_correct of ${_deck.length} rapid tactical patterns',
      );
      if (mounted && token == _deckToken) _startNewDeck();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;

    final shapes = <Shape>{};
    if (_answered && !_lastWasCorrect && _expectedMove is NormalMove) {
      final nm = _expectedMove as NormalMove;
      shapes.add(Arrow(color: AppColors.emerald, orig: nm.from, dest: nm.to));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'مواقف الفلاش السريعة' : 'Flash Positions',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'مجموعة جديدة' : 'New set',
            onPressed: _startNewDeck,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading || _deck.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  final boardSize = ResponsiveLayout.boardSizeFor(
                    constraints,
                    reservedHorizontal: 24,
                    reservedVertical: 220,
                    maxPhoneSize: 480,
                    maxTabletSize: 640,
                  );
                  final current = _deck[_index];
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: (_index + 1) / _deck.length,
                                  minHeight: 8,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Chip(
                              avatar: Icon(
                                Icons.timer_outlined,
                                size: 16,
                                color: _secondsLeft <= 4 ? AppColors.coral : AppColors.amber,
                              ),
                              label: Text(
                                isAr ? '$_secondsLeft ث' : '${_secondsLeft}s',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _secondsLeft <= 4 ? AppColors.coral : null,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Chip(
                              label: Text(
                                '$_correct/${_deck.length}',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          _answered
                              ? (_lastWasCorrect
                                  ? (isAr ? 'ممتاز! لمحة تكتيكية سريعة ✓' : 'Sharp! Instant tactical sight ✓')
                                  : (isAr ? 'انظر إلى السهم الأخضر للنقلة الحاسمة' : 'See the green arrow for the winning strike'))
                              : (isAr
                                  ? 'دور ${_orientation == Side.white ? "الأبيض" : "الأسود"} — اعثر على الضربة الأولى بسرعة! (${current.rating})'
                                  : '${_orientation == Side.white ? "White" : "Black"} to move — spot the first strike fast! (${current.rating})'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _answered
                                ? (_lastWasCorrect ? AppColors.emerald : AppColors.coral)
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: Center(
                          child: ChessBoardWrapper(
                            size: boardSize,
                            orientation: _orientation,
                            boardTheme: settings.boardTheme,
                            pieceSet: settings.pieceSet,
                            showCoordinates: settings.showCoordinates,
                            shapes: shapes,
                            onMove: (m, {viaDragAndDrop}) => _onUserMove(m),
                            gameData: GameData(
                              fen: _pos.fen,
                              playerSide: _answered
                                  ? PlayerSide.none
                                  : (_orientation == Side.white ? PlayerSide.white : PlayerSide.black),
                              sideToMove: _pos.turn,
                              validMoves: _answered ? const {} : makeLegalMoves(_pos),
                              lastMove: _lastMove,
                              kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
