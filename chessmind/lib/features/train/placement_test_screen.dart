import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import 'placement_and_roadmap.dart';

/// 5-position calibrated Placement Test (`550 + score * 220` Elo).
class PlacementTestScreen extends ConsumerStatefulWidget {
  const PlacementTestScreen({super.key});

  @override
  ConsumerState<PlacementTestScreen> createState() =>
      _PlacementTestScreenState();
}

class _PlacementTestScreenState extends ConsumerState<PlacementTestScreen> {
  int _index = 0;
  int _score = 0;
  bool _answered = false;
  bool _correct = false;
  bool _showHint = false;
  late Position _pos;
  Move? _lastMove;

  @override
  void initState() {
    super.initState();
    _loadQuestion(0);
  }

  ProficiencyQuestion get _q => kProficiencyQuestions[_index];

  void _loadQuestion(int idx) {
    _index = idx;
    _answered = false;
    _correct = false;
    _showHint = false;
    _lastMove = null;
    _pos = Chess.fromSetup(Setup.parseFen(kProficiencyQuestions[idx].fen));
  }

  void _onMove(Move move) {
    if (_answered || !_pos.isLegal(move)) return;
    final norm = move is NormalMove ? _pos.normalizeMove(move) : move;
    final isRight = _q.acceptedBestUcis.contains(norm.uci.toLowerCase());
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          isRight ? ChessSoundType.correct : ChessSoundType.wrong,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    setState(() {
      _pos = _pos.playUnchecked(norm);
      _lastMove = norm;
      _answered = true;
      _correct = isRight;
      if (isRight) _score++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);

    final gameData = GameData(
      playerSide: _answered ? PlayerSide.none : PlayerSide.white,
      sideToMove: _pos.turn,
      validMoves: _answered ? const {} : makeLegalMoves(_pos),
      fen: _pos.fen,
      kingSquareInCheck:
          _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
      lastMove: _lastMove,
    );

    final shapes = <Shape>{};
    if (_showHint && !_answered) {
      final exp = Move.parse(_q.acceptedBestUcis.first);
      if (exp is NormalMove) {
        shapes.add(Circle(color: AppColors.emerald, orig: exp.from));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'اختبار تحديد المستوى (5 مواقف)' : 'Placement Test (5 Positions)',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boardSize = math
                .min(constraints.maxWidth - 24, constraints.maxHeight * 0.46)
                .clamp(200.0, 420.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinearProgressIndicator(
                        value: (_index + (_answered ? 1 : 0)) /
                            kProficiencyQuestions.length,
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _q.title(isAr),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _q.prompt(isAr),
                        style: TextStyle(color: Theme.of(context).hintColor),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: ChessBoardWrapper(
                          size: boardSize,
                          gameData: gameData,
                          orientation: Side.white,
                          boardTheme: settings.boardTheme,
                          pieceSet: settings.pieceSet,
                          showCoordinates: settings.showCoordinates,
                          shapes: shapes,
                          onMove: (m, {viaDragAndDrop}) => _onMove(m),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_showHint || _answered)
                        Card(
                          color: (_answered
                                  ? (_correct
                                      ? AppColors.emerald
                                      : AppColors.coral)
                                  : AppColors.sky)
                              .withValues(alpha: 0.14),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              _answered
                                  ? _q.explanation(isAr)
                                  : _q.hint(isAr),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (!_answered) ...[
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    setState(() => _showHint = true),
                                icon: const Icon(Icons.lightbulb_outline),
                                label: Text(s.hint),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            flex: 2,
                            child: FilledButton(
                              onPressed: !_answered
                                  ? null
                                  : () {
                                      if (_index <
                                          kProficiencyQuestions.length - 1) {
                                        setState(() => _loadQuestion(_index + 1));
                                      } else {
                                        ref
                                            .read(userStatsProvider.notifier)
                                            .savePlacementResult(score: _score);
                                        final est =
                                            PlacementTestHelper.estimateElo(
                                          _score,
                                        );
                                        showDialog<void>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: Text(
                                              isAr
                                                  ? 'نتيجة تحديد المستوى'
                                                  : 'Placement Result',
                                            ),
                                            content: Text(
                                              isAr
                                                  ? 'أجبت على $_score / 5 بشكل صحيح.\nتصنيفك المبدئي: ~$est Elo'
                                                  : 'You scored $_score / 5.\nEstimated Elo: ~$est',
                                            ),
                                            actions: [
                                              FilledButton(
                                                onPressed: () {
                                                  Navigator.of(ctx).pop();
                                                  Navigator.of(context).pop();
                                                },
                                                child: Text(s.confirm),
                                              ),
                                            ],
                                          ),
                                        );
                                      }
                                    },
                              child: Text(
                                _index < kProficiencyQuestions.length - 1
                                    ? (isAr ? 'التالي' : 'Next')
                                    : (isAr ? 'عرض النتيجة' : 'Finish Test'),
                              ),
                            ),
                          ),
                        ],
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

/// 6-Stage Zero-to-Mastery Learning Roadmap + 90-Day Elo Projection.
class LearningRoadmapScreen extends ConsumerStatefulWidget {
  const LearningRoadmapScreen({super.key});

  @override
  ConsumerState<LearningRoadmapScreen> createState() =>
      _LearningRoadmapScreenState();
}

class _LearningRoadmapScreenState
    extends ConsumerState<LearningRoadmapScreen> {
  int _lessonsPerDay = 2;

  int _currentStageIndex(UserStats stats) {
    final elo = stats.effectiveElo;
    if (elo < 750 && stats.completedLessonIds.length < 4) return 0;
    if (elo < 950 || stats.activeMistakeCardsCount >= 5) return 1;
    if (elo < 1250 && stats.puzzlesSolvedIds.length < 25) return 2;
    if (elo < 1550 && stats.repertoireLinesCount < 10) return 3;
    if (elo < 1850) return 4;
    return 5;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final stats = ref.watch(userStatsProvider);
    final proj = SkillCalibrator.computeEloProjection(
      currentElo: stats.effectiveElo,
      completedItems: stats.completedLessonIds.length,
      totalItems: 162,
      lessonsPerDay: _lessonsPerDay,
    );
    final curIdx = _currentStageIndex(stats);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'خطة التدريب (6 مراحل + توقّع 90 يوماً)' : '6-Stage Plan & 90d Elo',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Card(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        colors: [
                          AppColors.emerald.withValues(alpha: 0.16),
                          AppColors.sky.withValues(alpha: 0.08),
                        ],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.trending_up_rounded,
                              color: AppColors.emeraldNeon,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isAr
                                    ? 'توقّع التقييم خلال 90 يوماً: ~${proj.projectedElo90d} Elo'
                                    : '90-Day Elo Projection: ~${proj.projectedElo90d} Elo',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15.5,
                                ),
                              ),
                            ),
                            FilledButton.tonal(
                              onPressed: () => context.push('/placement'),
                              child: Text(
                                isAr ? 'اختبار المستوى' : 'Placement',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(proj.summary(isAr)),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(
                              isAr
                                  ? 'الدروس يومياً: $_lessonsPerDay'
                                  : 'Sessions/day: $_lessonsPerDay',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Expanded(
                              child: Slider(
                                value: _lessonsPerDay.toDouble(),
                                min: 1,
                                max: 6,
                                divisions: 5,
                                onChanged: (v) =>
                                    setState(() => _lessonsPerDay = v.round()),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < kLearningRoadmapStages.length; i++) ...[
                  _StageCard(
                    stage: kLearningRoadmapStages[i],
                    completed: i < curIdx,
                    isCurrent: i == curIdx,
                    isAr: isAr,
                    onTap: () => context.push(kLearningRoadmapStages[i].actionRoute),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.stage,
    required this.completed,
    required this.isCurrent,
    required this.isAr,
    required this.onTap,
  });

  final LearningStage stage;
  final bool completed;
  final bool isCurrent;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = completed
        ? AppColors.emerald
        : (isCurrent ? AppColors.sky : Theme.of(context).dividerColor);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tone, width: isCurrent ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      stage.title(isAr),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      completed
                          ? (isAr ? 'مكتملة ✓' : 'Done ✓')
                          : stage.targetEloBand,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: completed || isCurrent
                            ? tone
                            : Theme.of(context).hintColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                stage.subtitle(isAr),
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).hintColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                stage.goals(isAr),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: completed ? AppColors.emerald : AppColors.sky,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
