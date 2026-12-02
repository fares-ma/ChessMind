using Microsoft.Maui.Graphics;

namespace ChessMind.Maui.Models;

public enum BoardThemeOption
{
    RoyalObsidian,
    LotusWarm,
    ClassicGreen,
    LotusSlate,
    ClassicWood,
    OceanBlue,
    RoyalAmethyst,
    WalnutIvory,
}

public enum PieceStyleOption
{
    ClassicStaunton,
    Chessnut,
    LotusAmber,
    NeoModern,
}

public enum AppThemePreference
{
    Dark,
    Light,
    System,
}

public enum TextSizeOption
{
    Normal = 0,
    Large = 1,
    ExtraLarge = 2,
}

public enum TimeControlOption
{
    Unlimited,
    Blitz3Plus2,
    Blitz5,
    Rapid10,
}

public enum UserFocusOption
{
    Openings,
    Endgames,
    Foundations,
}

public sealed record LotusRankInfo(
    int Index,
    string Key,
    string NameAr,
    string NameEn,
    int RequiredLines,
    Color Accent)
{
    public string Name(bool isArabic) => isArabic ? NameAr : NameEn;
}

public static class LotusRankCatalog
{
    public static IReadOnlyList<LotusRankInfo> All { get; } =
    [
        new(0, "beginner", "مبتدئ", "Beginner", 0, Color.FromArgb("#8FA1B3")),
        new(1, "novice", "هاوٍ", "Novice", 2, Color.FromArgb("#73D13D")),
        new(2, "apprentice", "متدرّب", "Apprentice", 4, Color.FromArgb("#52C41A")),
        new(3, "adept", "متمكّن", "Adept", 6, Color.FromArgb("#40A9FF")),
        new(4, "graduate", "متخرّج", "Graduate", 9, Color.FromArgb("#2F7CF6")),
        new(5, "expert", "خبير", "Expert", 12, Color.FromArgb("#9254DE")),
        new(6, "master", "أستاذ", "Master", 15, Color.FromArgb("#FFA940")),
        new(7, "grandmaster", "أستاذ دولي كبير", "Grandmaster", 18, Color.FromArgb("#FF6A00")),
        new(8, "legend", "أسطورة", "Legend", 20, Color.FromArgb("#FF3546")),
    ];

    public static LotusRankInfo ForMasteredLines(int masteredCount)
    {
        LotusRankInfo current = All[0];
        foreach (var r in All)
        {
            if (masteredCount >= r.RequiredLines)
                current = r;
        }
        return current;
    }

    public static LotusRankInfo? NextRank(LotusRankInfo current) =>
        current.Index + 1 < All.Count ? All[current.Index + 1] : null;
}

public sealed record BoardPalette(
    Color Light,
    Color Dark,
    Color LastMove,
    Color Selected,
    Color CoordLight,
    Color CoordDark);

public static class BoardThemeExtensions
{
    public static BoardPalette GetPalette(this BoardThemeOption opt) => opt switch
    {
        BoardThemeOption.RoyalObsidian => new BoardPalette(
            Light: Color.FromArgb("#EFECE4"),
            Dark: Color.FromArgb("#364D43"),
            LastMove: Color.FromArgb("#78EAB308"),
            Selected: Color.FromArgb("#7822C55E"),
            CoordLight: Color.FromArgb("#364D43"),
            CoordDark: Color.FromArgb("#EFECE4")),

        BoardThemeOption.WalnutIvory => new BoardPalette(
            Light: Color.FromArgb("#F3ECE0"),
            Dark: Color.FromArgb("#6F4E37"),
            LastMove: Color.FromArgb("#78E5C07B"),
            Selected: Color.FromArgb("#7830D158"),
            CoordLight: Color.FromArgb("#6F4E37"),
            CoordDark: Color.FromArgb("#F3ECE0")),

        BoardThemeOption.LotusWarm => new BoardPalette(
            Light: Color.FromArgb("#F3EBDC"),
            Dark: Color.FromArgb("#B58763"),
            LastMove: Color.FromArgb("#6BFF8500"),
            Selected: Color.FromArgb("#7552C41A"),
            CoordLight: Color.FromArgb("#966B49"),
            CoordDark: Color.FromArgb("#F3EBDC")),

        BoardThemeOption.ClassicGreen => new BoardPalette(
            Light: Color.FromArgb("#EEEED2"),
            Dark: Color.FromArgb("#769656"),
            LastMove: Color.FromArgb("#77BACA2B"),
            Selected: Color.FromArgb("#77F6F669"),
            CoordLight: Color.FromArgb("#769656"),
            CoordDark: Color.FromArgb("#EEEED2")),

        BoardThemeOption.LotusSlate => new BoardPalette(
            Light: Color.FromArgb("#E8EDF2"),
            Dark: Color.FromArgb("#4A5D70"),
            LastMove: Color.FromArgb("#66FF8500"),
            Selected: Color.FromArgb("#7752C41A"),
            CoordLight: Color.FromArgb("#4A5D70"),
            CoordDark: Color.FromArgb("#E8EDF2")),

        BoardThemeOption.ClassicWood => new BoardPalette(
            Light: Color.FromArgb("#F0D9B5"),
            Dark: Color.FromArgb("#A97449"),
            LastMove: Color.FromArgb("#77CDD26A"),
            Selected: Color.FromArgb("#77F6F669"),
            CoordLight: Color.FromArgb("#9B683F"),
            CoordDark: Color.FromArgb("#F0D9B5")),

        BoardThemeOption.OceanBlue => new BoardPalette(
            Light: Color.FromArgb("#DEE3E6"),
            Dark: Color.FromArgb("#708FA3"),
            LastMove: Color.FromArgb("#7740A9FF"),
            Selected: Color.FromArgb("#77FF8500"),
            CoordLight: Color.FromArgb("#567285"),
            CoordDark: Color.FromArgb("#DEE3E6")),

        BoardThemeOption.RoyalAmethyst => new BoardPalette(
            Light: Color.FromArgb("#EFEAF6"),
            Dark: Color.FromArgb("#79579E"),
            LastMove: Color.FromArgb("#77FFA940"),
            Selected: Color.FromArgb("#7752C41A"),
            CoordLight: Color.FromArgb("#6B4B8E"),
            CoordDark: Color.FromArgb("#EFEAF6")),

        _ => GetPalette(BoardThemeOption.LotusWarm),
    };

    public static string Label(this BoardThemeOption opt, bool isArabic) => opt switch
    {
        BoardThemeOption.RoyalObsidian => isArabic ? "سبج وذهب ملكي" : "Royal Obsidian",
        BoardThemeOption.WalnutIvory => isArabic ? "جوزي وعاجي (أتيليه)" : "Walnut & Ivory",
        BoardThemeOption.LotusWarm => isArabic ? "لوتس الدافئ" : "Lotus Warm",
        BoardThemeOption.ClassicGreen => isArabic ? "أخضر البطولات" : "Tournament Green",
        BoardThemeOption.LotusSlate => isArabic ? "أردوازي داكن" : "Lotus Slate",
        BoardThemeOption.ClassicWood => isArabic ? "خشب كلاسيكي" : "Classic Wood",
        BoardThemeOption.OceanBlue => isArabic ? "أزرق محيطي" : "Ocean Blue",
        BoardThemeOption.RoyalAmethyst => isArabic ? "بنفسجي ملكي" : "Royal Amethyst",
        _ => opt.ToString(),
    };
}

public static class PieceStyleExtensions
{
    public static string Label(this PieceStyleOption opt, bool isArabic) => opt switch
    {
        PieceStyleOption.ClassicStaunton => isArabic ? "ستاونتون الأصلي" : "Staunton Classic",
        PieceStyleOption.Chessnut => isArabic ? "شيسنت الأنيق" : "Chessnut Pro",
        PieceStyleOption.LotusAmber => isArabic ? "فارس الذهبي" : "Fares Gold",
        PieceStyleOption.NeoModern => isArabic ? "نيو عصري" : "Neo Contrast",
        _ => opt.ToString(),
    };
}

public static class TextSizeExtensions
{
    public static double ScaleFactor(this TextSizeOption opt) => opt switch
    {
        TextSizeOption.Normal => 1.0,
        TextSizeOption.ExtraLarge => 1.24,
        _ => 1.12, // Default: Large (comfortable mobile & 10-inch tablet legibility)
    };

    public static string Label(this TextSizeOption opt, bool isArabic) => opt switch
    {
        TextSizeOption.Normal => isArabic ? "عادي" : "Normal",
        TextSizeOption.Large => isArabic ? "كبير (موصى به)" : "Large (Recommended)",
        TextSizeOption.ExtraLarge => isArabic ? "كبير جداً" : "Extra Large",
        _ => opt.ToString(),
    };
}

public static class TimeControlExtensions
{
    public static int InitialSeconds(this TimeControlOption opt) => opt switch
    {
        TimeControlOption.Unlimited => 0,
        TimeControlOption.Blitz3Plus2 => 180,
        TimeControlOption.Blitz5 => 300,
        TimeControlOption.Rapid10 => 600,
        _ => 0,
    };

    public static int IncrementSeconds(this TimeControlOption opt) => opt switch
    {
        TimeControlOption.Blitz3Plus2 => 2,
        _ => 0,
    };

    public static string Label(this TimeControlOption opt, bool isArabic) => opt switch
    {
        TimeControlOption.Unlimited => isArabic ? "غير محدود" : "Unlimited",
        TimeControlOption.Blitz3Plus2 => "3+2",
        TimeControlOption.Blitz5 => "5+0",
        TimeControlOption.Rapid10 => "10+0",
        _ => "∞",
    };
}

public sealed record ThemeStatRecord(int Attempts, int Solved);

public sealed record SavedGame(
    string Id,
    string Title,
    string White,
    string Black,
    string Result,
    string Pgn,
    string PlayedAtIso,
    string Mode,
    int MoveCount);

public enum MistakeBucket
{
    Mistake = 0,
    Unsure = 1,
    Mastered = 2,
}

public sealed record PersonalMistakeCard(
    string Id,
    string SourceTitle,
    string Fen,
    string BestMoveUci,
    string PlayedUci,
    string PlayedSan,
    string BestSan,
    string ExplanationAr,
    string ExplanationEn,
    int CentipawnLoss,
    MistakeBucket Bucket,
    int Repetitions,
    string AddedAtIso);

public sealed record LotusPalette(
    Color Bg,
    Color Surface,
    Color SurfaceElevated,
    Color Border,
    Color Text,
    Color TextMuted,
    Color Primary,
    Color PrimaryStart,
    Color PrimaryEnd,
    Color OnPrimary,
    Color Emerald,
    Color Amber,
    Color Sky,
    Color Coral,
    Color Purple)
{
    private static readonly LotusPalette DarkPalette = new(
        Bg: Color.FromArgb("#08090C"),
        Surface: Color.FromArgb("#111319"),
        SurfaceElevated: Color.FromArgb("#181C24"),
        Border: Color.FromArgb("#252B37"),
        Text: Color.FromArgb("#F5F7FA"),
        TextMuted: Color.FromArgb("#929AA8"),
        Primary: Color.FromArgb("#E5C07B"),
        PrimaryStart: Color.FromArgb("#EED091"),
        PrimaryEnd: Color.FromArgb("#C9A052"),
        OnPrimary: Color.FromArgb("#08090C"),
        Emerald: Color.FromArgb("#30D158"),
        Amber: Color.FromArgb("#FFD60A"),
        Sky: Color.FromArgb("#38BDF8"),
        Coral: Color.FromArgb("#C94A5A"),
        Purple: Color.FromArgb("#BF5AF2"));

    private static readonly LotusPalette LightPalette = new(
        Bg: Color.FromArgb("#F7F4EC"),
        Surface: Color.FromArgb("#FFFDF8"),
        SurfaceElevated: Color.FromArgb("#EDE7D9"),
        Border: Color.FromArgb("#DCD3C1"),
        Text: Color.FromArgb("#1C1C1E"),
        TextMuted: Color.FromArgb("#635D53"),
        Primary: Color.FromArgb("#9B7228"),
        PrimaryStart: Color.FromArgb("#B68A38"),
        PrimaryEnd: Color.FromArgb("#7D5A1B"),
        OnPrimary: Color.FromArgb("#FFFFFF"),
        Emerald: Color.FromArgb("#28CD41"),
        Amber: Color.FromArgb("#FF9F0A"),
        Sky: Color.FromArgb("#007AFF"),
        Coral: Color.FromArgb("#C94A5A"),
        Purple: Color.FromArgb("#AF52DE"));

    public static LotusPalette Get(bool isDark) => isDark ? DarkPalette : LightPalette;
}

public sealed record ProgressBackupSnapshot(
    int Version,
    string ExportedAtUtc,
    int PuzzleElo,
    int PuzzleStreak,
    int BestStreak,
    int BestRushScore,
    int BestVisionScore,
    int OpeningXp,
    int GamesReviewedCount,
    int PassedRankTests,
    int DailyStreak,
    int? ProficiencyScore,
    List<string> SolvedPuzzleIds,
    List<string> MasteredEndgameIds,
    List<string> MasteredOpeningLineIds,
    List<string> CompletedFoundationIds,
    List<string> CompletedCupIds,
    List<string> CompletedCourseLessonIds,
    List<string> CompletedCheckpointIds,
    List<string> TrainedDates,
    Dictionary<string, long> OpeningLineNextReviewUtc,
    Dictionary<string, ChessMind.Core.Services.MasteryProgress> LineMastery,
    Dictionary<string, ChessMind.Core.Services.CustomMoveChoice> CustomRepertoireMoves,
    Dictionary<string, ThemeStatRecord> ThemeStats,
    Dictionary<string, int> DailyActivityCounts,
    List<ChessMind.Core.Data.EcoOpeningLine> CustomEcoLines,
    List<SavedGame> SavedGames,
    List<PersonalMistakeCard> MistakeCards,
    Dictionary<string, string> LineNotes);
