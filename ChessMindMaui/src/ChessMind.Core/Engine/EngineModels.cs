namespace ChessMind.Core.Engine;

public sealed record EngineEvaluation(
    int? Centipawns = null,
    int? MateIn = null,
    string? BestMoveUci = null,
    IReadOnlyList<string>? Pv = null,
    int Depth = 0)
{
    public IReadOnlyList<string> PrincipalVariation => Pv ?? Array.Empty<string>();

    /// <summary>Score from White's perspective (+ favors White, - favors Black).</summary>
    public int EffectiveCentipawns()
    {
        if (MateIn is { } m)
        {
            return m > 0 ? 10000 - (Math.Abs(m) * 10) : -10000 + (Math.Abs(m) * 10);
        }
        return Centipawns ?? 0;
    }

    public double WhiteWinProbability()
    {
        int cp = Math.Clamp(EffectiveCentipawns(), -1500, 1500);
        return 1.0 / (1.0 + Math.Exp(-0.00368208 * cp));
    }
}

public sealed record CandidateMoveLine(
    string Uci,
    string San,
    int? Centipawns,
    int? MateIn,
    IReadOnlyList<string> Pv);

public sealed record BotLevel(
    string Id,
    string NameAr,
    string NameEn,
    string DescAr,
    string DescEn,
    int Elo,
    int MaxDepth,
    int MoveTimeMs,
    int JitterCp)
{
    public string Name(bool isArabic) => isArabic ? NameAr : NameEn;
    public string Desc(bool isArabic) => isArabic ? DescAr : DescEn;
}

public static class BotCatalog
{
    public static IReadOnlyList<BotLevel> All { get; } =
    [
        new(
            "bot_600",
            "نادر المبتدئ",
            "Nader (Novice)",
            "يلعب نقلات بسيطة ويقع في أخطاء شائعة",
            "Friendly beginner who makes occasional tactical slips",
            600, MaxDepth: 1, MoveTimeMs: 120, JitterCp: 210),
        new(
            "bot_850",
            "سارة المتدربة",
            "Sara (Casual)",
            "تلتقط القطع المعلقة لكنها تخطئ في التكتيك المركب",
            "Spots basic captures but misses deeper combinations",
            850, MaxDepth: 2, MoveTimeMs: 180, JitterCp: 110),
        new(
            "bot_1100",
            "كريم النادي",
            "Karim (Club)",
            "لعب متوازن في الافتتاح وتكتيكات متوسطة",
            "Solid opening fundamentals and medium tactics",
            1100, MaxDepth: 3, MoveTimeMs: 250, JitterCp: 45),
        new(
            "bot_1350",
            "ليلى التكتيكية",
            "Layla (Tactician)",
            "تبحث عن الشوكات والتثبيتات باستمرار",
            "Sharp tactical eye for forks, pins, and skewers",
            1350, MaxDepth: 3, MoveTimeMs: 360, JitterCp: 15),
        new(
            "bot_1600",
            "طارق الاستراتيجي",
            "Tarek (Strategist)",
            "تخطيط قوي في وسط الدور وضغط متواصل",
            "Strong middlegame planning and positional pressure",
            1600, MaxDepth: 4, MoveTimeMs: 500, JitterCp: 0),
        new(
            "bot_1900",
            "ياسمين الأستاذة",
            "Yasmin (Master)",
            "تحدٍ عالٍ مع دقة ممتازة في النهايات",
            "Tough master-level play and crisp endgame technique",
            1900, MaxDepth: 5, MoveTimeMs: 700, JitterCp: 0),
        new(
            "bot_2200",
            "المهيب GM",
            "Grandmaster",
            "حسابات عميقة ودفاع صلب جداً",
            "Deep calculation and formidable defensive resilience",
            2200, MaxDepth: 6, MoveTimeMs: 950, JitterCp: 0),
        new(
            "bot_max",
            "فارس ماستر AI",
            "Fares Master AI",
            "أقصى قوة تحليلية للمحرك المحلي",
            "Maximum local C# Alpha-Beta engine strength",
            2500, MaxDepth: 7, MoveTimeMs: 1200, JitterCp: 0),
    ];
}
