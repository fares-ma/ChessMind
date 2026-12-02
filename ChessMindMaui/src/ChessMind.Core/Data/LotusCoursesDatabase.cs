using System.IO.Compression;
using System.Reflection;
using System.Text.Json;

namespace ChessMind.Core.Data;

public enum LotusSnippetType
{
    Lesson,
    KeyPosition,
    PlayableExercise,
    Puzzle,
    MoveToPlay,
    MoveToSquare,
    MoveFourTimes,
}

public sealed record LotusCourseQuiz(
    IReadOnlyList<string> OptionsEn,
    IReadOnlyList<string> OptionsAr,
    int CorrectOptionIndex)
{
    public IReadOnlyList<string> Options(bool isArabic) =>
        isArabic && OptionsAr.Count == OptionsEn.Count ? OptionsAr : OptionsEn;
}

public sealed record LotusCourseSnippet(
    LotusSnippetType Type,
    string Fen,
    string CommentEn,
    string CommentAr,
    IReadOnlyList<string> MovesUci,
    IReadOnlyDictionary<string, string> Arrows,
    IReadOnlyDictionary<string, string> Circles,
    LotusCourseQuiz? Quiz)
{
    public string Comment(bool isArabic) =>
        isArabic && !string.IsNullOrWhiteSpace(CommentAr) ? CommentAr : CommentEn;

    public bool IsInteractive => Type switch
    {
        LotusSnippetType.Lesson => Quiz is not null,
        LotusSnippetType.KeyPosition => MovesUci.Count > 0,
        LotusSnippetType.PlayableExercise => true,
        LotusSnippetType.Puzzle => MovesUci.Count > 0,
        LotusSnippetType.MoveToPlay => MovesUci.Count > 0 || Arrows.Count > 0,
        LotusSnippetType.MoveToSquare => Circles.Count > 0,
        LotusSnippetType.MoveFourTimes => true,
        _ => false,
    };
}

public sealed record LotusCourseLesson(
    string Id,
    string ChapterId,
    string SectionTitle,
    string Name,
    string TitleEn,
    string TitleAr,
    int XpReward,
    IReadOnlyList<LotusCourseSnippet> Snippets)
{
    public string Title(bool isArabic) =>
        isArabic && !string.IsNullOrWhiteSpace(TitleAr) ? TitleAr : TitleEn;
}

public sealed record LotusCourseSection(
    string SectionTitle,
    string DisplayTitleEn,
    string DisplayTitleAr,
    string IntroductionEn,
    string IntroductionAr,
    IReadOnlyList<LotusCourseLesson> Lessons)
{
    public string Title(bool isArabic) =>
        isArabic && !string.IsNullOrWhiteSpace(DisplayTitleAr) ? DisplayTitleAr : DisplayTitleEn;

    public string Introduction(bool isArabic) =>
        isArabic && !string.IsNullOrWhiteSpace(IntroductionAr) ? IntroductionAr : IntroductionEn;
}

public sealed record LotusCheckpointInfo(
    string Id,
    int Index,
    string TitleEn,
    string TitleAr,
    string PlanEn,
    string PlanAr)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string Plan(bool isArabic) => isArabic ? PlanAr : PlanEn;
}

public sealed record LotusCourseChapter(
    string ChapterId,
    int Order,
    string TitleEn,
    string TitleAr,
    IReadOnlyList<LotusCourseSection> Sections)
{
    public string Title(bool isArabic) =>
        isArabic && !string.IsNullOrWhiteSpace(TitleAr) ? TitleAr : TitleEn;

    public IEnumerable<LotusCourseLesson> AllLessons => Sections.SelectMany(s => s.Lessons);
}

/// <summary>
/// Full 14-chapter / 42-section / 162-lesson / 5,297-snippet Lotus curriculum loaded from
/// the embedded compact gzipped JSON packs (zero reflection, AOT-safe JsonDocument parsing).
/// </summary>
public sealed class LotusCoursesDatabase
{
    private static readonly Lazy<LotusCoursesDatabase> LazyInstance = new(Build, LazyThreadSafetyMode.ExecutionAndPublication);
    public static LotusCoursesDatabase Instance => LazyInstance.Value;
    public static bool IsLoaded => LazyInstance.IsValueCreated;

    public IReadOnlyList<LotusCourseChapter> Chapters { get; }
    public IReadOnlyList<LotusCheckpointInfo> Checkpoints { get; }
    public IReadOnlyDictionary<string, string> ArabicDictionary { get; }

    public int TotalChapters => Chapters.Count;
    public int TotalSections => Chapters.Sum(c => c.Sections.Count);
    public int TotalLessons => Chapters.Sum(c => c.Sections.Sum(s => s.Lessons.Count));
    public int TotalSnippets => Chapters.Sum(c => c.Sections.Sum(s => s.Lessons.Sum(l => l.Snippets.Count)));
    public int TotalQuizzes => Chapters.Sum(c => c.Sections.Sum(s => s.Lessons.Sum(l => l.Snippets.Count(sn => sn.Quiz is not null))));

    private LotusCoursesDatabase(
        IReadOnlyList<LotusCourseChapter> chapters,
        IReadOnlyList<LotusCheckpointInfo> checkpoints,
        IReadOnlyDictionary<string, string> arabicDict)
    {
        Chapters = chapters;
        Checkpoints = checkpoints;
        ArabicDictionary = arabicDict;
    }

    private static readonly Dictionary<string, (string En, string Ar)> ChapterTitles = new(StringComparer.Ordinal)
    {
        ["beginner_1"] = ("Chapter 1: Piece Mastery", "الفصل 1: إتقان حركة القطع"),
        ["beginner_2"] = ("Chapter 2: Checkmate & Endings", "الفصل 2: كش مات ونهاية المباراة"),
        ["beginner_4"] = ("Chapter 3: Material & Captures", "الفصل 3: المادة والتكسير"),
        ["beginner_5"] = ("Chapter 4: Special Moves & Checkmates", "الفصل 4: النقلات الخاصة وأنماط المات"),
        ["beginner_6"] = ("Chapter 5: Opening Principles", "الفصل 5: مبادئ الافتتاحية"),
        ["beginner_7"] = ("Chapter 6: Tactical Motifs I", "الفصل 6: الأنماط التكتيكية I"),
        ["beginner_8"] = ("Chapter 7: Tactical Motifs II", "الفصل 7: الأنماط التكتيكية II"),
        ["endgame_1"] = ("Chapter 8: Basic Checkmates", "الفصل 8: كش مات بالرخ والوزير"),
        ["endgame_2"] = ("Chapter 9: Stopping Passed Pawns", "الفصل 9: إيقاف ترقية البيادق"),
        ["endgame_3"] = ("Chapter 10: Edge Pawns & Opposition", "الفصل 10: بيادق الأطراف والتقابل"),
        ["endgame_4"] = ("Chapter 11: Deflection & Breakthrough", "الفصل 11: الإبعاد واختراق البيادق"),
        ["endgame_5"] = ("Chapter 12: Lone Pawn Promotion", "الفصل 12: ترقية البيدق الوحيد"),
        ["endgame_6"] = ("Chapter 13: Minor Piece Endgames", "الفصل 13: نهايات الفيل والحصان"),
        ["endgame_7"] = ("Chapter 14: Rook & Pawn Mastery", "الفصل 14: استراتيجيات الرخ والبيدق"),
    };

    private static LotusCoursesDatabase Build()
    {
        Assembly asm = typeof(LotusCoursesDatabase).Assembly;
        var arabicDict = new Dictionary<string, string>(StringComparer.Ordinal);
        var checkpoints = new List<LotusCheckpointInfo>();

        string? arRes = asm.GetManifestResourceNames()
            .FirstOrDefault(n => n.EndsWith("arabic_course_translations.json.gz", StringComparison.OrdinalIgnoreCase));
        if (arRes is not null)
        {
            using Stream? s = asm.GetManifestResourceStream(arRes);
            if (s is not null)
            {
                using var gz = new GZipStream(s, CompressionMode.Decompress);
                using var doc = JsonDocument.Parse(gz);
                var root = doc.RootElement;
                if (root.TryGetProperty("translations", out var trEl) && trEl.ValueKind == JsonValueKind.Object)
                {
                    foreach (var p in trEl.EnumerateObject())
                    {
                        if (p.Value.GetString() is { Length: > 0 } val)
                            arabicDict[p.Name] = val;
                    }
                }
                if (root.TryGetProperty("checkpoints", out var cpEl) && cpEl.ValueKind == JsonValueKind.Object)
                {
                    foreach (var p in cpEl.EnumerateObject())
                    {
                        var v = p.Value;
                        checkpoints.Add(new LotusCheckpointInfo(
                            Id: p.Name,
                            Index: v.TryGetProperty("index", out var ix) && ix.TryGetInt32(out int idx) ? idx : 0,
                            TitleEn: v.TryGetProperty("en", out var en) ? en.GetString() ?? p.Name : p.Name,
                            TitleAr: v.TryGetProperty("ar", out var ar) ? ar.GetString() ?? p.Name : p.Name,
                            PlanEn: v.TryGetProperty("plan_en", out var pen) ? pen.GetString() ?? "" : "",
                            PlanAr: v.TryGetProperty("plan_ar", out var par) ? par.GetString() ?? "" : ""));
                    }
                    checkpoints.Sort((a, b) => a.Index.CompareTo(b.Index));
                }
            }
        }

        var chapters = new List<LotusCourseChapter>();
        string? courseRes = asm.GetManifestResourceNames()
            .FirstOrDefault(n => n.EndsWith("courses_14ch.json.gz", StringComparison.OrdinalIgnoreCase));
        if (courseRes is not null)
        {
            using Stream? s = asm.GetManifestResourceStream(courseRes);
            if (s is not null)
            {
                using var gz = new GZipStream(s, CompressionMode.Decompress);
                using var doc = JsonDocument.Parse(gz);
                if (doc.RootElement.TryGetProperty("chapters", out var chArr) && chArr.ValueKind == JsonValueKind.Array)
                {
                    int chIdx = 0;
                    foreach (var chEl in chArr.EnumerateArray())
                    {
                        chIdx++;
                        string chId = chEl.GetProperty("chapter").GetString() ?? $"chapter_{chIdx}";
                        var (chEn, chAr) = ChapterTitles.TryGetValue(chId, out var titles)
                            ? titles
                            : (chId, chId);

                        var sections = new List<LotusCourseSection>();
                        if (chEl.TryGetProperty("sections", out var secArr) && secArr.ValueKind == JsonValueKind.Array)
                        {
                            foreach (var secEl in secArr.EnumerateArray())
                            {
                                string secTitle = ReadStringOrArray(secEl, "section_title", "");
                                string dispEn = ReadStringOrArray(secEl, "display_title", secTitle);
                                string dispAr = ReadStringOrArray(secEl, "display_title_ar", "");
                                if (string.IsNullOrWhiteSpace(dispAr)) dispAr = LookupAr(arabicDict, dispEn);
                                string introEn = ReadStringOrArray(secEl, "introduction", "");
                                string introAr = ReadStringOrArray(secEl, "introduction_ar", "");
                                if (string.IsNullOrWhiteSpace(introAr)) introAr = LookupAr(arabicDict, introEn);

                                var lessons = new List<LotusCourseLesson>();
                                if (secEl.TryGetProperty("elements", out var elArr) && elArr.ValueKind == JsonValueKind.Array)
                                {
                                    foreach (var el in elArr.EnumerateArray())
                                    {
                                        if (!el.TryGetProperty("data", out var data)) continue;
                                        string name = ReadStringOrArray(data, "name", $"lesson_{lessons.Count + 1}");
                                        string lTitleEn = ReadStringOrArray(data, "display_name", name);
                                        string lTitleAr = ReadStringOrArray(data, "display_name_ar", "");
                                        if (string.IsNullOrWhiteSpace(lTitleAr)) lTitleAr = LookupAr(arabicDict, lTitleEn);
                                        string lessonId = $"{chId}:{secTitle}:{name}";

                                        var snippets = new List<LotusCourseSnippet>();
                                        if (data.TryGetProperty("snippets", out var snArr) && snArr.ValueKind == JsonValueKind.Array)
                                        {
                                            foreach (var sn in snArr.EnumerateArray())
                                            {
                                                snippets.Add(ParseSnippet(sn, arabicDict));
                                            }
                                        }

                                        int xp = Math.Clamp(15 + (snippets.Count / 3), 15, 60);
                                        lessons.Add(new LotusCourseLesson(lessonId, chId, secTitle, name, lTitleEn, lTitleAr, xp, snippets));
                                    }
                                }
                                sections.Add(new LotusCourseSection(secTitle, dispEn, dispAr, introEn, introAr, lessons));
                            }
                        }

                        chapters.Add(new LotusCourseChapter(chId, chIdx, chEn, chAr, sections));
                    }
                }
            }
        }

        return new LotusCoursesDatabase(chapters, checkpoints, arabicDict);
    }

    private static LotusCourseSnippet ParseSnippet(JsonElement sn, IReadOnlyDictionary<string, string> arabicDict)
    {
        string typeStr = sn.TryGetProperty("type", out var tEl) ? tEl.GetString() ?? "lesson" : "lesson";
        LotusSnippetType type = typeStr switch
        {
            "key_position" => LotusSnippetType.KeyPosition,
            "playable_exercise" => LotusSnippetType.PlayableExercise,
            "puzzle" => LotusSnippetType.Puzzle,
            "move_to_play" => LotusSnippetType.MoveToPlay,
            "move_to_square" => LotusSnippetType.MoveToSquare,
            "move_four_times" => LotusSnippetType.MoveFourTimes,
            _ => LotusSnippetType.Lesson,
        };

        string fen = sn.TryGetProperty("fen", out var fEl) ? fEl.GetString() ?? Chess.ChessPosition.InitialFen : Chess.ChessPosition.InitialFen;
        string commentEn = sn.TryGetProperty("comment", out var cEl) && cEl.ValueKind == JsonValueKind.String ? cEl.GetString() ?? "" : "";
        string commentAr = sn.TryGetProperty("comment_ar", out var caEl) && caEl.ValueKind == JsonValueKind.String
            ? caEl.GetString() ?? ""
            : LookupAr(arabicDict, commentEn);

        var moves = new List<string>();
        if (sn.TryGetProperty("moves", out var mArr) && mArr.ValueKind == JsonValueKind.Array)
        {
            foreach (var mv in mArr.EnumerateArray())
            {
                if (mv.GetString() is { Length: >= 4 } u) moves.Add(u);
            }
        }

        var arrows = new Dictionary<string, string>(StringComparer.Ordinal);
        if (sn.TryGetProperty("arrows", out var aObj) && aObj.ValueKind == JsonValueKind.Object)
        {
            foreach (var prop in aObj.EnumerateObject())
            {
                if (prop.Value.GetString() is { } col) arrows[prop.Name] = col;
            }
        }

        var circles = new Dictionary<string, string>(StringComparer.Ordinal);
        if (sn.TryGetProperty("circles", out var cObj) && cObj.ValueKind == JsonValueKind.Object)
        {
            foreach (var prop in cObj.EnumerateObject())
            {
                if (prop.Value.GetString() is { } col) circles[prop.Name] = col;
            }
        }

        LotusCourseQuiz? quiz = null;
        if (sn.TryGetProperty("quiz", out var qObj) && qObj.ValueKind == JsonValueKind.Object)
        {
            var optsEn = new List<string>();
            if (qObj.TryGetProperty("options", out var oArr) && oArr.ValueKind == JsonValueKind.Array)
            {
                foreach (var o in oArr.EnumerateArray()) optsEn.Add(o.GetString() ?? "");
            }
            var optsAr = new List<string>();
            if (qObj.TryGetProperty("options_ar", out var oaArr) && oaArr.ValueKind == JsonValueKind.Array)
            {
                foreach (var o in oaArr.EnumerateArray()) optsAr.Add(o.GetString() ?? "");
            }
            int correctIdx = qObj.TryGetProperty("correct_option_index", out var ciEl) && ciEl.TryGetInt32(out int ci) ? ci : 0;
            if (optsEn.Count >= 2)
                quiz = new LotusCourseQuiz(optsEn, optsAr, Math.Clamp(correctIdx, 0, optsEn.Count - 1));
        }

        return new LotusCourseSnippet(type, fen, commentEn, commentAr, moves, arrows, circles, quiz);
    }

    private static string ReadStringOrArray(JsonElement el, string propName, string fallback)
    {
        if (!el.TryGetProperty(propName, out var p)) return fallback;
        if (p.ValueKind == JsonValueKind.String) return p.GetString() ?? fallback;
        if (p.ValueKind == JsonValueKind.Array)
        {
            var parts = new List<string>();
            foreach (var item in p.EnumerateArray())
            {
                if (item.ValueKind == JsonValueKind.String && item.GetString() is { Length: > 0 } s)
                    parts.Add(s);
            }
            return parts.Count > 0 ? string.Join(" ", parts) : fallback;
        }
        return fallback;
    }

    private static string LookupAr(IReadOnlyDictionary<string, string> dict, string en)
    {
        if (string.IsNullOrWhiteSpace(en)) return "";
        if (dict.TryGetValue(en, out string? found)) return found;
        string trimmed = en.Trim();
        return dict.TryGetValue(trimmed, out string? foundTrim) ? foundTrim : en;
    }
}
