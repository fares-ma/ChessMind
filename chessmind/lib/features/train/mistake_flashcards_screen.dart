import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/coach/coach_phrases.dart';
import '../../core/coach/coach_text.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../account/guided_coach_plan.dart';
import '../review/mistake_review_schedule.dart';
import '../review/post_game_service.dart';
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

  /// Show only the cards whose spaced review (+1 / +3 / +7 days) is due.
  bool _dueOnly = false;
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
    final afterMove = _pos.playUnchecked(norm);
    final ok =
        isSameMove(_pos, norm.uci, card.bestMoveUci) || afterMove.isCheckmate;
    final settings = ref.read(settingsProvider);

    ref.read(soundServiceProvider).play(
          ok ? ChessSoundType.correct : ChessSoundType.wrong,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );

    if (ok) {
      final solvedCleanly = !_revealed && !_madeMistake;
      // The failed attempt was already recorded on the wrong move; recording
      // it again here would penalise (and count/XP) the same card twice.
      final alreadyRecordedFailure = _madeMistake;
      final previewUpdated = alreadyRecordedFailure
          ? (ref.read(userStatsProvider).mistakeCards[card.canonicalKey] ?? card)
          : card.recordAttempt(solvedCleanly);
      if (!alreadyRecordedFailure) {
        ref.read(userStatsProvider.notifier).reviewMistakeCard(
              card.canonicalKey,
              solvedCleanly: solvedCleanly,
            );
        // Spaced review: only a result on/after the due day moves it on.
        ref
            .read(mistakeScheduleProvider.notifier)
            .record(card.canonicalKey, solvedCleanly: solvedCleanly);
      }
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
        ref
            .read(mistakeScheduleProvider.notifier)
            .record(card.canonicalKey, solvedCleanly: false);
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
    final reg = coachRegisterOf(settings);
    final schedules = ref.watch(mistakeScheduleProvider);
    final now = DateTime.now();
    final dueKeys = {
      for (final e in schedules.entries)
        if (MistakeReviewScheduler.isDue(e.value, now)) e.key,
    };
    final dueCards = allCards
        .where((c) => dueKeys.contains(c.canonicalKey))
        .toList(growable: false);
    final bucketCards = _dueOnly
        ? dueCards
        : allCards.where((c) => c.bucket == _bucket).toList(growable: false);

    _syncCard(bucketCards);

    final count0 =
        allCards.where((c) => c.bucket == MistakeBucket.mistake).length;
    final count1 =
        allCards.where((c) => c.bucket == MistakeBucket.unsure).length;
    final count2 =
        allCards.where((c) => c.bucket == MistakeBucket.mastered).length;

    return Scaffold(
      appBar: AppBar(
        leading: const LotusBackOrHomeButton(),
        title: Text(
          isAr ? 'بطاقات أخطائك' : 'Mistake flashcards',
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
                  padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
                  child: LotusUnderlineTabs(
                    labels: [
                      '${MistakeBucket.mistake.label(isAr)} ($count0)',
                      '${MistakeBucket.unsure.label(isAr)} ($count1)',
                      '${MistakeBucket.mastered.label(isAr)} ($count2)',
                    ],
                    selectedIndex: _bucket.index,
                    onChanged: (idx) {
                      setState(() {
                        _dueOnly = false;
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
                // Spaced-review filter: only shown when something is due
                // (keeps the default layout unchanged).
                if (dueCards.isNotEmpty || _dueOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const ValueKey('flashcards-due-filter'),
                      onPressed: () {
                        setState(() {
                          _dueOnly = !_dueOnly;
                          _index = 0;
                          _loadedCardKey = null;
                          _pinnedActiveCard = null;
                          _pinnedSolvedCard = null;
                          _promotedBucket = null;
                          _completed = false;
                          _madeMistake = false;
                        });
                      },
                      child: Text(
                        _dueOnly
                            ? coachText(
                                settings,
                                fusha: 'عرض كل البطاقات',
                                egy: 'اعرض كل الكروت',
                                en: 'Show all cards',
                              )
                            : coachText(
                                settings,
                                fusha: 'راجع البطاقات المستحقة اليوم',
                                egy: 'راجع الكروت المستحقة النهارده',
                                en: 'Review cards due today',
                              ),
                      ),
                    ),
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
                                Icon(
                                  Icons.inbox_outlined,
                                  size: 48,
                                  color: Theme.of(context).hintColor,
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
                            // Portrait: full width, but never so tall that the
                            // prompt and buttons fall below the fold.
                            final boardSize = isPhonePortrait
                                ? math.min(c.maxWidth, c.maxHeight * 0.62)
                                : math
                                    .min(c.maxWidth - 24, c.maxHeight * 0.58)
                                    .clamp(220.0, 680.0);
                            final shapes = <Shape>{};
                            if ((_showHint || _revealed) &&
                                !_completed &&
                                card.bestMoveUci.length >= 4) {
                              final best = canonicalDisplayNormalMove(
                                _pos,
                                Move.parse(card.bestMoveUci),
                              );
                              if (best != null) {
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
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: math.max(0.0, c.maxHeight - 16),
                                ),
                                child: Column(
                                  mainAxisAlignment: isPhonePortrait
                                      ? MainAxisAlignment.start
                                      : MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Center(
                                    child: ChessBoardWrapper(
                                      size: boardSize,
                                      edgeToEdge: isPhonePortrait &&
                                          boardSize >= c.maxWidth - 1,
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
                                        final best = card.bestMoveUci.length >= 4
                                            ? Move.parse(card.bestMoveUci)
                                            : null;
                                        final fromSq = best is NormalMove
                                            ? best.from
                                            : null;
                                        final fromRole = fromSq != null
                                            ? _pos.board.roleAt(fromSq)
                                            : null;
                                        final hintText = fromRole != null
                                            ? (isAr
                                                ? 'تلميح: جرّب تحريك ${pieceName(fromRole, reg)} في ${fromSq!.name}'
                                                : 'Hint: Try moving your ${pieceName(fromRole, CoachRegister.english)} on ${fromSq!.name}')
                                            : (isAr
                                                ? 'تلميح: ابحث عن أقوى نقلة تكتيكية في الموقف.'
                                                : 'Hint: Look for the strongest tactical move.');
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: Theme.of(context).dividerColor,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.lightbulb_outline_rounded,
                                                color: Theme.of(context).colorScheme.primary,
                                                size: 18,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  hintText,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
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
                                    LotusElevatedCard(
                                      padding: EdgeInsets.zero,
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.check_circle_rounded,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    isAr
                                                        ? 'إجابة صحيحة! نُقلت البطاقة إلى «${(_promotedBucket ?? card.bucket).label(true)}» — اضغط «التالي» للمتابعة.'
                                                        : 'Correct! Card moved to "${(_promotedBucket ?? card.bucket).label(false)}" — tap Next to continue.',
                                                    style: const TextStyle(
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                  if (schedules[card.canonicalKey] != null)
                                                    Text(
                                                      ReviewUiText.scheduled(
                                                        schedules[card.canonicalKey]!.dueDay,
                                                        reg,
                                                      ),
                                                      key: const ValueKey('flashcards-next-review'),
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color: Theme.of(context).hintColor,
                                                      ),
                                                    ),
                                                ],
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
                                                ? '${card.sourceTitle} • ${card.centipawnLoss >= 200 ? 'خطأ مؤثر' : 'فرصة أدق'}'
                                                : '${card.sourceTitle} • ${card.centipawnLoss >= 200 ? 'Major mistake' : 'Key improvement'}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            (_completed || _revealed)
                                                ? card.explanation(isAr)
                                                : (isAr
                                                    ? 'ابحث عن النقلة الأفضل في هذا الموقف.'
                                                    : 'Find the strongest move in this position.'),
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
