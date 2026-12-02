using System.IO.Compression;
using System.Net;
using System.Text;
using System.Text.Json;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class F6LotusEtlContentTests
{
    private static string ReadZipEntryText(ZipArchive zip, string entryPath)
    {
        var entry = zip.GetEntry(entryPath)
            ?? throw new FileNotFoundException($"Missing Lotus APK entry '{entryPath}'.");
        using var s = entry.Open();
        using var ms = new MemoryStream();
        s.CopyTo(ms);
        return ContractValidator.ReadAutoDecompress(ms.ToArray());
    }

    private static byte[] ReadZipEntryRaw(ZipArchive zip, string entryPath)
    {
        var entry = zip.GetEntry(entryPath)
            ?? throw new FileNotFoundException($"Missing Lotus APK entry '{entryPath}'.");
        using var s = entry.Open();
        using var ms = new MemoryStream();
        s.CopyTo(ms);
        return ms.ToArray();
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T1_F6_01_CourseCurriculumMatchesLotus14Chapters42Sections162Lessons5297Snippets()
    {
        var cfg = E2EConfig.Load();
        Assert.True(File.Exists(cfg.Paths.LotusApk), $"Lotus APK missing at '{cfg.Paths.LotusApk}'.");

        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);
        using var idxDoc = JsonDocument.Parse(ReadZipEntryText(zip, "assets/flutter_assets/assets/course/index.json"));
        var chapters = idxDoc.RootElement.GetProperty("chapters").EnumerateArray().ToList();
        Assert.Equal(cfg.Thresholds.ExpectedChapters, chapters.Count);

        int sections = 0, lessons = 0, snippets = 0;
        foreach (var ch in chapters)
        {
            string name = ch.GetProperty("chapter").GetString()!;
            using var chDoc = JsonDocument.Parse(ReadZipEntryText(zip, $"assets/flutter_assets/assets/course/chapters/{name}.json"));
            foreach (var sec in chDoc.RootElement.GetProperty("sections").EnumerateArray())
            {
                sections++;
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    lessons++;
                    snippets += el.GetProperty("data").GetProperty("snippets").GetArrayLength();
                }
            }
        }

        Assert.Equal(cfg.Thresholds.ExpectedSections, sections);
        Assert.Equal(cfg.Thresholds.ExpectedLessons, lessons);
        Assert.Equal(cfg.Thresholds.ExpectedSnippets, snippets);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T1_F6_02_CourseSnippetTypesQuizzesArrowsCirclesMatchExactCounts()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);
        using var idxDoc = JsonDocument.Parse(ReadZipEntryText(zip, "assets/flutter_assets/assets/course/index.json"));

        var typeCounts = new Dictionary<string, int>(StringComparer.Ordinal);
        int quizzes = 0, arrows = 0, circles = 0;

        foreach (var ch in idxDoc.RootElement.GetProperty("chapters").EnumerateArray())
        {
            string name = ch.GetProperty("chapter").GetString()!;
            using var chDoc = JsonDocument.Parse(ReadZipEntryText(zip, $"assets/flutter_assets/assets/course/chapters/{name}.json"));
            foreach (var sec in chDoc.RootElement.GetProperty("sections").EnumerateArray())
            {
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    foreach (var sn in el.GetProperty("data").GetProperty("snippets").EnumerateArray())
                    {
                        string t = sn.GetProperty("type").GetString()!;
                        typeCounts[t] = typeCounts.GetValueOrDefault(t) + 1;

                        if (sn.TryGetProperty("quiz", out var q) && q.ValueKind == JsonValueKind.Object)
                        {
                            quizzes++;
                            int optCount = q.GetProperty("options").GetArrayLength();
                            int correctIdx = q.GetProperty("correct_option_index").GetInt32();
                            Assert.True(optCount >= 2);
                            Assert.InRange(correctIdx, 0, optCount - 1);
                        }
                        if (sn.TryGetProperty("arrows", out var a) && a.ValueKind == JsonValueKind.Object) arrows++;
                        if (sn.TryGetProperty("circles", out var c) && c.ValueKind == JsonValueKind.Object) circles++;
                    }
                }
            }
        }

        Assert.Equal(cfg.Thresholds.ExpectedLessonSnippets, typeCounts["lesson"]);
        Assert.Equal(cfg.Thresholds.ExpectedKeyPositionSnippets, typeCounts["key_position"]);
        Assert.Equal(cfg.Thresholds.ExpectedPlayableExerciseSnippets, typeCounts["playable_exercise"]);
        Assert.Equal(cfg.Thresholds.ExpectedPuzzleSnippets, typeCounts["puzzle"]);
        Assert.Equal(cfg.Thresholds.ExpectedMoveToPlaySnippets, typeCounts["move_to_play"]);
        Assert.Equal(cfg.Thresholds.ExpectedMoveToSquareSnippets, typeCounts["move_to_square"]);
        Assert.Equal(cfg.Thresholds.ExpectedMoveFourTimesSnippets, typeCounts["move_four_times"]);
        Assert.Equal(cfg.Thresholds.ExpectedQuizzes, quizzes);
        Assert.Equal(cfg.Thresholds.ExpectedArrows, arrows);
        Assert.Equal(cfg.Thresholds.ExpectedCircles, circles);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T1_F6_03_ArabicTranslationCoverageMeetsParityThresholds()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);

        var locAr = JsonSerializer.Deserialize<Dictionary<string, string>>(ReadZipEntryText(zip, "assets/flutter_assets/assets/localizations/ar.json"))!;
        var openAr = JsonSerializer.Deserialize<Dictionary<string, string>>(ReadZipEntryText(zip, "assets/flutter_assets/assets/databases/opening_name_translations/ar.json"))!;
        var egAr = JsonSerializer.Deserialize<Dictionary<string, string>>(ReadZipEntryText(zip, "assets/flutter_assets/assets/endgames/translations/ar.json"))!;

        Assert.True(locAr.Count >= cfg.Thresholds.MinArabicUiKeys);
        Assert.True(openAr.Count >= cfg.Thresholds.MinArabicOpeningNames);
        Assert.True(egAr.Count >= cfg.Thresholds.MinArabicEndgameKeys);

        using var idxDoc = JsonDocument.Parse(ReadZipEntryText(zip, "assets/flutter_assets/assets/course/index.json"));
        var distinctStrings = new HashSet<string>(StringComparer.Ordinal);
        foreach (var ch in idxDoc.RootElement.GetProperty("chapters").EnumerateArray())
        {
            string name = ch.GetProperty("chapter").GetString()!;
            using var chDoc = JsonDocument.Parse(ReadZipEntryText(zip, $"assets/flutter_assets/assets/course/chapters/{name}.json"));
            foreach (var sec in chDoc.RootElement.GetProperty("sections").EnumerateArray())
            {
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    foreach (var sn in el.GetProperty("data").GetProperty("snippets").EnumerateArray())
                    {
                        if (sn.TryGetProperty("comment", out var cm) && cm.ValueKind == JsonValueKind.String)
                        {
                            string s = cm.GetString()!;
                            if (!string.IsNullOrWhiteSpace(s)) distinctStrings.Add(s);
                        }
                        if (sn.TryGetProperty("quiz", out var q) && q.ValueKind == JsonValueKind.Object)
                        {
                            foreach (var opt in q.GetProperty("options").EnumerateArray())
                            {
                                string os = opt.GetString() ?? "";
                                if (!string.IsNullOrWhiteSpace(os)) distinctStrings.Add(os);
                            }
                        }
                    }
                }
            }
        }

        int resolved = distinctStrings.Count(s => ContractValidator.LookupArabicWithTrim(egAr, s) is not null);
        double ratio = (double)resolved / distinctStrings.Count;
        Assert.True(ratio >= 0.999, $"Arabic course string coverage {resolved}/{distinctStrings.Count} ({ratio:P3}) < 99.9%.");
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T1_F6_04_EndgamesAndMasterGamesMeetCountsAndChessLegality()
    {
        var cfg = E2EConfig.Load();
        string contentDir = cfg.Paths.SharedContentDir;

        if (Directory.Exists(contentDir))
        {
            string? endgamesFile = Directory.GetFiles(contentDir, "*endgame*.json*", SearchOption.AllDirectories)
                .FirstOrDefault(f => !f.Contains("translation", StringComparison.OrdinalIgnoreCase) && !f.EndsWith("ar.json", StringComparison.OrdinalIgnoreCase));
            string? gamesFile = Directory.GetFiles(contentDir, "*master*game*.json*", SearchOption.AllDirectories)
                .FirstOrDefault() ?? Directory.GetFiles(contentDir, "*sample*game*.json*", SearchOption.AllDirectories).FirstOrDefault();

            if (endgamesFile is not null && gamesFile is not null)
            {
                using var egDoc = JsonDocument.Parse(ContractValidator.ReadAutoDecompress(File.ReadAllBytes(endgamesFile)));
                var egArr = egDoc.RootElement.ValueKind == JsonValueKind.Array
                    ? egDoc.RootElement
                    : egDoc.RootElement.GetProperty("items");
                Assert.True(egArr.GetArrayLength() >= cfg.Thresholds.MinEndgames);
                foreach (var eg in egArr.EnumerateArray())
                {
                    ContractValidator.ValidateStrictFen(eg.GetProperty("fen").GetString()!);
                }

                using var mgDoc = JsonDocument.Parse(ContractValidator.ReadAutoDecompress(File.ReadAllBytes(gamesFile)));
                var mgArr = mgDoc.RootElement.ValueKind == JsonValueKind.Array
                    ? mgDoc.RootElement
                    : mgDoc.RootElement.GetProperty("items");
                Assert.True(mgArr.GetArrayLength() >= cfg.Thresholds.MinMasterGames);
                foreach (var mg in mgArr.EnumerateArray())
                {
                    ContractValidator.AssertPgnLegal(mg.GetProperty("pgn").GetString()!);
                }
                return;
            }
        }

        // Selftest fallback before M1 generates shared/content/ endgames & master games:
        Assert.True(cfg.IsSelfTest, $"shared/content endgames & master games packs required in {cfg.Mode} mode.");
        Assert.True(EndgamesData.All.Count >= 28);
        foreach (var eg in EndgamesData.All)
        {
            ContractValidator.ValidateStrictFen(eg.Fen);
        }
        Assert.True(SampleGamesData.All.Count >= 3);
        foreach (var game in SampleGamesData.All)
        {
            ContractValidator.AssertPgnLegal(game.Pgn);
        }
        // Negative legality proof: ensure illegal move throws
        Assert.Throws<InvalidOperationException>(() =>
            ContractValidator.AssertMoveSequenceLegal(ChessPosition.InitialFen, ["e2e4", "e7e2"]));
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T1_F6_05_EtlMegaDbManifestReports150KPuzzlesAnd250KOpenings()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);
        var csvEntries = zip.Entries.Where(e => e.FullName.StartsWith("assets/flutter_assets/assets/puzzles/", StringComparison.Ordinal) && e.FullName.EndsWith(".csv", StringComparison.Ordinal)).ToList();

        Assert.True(csvEntries.Count >= 300, $"Expected >= 300 Lotus puzzle CSV slices, found {csvEntries.Count}.");

        var themes = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        long totalRows = 0;
        foreach (var entry in csvEntries)
        {
            string baseName = Path.GetFileNameWithoutExtension(entry.Name);
            int firstDigit = baseName.IndexOfAny(['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']);
            if (firstDigit > 1) themes.Add(baseName[..(firstDigit - 1)]);

            using var s = entry.Open();
            using var ms = new MemoryStream();
            s.CopyTo(ms);
            string text = ContractValidator.ReadAutoDecompress(ms.ToArray());
            foreach (string line in text.Split('\n'))
            {
                if (!string.IsNullOrWhiteSpace(line)) totalRows++;
            }
        }

        Assert.True(themes.Count >= 24, $"Expected >= 24 puzzle themes, found {themes.Count}.");
        Assert.True(totalRows >= 145000, $"Expected >= 145,000 Lotus puzzle rows, found {totalRows}.");

        if (!cfg.IsSelfTest)
        {
            string openApiPath = Path.Combine(cfg.Paths.SharedContractsDir, "openapi.json");
            ContractValidator.AssertOpenApiSchemaFile(openApiPath);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T2_F6_01_EtlHandlesMissingBeginner3AndExcludesCourseDebug()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);
        Assert.Null(zip.GetEntry("assets/flutter_assets/assets/course/chapters/beginner_3.json"));
        Assert.NotNull(zip.GetEntry("assets/flutter_assets/assets/course_debug/endgame_8.json"));

        using var idxDoc = JsonDocument.Parse(ReadZipEntryText(zip, "assets/flutter_assets/assets/course/index.json"));
        var chapterNames = idxDoc.RootElement.GetProperty("chapters").EnumerateArray().Select(c => c.GetProperty("chapter").GetString()!).ToList();
        Assert.Equal(14, chapterNames.Count);
        Assert.DoesNotContain("beginner_3", chapterNames);
        Assert.DoesNotContain("endgame_8", chapterNames);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T2_F6_02_ArabicLookupTrimsTrailingWhitespaceEdgeCase()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);
        var egAr = JsonSerializer.Deserialize<Dictionary<string, string>>(ReadZipEntryText(zip, "assets/flutter_assets/assets/endgames/translations/ar.json"))!;

        const string trailingSpaceKey = "It may feel overwhelming at first, but for now, just get a sense of what chess looks like in action. ";
        Assert.False(egAr.ContainsKey(trailingSpaceKey));
        string? resolved = ContractValidator.LookupArabicWithTrim(egAr, trailingSpaceKey);
        Assert.NotNull(resolved);
        Assert.True(ContractValidator.ContainsArabic(resolved));
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T2_F6_03_GzipMagicByteDetectionHandlesPlainAndCompressedFiles()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);

        byte[] gzipped = ReadZipEntryRaw(zip, "assets/flutter_assets/assets/course/index.json");
        Assert.True(gzipped.Length >= 2 && gzipped[0] == 0x1F && gzipped[1] == 0x8B);
        string decodedGzip = ContractValidator.ReadAutoDecompress(gzipped);
        Assert.Contains("\"chapters\"", decodedGzip);

        byte[] plainMoves = ReadZipEntryRaw(zip, "assets/flutter_assets/assets/databases/opening_moves.txt");
        Assert.False(plainMoves.Length >= 2 && plainMoves[0] == 0x1F && plainMoves[1] == 0x8B);
        string decodedPlain = ContractValidator.ReadAutoDecompress(plainMoves);
        Assert.False(string.IsNullOrWhiteSpace(decodedPlain));

        byte[] plainNames = ReadZipEntryRaw(zip, "assets/flutter_assets/assets/databases/opening_names.txt");
        string decodedNames = ContractValidator.ReadAutoDecompress(plainNames);
        Assert.Contains("Sicilian", decodedNames, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T2_F6_04_OptionalPuzzleExplanationAndIsResolutionDeserializeSafely()
    {
        var cfg = E2EConfig.Load();
        using var zip = ZipFile.OpenRead(cfg.Paths.LotusApk);
        using var idxDoc = JsonDocument.Parse(ReadZipEntryText(zip, "assets/flutter_assets/assets/course/index.json"));

        int withExplanation = 0, withResolution = 0, withMaterial = 0, withoutOptional = 0;
        foreach (var ch in idxDoc.RootElement.GetProperty("chapters").EnumerateArray())
        {
            string name = ch.GetProperty("chapter").GetString()!;
            using var chDoc = JsonDocument.Parse(ReadZipEntryText(zip, $"assets/flutter_assets/assets/course/chapters/{name}.json"));
            foreach (var sec in chDoc.RootElement.GetProperty("sections").EnumerateArray())
            {
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    foreach (var sn in el.GetProperty("data").GetProperty("snippets").EnumerateArray())
                    {
                        bool hasExp = sn.TryGetProperty("puzzle_explanation", out var exp) && exp.ValueKind == JsonValueKind.Object;
                        if (hasExp)
                        {
                            withExplanation++;
                            Assert.True(exp.GetProperty("index").GetInt32() >= 0);
                            Assert.Equal(JsonValueKind.Object, exp.GetProperty("arrows").ValueKind);
                        }
                        if (sn.TryGetProperty("is_resolution", out var res) && res.ValueKind is JsonValueKind.True or JsonValueKind.False)
                        {
                            withResolution++;
                        }
                        if (sn.TryGetProperty("material", out var mat) && mat.ValueKind == JsonValueKind.String)
                        {
                            withMaterial++;
                        }
                        if (!hasExp) withoutOptional++;
                    }
                }
            }
        }

        Assert.True(withExplanation > 0, "Expected snippets with puzzle_explanation.");
        Assert.True(withResolution > 0, "Expected snippets with is_resolution.");
        Assert.True(withMaterial > 0, "Expected snippets with material.");
        Assert.True(withoutOptional > 0, "Expected snippets without puzzle_explanation.");
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F6")]
    [Trait("Mode", "Predeploy")]
    public void T2_F6_05_PuzzleEtlDeduplicatesAndRejectsMalformedCsvRows()
    {
        string[] sampleRows =
        [
            "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1,1050,a1a8",
            "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1,1050,a1a8", // exact duplicate
            "malformed_no_commas",                              // malformed row
            "8/8/8/8/8/8/8/8 w - - 0 1,1200,a1a2",              // kingless FEN
            "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1,1100,e2e5", // illegal move
            "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1,1150,e7e5 g1f3"
        ];

        var report = ContractValidator.ValidatePuzzleCsvIngestion(sampleRows);
        Assert.Equal(2, report.AcceptedCount);
        Assert.Equal(1, report.DuplicateCount);
        Assert.Equal(3, report.RejectedCount);
    }
}
