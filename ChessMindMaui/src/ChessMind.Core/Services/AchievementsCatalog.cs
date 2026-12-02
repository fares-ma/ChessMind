namespace ChessMind.Core.Services;

public sealed record AchievementSnapshot(
    int SolvedPuzzles,
    int LongestStreak,
    int CurrentStreak,
    int BestRushScore,
    int MasteredEndgames,
    int CompletedCourseLessons,
    int CompletedCheckpoints,
    int RepertoireLinesCount,
    int GamesReviewedCount,
    int BestVisionScore);

public sealed record AchievementBadgeInfo(
    string Id,
    string TitleAr,
    string TitleEn,
    string DescAr,
    string DescEn,
    string IconPng,
    string AccentHex,
    bool IsUnlocked)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string Description(bool isArabic) => isArabic ? DescAr : DescEn;
}

public sealed record StreakHeatmapCell(
    string DateKey,
    DateOnly Date,
    int Count,
    int Level);

public static class AchievementsCatalog
{
    public static IReadOnlyList<AchievementBadgeInfo> Evaluate(AchievementSnapshot s) =>
    [
        new("first_puzzle", "أول لغز", "First Spark", "حل لغزاً تكتيكياً واحداً على الأقل", "Solve at least 1 tactical puzzle", "ic_bolt.png", "#10B981", s.SolvedPuzzles >= 1),
        new("puzzles_25", "صياد التكتيك", "Tactics Hunter", "حل 25 لغزاً تكتيكياً", "Solve 25 tactical puzzles", "ic_target.png", "#14B8A6", s.SolvedPuzzles >= 25),
        new("puzzles_75", "عين الصقر", "Sharp Tactician", "حل 75 لغزاً تكتيكياً", "Solve 75 tactical puzzles", "ic_spark.png", "#38BDF8", s.SolvedPuzzles >= 75),
        new("streak_3", "انطلاقة 3 أيام", "3-Day Habit", "حافظ على نشاط متواصل لمدة 3 أيام", "Maintain a 3-day training streak", "ic_flame.png", "#F59E0B", s.LongestStreak >= 3 || s.CurrentStreak >= 3),
        new("streak_7", "أسبوع كامل", "Weekly Warrior", "حافظ على نشاط متواصل لمدة 7 أيام", "Maintain a 7-day training streak", "ic_flame.png", "#F97316", s.LongestStreak >= 7 || s.CurrentStreak >= 7),
        new("rush_10", "سرعة البرق", "Speed Demon", "سجّل 10 نقاط أو أكثر في تحدي السرعة", "Score 10+ in Puzzle Rush", "ic_bolt.png", "#FBBF24", s.BestRushScore >= 10),
        new("endgames_5", "متقن النهايات", "Endgame Apprentice", "أتقن 5 تمارين في النهايات", "Master 5 endgame drills", "ic_crown.png", "#10B981", s.MasteredEndgames >= 5),
        new("endgames_16", "أستاذ النهايات", "Endgame Virtuoso", "أتقن 16 تمريناً في النهايات", "Master 16 endgame drills", "ic_trophy.png", "#FACC15", s.MasteredEndgames >= 16),
        new("courses_1", "طالب مجتهد", "First Lesson", "أكمل أول درس في مسار التعلّم", "Complete your first course lesson", "ic_book.png", "#38BDF8", s.CompletedCourseLessons >= 1),
        new("checkpoint_1", "اجتياز التحدي", "Checkpoint Victor", "اجتز نقطة تفتيش واحدة على الأقل", "Pass at least 1 course checkpoint", "ic_check.png", "#14B8A6", s.CompletedCheckpoints >= 1),
        new("repertoire_6", "باني الترسانة", "Opening Architect", "أتقن 6 خطوط افتتاحية في ترسانتك", "Master or customize 6 opening lines", "ic_compass.png", "#A855F7", s.RepertoireLinesCount >= 6),
        new("games_reviewed_3", "محلل المباريات", "Game Analyst", "راجع وحلّل 3 مباريات", "Review and analyze 3 games", "ic_why.png", "#059669", s.GamesReviewedCount >= 3),
    ];

    public static int LevelForCount(int count)
    {
        if (count <= 0) return 0;
        if (count == 1) return 1;
        if (count <= 3) return 2;
        if (count <= 6) return 3;
        return 4;
    }

    /// <summary>
    /// Builds 16 week columns × 7 days (112 days) ending at <paramref name="todayUtc"/>.
    /// </summary>
    public static IReadOnlyList<IReadOnlyList<StreakHeatmapCell>> Build16WeekHeatmap(
        IReadOnlyDictionary<string, int> activity,
        DateOnly? todayUtc = null)
    {
        DateOnly end = todayUtc ?? DateOnly.FromDateTime(DateTime.UtcNow);
        const int weeks = 16;
        DateOnly start = end.AddDays(-(weeks * 7 - 1));

        var columns = new List<IReadOnlyList<StreakHeatmapCell>>(weeks);
        for (int w = 0; w < weeks; w++)
        {
            var col = new List<StreakHeatmapCell>(7);
            for (int d = 0; d < 7; d++)
            {
                DateOnly day = start.AddDays((w * 7) + d);
                string key = day.ToString("yyyy-MM-dd");
                int count = activity.TryGetValue(key, out int c) ? c : 0;
                col.Add(new StreakHeatmapCell(key, day, count, LevelForCount(count)));
            }
            columns.Add(col);
        }
        return columns;
    }
}
