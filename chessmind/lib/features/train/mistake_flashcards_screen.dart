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
import '../../core/widgets/lotus_components.dart';
import '../account/guided_coach_plan.dart';
import 'mistake_flashcards_service.dart';

/// 3-Box Mistake Flashcards trainer (`Mistake` / `Unsure` / `Done`).
class MistakeFlashcardsScreen extends ConsumerStatefulWidget {
  const MistakeFlashcardsScreen({super.key});

  @override
  ConsumerState<MistakeFlashcardsScreen> createState() =>
      _MistakeFlashcardsScreenState();
}

class _MistakeFlashcardsScreenState
    extends ConsumerState<MistakeFlashcardsScreen> {
  MistakeBucket _bucket = MistakeBucket.mistake;
  int _index = 0;
  bool _completed = false;
  bool _showHint = false;
  bool _revealed = false;
  bool _madeMistake = false;
  String? _loadedCardKey;
  PersonalMistakeCard? _pinnedActiveCard;
  PersonalMistakeCard? _pinnedSolvedCard;
  MistakeBucket? _promotedBucket;
  Position _pos = Chess.initial;
  Side _cardSide = Side.white;
  Move? _lastMove;

  void _syncCard(List<PersonalMistakeCard> cards) {
    if (_pinnedSolvedCard != null || _pinnedActiveCard != null) return;
    if (cards.isEmpty) {
      _loadedCardKey = null;
      return;
    }
    final safeIdx = _index.clamp(0, cards.length - 1);
    final card = cards[safeIdx];
    if (_loadedCardKey == card.canonicalKey) return;
    _index = safeIdx;
    _loadedCardKey = card.canonicalKey;
    _completed = false;
    _showHint = false;
    _revealed = false;
    _madeMistake = false;
    _lastMove = null;
    try {
      _pos = Chess.fromSetup(Setup.parseFen(card.fen));
    } catch (_) {
      _pos = Chess.initial;
    }
    _cardSide = _pos.turn;
  }

  void _onMove(Move move, PersonalMistakeCard card) {
    if (_completed || !_pos.isLegal(move)) return;
    final norm = move is NormalMove ? _pos.normalizeMove(move) : move;
    final ok = isSameMove(_pos, norm.uci, card.bestMoveUci);
    final settings = ref.read(settingsProvider);

    ref.read(soundServiceProvider).play(
          ok ? ChessSoundType.correct : ChessSoundType.wrong,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );

    if (ok) {
      final solvedCleanly = !_revealed && !_madeMistake;
      final previewUpdated = card.recordAttempt(solvedCleanly);
      ref.read(userStatsProvider.notifier).reviewMistakeCard(
            card.canonicalKey,
            solvedCleanly: solvedCleanly,
          );
      ref.read(guidedChainProgressProvider.notifier).markDone('fix_mistakes');
      setState(() {
        _pos = _pos.playUnchecked(norm);
        _lastMove = norm;
        _completed = true;
        _pinnedActiveCard = null;
        _pinnedSolvedCard = card;
        _promotedBucket = previewUpdated.bucket;
      });
    } else {
      if (!_madeMistake) {
        ref.read(userStatsProvider.notifier).reviewMistakeCard(
              card.canonicalKey,
              solvedCleanly: false,
            );
      }
      setState(() {
        _madeMistake = true;
        _pinnedActiveCard = card;
        _showHint = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final allCards =
        stats.mistakeCards.values.where((c) => !c.deleted).toList();
    final bucketCards =
        allCards.where((c) => c.bucket == _bucket).toList(growable: false);

    _syncCard(bucketCards);

    final count0 =
        allCards.where((c) => c.bucket == MistakeBucket.mistake).length;
    final count1 =
        allCards.where((c) => c.bucket == MistakeBucket.unsure).length;
    final count2 =
        allCards.where((c) => c.bucket == MistakeBucket.mastered).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'بطاقات الأخطاء (3 صناديق)' : '3-Box Mistake Flashcards',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: LotusSegmentedTabs(
                    labels: [
                      '${MistakeBucket.mistake.label(isAr)} ($count0)',
                      '${MistakeBucket.unsure.label(isAr)} ($count1)',
                      '${MistakeBucket.mastered.label(isAr)} ($count2)',
                    ],
                    selectedIndex: _bucket.index,
                    activeColors: const [
                      AppColors.coral,
                      AppColors.amber,
                      AppColors.emerald,
                    ],
                    onChanged: (idx) {
                      setState(() {
                        _bucket = MistakeBucket.values[idx];
                        _index = 0;
                        _loadedCardKey = null;
                        _pinnedActiveCard = null;
                        _pinnedSolvedCard = null;
                        _promotedBucket = null;
                        _completed = false;
                        _madeMistake = false;
                      });
                    },
                  ),
                ),
                Expanded(
                  child: (_pinnedSolvedCard == null &&
                          _pinnedActiveCard == null &&
                          bucketCards.isEmpty)
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.inbox_outlined,
                                  size: 56,
                                  color: AppColors.sky,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  isAr
                                      ? 'لا توجد بطاقات في هذا الصندوق حالياً.\nحلّل مباراة في «مباريات» لإضافة أخطائك تلقائياً.'
                                      : 'No cards in this bucket yet.\nAnalyze a game in Games to capture mistakes automatically.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Theme.of(context).hintColor,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, c) {
                            final card = _pinnedSolvedCard ??
                                _pinnedActiveCard ??
                                bucketCards[_index.clamp(
                                  0,
                                  bucketCards.length - 1,
                                )];
                            final isPhonePortrait = c.maxWidth < 600;
                            final boardSize = isPhonePortrait
                                ? c.maxWidth
                                : math
                                    .min(c.maxWidth - 24, c.maxHeight * 0.5)
                                    .clamp(200.0, 420.0);
                            final shapes = <Shape>{};
                            if ((_showHint || _revealed) && !_completed) {
                              final best = Move.parse(card.bestMoveUci);
                              if (best is NormalMove) {
                                shapes.add(
                                  _revealed
                                      ? Arrow(
                                          color: AppColors.emerald,
                                          orig: best.from,
                                          dest: best.to,
                                        )
                                      : Circle(
                                          color: AppColors.amber,
                                          orig: best.from,
                                        ),
                                );
                              }
                            }
                            final gd = GameData(
                              playerSide: _completed
                                  ? PlayerSide.none
                                  : (_pos.turn == Side.white
                                      ? PlayerSide.white
                                      : PlayerSide.black),
                              sideToMove: _pos.turn,
                              validMoves: _completed
                                  ? const {}
                                  : makeLegalMoves(_pos),
                              fen: _pos.fen,
                              kingSquareInCheck: _pos.isCheck
                                  ? _pos.board.kingOf(_pos.turn)
                                  : null,
                              lastMove: _lastMove,
                            );

                            return SingleChildScrollView(
                              padding: EdgeInsets.symmetric(
                                horizontal: isPhonePortrait ? 0 : 16,
                                vertical: 8,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Center(
                                    child: ChessBoardWrapper(
                                      size: boardSize,
                                      edgeToEdge: isPhonePortrait,
                                      gameData: gd,
                                      orientation: _cardSide,
                                      boardTheme: settings.boardTheme,
                                      pieceSet: settings.pieceSet,
                                      showCoordinates: settings.showCoordinates,
                                      shapes: shapes,
                                      onMove: (m, {viaDragAndDrop}) =>
                                          _onMove(m, card),
                                    ),
                                  ),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isPhonePortrait ? 16 : 0,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                  if (_showHint && !_revealed && !_completed) ...[
                                    const SizedBox(height: 10),
                                    Builder(
                                      builder: (_) {
                                        final best = Move.parse(card.bestMoveUci);
                                        final fromSq = best is NormalMove
                                            ? best.from.name.toUpperCase()
                                            : '';
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.amber.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: AppColors.amber.withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(
                                                Icons.lightbulb_outline_rounded,
                                                color: AppColors.amber,
                                                size: 18,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  isAr
                                                      ? (fromSq.isNotEmpty
                                                          ? 'تلميح: ابدأ بالقطعة الموجودة في المربع $fromSq'
                                                          : 'تلميح: ابحث عن أقوى نقلة تكتيكية في الموقف.')
                                                      : (fromSq.isNotEmpty
                                                          ? 'Hint: Move the piece on square $fromSq'
                                                          : 'Hint: Look for the strongest tactical move.'),
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  if (_completed) ...[
                                    Card(
                                      color: AppColors.emerald
                                          .withValues(alpha: 0.14),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.check_circle_rounded,
                                              color: AppColors.emerald,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                isAr
                                                    ? 'إجابة صحيحة! نُقلت البطاقة إلى «${(_promotedBucket ?? card.bucket).label(true)}» — اضغط «التالي» للمتابعة.'
                                                    : 'Correct! Card moved to "${(_promotedBucket ?? card.bucket).label(false)}" — tap Next to continue.',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            isAr
                                                ? '${card.sourceTitle} • خسارة ${card.centipawnLoss} سنتيبون'
                                                : '${card.sourceTitle} • -${card.centipawnLoss} cp',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            card.explanation(isAr),
                                            style: TextStyle(
                                              color:
                                                  Theme.of(context).hintColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: _completed
                                              ? null
                                              : () => setState(
                                                    () => _showHint = true,
                                                  ),
                                          child: Text(isAr ? 'تلميح' : 'Hint'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: _completed
                                              ? null
                                              : () => setState(
                                                    () => _revealed = true,
                                                  ),
                                          child: Text(
                                            isAr ? 'الحل' : 'Show Answer',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: FilledButton(
                                          onPressed: () {
                                            setState(() {
                                              final wasPinned =
                                                  _pinnedSolvedCard != null ||
                                                      _pinnedActiveCard != null;
                                              _pinnedActiveCard = null;
                                              _pinnedSolvedCard = null;
                                              _promotedBucket = null;
                                              _completed = false;
                                              _madeMistake = false;
                                              _loadedCardKey = null;
                                              if (bucketCards.isEmpty) {
                                                _index = 0;
                                              } else if (!wasPinned) {
                                                _index = (_index + 1) %
                                                    bucketCards.length;
                                              } else {
                                                _index = _index.clamp(
                                                  0,
                                                  bucketCards.length - 1,
                                                );
                                              }
                                            });
                                          },
                                          child: Text(isAr ? 'التالي' : 'Next'),
                                        ),
                                      ),
                                    ],
                                  ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
