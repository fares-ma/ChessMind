import 'dart:convert';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../account/auto_blunder_service.dart';
import '../account/chess_accounts_service.dart';
import 'placement_and_roadmap.dart';

/// Complete 10-step Diagnostic Placement Assessment:
/// 1) Background & Playing Style questionnaire
/// 2-9) 8 Multi-Domain Chess Positions (Tactics, Openings, Defense, Endgames)
/// 10) Integrated Diagnosis Card (Level, Stage, Strengths, Weaknesses, Coach Decision)
///     -> enters `/train` cleanly via `context.go('/train')` (never black screens!).
class PlacementTestScreen extends ConsumerStatefulWidget {
  const PlacementTestScreen({super.key});

  @override
  ConsumerState<PlacementTestScreen> createState() =>
      _PlacementTestScreenState();
}

class _PlacementTestScreenState extends ConsumerState<PlacementTestScreen> {
  // Phase 0: Style & Experience | Phase 1: Interactive Positions | Phase 2: Integrated Diagnosis
  int _phase = 0;
  // Not "Brand new": that choice skips the board test (see the CTA below),
  // so it must be an explicit pick rather than a silent default.
  PlayerExperienceBand _experience = PlayerExperienceBand.casual;
  PlayerPlayStyle _style = PlayerPlayStyle.balanced;

  int _index = 0;
  final Map<String, bool> _results = {};
  bool _answered = false;
  bool _correct = false;
  bool _showHint = false;
  late Position _pos;
  late Side _initialTurn;
  Move? _lastMove;

  PlacementDiagnosis? _diagnosis;

  @override
  void initState() {
    super.initState();
    _loadQuestion(0);
  }

  ProficiencyQuestion get _q => kProficiencyQuestions[_index];

  /// Leading praise ("Correct!", "ممتاز!") of an explanation, which must not
  /// follow "Not quite —" on a missed answer. Move tokens such as "Nxe5!"
  /// contain digits and are kept.
  static final RegExp _praisePrefix = RegExp(r'^[^!\d#+]{1,24}!\s+');

  static String _bidi(String text, bool isAr) =>
      isAr ? isolateChessNotation(text) : text;

  static String _withoutPraise(String text) =>
      text.replaceFirst(_praisePrefix, '');

  String _neutralTitle(bool isAr) {
    final n = kProficiencyQuestions.length;
    return isAr ? 'الموقف ${_index + 1}/$n' : 'Position ${_index + 1}/$n';
  }

  String _neutralPrompt(bool isAr) {
    final white = _initialTurn == Side.white;
    if (isAr) {
      return white
          ? 'الأبيض يلعب — أوجد أفضل نقلة.'
          : 'الأسود يلعب — أوجد أفضل نقلة.';
    }
    return white
        ? 'White to move — find the best move.'
        : 'Black to move — find the best move.';
  }

  void _loadQuestion(int idx) {
    _index = idx;
    _answered = false;
    _correct = false;
    _showHint = false;
    _lastMove = null;
    _pos = Chess.fromSetup(Setup.parseFen(kProficiencyQuestions[idx].fen));
    _initialTurn = _pos.turn;
  }

  void _onMove(Move move) {
    if (_answered || !_pos.isLegal(move)) return;
    final norm = move is NormalMove ? _pos.normalizeMove(move) : move;
    final isRight = _q.acceptedBestUcis.any(
      (u) => isSameMove(_pos, norm.uci, u),
    );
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
      _results[_q.id] = isRight;
    });
  }

  Future<void> _finishAndDiagnose() async {
    final diag = PlacementTestHelper.evaluateAssessment(
      experience: _experience,
      style: _style,
      positionResults: _results,
    );
    ref.read(userStatsProvider.notifier).savePlacementResult(
          score: diag.correctCount,
          explicitElo: diag.estimatedElo,
        );
    ref
        .read(settingsProvider.notifier)
        .setPreferredFocus(diag.weakestCategory.focusKey);

    // Seed an initial personalized CoachStudyDigest so Guided Chain immediately matches!
    final digest = CoachStudyDigest(
      analyzedGamesCount: 0,
      mistakesCount: math.max(0, diag.totalPositions - diag.correctCount),
      primaryTheme: diag.weakestCategory.digestTheme,
      createdAtIso: DateTime.now().toUtc().toIso8601String(),
    );
    await ref.read(sharedPreferencesProvider).setString(
          'coach_latest_digest_json',
          jsonEncode(digest.toJson()),
        );
    ref.invalidate(accountSyncProvider);

    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    ref
        .read(soundServiceProvider)
        .playVoiceClip(
          'placement_done',
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        )
        .ignore();
    setState(() {
      _diagnosis = diag;
      _phase = 2;
    });
  }

  void _handleSafeExit() {
    if (context.canPop()) {
      context.pop();
    } else if (ref.read(settingsProvider).hasCompletedOnboarding) {
      context.go('/train');
    } else {
      context.go('/onboarding');
    }
  }

  void _startFromZero() {
    ref.read(userStatsProvider.notifier).savePlacementResult(
          score: 0,
          explicitElo: PlayerExperienceBand.absoluteBeginner.baseElo,
        );
    _enterGuidedApp();
  }

  void _enterGuidedApp() {
    ref.read(settingsProvider.notifier).completeOnboarding();
    context.go('/train');
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleSafeExit();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _handleSafeExit,
          ),
          title: Text(
            _phase == 2
                ? (isAr ? 'نتيجة التشخيص المخصّص' : 'Your Diagnostic Result')
                : (isAr
                    ? 'اختبار تحديد المستوى والأسلوب'
                    : 'Level & Style Assessment'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
        ),
        body: SafeArea(
          child: switch (_phase) {
            0 => _buildStylePhase(isAr, theme, muted),
            2 => _buildDiagnosisPhase(isAr, theme, isDark, muted),
            _ => _buildBoardTestPhase(settings, isAr, s, theme, muted),
          },
        ),
      ),
    );
  }

  Widget _buildStylePhase(bool isAr, ThemeData theme, Color muted) {
    final isDark = theme.brightness == Brightness.dark;
    return WideReadingColumn(
      maxWidth: 640,
      horizontalPadding: 20,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(
              value: 0.1,
              minHeight: 7,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 16),
            Text(
              isAr
                  ? 'أخبرنا عن خبرتك وأسلوبك قبل المواقف الـ 8'
                  : 'Tell us your background & style before 8 live positions',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isAr
                  ? 'سنحلّل إجاباتك مع المواقف التفاعلية لنحدّد مرحلتك ومزاياك ونقاط ضعفك وخطة تدريبك بدقة.'
                  : 'We combine your background with 8 board tests across openings, tactics, defense & endgames to build your exact plan.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: muted,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            LotusSectionHeader(
              title: isAr ? '1. ما مدى خبرتك الحالية؟' : '1. Current chess experience',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final band in PlayerExperienceBand.values)
                  ChoiceChip(
                    selected: _experience == band,
                    onSelected: (_) => setState(() => _experience = band),
                    label: Text('${band.label(isAr)} (~${band.baseElo})'),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            LotusSectionHeader(
              title: isAr ? '2. ما الأسلوب الأقرب لطريقة لعبك؟' : '2. Preferred playing style',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final st in PlayerPlayStyle.values)
                  ChoiceChip(
                    selected: _style == st,
                    onSelected: (_) => setState(() => _style = st),
                    label: Text(st.label(isAr)),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.lightSurfaceElevated)
                    .withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                isAr
                    ? 'الاختبار يشمل 8 مواقف قصيرة (تكتيك، افتتاحيات، دفاع، ونهايات) — وبعدها يُعرض تشخيصك الكامل وتدخل خطتك مباشرة.'
                    : 'Includes 8 short positions (Tactics, Openings, Defense, Endgames) followed by your full diagnosis & guided plan.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: muted,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (_experience == PlayerExperienceBand.absoluteBeginner) ...[
              // A brand-new player gets nothing from 8 tactics positions:
              // start the path from the first lesson (same result as the
              // onboarding "learn the rules" path: score 0, ~100 Elo).
              FilledButton.icon(
                onPressed: _startFromZero,
                icon: const Icon(Icons.school_outlined, size: 20),
                label: Text(
                  isAr
                      ? 'ابدأ التعلّم من الدرس الأول'
                      : 'Start learning from the first lesson',
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() => _phase = 1),
                child: Text(
                  isAr
                      ? 'أريد حلّ المواقف الـ 8 على أي حال'
                      : 'Take the 8-position test anyway',
                ),
              ),
            ] else ...[
              FilledButton.icon(
                onPressed: () => setState(() => _phase = 1),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: Text(
                  isAr
                      ? 'ابدأ المواقف الـ 8 الآن'
                      : 'Start 8 Interactive Positions',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _startFromZero,
                icon: const Icon(Icons.school_outlined, size: 19),
                label: Text(
                  isAr
                      ? 'لا أعرف قواعد الشطرنج بعد — ابدأ من الصفر'
                      : "I don't know chess rules yet — Start from 0",
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBoardTestPhase(
    AppSettings settings,
    bool isAr,
    AppStrings s,
    ThemeData theme,
    Color muted,
  ) {
    final gameData = GameData(
      playerSide: _answered
          ? PlayerSide.none
          : (_pos.turn == Side.white ? PlayerSide.white : PlayerSide.black),
      sideToMove: _pos.turn,
      validMoves: _answered ? const {} : makeLegalMoves(_pos),
      fen: _pos.fen,
      kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
      lastMove: _lastMove,
    );

    final shapes = <Shape>{};
    if (_showHint && !_answered) {
      final exp = Move.parse(_q.acceptedBestUcis.first);
      if (exp is NormalMove) {
        shapes.add(Circle(color: AppColors.emerald, orig: exp.from));
      }
    } else if (_answered && !_correct && _lastMove == null) {
      // "I don't know": show the answer on the untouched position.
      final exp = Move.parse(_q.acceptedBestUcis.first);
      if (exp is NormalMove) {
        shapes.add(Arrow(color: AppColors.emerald, orig: exp.from, dest: exp.to));
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final boardSize = math
            .min(constraints.maxWidth - 24, constraints.maxHeight * 0.56)
            .clamp(220.0, 680.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 780,
                minHeight: math.max(0.0, constraints.maxHeight - 32),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: (1 + _index + (_answered ? 1 : 0)) /
                        (kProficiencyQuestions.length + 1),
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        // The themed title/prompt name the tactic ("fork",
                        // "pin on f3") — a diagnostic must not give the
                        // answer away, so they are revealed only after the
                        // attempt (the Hint button still offers the idea).
                        child: Text(
                          _answered ? _bidi(_q.title(isAr), isAr) : _neutralTitle(isAr),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                          ),
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          _q.category.label(isAr),
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _answered ? _bidi(_q.prompt(isAr), isAr) : _neutralPrompt(isAr),
                    style: TextStyle(color: muted, fontSize: 13.5),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: ChessBoardWrapper(
                      size: boardSize,
                      gameData: gameData,
                      orientation: _initialTurn,
                      boardTheme: settings.boardTheme,
                      pieceSet: settings.pieceSet,
                      showCoordinates: settings.showCoordinates,
                      shapes: shapes,
                      onMove: (m, {viaDragAndDrop}) => _onMove(m),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_showHint || _answered)
                    LotusElevatedCard(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            !_answered
                                ? Icons.lightbulb_outline_rounded
                                : (_correct
                                    ? Icons.check_rounded
                                    : Icons.close_rounded),
                            size: 18,
                            color: _answered && _correct
                                ? theme.colorScheme.primary
                                : muted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                          _answered
                              ? (_correct
                                  ? _bidi(_q.explanation(isAr), isAr)
                                  : (isAr
                                      ? 'إجابة غير موفقة — الفكرة الصحيحة: ${_bidi(_withoutPraise(_q.explanation(true)), true)}'
                                      : 'Not quite — best continuation: ${_withoutPraise(_q.explanation(false))}'))
                              : _bidi(_q.hint(isAr), isAr),
                          style: const TextStyle(fontSize: 13.5, height: 1.45),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (!_answered) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() => _showHint = true),
                            icon: const Icon(Icons.lightbulb_outline, size: 18),
                            label: Text(s.hint),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextButton(
                            onPressed: () {
                              setState(() {
                                _answered = true;
                                _correct = false;
                                _results[_q.id] = false;
                              });
                            },
                            child: Text(isAr ? 'لا أعرف' : 'Skip'),
                          ),
                        ),
                      ],
                      if (_answered)
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              if (_index < kProficiencyQuestions.length - 1) {
                                setState(() => _loadQuestion(_index + 1));
                              } else {
                                _finishAndDiagnose();
                              }
                            },
                            icon: Icon(
                              _index < kProficiencyQuestions.length - 1
                                  ? Icons.arrow_forward_rounded
                                  : Icons.check_rounded,
                              size: 19,
                            ),
                            label: Text(
                              _index < kProficiencyQuestions.length - 1
                                  ? (isAr ? 'الموقف التالي' : 'Next Position')
                                  : (isAr
                                      ? 'تحليل نتيجتي وبناء خطتي'
                                      : 'Analyze Result & Build Plan'),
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
    );
  }

  Widget _buildDiagnosisPhase(
    bool isAr,
    ThemeData theme,
    bool isDark,
    Color muted,
  ) {
    final diag = _diagnosis!;
    return WideReadingColumn(
      maxWidth: 640,
      horizontalPadding: 20,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 36),
        children: [
          LotusElevatedCard(
            padding: const EdgeInsets.all(20),
            radius: 22,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr
                                ? 'مستواك: Elo ${diag.estimatedElo}'
                                : 'Calibrated Level: Elo ${diag.estimatedElo}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isAr
                                ? 'المرحلة ${diag.recommendedStage} من 14 • ${diag.correctCount}/${diag.totalPositions} صحيحة • ${diag.style.label(true)}'
                                : 'Stage ${diag.recommendedStage} of 14 • ${diag.correctCount}/${diag.totalPositions} solved • ${diag.style.label(false)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.check_rounded,
                      color: theme.colorScheme.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        diag.strengthNote(isAr),
                        style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.circle_outlined,
                      color: muted,
                      size: 14,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        diag.weaknessNote(isAr),
                        style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (isDark
                            ? AppColors.darkSurfaceElevated
                            : AppColors.lightSurfaceElevated)
                        .withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    diag.coachDecision(isAr),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _enterGuidedApp,
            icon: const Icon(Icons.play_arrow_rounded, size: 22),
            label: Text(
              isAr ? 'ابدأ خطتي المتكاملة الآن' : 'Enter My Guided Plan Now',
            ),
          ),
        ],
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
        leading: const LotusBackOrHomeButton(),
        title: Text(
          isAr ? 'خطة التدريب' : 'Training plan',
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
                LotusElevatedCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.trending_up_rounded,
                              color: Theme.of(context).colorScheme.primary,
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
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(proj.summary(isAr)),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () => context.push('/placement'),
                            child: Text(
                              isAr ? 'اختبار المستوى' : 'Placement test',
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                isAr
                                    ? 'الدروس يومياً: $_lessonsPerDay'
                                    : 'Sessions/day: $_lessonsPerDay',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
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
                const SizedBox(height: 14),
                for (var i = 0; i < kLearningRoadmapStages.length; i++) ...[
                  _StageCard(
                    stage: kLearningRoadmapStages[i],
                    completed: i < curIdx,
                    isCurrent: i == curIdx,
                    isAr: isAr,
                    onTap: () {
                      final route = kLearningRoadmapStages[i].actionRoute;
                      if (route == '/games' ||
                          route == '/review' ||
                          route == '/puzzles' ||
                          route == '/play' ||
                          route == '/train') {
                        context.go(route == '/review' ? '/games' : route);
                      } else {
                        context.push(route);
                      }
                    },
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
    final tone = isCurrent
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).dividerColor;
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
                    child: Text(
                      completed
                          ? (isAr ? 'مكتملة' : 'Done')
                          : stage.targetEloBand,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                stage.subtitle(isAr),
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 6),
              Text(
                stage.goals(isAr),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
