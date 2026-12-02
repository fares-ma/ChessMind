using ChessMind.Core.Data;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public enum ChessSkillTier
{
    Beginner,
    Improver,
    Intermediate,
    Club,
    Advanced,
    Master
}

public sealed record CalibratedTrainingPlan(
    int EffectiveElo,
    ChessSkillTier Tier,
    string LevelTitleAr,
    string LevelTitleEn,
    string RecommendedBotId,
    string FocusDomain,
    string? WeakestOpeningName,
    string? WeakestOpeningId,
    int DailyPuzzleGoal,
    int TargetDailyMinutes,
    string CoachSummaryAr,
    string CoachSummaryEn,
    string NextActionTitleAr,
    string NextActionTitleEn);

/// <summary>
/// Derives a personalized Lotus-style training curriculum from linked online profiles,
/// analyzed game analytics, optional 5-position placement test score, and puzzle Elo.
/// </summary>
public sealed record EloProjection(
    int CurrentElo,
    int TargetElo,
    int LessonsPerDay,
    int EstimatedWeeks,
    string TargetDateIso,
    string SummaryAr,
    string SummaryEn);

public static class SkillCalibrator
{
    public static EloProjection ComputeEloProjection(
        int currentElo,
        int completedItems,
        int totalItems,
        int lessonsPerDay = 2)
    {
        int targetElo = currentElo switch
        {
            < 950 => 1000,
            < 1150 => 1200,
            < 1450 => 1500,
            < 1750 => 1800,
            < 1950 => 2000,
            _ => currentElo + 150
        };

        int safeDaily = Math.Max(1, lessonsPerDay);
        int remainingWork = Math.Max(8, totalItems - completedItems);
        int estimatedWeeks = Math.Clamp((int)Math.Ceiling((double)remainingWork / (safeDaily * 7)), 2, 16);
        DateTime targetDate = DateTime.UtcNow.AddDays(estimatedWeeks * 7);
        string dateLabel = targetDate.ToString("yyyy-MM-dd");

        string ar = $"بمعدل {safeDaily} تمرين يومياً، التوقع للوصول إلى {targetElo} Elo خلال {estimatedWeeks} أسابيع ({dateLabel}).";
        string en = $"At {safeDaily} sessions/day, projected to reach {targetElo} Elo in {estimatedWeeks} weeks ({dateLabel}).";

        return new EloProjection(currentElo, targetElo, safeDaily, estimatedWeeks, dateLabel, ar, en);
    }
    public static CalibratedTrainingPlan BuildPlan(
        OnlinePlayerProfile? profile,
        OnlineAnalyticsResult? analytics,
        int? proficiencyScore = null,
        int? proficiencyMaxScore = null,
        int currentPuzzleElo = 900)
    {
        int effectiveElo = ResolveEffectiveElo(profile, proficiencyScore, proficiencyMaxScore, currentPuzzleElo);
        ChessSkillTier tier = ClassifyTier(effectiveElo);
        (string titleAr, string titleEn) = TierLabels(tier);
        string botId = RecommendBotId(effectiveElo);

        // Identify weakest opening from online analytics.
        OpeningStatSummary? weakest = null;
        if (analytics is { OpeningStats.Count: > 0 })
        {
            foreach (OpeningStatSummary stat in analytics.OpeningStats)
            {
                if (stat.Games < 2)
                    continue;
                if (weakest is null || stat.WinRate < weakest.WinRate)
                    weakest = stat;
            }
            weakest ??= analytics.OpeningStats[^1];
        }

        string? matchedOpeningId = weakest?.RecommendedCourseId ?? MatchOpeningCourseId(weakest?.Name);

        int recentTotal = analytics is null
            ? 0
            : analytics.RecentWins + analytics.RecentDraws + analytics.RecentLosses;
        double recentWinPct = recentTotal > 0 && analytics is not null
            ? (100.0 * analytics.RecentWins) / recentTotal
            : 50.0;

        // Determine primary training domain.
        string focusDomain;
        if (analytics is not null && recentTotal >= 3 && recentWinPct < 42.0)
            focusDomain = "tactics";
        else if (weakest is not null && weakest.WinRate < 48.0)
            focusDomain = "opening";
        else if (effectiveElo < 950)
            focusDomain = "tactics";
        else if (effectiveElo < 1350)
            focusDomain = "opening";
        else if (effectiveElo < 1700)
            focusDomain = "endgame";
        else
            focusDomain = "conversion";

        int dailyGoal = tier switch
        {
            ChessSkillTier.Beginner => 4,
            ChessSkillTier.Improver => 5,
            ChessSkillTier.Intermediate => 6,
            ChessSkillTier.Club => 8,
            _ => 10
        };
        int dailyMinutes = tier <= ChessSkillTier.Improver ? 10 : 15;

        (string summaryAr, string summaryEn, string nextAr, string nextEn) =
            BuildNarrative(effectiveElo, titleAr, titleEn, focusDomain, weakest?.Name, profile, proficiencyScore);

        return new CalibratedTrainingPlan(
            EffectiveElo: effectiveElo,
            Tier: tier,
            LevelTitleAr: titleAr,
            LevelTitleEn: titleEn,
            RecommendedBotId: botId,
            FocusDomain: focusDomain,
            WeakestOpeningName: weakest?.Name,
            WeakestOpeningId: matchedOpeningId,
            DailyPuzzleGoal: dailyGoal,
            TargetDailyMinutes: dailyMinutes,
            CoachSummaryAr: summaryAr,
            CoachSummaryEn: summaryEn,
            NextActionTitleAr: nextAr,
            NextActionTitleEn: nextEn);
    }

    public static int ResolveEffectiveElo(
        OnlinePlayerProfile? profile,
        int? proficiencyScore,
        int? proficiencyMaxScore,
        int currentPuzzleElo)
    {
        if (profile is not null)
        {
            int[] ratings = [profile.RapidRating ?? 0, profile.BlitzRating ?? 0, profile.BulletRating ?? 0, profile.BestRating ?? 0];
            int best = ratings.Max();
            if (best >= 200)
                return Math.Clamp(best, 400, 2600);
        }

        if (proficiencyScore is { } score && proficiencyMaxScore is > 0)
        {
            double ratio = Math.Clamp((double)score / proficiencyMaxScore.Value, 0.0, 1.0);
            return (int)Math.Round(550 + (ratio * 1100), MidpointRounding.AwayFromZero);
        }

        return Math.Clamp(currentPuzzleElo, 500, 2200);
    }

    public static ChessSkillTier ClassifyTier(int elo) => elo switch
    {
        < 750 => ChessSkillTier.Beginner,
        < 1050 => ChessSkillTier.Improver,
        < 1350 => ChessSkillTier.Intermediate,
        < 1650 => ChessSkillTier.Club,
        < 2000 => ChessSkillTier.Advanced,
        _ => ChessSkillTier.Master
    };

    public static string RecommendBotId(int effectiveElo)
    {
        BotLevel best = BotCatalog.All[0];
        int bestDiff = Math.Abs(best.Elo - effectiveElo);
        foreach (BotLevel bot in BotCatalog.All)
        {
            int diff = Math.Abs(bot.Elo - effectiveElo);
            if (diff < bestDiff)
            {
                best = bot;
                bestDiff = diff;
            }
        }
        return best.Id;
    }

    private static (string Ar, string En) TierLabels(ChessSkillTier tier) => tier switch
    {
        ChessSkillTier.Beginner => ("مبتدئ أساسي", "Foundational Beginner"),
        ChessSkillTier.Improver => ("متدرّب صاعد", "Rising Improver"),
        ChessSkillTier.Intermediate => ("مستوى متوسط", "Intermediate Player"),
        ChessSkillTier.Club => ("لاعب نادٍ قوي", "Strong Club Player"),
        ChessSkillTier.Advanced => ("متقدّم تكتيكياً", "Advanced Tactician"),
        _ => ("مستوى أستاذ", "Master Tier")
    };

    private static string? MatchOpeningCourseId(string? openingName)
    {
        if (string.IsNullOrWhiteSpace(openingName))
            return null;

        string lower = openingName.ToLowerInvariant();
        foreach (OpeningCourse course in OpeningsData.All)
        {
            if (lower.Contains(course.NameEn.Split('(')[0].Trim(), StringComparison.OrdinalIgnoreCase))
                return course.Id;
        }

        if (lower.Contains("sicilian")) return "sicilian_black";
        if (lower.Contains("italian") || lower.Contains("giuoco")) return "italian_white";
        if (lower.Contains("ruy") || lower.Contains("spanish")) return "ruy_lopez_white";
        if (lower.Contains("french")) return "french_black";
        if (lower.Contains("caro")) return "caro_kann_black";
        if (lower.Contains("london")) return "london_white";
        if (lower.Contains("queen") || lower.Contains("qgd")) return "queens_gambit_white";
        if (lower.Contains("king's indian") || lower.Contains("kings indian")) return "kings_indian_black";
        return null;
    }

    private static (string Ar, string En, string NextAr, string NextEn) BuildNarrative(
        int elo,
        string titleAr,
        string titleEn,
        string focusDomain,
        string? weakestOpening,
        OnlinePlayerProfile? profile,
        int? proficiencyScore)
    {
        string sourceAr = profile is not null
            ? $"بناءً على حسابك ({profile.Username}) وتقييمك الحالي {elo}"
            : proficiencyScore is { } p
                ? $"بناءً على اختبار تحديد المستوى ({p}/5) وتصنيف {elo}"
                : $"وفق مسارك التقديري الحالي (~{elo} Elo)";

        string sourceEn = profile is not null
            ? $"Calibrated from {profile.Username} ({elo} Elo)"
            : proficiencyScore is { } p2
                ? $"Calibrated from placement test ({p2}/5, ~{elo} Elo)"
                : $"Estimated level: ~{elo} Elo";

        return focusDomain switch
        {
            "opening" when !string.IsNullOrWhiteSpace(weakestOpening) => (
                $"{sourceAr} — مستواك \"{titleAr}\". أكبر فرصة سريعة لرفع نقاطك الآن هي تقوية افتتاح \"{weakestOpening}\" وتثبيت تفريعاته.",
                $"{sourceEn} — Tier: {titleEn}. Your fastest rating gain comes from tightening up {weakestOpening}.",
                $"تدرّب على {weakestOpening}",
                $"Drill {weakestOpening}"
            ),
            "tactics" => (
                $"{sourceAr} — مستواك \"{titleAr}\". نركّز اليوم على تقليل الأخطاء الفادحة واقتناص الشوكات والقطع غير المحمية.",
                $"{sourceEn} — Tier: {titleEn}. Today's focus is eliminating hanging-piece slips and spotting clean tactical forks.",
                "تمرين التكتيك اليومي + أخطائي",
                "Daily Tactics + My Mistakes"
            ),
            "endgame" => (
                $"{sourceAr} — مستواك \"{titleAr}\". لكي تصعد للمستوى التالي ركّز على تقنيات النهايات وتحويل الأفضلية لفوز.",
                $"{sourceEn} — Tier: {titleEn}. Sharpen technical endgames and clean conversion to break into the next rating bracket.",
                "تدريب النهايات الحرجة",
                "Practice Critical Endgames"
            ),
            _ => (
                $"{sourceAr} — مستواك \"{titleAr}\". اختبر قراراتك في دور تدريبي حي مع تعليق فوري من المدرب.",
                $"{sourceEn} — Tier: {titleEn}. Challenge the coach-supervised Playout mode and review every slip immediately.",
                "بدء جلسة Playout ذكية",
                "Launch Coach Playout"
            )
        };
    }
}
