import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../train/mistake_flashcards_service.dart';
import 'auto_blunder_service.dart';
import 'chess_accounts_service.dart';
import 'player_calibration_service.dart';

/// Unified handle matcher used across Review, Analytics, and Guided Coach so
/// multi-account stats (Lichess + Chess.com) always agree 100%.
bool matchesPlayerHandles(String playerName, Set<String> handles) {
  final lower = playerName.trim().toLowerCase();
  if (lower.isEmpty) return false;
  if (lower == 'you' || lower == 'أنت') return true;
  for (final h in handles) {
    final clean = h.trim().toLowerCase();
    if (clean.isNotEmpty && lower == clean) return true;
  }
  return false;
}

/// Returns `'win'`, `'loss'`, `'draw'`, or `null` from the player's perspective
/// across any linked Lichess / Chess.com handle or local game.
String? resolvePlayerOutcome(SavedGame game, Set<String> handles) {
  final res = game.result.trim();
  if (res == '1/2-1/2') return 'draw';
  if (res != '1-0' && res != '0-1') return null;

  final isWhite = matchesPlayerHandles(game.white, handles);
  final isBlack = matchesPlayerHandles(game.black, handles);
  if (isWhite && !isBlack) {
    return res == '1-0' ? 'win' : 'loss';
  }
  if (isBlack && !isWhite) {
    return res == '0-1' ? 'win' : 'loss';
  }
  // If neither handle matched (e.g., local PGN or single-side unknown), treat White as user only for local AI games.
  if (game.mode == 'ai' || game.mode == 'local') {
    return res == '1-0' ? 'win' : 'loss';
  }
  return null;
}

/// One decisive, ordered step inside the player's connected Daily Guided Chain.
class GuidedMissionStep {
  const GuidedMissionStep({
    required this.id,
    required this.stepNumber,
    required this.titleAr,
    required this.titleEn,
    required this.reasonAr,
    required this.reasonEn,
    required this.ctaAr,
    required this.ctaEn,
    required this.completed,
    required this.locked,
    this.targetGameId,
    this.puzzleTheme,
    this.stageNumber,
    this.openingName,
  });

  final String id; // 'review_game' | 'fix_mistakes' | 'tactical_drills' | 'guided_lesson' | 'weak_opening'
  final int stepNumber;
  final String titleAr;
  final String titleEn;
  final String reasonAr;
  final String reasonEn;
  final String ctaAr;
  final String ctaEn;
  final bool completed;
  final bool locked;
  final String? targetGameId;
  final String? puzzleTheme;
  final int? stageNumber;
  final String? openingName;

  String title(bool isAr) => isAr ? titleAr : titleEn;
  String reason(bool isAr) => isAr ? reasonAr : reasonEn;
  String cta(bool isAr) => isAr ? ctaAr : ctaEn;
}

/// Complete executive diagnosis & mandatory guided chain computed automatically
/// from the player's real games, mistakes, Elo, and linked accounts.
class PlayerGuidedPlan {
  const PlayerGuidedPlan({
    required this.effectiveElo,
    required this.recommendedStage,
    required this.analyzedGamesCount,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.primaryWeaknessTheme,
    required this.strengthsAr,
    required this.strengthsEn,
    required this.weaknessesAr,
    required this.weaknessesEn,
    required this.coachDecisionAr,
    required this.coachDecisionEn,
    required this.priorityGames,
    required this.steps,
    this.strongestOpeningName,
    this.strongestOpeningWinRate,
    this.weakestOpeningName,
    this.weakestOpeningWinRate,
  });

  final int effectiveElo;
  final int recommendedStage;
  final int analyzedGamesCount;
  final int wins;
  final int draws;
  final int losses;
  final String primaryWeaknessTheme;
  final List<String> strengthsAr;
  final List<String> strengthsEn;
  final List<String> weaknessesAr;
  final List<String> weaknessesEn;
  final String coachDecisionAr;
  final String coachDecisionEn;
  final List<SavedGame> priorityGames;
  final List<GuidedMissionStep> steps;
  final String? strongestOpeningName;
  final double? strongestOpeningWinRate;
  final String? weakestOpeningName;
  final double? weakestOpeningWinRate;

  int get completedStepsCount => steps.where((s) => s.completed).length;
  bool get allStepsDone => steps.isNotEmpty && completedStepsCount == steps.length;

  GuidedMissionStep? get nextRequiredStep {
    for (final s in steps) {
      if (!s.completed) return s;
    }
    return null;
  }

  List<String> strengths(bool isAr) => isAr ? strengthsAr : strengthsEn;
  List<String> weaknesses(bool isAr) => isAr ? weaknessesAr : weaknessesEn;
  String coachDecision(bool isAr) => isAr ? coachDecisionAr : coachDecisionEn;

  static String _todayKey() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static PlayerGuidedPlan build({
    required UserStats stats,
    required AppSettings settings,
    required CoachStudyDigest? digest,
    required Set<String> doneStepIdsToday,
  }) {
    final handles = <String>{
      if (settings.lichessUsername.trim().isNotEmpty)
        settings.lichessUsername.trim(),
      if (settings.chessComUsername.trim().isNotEmpty)
        settings.chessComUsername.trim(),
    };

    final effectiveElo = stats.effectiveElo;
    final recommendedStage =
        PlayerCalibrationService.recommendedChapterIndexForElo(effectiveElo) + 1;

    final savedGames = stats.savedGames;
    var wins = 0;
    var draws = 0;
    var losses = 0;
    for (final g in savedGames) {
      final outcome = resolvePlayerOutcome(g, handles);
      if (outcome == 'win') {
        wins++;
      } else if (outcome == 'draw') {
        draws++;
      } else if (outcome == 'loss') {
        losses++;
      }
    }

    // Compute real opening stats using unified multi-account handles
    final opMap = <String, ({int games, int wins})>{};
    final opRe = RegExp(r'\[Opening\s+"([^"]+)"\]');
    final ecoUrlRe = RegExp(r'\[ECOUrl\s+"([^"]+)"\]');
    final ecoRe = RegExp(r'\[ECO\s+"([^"]+)"\]');
    for (final g in savedGames) {
      final out = resolvePlayerOutcome(g, handles);
      if (out == null) continue;
      final m = opRe.firstMatch(g.pgn);
      var rawOp = m?.group(1)?.trim() ?? '';
      if (rawOp.isEmpty || rawOp == '?' || rawOp.toLowerCase() == 'unknown') {
        final ecoUrl = ecoUrlRe.firstMatch(g.pgn)?.group(1)?.trim() ?? '';
        if (ecoUrl.isNotEmpty) {
          final slug = ecoUrl.split('/').last.split('?').first;
          rawOp = slug
              .replaceAll('-', ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
        }
      }
      if (rawOp.isEmpty || rawOp == '?' || rawOp.toLowerCase() == 'unknown') {
        final eco = ecoRe.firstMatch(g.pgn)?.group(1)?.trim() ?? '';
        if (eco.isNotEmpty && eco != '?') rawOp = eco;
      }
      if (rawOp.isEmpty || rawOp.toLowerCase() == 'unknown') continue;
      final shortOp = rawOp.split(':').first.trim();
      final prev = opMap[shortOp] ?? (games: 0, wins: 0);
      opMap[shortOp] = (
        games: prev.games + 1,
        wins: prev.wins + (out == 'win' ? 1 : 0),
      );
    }

    ({String name, int games, double winRate})? strongestOp;
    ({String name, int games, double winRate})? weakestOp;
    if (opMap.isNotEmpty) {
      final allOps = opMap.entries
          .map(
            (e) => (
              name: e.key,
              games: e.value.games,
              winRate: e.value.games > 0 ? (e.value.wins * 100.0 / e.value.games) : 0.0,
            ),
          )
          .toList(growable: false);
      final qualified = allOps.where((o) => o.games >= 2).toList(growable: false);
      final pool = qualified.isNotEmpty ? qualified : allOps;
      final byWin = List.of(pool)..sort((a, b) => b.winRate.compareTo(a.winRate));
      strongestOp = byWin.first;
      weakestOp = byWin.last;
      if (strongestOp.name == weakestOp.name && byWin.length == 1) {
        if (strongestOp.winRate >= 50) {
          weakestOp = null;
        } else {
          strongestOp = null;
        }
      }
    }

    // Pick top 3 priority games to review automatically (losses with >= 14 moves first, then longest games)
    final lossCandidates = <SavedGame>[];
    final otherCandidates = <SavedGame>[];
    for (final g in savedGames) {
      if (g.pgn.trim().isEmpty || g.moveCount < 8) continue;
      final out = resolvePlayerOutcome(g, handles);
      if (out == 'loss') {
        lossCandidates.add(g);
      } else {
        otherCandidates.add(g);
      }
    }
    final priorityGames = <SavedGame>[
      ...lossCandidates.take(3),
      if (lossCandidates.length < 3)
        ...otherCandidates.take(3 - lossCandidates.length),
    ];

    // Primary weakness theme from digest or active mistake cards
    String primaryTheme = digest?.primaryTheme ?? '';
    if (primaryTheme.isEmpty && stats.mistakeCards.isNotEmpty) {
      final counts = <String, int>{};
      for (final c in stats.mistakeCards.values) {
        if (c.deleted || c.bucket == MistakeBucket.mastered) continue;
        final lowerExp = c.explanationEn.toLowerCase();
        final inferred = lowerExp.contains('mate')
            ? 'mateIn1'
            : lowerExp.contains('fork')
                ? 'fork'
                : lowerExp.contains('pin')
                    ? 'pin'
                    : lowerExp.contains('endgame')
                        ? 'endgame'
                        : 'hangingPiece';
        counts[inferred] = (counts[inferred] ?? 0) + 1;
      }
      if (counts.isNotEmpty) {
        final top = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        primaryTheme = top.first.key;
      }
    }
    if (primaryTheme.isEmpty) {
      primaryTheme = effectiveElo < 1100 ? 'hangingPiece' : 'fork';
    }

    final themeAr = CoachStudyDigest.themeLabelAr(primaryTheme);
    final themeEn = CoachStudyDigest.themeLabelEn(primaryTheme);

    // Build Strengths (مزاياك)
    final strengthsAr = <String>[];
    final strengthsEn = <String>[];
    final decidedTotal = wins + draws + losses;
    if (decidedTotal >= 3) {
      final winPct = (wins * 100 / decidedTotal).round();
      if (winPct >= 50) {
        strengthsAr.add('معدل فوز قوي ($winPct%) في آخر $decidedTotal مباراة ($wins فوز).');
        strengthsEn.add('Strong win rate ($winPct%) across your last $decidedTotal games ($wins wins).');
      } else {
        strengthsAr.add('استمرارية ممتازة في اللعب ($decidedTotal مباراة محلّلة لضبط مستواك بدقة).');
        strengthsEn.add('Consistent play volume ($decidedTotal analyzed games calibrating your plan).');
      }
    }
    if (strongestOp != null) {
      strengthsAr.add(
        'أقوى افتتاحياتك: «${strongestOp.name}» بنسبة فوز ${strongestOp.winRate.round()}% (${strongestOp.games} مباريات).',
      );
      strengthsEn.add(
        'Strongest opening: "${strongestOp.name}" at ${strongestOp.winRate.round()}% win rate (${strongestOp.games} games).',
      );
    }
    if (stats.puzzlesSolvedIds.length >= 5 || stats.completedLessonIds.isNotEmpty) {
      strengthsAr.add(
        'انضباط تدريبي جيد: ${stats.completedLessonIds.length} درس مكتمل و${stats.puzzlesSolvedIds.length} لغز محلول.',
      );
      strengthsEn.add(
        'Solid training momentum: ${stats.completedLessonIds.length} lessons and ${stats.puzzlesSolvedIds.length} puzzles solved.',
      );
    }
    if (strengthsAr.isEmpty) {
      strengthsAr.add('مستواك المضبوط حالياً Elo $effectiveElo (المرحلة $recommendedStage من 14).');
      strengthsEn.add('Calibrated level: Elo $effectiveElo (Stage $recommendedStage of 14).');
    }

    // Build Weaknesses (عيوبك)
    final weaknessesAr = <String>[];
    final weaknessesEn = <String>[];
    final activeMistakes = stats.activeMistakeCardsCount;
    if (activeMistakes > 0) {
      weaknessesAr.add('رصدنا $activeMistakes خطأ متكرر من مبارياتك — أبرزها في «$themeAr».');
      weaknessesEn.add('Detected $activeMistakes recurring mistakes — primarily "$themeEn".');
    } else {
      weaknessesAr.add('التركيز التكتيكي المطلوب لرفع مستواك الآن: «$themeAr».');
      weaknessesEn.add('Primary tactical focus to raise your rating now: "$themeEn".');
    }
    if (weakestOp != null && weakestOp.winRate < 55) {
      weaknessesAr.add(
        'أضعف افتتاحياتك: «${weakestOp.name}» (${weakestOp.winRate.round()}% فوز فقط من ${weakestOp.games} مباريات).',
      );
      weaknessesEn.add(
        'Weakest opening: "${weakestOp.name}" (only ${weakestOp.winRate.round()}% win rate in ${weakestOp.games} games).',
      );
    }
    final actualLossCount = math.min(3, lossCandidates.length);
    if (actualLossCount > 0) {
      weaknessesAr.add('لديك $actualLossCount مباريات خاسرة حاسمة لم تُراجع بعد.');
      weaknessesEn.add('You have $actualLossCount instructive losses awaiting review.');
    } else if (priorityGames.isNotEmpty) {
      weaknessesAr.add('لديك ${priorityGames.length} مباريات تعليمية جاهزة للمراجعة.');
      weaknessesEn.add('You have ${priorityGames.length} instructive games awaiting review.');
    }

    // Executive Coach Decision (قرار حاسم وليس مجرد اقتراح)
    final coachDecisionAr = activeMistakes > 0
        ? 'قرار المدرب لك اليوم: نبدأ فوراً بمراجعة أهم خسارة وتصحيح أخطاء «$themeAr»، ثم نكمل درسك المقرّر في المرحلة $recommendedStage.'
        : 'قرار المدرب لك اليوم: اتبع الخطوات الـ 4 بالترتيب — ابدأ بتدريب «$themeAr» ثم درسك في المرحلة $recommendedStage لرفع تقييمك فوق ${effectiveElo + 100}.';
    final coachDecisionEn = activeMistakes > 0
        ? 'Coach’s plan for today: fix "$themeEn" mistakes from your real games first, then complete your assigned Stage $recommendedStage lesson.'
        : 'Coach’s plan for today: follow these 4 steps in order — drill "$themeEn" then finish your Stage $recommendedStage lesson to push past ${effectiveElo + 100}.';

    // Build ordered 4-step Mandatory Guided Chain
    final rawSteps = <({
      String id,
      String titleAr,
      String titleEn,
      String reasonAr,
      String reasonEn,
      String ctaAr,
      String ctaEn,
      String? targetGameId,
      String? puzzleTheme,
      int? stageNumber,
      String? openingName,
    })>[];

    // Step 1: Review priority game OR fix mistake cards
    if (activeMistakes > 0) {
      rawSteps.add((
        id: 'fix_mistakes',
        titleAr: 'صحّح أخطاء مبارياتك ($activeMistakes بطاقات)',
        titleEn: 'Fix your real-game mistakes ($activeMistakes cards)',
        reasonAr: 'مقرّر أولاً: تصحيح الفرص الضائعة في «$themeAr» من مبارياتك الحقيقية.',
        reasonEn: 'Mandatory first: repair missed "$themeEn" tactics from your own games.',
        ctaAr: 'صحّح الأخطاء الآن',
        ctaEn: 'Fix Mistakes Now',
        targetGameId: null,
        puzzleTheme: null,
        stageNumber: null,
        openingName: null,
      ));
    } else if (priorityGames.isNotEmpty) {
      final topGame = priorityGames.first;
      rawSteps.add((
        id: 'review_game',
        titleAr: 'راجع مباراتك الحاسمة (${topGame.white} ضد ${topGame.black})',
        titleEn: 'Review key game (${topGame.white} vs ${topGame.black})',
        reasonAr: 'مقرّر أولاً: تحليل أهم لحظة انقلاب في آخر خسارة لك لتفادي تكرارها.',
        reasonEn: 'Mandatory first: inspect the turning point in your most instructive game.',
        ctaAr: 'ابدأ المراجعة الآن',
        ctaEn: 'Review Game Now',
        targetGameId: topGame.id,
        puzzleTheme: null,
        stageNumber: null,
        openingName: null,
      ));
    } else {
      rawSteps.add((
        id: 'play_calibration',
        titleAr: 'العب مباراة تقييم أو اربط حسابك',
        titleEn: 'Play 1 game or link your account',
        reasonAr: 'مقرّر أولاً: ليرصد المدرب أخطاءك الحقيقية ويبني خطتك الشخصية.',
        reasonEn: 'Mandatory first: so the coach can detect your real mistakes & strengths.',
        ctaAr: 'العب الآن',
        ctaEn: 'Play Now',
        targetGameId: null,
        puzzleTheme: null,
        stageNumber: null,
        openingName: null,
      ));
    }

    // Step 2: Targeted Puzzles matched automatically to the player's actual weakness
    rawSteps.add((
      id: 'tactical_drills',
      titleAr: 'ألغاز موجّهة: $themeAr',
      titleEn: 'Targeted Puzzles: $themeEn',
      reasonAr: 'تم اختيار هذا الموضوع تلقائياً لعلاج أكبر نقطة ضعف في أدائك الحالي.',
      reasonEn: 'Automatically locked to your #1 detected tactical weakness.',
      ctaAr: 'ابدأ الألغاز الموجّهة',
      ctaEn: 'Start Targeted Puzzles',
      targetGameId: null,
      puzzleTheme: primaryTheme,
      stageNumber: null,
      openingName: null,
    ));

    // Step 3: Assigned Course Lesson at calibrated stage
    rawSteps.add((
      id: 'guided_lesson',
      titleAr: 'درسك المقرّر — المرحلة $recommendedStage',
      titleEn: 'Assigned Lesson — Stage $recommendedStage',
      reasonAr: 'مختار تلقائياً حسب مستواك (Elo $effectiveElo) لتطوير فهمك الاستراتيجي.',
      reasonEn: 'Auto-assigned for your Elo $effectiveElo track to build strategic mastery.',
      ctaAr: 'ابدأ الدرس المقرّر',
      ctaEn: 'Start Assigned Lesson',
      targetGameId: null,
      puzzleTheme: null,
      stageNumber: recommendedStage,
      openingName: null,
    ));

    // Step 4: Weakest opening OR daily opening drill
    final weakOpName = weakestOp?.name ?? digest?.weakestOpeningName;
    rawSteps.add((
      id: 'weak_opening',
      titleAr: weakOpName != null
          ? 'قوِّ افتتاحية «$weakOpName»'
          : 'تثبيت ترسانة الافتتاحيات',
      titleEn: weakOpName != null
          ? 'Strengthen "$weakOpName"'
          : 'Drill your Opening Repertoire',
      reasonAr: weakOpName != null
          ? 'نتائجك في هذه الافتتاحية تحتاج رفعاً فورياً عبر التدريب المكرّر.'
          : 'مراجعة سريعة لترسانتك حتى لا تخرج عن النظرية في أول 10 نقلات.',
      reasonEn: weakOpName != null
          ? 'Your win rate in this opening needs an immediate boost.'
          : 'Quick spaced-repetition drill to stay sharp in the first 10 moves.',
      ctaAr: 'تدرّب على الافتتاح',
      ctaEn: 'Drill Opening',
      targetGameId: null,
      puzzleTheme: null,
      stageNumber: null,
      openingName: weakOpName,
    ));

    // Enforce sequential chain locking when Auto-Pilot Guided Mode is ON.
    // If Step 1 transitions dynamically from 'fix_mistakes' to 'review_game'
    // after the user repairs their mistakes mid-day, preserve Step 1 completion
    // so Steps 2-4 do not re-lock.
    final steps = <GuidedMissionStep>[];
    var previousCompleted = true;
    for (var i = 0; i < rawSteps.length; i++) {
      final r = rawSteps[i];
      final done = doneStepIdsToday.contains(r.id) ||
          (i == 0 &&
              (doneStepIdsToday.contains('fix_mistakes') ||
                  doneStepIdsToday.contains('review_game')));
      final locked = settings.autoCoachEnabled && !done && !previousCompleted;
      steps.add(
        GuidedMissionStep(
          id: r.id,
          stepNumber: i + 1,
          titleAr: r.titleAr,
          titleEn: r.titleEn,
          reasonAr: r.reasonAr,
          reasonEn: r.reasonEn,
          ctaAr: r.ctaAr,
          ctaEn: r.ctaEn,
          completed: done,
          locked: locked,
          targetGameId: r.targetGameId,
          puzzleTheme: r.puzzleTheme,
          stageNumber: r.stageNumber,
          openingName: r.openingName,
        ),
      );
      previousCompleted = done;
    }

    return PlayerGuidedPlan(
      effectiveElo: effectiveElo,
      recommendedStage: recommendedStage,
      analyzedGamesCount: savedGames.length,
      wins: wins,
      draws: draws,
      losses: losses,
      primaryWeaknessTheme: primaryTheme,
      strengthsAr: strengthsAr,
      strengthsEn: strengthsEn,
      weaknessesAr: weaknessesAr,
      weaknessesEn: weaknessesEn,
      coachDecisionAr: coachDecisionAr,
      coachDecisionEn: coachDecisionEn,
      priorityGames: priorityGames,
      steps: steps,
      strongestOpeningName: strongestOp?.name,
      strongestOpeningWinRate: strongestOp?.winRate,
      weakestOpeningName: weakOpName,
      weakestOpeningWinRate: weakestOp?.winRate ?? digest?.weakestOpeningWinRate,
    );
  }

  static String get todayStorageKey => 'guided_chain_done_${_todayKey()}';
}

class GuidedChainProgressNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getStringList(PlayerGuidedPlan.todayStorageKey) ?? const [];
    return raw.toSet();
  }

  Future<void> markDone(String stepId) async {
    if (state.contains(stepId)) return;
    final next = {...state, stepId};
    state = next;
    await ref
        .read(sharedPreferencesProvider)
        .setStringList(PlayerGuidedPlan.todayStorageKey, next.toList());
  }

  Future<void> resetToday() async {
    state = const {};
    await ref
        .read(sharedPreferencesProvider)
        .remove(PlayerGuidedPlan.todayStorageKey);
  }
}

final guidedChainProgressProvider =
    NotifierProvider<GuidedChainProgressNotifier, Set<String>>(
      GuidedChainProgressNotifier.new,
    );

/// Always-up-to-date guided diagnosis & ordered daily mission chain.
final playerGuidedPlanProvider = Provider<PlayerGuidedPlan>((ref) {
  final stats = ref.watch(userStatsProvider);
  final settings = ref.watch(settingsProvider);
  final digest = ref.watch(accountSyncProvider.select((s) => s.latestDigest));
  final doneToday = ref.watch(guidedChainProgressProvider);
  return PlayerGuidedPlan.build(
    stats: stats,
    settings: settings,
    digest: digest,
    doneStepIdsToday: doneToday,
  );
});
