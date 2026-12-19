import '../../core/storage/app_storage.dart';
import '../puzzles/puzzle_progress_store.dart';
import '../train/mistake_flashcards_service.dart';
import 'boss_catalog.dart';
import 'engine/boss_models.dart';

/// Generated weekly "Personal Nemesis" boss challenge derived from recent
/// user mistakes and Elo calibration.
class NemesisBossChallenge {
  const NemesisBossChallenge({
    required this.stage,
    required this.weaknessThemeId,
    required this.reasonAr,
    required this.reasonEn,
    required this.recommendedDifficulty,
    required this.weaknessCount,
  });

  final BossStageMeta stage;
  final String weaknessThemeId;
  final String reasonAr;
  final String reasonEn;
  final BossDifficulty recommendedDifficulty;
  final int weaknessCount;

  String reason(bool isArabic) => isArabic ? reasonAr : reasonEn;
}

/// Builds a weekly boss challenge targeting the learner's top recent weakness.
class NemesisBossGenerator {
  const NemesisBossGenerator._();

  static BossStageId _stageForTheme(String themeId) => switch (themeId) {
        'fork' => BossStageId.hexKing,
        'promotion' => BossStageId.alienPawn,
        'pin' => BossStageId.arcaneBoss,
        'skewer' => BossStageId.alienUfo,
        'backRankMate' => BossStageId.theWall,
        _ => BossStageId.hexKing,
      };

  static String _themeLabelAr(String themeId) => switch (themeId) {
        'fork' => 'الشوكة التكتيكية',
        'promotion' => 'الترقية والبيادق',
        'pin' => 'التثبيت',
        'skewer' => 'الطعن التكتيكي',
        'backRankMate' => 'مات الصف الخلفي',
        _ => 'الانتباه التكتيكي',
      };

  static String _themeLabelEn(String themeId) => switch (themeId) {
        'fork' => 'Forks',
        'promotion' => 'Promotion',
        'pin' => 'Pins',
        'skewer' => 'Skewers',
        'backRankMate' => 'Back-rank mates',
        _ => 'Tactical awareness',
      };

  static String? _inferThemeFromText(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('back rank') ||
        lower.contains('backrank') ||
        lower.contains('الصف الخلفي') ||
        lower.contains('مات الصف')) {
      return 'backRankMate';
    }
    if (lower.contains('skewer') || lower.contains('سيخ')) {
      return 'skewer';
    }
    if (lower.contains('pin') ||
        lower.contains('تثبيت') ||
        lower.contains('مربوط')) {
      return 'pin';
    }
    if (lower.contains('promot') || lower.contains('ترقية')) {
      return 'promotion';
    }
    if (lower.contains('fork') ||
        lower.contains('شوكة') ||
        lower.contains('هجوم مزدوج')) {
      return 'fork';
    }
    return null;
  }

  static BossDifficulty _difficultyForElo(int elo) {
    if (elo < 1100) return BossDifficulty.easy;
    if (elo < 1600) return BossDifficulty.medium;
    return BossDifficulty.hard;
  }

  static NemesisBossChallenge generate({
    required UserStats stats,
    DateTime? now,
    Map<String, ThemeStat> puzzleThemeStats = const {},
  }) {
    final refNow = (now ?? DateTime.now()).toUtc();
    final cutoff = refNow.subtract(const Duration(days: 7));
    final themeCounts = <String, int>{};

    // 1. Recent 7-day mistake flashcards.
    for (final card in stats.mistakeCards.values) {
      if (card.deleted || card.bucket == MistakeBucket.mastered) continue;
      final ts = DateTime.tryParse(card.updatedAtIso)?.toUtc() ??
          DateTime.tryParse(card.addedAtIso)?.toUtc();
      if (ts != null && ts.isBefore(cutoff)) continue;
      final inferred = _inferThemeFromText(
        '${card.explanationEn} ${card.explanationAr} ${card.sourceTitle}',
      );
      if (inferred != null) {
        themeCounts[inferred] = (themeCounts[inferred] ?? 0) + 1;
      }
    }

    // 2. Puzzle SRS lapses (infer from puzzleId prefix/token if present).
    for (final entry in stats.puzzleSrs.values) {
      if (entry.lapses <= 0) continue;
      final inferred = _inferThemeFromText(entry.puzzleId);
      if (inferred != null) {
        themeCounts[inferred] = (themeCounts[inferred] ?? 0) + entry.lapses;
      }
    }

    // 3. Optional per-theme puzzle stats lapses for richer targeting.
    const supportedThemes = [
      'fork',
      'promotion',
      'pin',
      'skewer',
      'backRankMate',
    ];
    for (final t in supportedThemes) {
      final s = puzzleThemeStats[t];
      if (s == null) continue;
      final misses = s.attempts - s.solved;
      if (misses > 0) {
        themeCounts[t] = (themeCounts[t] ?? 0) + misses;
      }
    }

    var topTheme = 'fork';
    var topCount = 0;
    themeCounts.forEach((theme, count) {
      if (count > topCount) {
        topTheme = theme;
        topCount = count;
      }
    });

    final stage = BossCatalog.byId(_stageForTheme(topTheme));
    final diff = _difficultyForElo(stats.effectiveElo);

    final reasonAr = topCount > 0
        ? 'استهدف نقطة ضعفك الأسبوعية: ${_themeLabelAr(topTheme)} ($topCount ${topCount == 1 ? 'خطأ' : 'أخطاء'})'
        : 'تحدٍ أسبوعي لمعايرة تكتيكاتك ضد ${stage.nameAr}';
    final reasonEn = topCount > 0
        ? 'Targets your weekly weakness: ${_themeLabelEn(topTheme)} ($topCount ${topCount == 1 ? 'miss' : 'misses'})'
        : 'Weekly challenge to sharpen tactics vs ${stage.nameEn}';

    return NemesisBossChallenge(
      stage: stage,
      weaknessThemeId: topTheme,
      reasonAr: reasonAr,
      reasonEn: reasonEn,
      recommendedDifficulty: diff,
      weaknessCount: topCount,
    );
  }
}
