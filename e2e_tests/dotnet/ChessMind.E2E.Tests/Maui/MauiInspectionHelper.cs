using System.Diagnostics;
using System.Globalization;
using System.IO.Compression;
using System.Reflection;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Maui;

internal static class MauiInspectionHelper
{
    private static readonly string[] ValidArrowColors = ["green", "yellow", "red"];

    public static string GetMauiRoot(E2EConfig cfg) =>
        Path.Combine(cfg.RepoRoot, "ChessMindMaui");

    public static string GetMauiCoreDir(E2EConfig cfg) =>
        Path.Combine(cfg.RepoRoot, "ChessMindMaui", "src", "ChessMind.Core");

    public static string GetMauiAppDir(E2EConfig cfg) =>
        Path.Combine(cfg.RepoRoot, "ChessMindMaui", "src", "ChessMind.Maui");

    public static string GetMauiCoreTestsCsproj(E2EConfig cfg) =>
        Path.Combine(cfg.RepoRoot, "ChessMindMaui", "tests", "ChessMind.Core.Tests", "ChessMind.Core.Tests.csproj");

    public static string GetMauiAppCsproj(E2EConfig cfg) =>
        Path.Combine(cfg.RepoRoot, "ChessMindMaui", "src", "ChessMind.Maui", "ChessMind.Maui.csproj");

    public static string GetMauiCoreCsproj(E2EConfig cfg) =>
        Path.Combine(cfg.RepoRoot, "ChessMindMaui", "src", "ChessMind.Core", "ChessMind.Core.csproj");

    public static (string Aapt2Path, string ApksignerPath, double MauiApkMinMb, double MauiApkMaxMb, double MaxAssetEntryMb) ReadMauiBuildConfig(E2EConfig cfg)
    {
        string? explicitPath = Environment.GetEnvironmentVariable("CHESSMIND_E2E_CONFIG");
        string path = !string.IsNullOrWhiteSpace(explicitPath) && File.Exists(explicitPath)
            ? explicitPath
            : Path.Combine(cfg.RepoRoot, "e2e_tests", "config", cfg.IsLive ? "e2e.live.example.json" : "e2e.predeploy.json");

        using var doc = JsonDocument.Parse(File.ReadAllText(path, Encoding.UTF8));
        var root = doc.RootElement;
        var paths = root.GetProperty("paths");
        var thresholds = root.GetProperty("thresholds");

        string aapt2 = paths.TryGetProperty("aapt2Path", out var a2) ? a2.GetString() ?? @"C:\Android\Sdk\build-tools\36.0.0\aapt2.exe" : @"C:\Android\Sdk\build-tools\36.0.0\aapt2.exe";
        string apksigner = paths.TryGetProperty("apksignerPath", out var asg) ? asg.GetString() ?? @"C:\Android\Sdk\build-tools\36.0.0\apksigner.bat" : @"C:\Android\Sdk\build-tools\36.0.0\apksigner.bat";
        double minMb = thresholds.TryGetProperty("mauiApkMinMb", out var mn) ? mn.GetDouble() : 28.0;
        double maxMb = thresholds.TryGetProperty("mauiApkMaxMb", out var mx) ? mx.GetDouble() : 38.0;
        double maxEntryMb = thresholds.TryGetProperty("maxAssetEntryMb", out var me) ? me.GetDouble() : 5.0;

        return (aapt2, apksigner, minMb, maxMb, maxEntryMb);
    }

    public static async Task<(int ExitCode, string StdOut, string StdErr)> RunProcessAsync(
        string fileName,
        IReadOnlyList<string> args,
        string workingDirectory,
        int timeoutSeconds = 180)
    {
        var psi = new ProcessStartInfo
        {
            FileName = fileName,
            WorkingDirectory = workingDirectory,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };
        foreach (string a in args)
        {
            psi.ArgumentList.Add(a);
        }

        using var proc = Process.Start(psi) ?? throw new InvalidOperationException($"Failed to start process '{fileName}'.");
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(timeoutSeconds));
        try
        {
            var stdOutTask = proc.StandardOutput.ReadToEndAsync(cts.Token);
            var stdErrTask = proc.StandardError.ReadToEndAsync(cts.Token);
            await proc.WaitForExitAsync(cts.Token);
            await Task.WhenAny(Task.WhenAll(stdOutTask, stdErrTask), Task.Delay(2000, cts.Token));
            string outStr = stdOutTask.IsCompletedSuccessfully ? stdOutTask.Result : string.Empty;
            string errStr = stdErrTask.IsCompletedSuccessfully ? stdErrTask.Result : string.Empty;
            return (proc.ExitCode, outStr, errStr);
        }
        catch
        {
            try
            {
                if (!proc.HasExited)
                {
                    proc.Kill(entireProcessTree: true);
                }
            }
            catch
            {
                // Ignore cleanup error on timeout/cancellation.
            }
            throw;
        }
    }

    public static double ComputeWcagContrast(string fgHex, string bgHex)
    {
        double l1 = RelativeLuminance(fgHex);
        double l2 = RelativeLuminance(bgHex);
        double lighter = Math.Max(l1, l2);
        double darker = Math.Min(l1, l2);
        return (lighter + 0.05) / (darker + 0.05);
    }

    private static double RelativeLuminance(string hex)
    {
        string clean = hex.Trim().TrimStart('#');
        if (clean.Length == 8) clean = clean[2..];
        if (clean.Length != 6)
            throw new FormatException($"Expected 6- or 8-digit hex color, got '{hex}'.");

        double r = Linearize(int.Parse(clean[0..2], NumberStyles.HexNumber, CultureInfo.InvariantCulture) / 255.0);
        double g = Linearize(int.Parse(clean[2..4], NumberStyles.HexNumber, CultureInfo.InvariantCulture) / 255.0);
        double b = Linearize(int.Parse(clean[4..6], NumberStyles.HexNumber, CultureInfo.InvariantCulture) / 255.0);
        return (0.2126 * r) + (0.7152 * g) + (0.0722 * b);
    }

    private static double Linearize(double c) =>
        c <= 0.03928 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);

    public static string ReadAllMauiSourceText(E2EConfig cfg)
    {
        var sb = new StringBuilder();
        string srcRoot = Path.Combine(GetMauiRoot(cfg), "src");
        if (!Directory.Exists(srcRoot)) return string.Empty;

        foreach (string file in Directory.GetFiles(srcRoot, "*.*", SearchOption.AllDirectories))
        {
            if (file.Contains($"{Path.DirectorySeparatorChar}bin{Path.DirectorySeparatorChar}", StringComparison.OrdinalIgnoreCase) ||
                file.Contains($"{Path.DirectorySeparatorChar}obj{Path.DirectorySeparatorChar}", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }
            string ext = Path.GetExtension(file).ToLowerInvariant();
            if (ext is ".cs" or ".xaml" or ".xml")
            {
                sb.AppendLine($"// FILE: {file}");
                sb.AppendLine(File.ReadAllText(file, Encoding.UTF8));
            }
        }
        return sb.ToString();
    }

    public static Type? FindMauiBackendClientType()
    {
        Assembly asm = typeof(ChessAiEngine).Assembly;
        return asm.GetTypes().FirstOrDefault(t =>
            t.IsPublic &&
            (t.Name.Contains("ApiClient", StringComparison.OrdinalIgnoreCase) ||
             t.Name.Contains("BackendClient", StringComparison.OrdinalIgnoreCase) ||
             t.Name.Contains("SyncClient", StringComparison.OrdinalIgnoreCase) ||
             t.Name.Contains("CloudBackend", StringComparison.OrdinalIgnoreCase)) &&
            t.GetMethods(BindingFlags.Public | BindingFlags.Instance)
             .Any(m => m.Name.Contains("Analyze", StringComparison.OrdinalIgnoreCase) ||
                       m.Name.Contains("Sync", StringComparison.OrdinalIgnoreCase)));
    }

    public static void AssertMauiBackendEndpointsWired(E2EConfig cfg, params string[] requiredEndpoints)
    {
        string allSrc = ReadAllMauiSourceText(cfg);
        foreach (string ep in requiredEndpoints)
        {
            Assert.True(
                allSrc.Contains(ep, StringComparison.Ordinal),
                $"MAUI V10 source does not integrate unified backend endpoint '{ep}'.");
        }
    }

    public static JsonDocument LoadSharedContentJson(E2EConfig cfg, string fileName)
    {
        string fullPath = Path.Combine(cfg.Paths.SharedContentDir, fileName);
        Assert.True(File.Exists(fullPath), $"Missing shared content file '{fullPath}'.");
        string json = ContractValidator.ReadAutoDecompress(File.ReadAllBytes(fullPath));
        return JsonDocument.Parse(json);
    }

    public static JsonDocument? TryLoadMauiCoursesBundle(E2EConfig cfg)
    {
        string srcRoot = Path.Combine(GetMauiRoot(cfg), "src");
        if (Directory.Exists(srcRoot))
        {
            var candidates = Directory.GetFiles(srcRoot, "*courses*.json*", SearchOption.AllDirectories)
                .Where(p => !p.Contains($"{Path.DirectorySeparatorChar}bin{Path.DirectorySeparatorChar}", StringComparison.OrdinalIgnoreCase) &&
                            !p.Contains($"{Path.DirectorySeparatorChar}obj{Path.DirectorySeparatorChar}", StringComparison.OrdinalIgnoreCase) &&
                            !p.Contains("translation", StringComparison.OrdinalIgnoreCase))
                .ToList();
            foreach (string c in candidates)
            {
                string raw = ContractValidator.ReadAutoDecompress(File.ReadAllBytes(c));
                return JsonDocument.Parse(raw);
            }
        }

        Assembly coreAsm = typeof(CoursesData).Assembly;
        string? resName = coreAsm.GetManifestResourceNames()
            .FirstOrDefault(n => n.Contains("courses", StringComparison.OrdinalIgnoreCase) &&
                                 n.Contains(".json", StringComparison.OrdinalIgnoreCase) &&
                                 !n.Contains("translation", StringComparison.OrdinalIgnoreCase));
        if (resName is not null)
        {
            using Stream? s = coreAsm.GetManifestResourceStream(resName);
            if (s is not null)
            {
                using var ms = new MemoryStream();
                s.CopyTo(ms);
                return JsonDocument.Parse(ContractValidator.ReadAutoDecompress(ms.ToArray()));
            }
        }

        return null;
    }

    public static void AssertMauiHasLotusCourses(E2EConfig cfg, out JsonDocument? bundleDoc)
    {
        bundleDoc = TryLoadMauiCoursesBundle(cfg);
        if (bundleDoc is not null) return;

        // Also check whether CoursesData itself was upgraded to expose Sections & Snippets via reflection
        PropertyInfo? sectionsProp = typeof(CourseChapter).GetProperty("Sections");
        int totalSteps = CoursesData.Chapters.Sum(ch => ch.Lessons.Sum(l => l.Steps.Count));
        Assert.True(
            sectionsProp is not null && totalSteps >= cfg.Thresholds.ExpectedSnippets,
            $"MAUI V10 lacks 14-chapter Lotus-depth courses (no bundled courses_14ch.json(.gz) in ChessMindMaui/src and CoursesData still has {CoursesData.Chapters.Count} chapters / {CoursesData.Chapters.Sum(c => c.Lessons.Count)} lessons / {totalSteps} steps instead of 14/42/162/{cfg.Thresholds.ExpectedSnippets}).");
    }

    public static CoursesBundleSummary ValidateCoursesBundleJson(JsonDocument doc, E2EThresholds th, bool validateArabic)
    {
        var root = doc.RootElement;
        var chapters = root.GetProperty("chapters").EnumerateArray().ToList();
        Assert.Equal(th.ExpectedChapters, chapters.Count);

        var chapterIds = new List<string>(chapters.Count);
        int sections = 0, lessons = 0, snippets = 0, quizzes = 0, arrowMaps = 0, circleMaps = 0;
        int arabicTotal = 0, arabicPresent = 0;
        var typeCounts = new Dictionary<string, int>(StringComparer.Ordinal);
        var moveToSquareExamples = new List<(string Fen, string TargetSq)>();
        var moveFourTimesExamples = new List<string>();
        var playableExamples = new List<string>();
        var quizExamples = new List<(int OptionCount, int CorrectIndex)>();

        foreach (var ch in chapters)
        {
            string chId = ch.GetProperty("chapter").GetString() ?? "";
            Assert.False(string.IsNullOrWhiteSpace(chId));
            chapterIds.Add(chId);

            foreach (var sec in ch.GetProperty("sections").EnumerateArray())
            {
                sections++;
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    lessons++;
                    var data = el.GetProperty("data");
                    foreach (var sn in data.GetProperty("snippets").EnumerateArray())
                    {
                        snippets++;
                        string t = sn.GetProperty("type").GetString() ?? "";
                        typeCounts[t] = typeCounts.GetValueOrDefault(t) + 1;

                        string fen = sn.GetProperty("fen").GetString() ?? "";
                        Assert.False(string.IsNullOrWhiteSpace(fen));
                        var pos = ChessPosition.FromFen(fen); // supports kingless tutorial FENs

                        if (t == "playable_exercise" && playableExamples.Count < 3)
                            playableExamples.Add(fen);
                        if (t == "move_four_times" && moveFourTimesExamples.Count < 3)
                            moveFourTimesExamples.Add(fen);

                        if (sn.TryGetProperty("comment", out var cmEl) && cmEl.ValueKind == JsonValueKind.String &&
                            !string.IsNullOrWhiteSpace(cmEl.GetString()))
                        {
                            arabicTotal++;
                            if (sn.TryGetProperty("comment_ar", out var cmArEl) && cmArEl.ValueKind == JsonValueKind.String &&
                                ContractValidator.ContainsArabic(cmArEl.GetString()))
                            {
                                arabicPresent++;
                            }
                        }

                        if (sn.TryGetProperty("quiz", out var q) && q.ValueKind == JsonValueKind.Object)
                        {
                            quizzes++;
                            var opts = q.GetProperty("options").EnumerateArray().ToList();
                            int correctIdx = q.GetProperty("correct_option_index").GetInt32();
                            Assert.True(opts.Count >= 2, "Quiz must have at least 2 options.");
                            Assert.InRange(correctIdx, 0, opts.Count - 1);
                            quizExamples.Add((opts.Count, correctIdx));

                            if (validateArabic && q.TryGetProperty("options_ar", out var optsAr) && optsAr.ValueKind == JsonValueKind.Array)
                            {
                                Assert.Equal(opts.Count, optsAr.GetArrayLength());
                            }
                        }

                        if (sn.TryGetProperty("arrows", out var arrows) && arrows.ValueKind == JsonValueKind.Object)
                        {
                            arrowMaps++;
                            foreach (var prop in arrows.EnumerateObject())
                            {
                                Assert.True(prop.Name.Length == 4, $"Invalid arrow key '{prop.Name}'.");
                                Assert.True(Square.TryParse(prop.Name[..2], out _), $"Invalid arrow origin '{prop.Name}'.");
                                Assert.True(Square.TryParse(prop.Name[2..4], out _), $"Invalid arrow dest '{prop.Name}'.");
                                string color = prop.Value.GetString() ?? "";
                                Assert.Contains(color, ValidArrowColors);
                            }
                        }

                        if (sn.TryGetProperty("circles", out var circles) && circles.ValueKind == JsonValueKind.Object)
                        {
                            circleMaps++;
                            string? targetSq = null;
                            string? fallbackSq = null;
                            foreach (var prop in circles.EnumerateObject())
                            {
                                Assert.True(prop.Name.Length == 2, $"Invalid circle square '{prop.Name}'.");
                                Assert.True(Square.TryParse(prop.Name, out var cSq), $"Invalid circle square '{prop.Name}'.");
                                string color = prop.Value.GetString() ?? "";
                                Assert.Contains(color, ValidArrowColors);
                                fallbackSq ??= prop.Name;
                                var occupant = pos.PieceAt(cSq);
                                if (occupant is null || occupant.Value.Side != pos.SideToMove)
                                {
                                    targetSq ??= prop.Name;
                                }
                            }
                            if (t == "move_to_square" && (targetSq ?? fallbackSq) is { } chosenSq && moveToSquareExamples.Count < 3)
                            {
                                moveToSquareExamples.Add((fen, chosenSq));
                            }
                        }

                        if (t is "puzzle" or "key_position" &&
                            sn.TryGetProperty("moves", out var movesEl) &&
                            movesEl.ValueKind == JsonValueKind.Array &&
                            movesEl.GetArrayLength() > 0 &&
                            pos.KingSquare(Side.White) is not null &&
                            pos.KingSquare(Side.Black) is not null)
                        {
                            var ucis = movesEl.EnumerateArray().Select(x => x.GetString() ?? "").ToArray();
                            ContractValidator.AssertMoveSequenceLegal(fen, ucis);
                        }
                    }
                }
            }
        }

        Assert.Equal(th.ExpectedSections, sections);
        Assert.Equal(th.ExpectedLessons, lessons);
        Assert.Equal(th.ExpectedSnippets, snippets);
        Assert.Equal(th.ExpectedLessonSnippets, typeCounts.GetValueOrDefault("lesson"));
        Assert.Equal(th.ExpectedKeyPositionSnippets, typeCounts.GetValueOrDefault("key_position"));
        Assert.Equal(th.ExpectedPlayableExerciseSnippets, typeCounts.GetValueOrDefault("playable_exercise"));
        Assert.Equal(th.ExpectedPuzzleSnippets, typeCounts.GetValueOrDefault("puzzle"));
        Assert.Equal(th.ExpectedMoveToPlaySnippets, typeCounts.GetValueOrDefault("move_to_play"));
        Assert.Equal(th.ExpectedMoveToSquareSnippets, typeCounts.GetValueOrDefault("move_to_square"));
        Assert.Equal(th.ExpectedMoveFourTimesSnippets, typeCounts.GetValueOrDefault("move_four_times"));
        Assert.Equal(th.ExpectedQuizzes, quizzes);
        Assert.Equal(th.ExpectedArrows, arrowMaps);
        Assert.Equal(th.ExpectedCircles, circleMaps);
        Assert.DoesNotContain("beginner_3", chapterIds);
        Assert.DoesNotContain("endgame_8", chapterIds);

        if (validateArabic && arabicTotal > 0)
        {
            double ratio = (double)arabicPresent / arabicTotal;
            Assert.True(ratio >= 0.999, $"Arabic snippet coverage {arabicPresent}/{arabicTotal} ({ratio:P3}) < 99.9%.");
        }

        return new CoursesBundleSummary(
            chapters.Count,
            sections,
            lessons,
            snippets,
            typeCounts,
            quizzes,
            arrowMaps,
            circleMaps,
            moveToSquareExamples,
            moveFourTimesExamples,
            playableExamples,
            quizExamples);
    }

    public static void ValidateEndgamesJson(JsonDocument doc, int minCount)
    {
        var items = doc.RootElement.GetProperty("items").EnumerateArray().ToList();
        Assert.True(items.Count >= minCount, $"Expected >= {minCount} endgames, got {items.Count}.");

        var ids = new HashSet<string>(StringComparer.Ordinal);
        var categories = new HashSet<string>(StringComparer.Ordinal);
        foreach (var eg in items)
        {
            string id = eg.GetProperty("id").GetString() ?? "";
            string cat = eg.GetProperty("category").GetString() ?? "";
            string fen = eg.GetProperty("fen").GetString() ?? "";
            string side = eg.GetProperty("player_side").GetString() ?? "";
            string titleEn = eg.GetProperty("title_en").GetString() ?? "";
            string titleAr = eg.GetProperty("title_ar").GetString() ?? "";
            string descAr = eg.GetProperty("description_ar").GetString() ?? "";
            string hintAr = eg.GetProperty("hint_ar").GetString() ?? "";

            Assert.False(string.IsNullOrWhiteSpace(id));
            Assert.True(ids.Add(id), $"Duplicate endgame id '{id}'.");
            categories.Add(cat);

            var pos = ContractValidator.ValidateStrictFen(fen);
            Assert.True(pos.GetLegalMoves().Count > 0, $"Endgame '{id}' has 0 legal moves.");
            Assert.Equal(pos.SideToMove == Side.White ? "w" : "b", side);

            Assert.False(string.IsNullOrWhiteSpace(titleEn));
            Assert.True(ContractValidator.ContainsArabic(titleAr), $"Endgame '{id}' missing Arabic title.");
            Assert.True(ContractValidator.ContainsArabic(descAr), $"Endgame '{id}' missing Arabic description.");
            Assert.True(ContractValidator.ContainsArabic(hintAr), $"Endgame '{id}' missing Arabic hint.");
        }

        foreach (string reqCat in EndgamesData.Categories)
        {
            Assert.Contains(reqCat, categories);
        }
    }

    public static void ValidateMasterGamesJson(JsonDocument doc, int minCount)
    {
        var items = doc.RootElement.GetProperty("items").EnumerateArray().ToList();
        Assert.True(items.Count >= minCount, $"Expected >= {minCount} master games, got {items.Count}.");

        var ids = new HashSet<string>(StringComparer.Ordinal);
        foreach (var mg in items)
        {
            string id = mg.GetProperty("id").GetString() ?? "";
            string titleEn = mg.GetProperty("title_en").GetString() ?? "";
            string titleAr = mg.GetProperty("title_ar").GetString() ?? "";
            string subtitleEn = mg.GetProperty("subtitle_en").GetString() ?? "";
            string subtitleAr = mg.GetProperty("subtitle_ar").GetString() ?? "";
            string pgn = mg.GetProperty("pgn").GetString() ?? "";
            int plyCount = mg.GetProperty("ply_count").GetInt32();

            Assert.False(string.IsNullOrWhiteSpace(id));
            Assert.True(ids.Add(id), $"Duplicate master game id '{id}'.");
            Assert.False(string.IsNullOrWhiteSpace(titleEn));
            Assert.False(string.IsNullOrWhiteSpace(subtitleEn));
            Assert.True(ContractValidator.ContainsArabic(titleAr), $"Game '{id}' missing Arabic title.");
            Assert.True(ContractValidator.ContainsArabic(subtitleAr), $"Game '{id}' missing Arabic subtitle.");
            ContractValidator.AssertPgnLegal(pgn, plyCount);
        }
    }

    public static void InspectMauiApkStructure(E2EConfig cfg)
    {
        Assert.True(File.Exists(cfg.Paths.MauiApk), $"MAUI APK not found at '{cfg.Paths.MauiApk}'.");
        var (_, _, minMb, maxMb, maxEntryMb) = ReadMauiBuildConfig(cfg);
        long len = new FileInfo(cfg.Paths.MauiApk).Length;
        double mb = len / (1024.0 * 1024.0);
        Assert.True(mb >= minMb && mb <= maxMb, $"MAUI APK size {mb:F2} MB outside [{minMb}, {maxMb}] MB.");

        using var zip = ZipFile.OpenRead(cfg.Paths.MauiApk);
        long maxEntryBytes = (long)(maxEntryMb * 1024 * 1024);
        var bloated = new List<string>();
        bool hasMonodroid = false;
        bool hasManifest = false;

        foreach (var entry in zip.Entries)
        {
            if (entry.FullName.Equals("lib/arm64-v8a/libmonodroid.so", StringComparison.OrdinalIgnoreCase))
                hasMonodroid = true;
            if (entry.FullName.Equals("AndroidManifest.xml", StringComparison.OrdinalIgnoreCase))
                hasManifest = true;

            bool isAssetOrDb = entry.FullName.StartsWith("assets/", StringComparison.OrdinalIgnoreCase) ||
                Regex.IsMatch(entry.FullName, @"\.(db|sqlite|sqlite3|csv|tsv|bin|json\.gz)$", RegexOptions.IgnoreCase);
            if (isAssetOrDb && entry.Length > maxEntryBytes)
            {
                bloated.Add($"{entry.FullName} ({entry.Length / (1024.0 * 1024.0):F2} MB)");
            }
        }

        Assert.True(hasManifest, "MAUI APK missing AndroidManifest.xml.");
        Assert.True(hasMonodroid, "MAUI APK missing lib/arm64-v8a/libmonodroid.so.");
        Assert.True(bloated.Count == 0, $"MAUI APK contains >{maxEntryMb} MB asset/DB bloat: {string.Join(", ", bloated)}");
    }

    public static IReadOnlyDictionary<string, string> LoadArabicCourseDictionary(E2EConfig cfg)
    {
        using var doc = LoadSharedContentJson(cfg, "arabic_course_translations.json.gz");
        var dict = new Dictionary<string, string>(StringComparer.Ordinal);
        if (doc.RootElement.TryGetProperty("translations", out var translations) && translations.ValueKind == JsonValueKind.Object)
        {
            foreach (var p in translations.EnumerateObject())
            {
                string? val = p.Value.GetString();
                if (!string.IsNullOrWhiteSpace(val))
                    dict[p.Name] = val;
            }
            return dict;
        }
        if (doc.RootElement.TryGetProperty("entries", out var entries) && entries.ValueKind == JsonValueKind.Object)
        {
            foreach (var p in entries.EnumerateObject())
            {
                string? val = p.Value.GetString();
                if (!string.IsNullOrWhiteSpace(val))
                    dict[p.Name] = val;
            }
            return dict;
        }

        if (doc.RootElement.ValueKind == JsonValueKind.Object)
        {
            foreach (var p in doc.RootElement.EnumerateObject())
            {
                if (p.Value.ValueKind == JsonValueKind.String)
                {
                    string? val = p.Value.GetString();
                    if (!string.IsNullOrWhiteSpace(val))
                        dict[p.Name] = val;
                }
            }
        }
        return dict;
    }

    public static string ReadMauiColorsXaml(E2EConfig cfg)
    {
        string path = Path.Combine(GetMauiAppDir(cfg), "Resources", "Styles", "Colors.xaml");
        Assert.True(File.Exists(path), $"Colors.xaml not found at '{path}'.");
        return File.ReadAllText(path, Encoding.UTF8);
    }

    public static string ReadMauiAppModels(E2EConfig cfg)
    {
        string path = Path.Combine(GetMauiAppDir(cfg), "Models", "AppModels.cs");
        Assert.True(File.Exists(path), $"AppModels.cs not found at '{path}'.");
        return File.ReadAllText(path, Encoding.UTF8);
    }

    public static string? TryExtractXamlColorHex(string xaml, string key)
    {
        var m = Regex.Match(xaml, $@"<Color\s+x:Key=""{Regex.Escape(key)}""\s*>([^<]+)</Color>", RegexOptions.IgnoreCase);
        return m.Success ? m.Groups[1].Value.Trim() : null;
    }

    public static string CreateE2EScratchDir(E2EConfig cfg, string subFolder)
    {
        string dir = Path.Combine(cfg.RepoRoot, "e2e_tests", "artifacts", subFolder);
        Directory.CreateDirectory(dir);
        return dir;
    }

    public static IReadOnlyList<ChessMove> GetPseudoOrLegalMoves(ChessPosition pos)
    {
        if (pos.KingSquare(pos.SideToMove) is not null)
            return pos.GetLegalMoves();

        // Tutorial FENs in Lotus courses omit kings; verify piece movement geometry directly.
        var moves = new List<ChessMove>();
        for (int f = 0; f < 64; f++)
        {
            var from = Square.FromIndex(f);
            var piece = pos.PieceAt(from);
            if (piece is null || piece.Value.Side != pos.SideToMove) continue;
            for (int t = 0; t < 64; t++)
            {
                if (f == t) continue;
                var to = Square.FromIndex(t);
                var target = pos.PieceAt(to);
                if (target is not null && target.Value.Side == pos.SideToMove) continue;
                int df = Math.Abs(to.File - from.File);
                int dr = Math.Abs(to.Rank - from.Rank);
                bool validGeom = piece.Value.Role switch
                {
                    PieceRole.Rook => (df == 0 || dr == 0) && IsClearRay(pos, from, to),
                    PieceRole.Bishop => df == dr && IsClearRay(pos, from, to),
                    PieceRole.Queen => (df == 0 || dr == 0 || df == dr) && IsClearRay(pos, from, to),
                    PieceRole.Knight => (df == 1 && dr == 2) || (df == 2 && dr == 1),
                    PieceRole.King => df <= 1 && dr <= 1,
                    PieceRole.Pawn => (to.File == from.File && target is null &&
                        ((piece.Value.Side == Side.White && to.Rank - from.Rank == 1) ||
                         (piece.Value.Side == Side.Black && from.Rank - to.Rank == 1))) ||
                        (df == 1 && target is not null &&
                        ((piece.Value.Side == Side.White && to.Rank - from.Rank == 1) ||
                         (piece.Value.Side == Side.Black && from.Rank - to.Rank == 1))),
                    _ => false
                };
                if (validGeom) moves.Add(new ChessMove(from, to));
            }
        }
        return moves;
    }

    private static bool IsClearRay(ChessPosition pos, Square from, Square to)
    {
        int stepF = Math.Sign(to.File - from.File);
        int stepR = Math.Sign(to.Rank - from.Rank);
        int f = from.File + stepF;
        int r = from.Rank + stepR;
        while (f != to.File || r != to.Rank)
        {
            if (pos.PieceAt(new Square(f, r)) is not null) return false;
            f += stepF;
            r += stepR;
        }
        return true;
    }
}

internal sealed record CoursesBundleSummary(
    int Chapters,
    int Sections,
    int Lessons,
    int Snippets,
    IReadOnlyDictionary<string, int> TypeCounts,
    int Quizzes,
    int ArrowMaps,
    int CircleMaps,
    IReadOnlyList<(string Fen, string TargetSq)> MoveToSquareExamples,
    IReadOnlyList<string> MoveFourTimesExamples,
    IReadOnlyList<string> PlayableExamples,
    IReadOnlyList<(int OptionCount, int CorrectIndex)> QuizExamples);
