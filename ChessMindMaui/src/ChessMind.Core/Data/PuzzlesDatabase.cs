using System.Globalization;
using System.IO.Compression;
using System.Reflection;

namespace ChessMind.Core.Data;

/// <summary>
/// Full offline tactical puzzle repository (~10,139 puzzles) combining curated PuzzlesData
/// with 9,820 Lichess CC0 puzzles from the embedded compressed TSV stream.
/// </summary>
public sealed class PuzzlesDatabase
{
    private static readonly Lazy<PuzzlesDatabase> LazyInstance = new(Build, LazyThreadSafetyMode.ExecutionAndPublication);
    public static PuzzlesDatabase Instance => LazyInstance.Value;
    public static bool IsLoaded => LazyInstance.IsValueCreated;

    public IReadOnlyList<ChessPuzzle> AllPuzzles { get; }
    private readonly Dictionary<string, IReadOnlyList<ChessPuzzle>> _byTheme;

    public int TotalCount => AllPuzzles.Count;

    private static readonly HashSet<string> SpecificThemes = new(
        PuzzlesData.Themes.Where(t => !string.Equals(t, "endgame", StringComparison.OrdinalIgnoreCase)),
        StringComparer.OrdinalIgnoreCase);

    private PuzzlesDatabase(
        IReadOnlyList<ChessPuzzle> all,
        Dictionary<string, IReadOnlyList<ChessPuzzle>> byTheme)
    {
        AllPuzzles = all;
        _byTheme = byTheme;
    }

    public IReadOnlyList<ChessPuzzle> Query(string? theme = null, int? minElo = null, int? maxElo = null)
    {
        IReadOnlyList<ChessPuzzle> pool = string.IsNullOrWhiteSpace(theme) || string.Equals(theme, "all", StringComparison.OrdinalIgnoreCase)
            ? AllPuzzles
            : (_byTheme.TryGetValue(theme, out IReadOnlyList<ChessPuzzle>? found) ? found : Array.Empty<ChessPuzzle>());

        if (minElo is null && maxElo is null)
            return pool;

        List<ChessPuzzle> filtered = [];
        foreach (ChessPuzzle p in pool)
        {
            if (minElo is { } mn && p.Rating < mn) continue;
            if (maxElo is { } mx && p.Rating > mx) continue;
            filtered.Add(p);
        }
        return filtered;
    }

    public ChessPuzzle SelectAdaptivePuzzle(
        int userElo,
        string? theme = null,
        int? minElo = null,
        int? maxElo = null,
        IReadOnlySet<string>? solvedIds = null,
        string? excludeId = null)
    {
        IReadOnlyList<ChessPuzzle> pool = Query(theme, minElo, maxElo);
        if (pool.Count == 0) pool = AllPuzzles;

        ChessPuzzle? bestUnsolved = null;
        int bestUnsolvedDiff = int.MaxValue;
        ChessPuzzle? fallbackAny = null;
        int fallbackDiff = int.MaxValue;

        foreach (ChessPuzzle p in pool)
        {
            if (!string.IsNullOrEmpty(excludeId) && string.Equals(p.Id, excludeId, StringComparison.Ordinal) && pool.Count > 1)
                continue;

            int diff = Math.Abs(p.Rating - userElo);
            if (solvedIds is null || !solvedIds.Contains(p.Id))
            {
                if (diff < bestUnsolvedDiff)
                {
                    bestUnsolvedDiff = diff;
                    bestUnsolved = p;
                    if (diff == 0) break;
                }
            }
            else if (diff < fallbackDiff)
            {
                fallbackDiff = diff;
                fallbackAny = p;
            }
        }

        return bestUnsolved ?? fallbackAny ?? pool[0];
    }

    private static PuzzlesDatabase Build()
    {
        List<ChessPuzzle> merged = [.. PuzzlesData.All];
        HashSet<string> seenIds = new(merged.Select(p => p.Id), StringComparer.Ordinal);
        HashSet<string> seenPositions = new(
            merged.Select(p => $"{p.Fen}|{string.Join(" ", p.MovesUci)}"),
            StringComparer.Ordinal);

        Dictionary<string, List<string>> rawTagsById = new(StringComparer.Ordinal);

        Assembly asm = typeof(PuzzlesDatabase).Assembly;
        string? resName = asm.GetManifestResourceNames()
            .FirstOrDefault(n => n.EndsWith("puzzles_cc0.tsv.gz", StringComparison.OrdinalIgnoreCase));

        if (resName is not null)
        {
            using Stream? stream = asm.GetManifestResourceStream(resName);
            if (stream is not null)
            {
                using var gz = new GZipStream(stream, CompressionMode.Decompress);
                using var reader = new StreamReader(gz);
                while (reader.ReadLine() is { } rawLine)
                {
                    if (string.IsNullOrEmpty(rawLine)) continue;
                    string[] parts = rawLine.Split('\t');
                    if (parts.Length < 5) continue;

                    string id = parts[0].Trim();
                    string fen = parts[1].Trim();
                    string movesStr = parts[2].Trim();
                    if (id.Length == 0 || fen.Length == 0 || movesStr.Length == 0) continue;
                    if (!int.TryParse(parts[3].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out int rating)) continue;
                    if (!seenIds.Add(id)) continue;

                    string[] movesUci = movesStr.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                    if (movesUci.Length < 2) continue;

                    string uniq = $"{fen}|{string.Join(" ", movesUci)}";
                    if (!seenPositions.Add(uniq)) continue;

                    string themesRaw = parts[4].Trim();
                    List<string> tags = [];
                    if (themesRaw.Length > 0)
                    {
                        foreach (string tok in themesRaw.Split(' ', StringSplitOptions.RemoveEmptyEntries))
                            tags.Add(MapTagToCurated(tok));
                    }

                    string primaryTheme = PickPrimaryTheme(tags);
                    var (titleAr, titleEn, hintAr, hintEn) = CopyForTheme(primaryTheme, rating);

                    ChessPuzzle pz = new(id, fen, movesUci, primaryTheme, rating, titleAr, titleEn, hintAr, hintEn);
                    merged.Add(pz);
                    if (tags.Count > 0)
                        rawTagsById[id] = tags;
                }
            }
        }

        Dictionary<string, List<ChessPuzzle>> index = new(StringComparer.OrdinalIgnoreCase);
        foreach (ChessPuzzle p in merged)
        {
            HashSet<string> keys = new(StringComparer.OrdinalIgnoreCase) { p.Theme };
            if (rawTagsById.TryGetValue(p.Id, out List<string>? tags))
            {
                foreach (string t in tags) keys.Add(t);
            }
            if (keys.Contains("backRankMate")) keys.Add("backRank");
            if (keys.Contains("backRank")) keys.Add("backRankMate");
            if (keys.Contains("promotion")) keys.Add("advancedPawn");

            foreach (string k in keys)
            {
                if (!index.TryGetValue(k, out List<ChessPuzzle>? list))
                {
                    list = [];
                    index[k] = list;
                }
                list.Add(p);
            }
        }

        Dictionary<string, IReadOnlyList<ChessPuzzle>> frozen = new(index.Count, StringComparer.OrdinalIgnoreCase);
        foreach ((string k, List<ChessPuzzle> list) in index)
            frozen[k] = list;

        return new PuzzlesDatabase(merged, frozen);
    }

    private static string MapTagToCurated(string rawTag) => rawTag switch
    {
        "backRankMate" => "backRank",
        "promotion" => "advancedPawn",
        _ => rawTag,
    };

    private static string PickPrimaryTheme(List<string> tags)
    {
        foreach (string t in tags)
        {
            if (SpecificThemes.Contains(t))
                return t;
        }
        foreach (string t in tags)
        {
            if (string.Equals(t, "endgame", StringComparison.OrdinalIgnoreCase))
                return "endgame";
        }
        foreach (string t in tags)
        {
            if (PuzzlesData.Themes.Contains(t, StringComparer.OrdinalIgnoreCase))
                return t;
        }
        return "fork";
    }

    private static (string TitleAr, string TitleEn, string HintAr, string HintEn) CopyForTheme(string theme, int rating) => theme switch
    {
        "mateIn1" => ("كش مات في نقلة", "Mate in 1", "ابحث عن الضربة القاضية التي تنهي الدور فوراً.", "Find the immediate checkmating move."),
        "mateIn2" => ("كش مات في نقلتين", "Mate in 2", "ابدأ بكش أو تضحية إجبارية تمهد للمات.", "Force the king with a check or sacrifice to mate next move."),
        "mateIn3" => ("كش مات في 3 نقلات", "Mate in 3", "احسب التسلسل الإجباري بالكامل حتى كش مات.", "Calculate the forcing sequence cleanly to checkmate."),
        "fork" => ("شوكة تكتيكية", "Tactical Fork", "هاجم قطعتين ثمينتين في نقلة واحدة.", "Attack two valuable targets simultaneously."),
        "pin" => ("تكتيك التثبيت", "Tactical Pin", "استغل القطعة المثبتة أمام الملك أو قطعة أثمن.", "Exploit the pinned defender cleanly."),
        "skewer" => ("تكتيك السيخ", "Skewer Tactic", "هاجم القطعة الثمينة لخطف ما خلفها.", "Attack the higher-value piece to win what sits behind it."),
        "discoveredAttack" => ("هجوم مكشوف", "Discovered Attack", "حرّك القطعة الأمامية بإيقاع لتكشف خطراً خلفها.", "Unleash a hidden attacker with tempo."),
        "sacrifice" => ("تضحية حاسمة", "Tactical Sacrifice", "ضحِّ لتدمير الدفاع وفتح الخطوط.", "Sacrifice material to break open the position."),
        "deflection" => ("تشتيت المدافع", "Deflection", "اسحب المدافع الحرج بعيداً عن واجبه.", "Lure the key defender away from its duty."),
        "backRank" => ("تكتيك الصف الخلفي", "Back-Rank Tactic", "استغل ضعف الصف الأخير لدى الخصم!", "Exploit the opponent's exposed back rank."),
        "trappedPiece" => ("قطعة محاصرة", "Trapped Piece", "أغلق كل منافذ الهروب أمام قطعة الخصم.", "Cut off every escape square of an enemy piece."),
        "capturingDefender" => ("إزالة المدافع", "Capturing the Defender", "أزِل القطعة الحامية لتنهار الترسانة الدفاعية.", "Eliminate the piece guarding a key target."),
        "clearance" => ("تضحية التفريغ", "Clearance", "أفرغ المربع أو الخط لقطعة أخرى قاتلة.", "Vacate the square or file for a decisive follow-up."),
        "doubleCheck" => ("كش مزدوج", "Double Check", "الكش المزدوج يجبر الملك على التحرك فوراً.", "Double check forces the king to move."),
        "exposedKing" => ("الملك المكشوف", "Exposed King Hunt", "طارد الملك العاري قبل أن يعيد ترتيب دفاعه.", "Hunt the exposed king without giving a breather."),
        "kingsideAttack" => ("هجوم جناح الملك", "Kingside Attack", "ركز القطع والبيادق نحو حصون الملك.", "Coordinate pieces directly against the castled king."),
        "quietMove" => ("النقلة الهادئة القاتلة", "Quiet Winning Move", "أحياناً تفوق النقلة الهادئة أي كش مباشر.", "Sometimes a quiet consolidating threat is unstoppable."),
        "xRayAttack" => ("هجوم الأشعة", "X-Ray Attack", "دافع أو اضغط من خلف قطعة أخرى على نفس الخط.", "Maintain tactical control through intervening pieces."),
        "advancedPawn" => ("بيدق متقدم / ترقية", "Passed Pawn Promotion", "ادعم البيدق الحر أو رقِّه لكسب ميزة حاسمة.", "Push or promote your passed pawn decisively."),
        "bishopEndgame" => ("تكتيك نهاية الفيل", "Bishop Endgame Tactic", "نشّط الملك وسيطر على الأوتار الفاصلة.", "Use king activity and diagonals in the bishop endgame."),
        "rookEndgame" => ("تكتيك نهاية الرخ", "Rook Endgame Tactic", "نشاط الرخاخ والصف السابع يحسم النهاية.", "Activate your rook on open files and the 7th rank."),
        "zugzwang" => ("تسوكزفانغ", "Zugzwang", "اضغط الخصم حتى تصبح كل نقلاته ضارة.", "Tighten the grip until any move hurts the opponent."),
        "intermezzo" => ("نقلة بينية", "Zwischenzug / Intermezzo", "ابحث عن ضربة وسطى قبل الاستعادة المتوقعة.", "Insert an unexpected intermediate threat first."),
        _ => ($"تكتيك تصنيف {rating}", $"Tactical Puzzle ({rating})", "ابحث عن النقلة الأقوى التي تقلب الموقف لصالحك.", "Find the sharpest tactical continuation."),
    };
}
