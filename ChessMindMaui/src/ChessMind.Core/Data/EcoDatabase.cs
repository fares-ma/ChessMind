using System.IO.Compression;
using System.Reflection;
using ChessMind.Core.Chess;

namespace ChessMind.Core.Data;

/// <summary>
/// Full offline ECO Encyclopedia (~3,900+ lines) combining curated EcoOpeningsData (78 detailed lines)
/// with 3,864 classified CC0 ECO lines + Arabic opening family translation and O(1) lookup.
/// </summary>
public sealed class EcoDatabase
{
    private static readonly Lazy<EcoDatabase> LazyInstance = new(Build, LazyThreadSafetyMode.ExecutionAndPublication);
    public static EcoDatabase Instance => LazyInstance.Value;
    public static bool IsLoaded => LazyInstance.IsValueCreated;
    public static int FastTotalCount => LazyInstance.IsValueCreated ? LazyInstance.Value.TotalCount : 3942;

    public IReadOnlyList<EcoOpeningLine> AllLines { get; }
    private readonly Dictionary<string, EcoOpeningLine> _bySequenceKey;

    public int TotalCount => AllLines.Count;

    private EcoDatabase(
        IReadOnlyList<EcoOpeningLine> allLines,
        Dictionary<string, EcoOpeningLine> bySequenceKey)
    {
        AllLines = allLines;
        _bySequenceKey = bySequenceKey;
    }

    public IReadOnlyList<EcoOpeningLine> Search(
        string? query,
        string? category = null,
        Side? side = null,
        IReadOnlyList<EcoOpeningLine>? extraLines = null,
        int limit = 80)
    {
        string q = query?.Trim() ?? string.Empty;
        bool hasCat = !string.IsNullOrWhiteSpace(category) &&
                      !string.Equals(category, "all", StringComparison.OrdinalIgnoreCase);
        bool customOnly = string.Equals(category, "custom", StringComparison.OrdinalIgnoreCase);

        List<EcoOpeningLine> results = [];

        void Scan(IEnumerable<EcoOpeningLine> source)
        {
            foreach (EcoOpeningLine line in source)
            {
                if (results.Count >= limit) return;
                if (customOnly && !line.IsCustom) continue;
                if (hasCat && !customOnly && !string.Equals(line.Category, category, StringComparison.OrdinalIgnoreCase)) continue;
                if (side is { } s && line.PlayerSide != s) continue;

                if (q.Length == 0 ||
                    line.Eco.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                    line.NameEn.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                    line.NameAr.Contains(q, StringComparison.OrdinalIgnoreCase))
                {
                    results.Add(line);
                }
            }
        }

        if (extraLines is { Count: > 0 }) Scan(extraLines);
        if (!customOnly) Scan(AllLines);
        return results;
    }

    public EcoOpeningLine? IdentifyOpening(
        IReadOnlyList<string> movesUci,
        IReadOnlyList<EcoOpeningLine>? extraLines = null)
    {
        if (movesUci.Count == 0) return null;

        if (extraLines is { Count: > 0 })
        {
            EcoOpeningLine? customBest = null;
            int bestLen = 0;
            foreach (EcoOpeningLine line in extraLines)
            {
                if (line.MovesUci.Count == 0 || line.MovesUci.Count > movesUci.Count || line.MovesUci.Count <= bestLen)
                    continue;
                bool match = true;
                for (int i = 0; i < line.MovesUci.Count; i++)
                {
                    if (!string.Equals(line.MovesUci[i], movesUci[i], StringComparison.OrdinalIgnoreCase))
                    {
                        match = false;
                        break;
                    }
                }
                if (match)
                {
                    customBest = line;
                    bestLen = line.MovesUci.Count;
                }
            }
            if (customBest is not null) return customBest;
        }

        int maxCheck = Math.Min(movesUci.Count, 24);
        for (int len = maxCheck; len >= 1; len--)
        {
            string key = string.Join(" ", movesUci.Take(len));
            if (_bySequenceKey.TryGetValue(key, out EcoOpeningLine? hit))
                return hit;
        }
        return null;
    }

    private static EcoDatabase Build()
    {
        List<EcoOpeningLine> merged = [.. EcoOpeningsData.All];
        Dictionary<string, EcoOpeningLine> bySeq = new(StringComparer.OrdinalIgnoreCase);
        foreach (EcoOpeningLine item in merged)
        {
            if (item.MovesUci.Count == 0) continue;
            string key = string.Join(" ", item.MovesUci);
            bySeq.TryAdd(key, item);
        }

        Assembly asm = typeof(EcoDatabase).Assembly;
        string? resName = asm.GetManifestResourceNames()
            .FirstOrDefault(n => n.EndsWith("eco_openings.tsv.gz", StringComparison.OrdinalIgnoreCase));

        if (resName is not null)
        {
            using Stream? stream = asm.GetManifestResourceStream(resName);
            if (stream is not null)
            {
                using var gz = new GZipStream(stream, CompressionMode.Decompress);
                using var reader = new StreamReader(gz);
                int idx = 0;
                while (reader.ReadLine() is { } rawLine)
                {
                    if (string.IsNullOrEmpty(rawLine)) continue;
                    string[] parts = rawLine.Split('\t');
                    if (parts.Length < 4) continue;

                    string eco = parts[0].Trim();
                    string nameEn = parts[1].Trim();
                    string uciStr = parts[2].Trim();
                    string sanStr = parts[3].Trim();
                    if (eco.Length == 0 || nameEn.Length == 0 || uciStr.Length == 0) continue;
                    if (bySeq.ContainsKey(uciStr)) continue;

                    string[] movesUci = uciStr.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                    if (movesUci.Length == 0) continue;

                    string[] movesSan = sanStr.Length == 0
                        ? movesUci
                        : sanStr.Split(' ', StringSplitOptions.RemoveEmptyEntries);

                    string nameAr = TranslateOpeningNameToArabic(nameEn);
                    string category = CategoryForEco(eco);
                    Side side = InferSide(nameEn, movesUci.Length);
                    int difficulty = Math.Clamp((movesUci.Length + 1) / 2, 1, 3);
                    string previewSan = string.Join(" ", movesSan.Take(6));

                    var line = new EcoOpeningLine(
                        Id: $"cc0_{eco.ToLowerInvariant()}_{idx++}",
                        Eco: eco,
                        NameAr: nameAr,
                        NameEn: nameEn,
                        PlayerSide: side,
                        Category: category,
                        MovesUci: movesUci,
                        MovesSan: movesSan,
                        IdeaAr: $"خط افتتاحي مصنف ({eco}): {nameAr} ({previewSan}).",
                        IdeaEn: $"ECO {eco} line: {nameEn} ({previewSan}).",
                        KeyTrapAr: "اتبع ترتيب النقلات بدقة وراقب التكتيكات المبكرة في هذا التفرّع.",
                        KeyTrapEn: "Follow move-order precision and watch for early tactical motifs.",
                        Difficulty: difficulty);

                    merged.Add(line);
                    bySeq[uciStr] = line;
                }
            }
        }

        return new EcoDatabase(merged, bySeq);
    }

    private static string CategoryForEco(string eco) => char.ToUpperInvariant(eco[0]) switch
    {
        'A' => "flank",
        'B' => "semiOpen",
        'C' => "open",
        'D' => "closed",
        'E' => "indian",
        _ => "flank",
    };

    private static Side InferSide(string nameEn, int plyCount)
    {
        if (nameEn.Contains("Defense", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Counter", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Sicilian", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("French", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Caro-Kann", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Petrov", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Philidor", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Scandinavian", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Indian", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Slav", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Pirc", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Alekhine", StringComparison.OrdinalIgnoreCase) ||
            nameEn.Contains("Benoni", StringComparison.OrdinalIgnoreCase))
        {
            return Side.Black;
        }
        return plyCount % 2 == 0 ? Side.Black : Side.White;
    }

    private static string TranslateOpeningNameToArabic(string nameEn)
    {
        foreach (var (en, ar) in FamilyTranslations)
        {
            if (nameEn.StartsWith(en, StringComparison.OrdinalIgnoreCase))
            {
                string rest = nameEn[en.Length..].Trim(' ', ':', '-', ',');
                return rest.Length == 0 ? ar : $"{ar} — {rest}";
            }
        }
        return nameEn;
    }

    private static readonly (string En, string Ar)[] FamilyTranslations =
    [
        ("Sicilian Defense", "الدفاع الصقلي"),
        ("French Defense", "الدفاع الفرنسي"),
        ("Caro-Kann Defense", "دفاع كارو-كان"),
        ("Italian Game", "الافتتاح الإيطالي"),
        ("Ruy Lopez", "روي لوبيز (الإسباني)"),
        ("Spanish Opening", "الافتتاح الإسباني"),
        ("Queen's Gambit Declined", "غامبيت الوزير المرفوض"),
        ("Queen's Gambit Accepted", "غامبيت الوزير المقبول"),
        ("Queen's Gambit", "غامبيت الوزير"),
        ("King's Indian Defense", "الدفاع الهندي الملكي"),
        ("King's Indian Attack", "الهجوم الهندي الملكي"),
        ("Nimzo-Indian Defense", "الدفاع النيمزو-هندي"),
        ("Queen's Indian Defense", "الدفاع الهندي للوزير"),
        ("Bogo-Indian Defense", "دفاع بوغو-هندي"),
        ("Old Indian Defense", "الدفاع الهندي القديم"),
        ("Grünfeld Defense", "دفاع غرونفيلد"),
        ("Grunfeld Defense", "دفاع غرونفيلد"),
        ("Semi-Slav Defense", "الدفاع شبه السلافي"),
        ("Slav Defense", "الدفاع السلافي"),
        ("London System", "نظام لندن"),
        ("Catalan Opening", "الافتتاح الكتالوني"),
        ("Scotch Game", "الافتتاح الاسكتلندي"),
        ("Vienna Gambit", "غامبيت فيينا"),
        ("Vienna Game", "افتتاح فيينا"),
        ("King's Gambit", "غامبيت الملك"),
        ("Petrov's Defense", "دفاع بتروف"),
        ("Philidor Defense", "دفاع فيليدور"),
        ("Scandinavian Defense", "الدفاع الإسكندنافي"),
        ("Pirc Defense", "دفاع بيرتس"),
        ("Modern Defense", "الدفاع الحديث"),
        ("Alekhine Defense", "دفاع أليخين"),
        ("Benoni Defense", "دفاع بينوني"),
        ("Benko Gambit", "غامبيت بينكو"),
        ("Dutch Defense", "الدفاع الهولندي"),
        ("Bird Opening", "افتتاح بيرد"),
        ("English Opening", "الافتتاح الإنجليزي"),
        ("Réti Opening", "افتتاح ريتي"),
        ("Reti Opening", "افتتاح ريتي"),
        ("Four Knights Game", "افتتاح الفرسان الأربعة"),
        ("Bishop's Opening", "افتتاح الفيل"),
        ("Evans Gambit", "غامبيت إيفانز"),
        ("Colle System", "نظام كولي"),
        ("Torre Attack", "هجوم توري"),
        ("Trompowsky Attack", "هجوم ترومبوفسكي"),
        ("Tarrasch Defense", "دفاع تاراش"),
        ("Nimzo-Larsen Attack", "هجوم نيمزو-لارسن"),
        ("Budapest Defense", "دفاع بودابست"),
        ("Polish Opening", "الافتتاح البولندي"),
        ("Grob Opening", "افتتاح غروب"),
        ("Queen's Pawn Game", "افتتاح بيدق الوزير"),
        ("King's Pawn Game", "افتتاح بيدق الملك"),
        ("Zukertort Opening", "افتتاح زوكيرتورت"),
    ];
}
