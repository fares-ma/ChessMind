using System.Globalization;

namespace ChessMind.Core.Services;

public sealed record PlayerRarityInfo(
    int TierIndex,
    string Key,
    string NameAr,
    string NameEn,
    string AccentHex,
    string SecondaryHex,
    int GamesCurrent,
    int GamesGoal,
    int StreakCurrent,
    int StreakGoal,
    int MasteryCurrent,
    int MasteryGoal,
    string? NextTierNameAr,
    string? NextTierNameEn)
{
    public string Name(bool isArabic) => isArabic ? NameAr : NameEn;
    public string? NextTierName(bool isArabic) => isArabic ? NextTierNameAr : NextTierNameEn;
}

/// <summary>
/// Computes Lotus Pro player card rarity frames (Base -> Prismatic)
/// and the forgiving daily streak algorithm (+1 per active day, -1 per missed day).
/// </summary>
public static class PlayerRarityCalculator
{
    private sealed record RaritySpec(
        string Key,
        string NameAr,
        string NameEn,
        string AccentHex,
        string SecondaryHex,
        int GamesReq,
        int StreakReq,
        int MasteryReq);

    private static readonly RaritySpec[] Specs =
    [
        new("base", "أساسي", "Base", "#8E97A6", "#1A1F28", 0, 0, 0),
        new("bronze", "برونزي", "Bronze", "#CD7F32", "#4A2E14", 3, 2, 6),
        new("silver", "فضي", "Silver", "#CBD5E1", "#334155", 8, 5, 16),
        new("gold", "ذهبي", "Gold", "#E5C07B", "#5C4518", 18, 10, 35),
        new("blooming", "زمردي متفتح", "Blooming", "#30D158", "#124224", 35, 18, 70),
        new("prismatic", "منشوري فاخر", "Prismatic", "#BF5AF2", "#471B66", 60, 30, 120),
    ];

    public static PlayerRarityInfo Compute(int totalGames, int streakScore, int masteryPointsTotal)
    {
        int achievedIdx = 0;
        for (int i = 1; i < Specs.Length; i++)
        {
            RaritySpec s = Specs[i];
            if (totalGames >= s.GamesReq && streakScore >= s.StreakReq && masteryPointsTotal >= s.MasteryReq)
                achievedIdx = i;
        }

        RaritySpec cur = Specs[achievedIdx];
        RaritySpec goal = achievedIdx + 1 < Specs.Length ? Specs[achievedIdx + 1] : cur;

        return new PlayerRarityInfo(
            TierIndex: achievedIdx,
            Key: cur.Key,
            NameAr: cur.NameAr,
            NameEn: cur.NameEn,
            AccentHex: cur.AccentHex,
            SecondaryHex: cur.SecondaryHex,
            GamesCurrent: totalGames,
            GamesGoal: goal.GamesReq,
            StreakCurrent: streakScore,
            StreakGoal: goal.StreakReq,
            MasteryCurrent: masteryPointsTotal,
            MasteryGoal: goal.MasteryReq,
            NextTierNameAr: achievedIdx + 1 < Specs.Length ? goal.NameAr : null,
            NextTierNameEn: achievedIdx + 1 < Specs.Length ? goal.NameEn : null);
    }

    public static int ComputeForgivingStreak(int currentScore, string? lastTrainedDateKey, string todayDateKey)
    {
        int safe = Math.Max(0, currentScore);
        if (string.IsNullOrWhiteSpace(lastTrainedDateKey) ||
            !DateTime.TryParseExact(lastTrainedDateKey, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out DateTime lastDate) ||
            !DateTime.TryParseExact(todayDateKey, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out DateTime today))
        {
            return safe;
        }

        int deltaDays = (int)(today.Date - lastDate.Date).TotalDays;
        if (deltaDays <= 1) return safe;

        int missedDays = deltaDays - 1;
        return Math.Max(0, safe - missedDays);
    }
}
