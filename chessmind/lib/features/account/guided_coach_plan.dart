import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/coach/coach_text.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/eco_database_loader.dart';
import '../../data/puzzle_theme_catalog.dart';
import '../openings/openings_controller.dart';
import '../openings/training/flash_session.dart';
import '../puzzles/puzzle_progress_store.dart';
import '../review/mistake_review_schedule.dart';
import '../review/online_import_service.dart';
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
          rawOp = OnlineImportService.cleanOpeningName(slug);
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

    String arGames(int n) => switch (n) {
          1 => 'مباراة واحدة',
          2 => 'مباراتين',
          >= 3 && <= 10 => '$n مباريات',
          _ => '$n مباراة',
        };
    String arMistakes(int n) => switch (n) {
          1 => 'خطأ واحد متكرر',
          2 => 'خطأين متكررين',
          >= 3 && <= 10 => '$n أخطاء متكررة',
          _ => '$n خطأً متكرراً',
        };
    String arCards(int n) => switch (n) {
          1 => 'بطاقة واحدة',
          2 => 'بطاقتان',
          >= 3 && <= 10 => '$n بطاقات',
          _ => '$n بطاقة',
        };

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
        'أقوى افتتاحياتك: «${strongestOp.name}» بنسبة فوز ${strongestOp.winRate.round()}% (${arGames(strongestOp.games)}).',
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
      weaknessesAr.add('رصدنا ${arMistakes(activeMistakes)} من مبارياتك — أبرزها في «$themeAr».');
      weaknessesEn.add('Detected $activeMistakes recurring mistakes — primarily "$themeEn".');
    } else {
      weaknessesAr.add('التركيز التكتيكي المطلوب لرفع مستواك الآن: «$themeAr».');
      weaknessesEn.add('Primary tactical focus to raise your rating now: "$themeEn".');
    }
    if (weakestOp != null && weakestOp.winRate < 55) {
      weaknessesAr.add(
        'أضعف افتتاحياتك: «${weakestOp.name}» (${weakestOp.winRate.round()}% فوز فقط من ${arGames(weakestOp.games)}).',
      );
      weaknessesEn.add(
        'Weakest opening: "${weakestOp.name}" (only ${weakestOp.winRate.round()}% win rate in ${weakestOp.games} games).',
      );
    }
    final actualLossCount = math.min(3, lossCandidates.length);
    if (actualLossCount > 0) {
      weaknessesAr.add('لديك ${arGames(actualLossCount)} خاسرة حاسمة لم تُراجع بعد.');
      weaknessesEn.add('You have $actualLossCount instructive losses awaiting review.');
    } else if (priorityGames.isNotEmpty) {
      weaknessesAr.add('لديك ${arGames(priorityGames.length)} تعليمية جاهزة للمراجعة.');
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
        titleAr: 'صحّح أخطاء مبارياتك (${arCards(activeMistakes)})',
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
          : 'تثبيت افتتاحياتك',
      titleEn: weakOpName != null
          ? 'Strengthen "$weakOpName"'
          : 'Drill your Opening Repertoire',
      reasonAr: weakOpName != null
          ? 'نتائجك في هذه الافتتاحية تحتاج رفعاً فورياً عبر التدريب المكرّر.'
          : 'مراجعة سريعة لافتتاحياتك حتى لا تخرج عن النظرية في أول 10 نقلات.',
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

// ===========================================================================
// Daily 10-minute plan: about three short steps picked from the player's
// weaknesses (due mistake cards, weakest puzzle theme, due opening positions,
// next lesson). The choice is frozen for the day; completion reuses the
// guided chain marks (fix_mistakes / weak_opening / guided_lesson) plus the
// per-theme puzzle results.
// ===========================================================================

/// Puzzles of the weak theme that complete the puzzle step.
const int kDailyPlanPuzzleTarget = 3;

/// One frozen step of today's plan.
class DailyPlanSpec {
  const DailyPlanSpec({
    required this.id,
    this.count = 0,
    this.theme,
    this.baseAttempts = 0,
    this.dataDriven = false,
    this.attempts = 0,
    this.solved = 0,
  });

  /// 'mistakes' | 'puzzles' | 'openings' | 'lesson'.
  final String id;

  /// Due cards / positions when the plan was made.
  final int count;

  /// Puzzle theme (catalog id) for the puzzle step.
  final String? theme;

  /// Attempts of [theme] when the plan was made (progress baseline).
  final int baseAttempts;

  /// The theme was chosen from enough results (not a starter suggestion).
  final bool dataDriven;
  final int attempts;
  final int solved;

  int get minutes => switch (id) {
        'mistakes' => 3,
        'puzzles' => 4,
        'openings' => 3,
        _ => 3,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': count,
        if (theme != null) 'theme': theme,
        'base': baseAttempts,
        'data': dataDriven,
        'a': attempts,
        's': solved,
      };

  static DailyPlanSpec? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String ||
        !const {'mistakes', 'puzzles', 'openings', 'lesson'}.contains(id)) {
      return null;
    }
    int n(Object? v) => v is int ? v : 0;
    return DailyPlanSpec(
      id: id,
      count: n(raw['n']),
      theme: raw['theme'] is String ? raw['theme'] as String : null,
      baseAttempts: n(raw['base']),
      dataDriven: raw['data'] == true,
      attempts: n(raw['a']),
      solved: n(raw['s']),
    );
  }
}

/// A step of today's plan with its live completion.
class DailyPlanStep {
  const DailyPlanStep({
    required this.spec,
    required this.done,
    this.progress = 0,
  });

  final DailyPlanSpec spec;
  final bool done;

  /// Puzzles of the theme played today (puzzle step only).
  final int progress;

  String get id => spec.id;
  int get minutes => spec.minutes;

  String title(AppSettings s) {
    switch (spec.id) {
      case 'mistakes':
        final n = math.min(spec.count, 5);
        return coachText(
          s,
          fusha: 'راجع $n من بطاقات أخطائك المستحقة',
          egy: 'راجع $n من كروت غلطاتك اللي معادها جه',
          en: 'Review $n of your due mistake cards',
        );
      case 'puzzles':
        final t = spec.theme ?? 'fork';
        return coachText(
          s,
          fusha: 'حلّ $kDailyPlanPuzzleTarget ألغاز «${puzzleThemeTitle(t, true)}»',
          egy: 'حل $kDailyPlanPuzzleTarget ألغاز «${puzzleThemeTitle(t, true)}»',
          en: 'Solve $kDailyPlanPuzzleTarget "${puzzleThemeTitle(t, false)}" puzzles',
        );
      case 'openings':
        return coachText(
          s,
          fusha: 'راجع مواقف الافتتاح المستحقة (${spec.count})',
          egy: 'راجع مواقف الافتتاح اللي معادها جه (${spec.count})',
          en: 'Review your due opening positions (${spec.count})',
        );
      default:
        return coachText(
          s,
          fusha: 'أكمل درساً واحداً من مسارك',
          egy: 'كمّل درس واحد من مسارك',
          en: 'Finish one lesson of your course',
        );
    }
  }

  /// Why this step — only what the data shows.
  String reason(AppSettings s) {
    switch (spec.id) {
      case 'mistakes':
        return coachText(
          s,
          fusha: 'أخطاء من مبارياتك حان موعد مراجعتها.',
          egy: 'غلطات من ماتشاتك وجه وقت مراجعتها.',
          en: 'Mistakes from your own games that are due for review.',
        );
      case 'puzzles':
        if (!spec.dataDriven) {
          return coachText(
            s,
            fusha: 'لا توجد نتائج كافية بعد لتحديد أضعف موضوع؛ هذا موضوع أساسي للبدء.',
            egy: 'لسه مفيش نتايج كفاية نعرف منها أضعف موضوع؛ ده موضوع أساسي نبدأ بيه.',
            en: 'Not enough results yet to find your weakest theme; this is a core theme to start with.',
          );
        }
        final pct = spec.attempts == 0 ? 0 : (spec.solved * 100 / spec.attempts).round();
        return coachText(
          s,
          fusha: 'أضعف موضوع في نتائجك: حللت $pct% من ${spec.attempts} محاولة.',
          egy: 'أضعف موضوع في نتايجك: حلّيت $pct% من ${spec.attempts} محاولة.',
          en: 'Your weakest theme so far: $pct% solved in ${spec.attempts} attempts.',
        );
      case 'openings':
        return coachText(
          s,
          fusha: 'مواقف من افتتاحياتك حان موعد مراجعتها حتى لا تنساها.',
          egy: 'مواقف من افتتاحياتك جه وقت مراجعتها عشان ما تنساهاش.',
          en: 'Positions from your repertoire that are due, so you do not forget them.',
        );
      default:
        return coachText(
          s,
          fusha: 'خطوة جديدة في المسار.',
          egy: 'خطوة جديدة في المسار.',
          en: 'The next step of your course.',
        );
    }
  }
}

class DailyTenPlan {
  const DailyTenPlan(this.steps);

  final List<DailyPlanStep> steps;

  int get totalMinutes => steps.fold(0, (a, s) => a + s.minutes);
  int get doneCount => steps.where((s) => s.done).length;
  bool get allDone => steps.isNotEmpty && doneCount == steps.length;
  int get remainingMinutes =>
      steps.where((s) => !s.done).fold(0, (a, s) => a + s.minutes);

  /// Gentle one-line reminder for the training tools sheet.
  String reminder(AppSettings s) {
    if (allDone) {
      return coachText(
        s,
        fusha: 'أنهيت خطة اليوم.',
        egy: 'خلّصت خطة النهارده.',
        en: 'Today\'s plan is done.',
      );
    }
    final left = steps.length - doneCount;
    if (doneCount == 0) {
      return coachText(
        s,
        fusha: '$left خطوات قصيرة، حوالي $totalMinutes دقائق.',
        egy: '$left خطوات قصيرة، حوالي $totalMinutes دقايق.',
        en: '$left short steps, about $totalMinutes minutes.',
      );
    }
    return coachText(
      s,
      fusha: left == 1
          ? 'بقيت خطوة واحدة، حوالي $remainingMinutes دقائق.'
          : 'بقيت $left خطوات، حوالي $remainingMinutes دقائق.',
      egy: left == 1
          ? 'فاضل خطوة واحدة، حوالي $remainingMinutes دقايق.'
          : 'فاضل $left خطوات، حوالي $remainingMinutes دقايق.',
      en: left == 1
          ? 'One step left, about $remainingMinutes minutes.'
          : '$left steps left, about $remainingMinutes minutes.',
    );
  }

  static String storageKeyFor(DateTime now) =>
      'daily_ten_plan_${MistakeReviewScheduler.dayKey(now)}';

  /// Picks today's steps (about 10 minutes) from the player's data.
  static List<DailyPlanSpec> choose({
    required int dueMistakes,
    required Map<String, ThemeStat> themeStats,
    required int dueOpeningPositions,
  }) {
    final pick = pickWeakestThemes(themeStats, count: 1);
    final theme = pick.themes.isEmpty ? 'fork' : pick.themes.first;
    final st = themeStats[theme] ?? const ThemeStat();
    final puzzles = DailyPlanSpec(
      id: 'puzzles',
      theme: theme,
      baseAttempts: st.attempts,
      dataDriven: pick.dataDriven,
      attempts: st.attempts,
      solved: st.solved,
    );
    final out = <DailyPlanSpec>[
      if (dueMistakes > 0) DailyPlanSpec(id: 'mistakes', count: dueMistakes),
      puzzles,
      if (dueOpeningPositions > 0)
        DailyPlanSpec(id: 'openings', count: dueOpeningPositions),
    ];
    if (out.length < 3) out.add(const DailyPlanSpec(id: 'lesson'));
    return out.take(3).toList(growable: false);
  }

  /// Live completion of the frozen [specs].
  static DailyTenPlan evaluate(
    List<DailyPlanSpec> specs, {
    required Set<String> doneChainIds,
    required Map<String, ThemeStat> themeStats,
  }) {
    return DailyTenPlan([
      for (final spec in specs)
        switch (spec.id) {
          'mistakes' => DailyPlanStep(
              spec: spec,
              done: doneChainIds.contains('fix_mistakes'),
            ),
          'openings' => DailyPlanStep(
              spec: spec,
              done: doneChainIds.contains('weak_opening'),
            ),
          'lesson' => DailyPlanStep(
              spec: spec,
              done: doneChainIds.contains('guided_lesson'),
            ),
          _ => () {
              final played = math.max(
                0,
                (themeStats[spec.theme]?.attempts ?? 0) - spec.baseAttempts,
              );
              return DailyPlanStep(
                spec: spec,
                done: played >= kDailyPlanPuzzleTarget,
                progress: math.min(played, kDailyPlanPuzzleTarget),
              );
            }(),
        },
    ]);
  }
}

/// Due mistake cards: active cards never scheduled yet or due today.
int dueMistakeCardCount(
  UserStats stats,
  Map<String, MistakeSchedule> schedule, [
  DateTime? now,
]) {
  final t = now ?? DateTime.now();
  var n = 0;
  for (final c in stats.mistakeCards.values) {
    if (c.deleted || c.bucket == MistakeBucket.mastered) continue;
    final s = schedule[c.canonicalKey];
    if (s == null || MistakeReviewScheduler.isDue(s, t)) n++;
  }
  return n;
}

/// Today's 10-minute plan (frozen once per day, live completion).
final dailyTenPlanProvider = Provider<DailyTenPlan>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final themeStats = ref.watch(puzzleThemeStatsProvider);
  final doneToday = ref.watch(guidedChainProgressProvider);
  final key = DailyTenPlan.storageKeyFor(DateTime.now());
  List<DailyPlanSpec>? specs;
  final raw = prefs.getString(key);
  if (raw != null && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        specs = decoded.map(DailyPlanSpec.fromJson).whereType<DailyPlanSpec>().toList();
      }
    } catch (_) {}
  }
  if (specs == null || specs.isEmpty) {
    final stats = ref.read(userStatsProvider);
    final schedule = ref.read(mistakeScheduleProvider);
    ref.watch(ecoDatabaseProvider);
    final dueOpenings = ref.read(openingsControllerProvider).dueCount;
    specs = DailyTenPlan.choose(
      dueMistakes: dueMistakeCardCount(stats, schedule),
      themeStats: themeStats,
      dueOpeningPositions: dueOpenings,
    );
    // Freeze the choice for the day once the opening data is loaded (before
    // that, due opening positions cannot be counted yet).
    if (ref.read(ecoDatabaseProvider).hasValue) {
      prefs.setString(key, jsonEncode([for (final s in specs) s.toJson()]));
    }
  }
  return DailyTenPlan.evaluate(
    specs,
    doneChainIds: doneToday,
    themeStats: themeStats,
  );
});

/// Route of a plan step (the opening step first starts a due-positions session).
String dailyPlanStepRoute(WidgetRef ref, DailyPlanStep step) {
  switch (step.id) {
    case 'mistakes':
      return '/flashcards';
    case 'puzzles':
      return '/puzzles/theme/${step.spec.theme ?? 'fork'}';
    case 'openings':
      ref
          .read(openingsControllerProvider.notifier)
          .startSession(OpeningSessionMode.rehearse);
      return '/openings';
    default:
      return '/courses';
  }
}

/// First entry of the training tools sheet: the plan with a gentle reminder.
class DailyTenPlanToolRow extends ConsumerWidget {
  const DailyTenPlanToolRow({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final plan = ref.watch(dailyTenPlanProvider);
    return LotusListRow(
      key: const ValueKey('daily_ten_plan_row'),
      icon: Icons.timer_outlined,
      iconColor: Theme.of(context).colorScheme.primary,
      title: coachText(
        settings,
        fusha: 'خطة اليوم: 10 دقائق',
        egy: 'خطة النهارده: 10 دقايق',
        en: 'Today\'s 10-minute plan',
      ),
      subtitle: plan.reminder(settings),
      onTap: onOpen,
    );
  }
}

/// Bottom sheet with today's steps; tapping a step opens it.
Future<void> showDailyTenPlanSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => const _DailyTenPlanSheet(),
  );
}

class _DailyTenPlanSheet extends ConsumerWidget {
  const _DailyTenPlanSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final plan = ref.watch(dailyTenPlanProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final accent = theme.colorScheme.primary;
    final isAr = settings.isArabic;
    return SafeArea(
      child: Padding(
        key: const ValueKey('daily_ten_plan_sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              coachText(
                settings,
                fusha: 'خطة اليوم: 10 دقائق',
                egy: 'خطة النهارده: 10 دقايق',
                en: 'Today\'s 10-minute plan',
              ),
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(plan.reminder(settings), style: TextStyle(color: muted, fontSize: 13)),
            const SizedBox(height: 12),
            for (var i = 0; i < plan.steps.length; i++)
              InkWell(
                key: ValueKey('daily_plan_step_${plan.steps[i].id}'),
                onTap: () {
                  final router = GoRouter.of(context);
                  final route = dailyPlanStepRoute(ref, plan.steps[i]);
                  Navigator.of(context).pop();
                  router.push(route);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 26,
                        child: plan.steps[i].done
                            ? Icon(Icons.check_rounded, size: 20, color: accent)
                            : Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: muted,
                                ),
                              ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plan.steps[i].title(settings),
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: plan.steps[i].done ? muted : null,
                                decoration: plan.steps[i].done
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              plan.steps[i].id == 'puzzles' && !plan.steps[i].done
                                  ? '${plan.steps[i].reason(settings)} '
                                      '(${plan.steps[i].progress}/$kDailyPlanPuzzleTarget)'
                                  : plan.steps[i].reason(settings),
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        isAr ? '${plan.steps[i].minutes} د' : '${plan.steps[i].minutes} min',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
