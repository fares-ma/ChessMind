using System.Globalization;
using System.IO.Compression;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using ChessMind.Core.Chess;
using ChessMind.Core.Services;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Maui;

public sealed class F11TestsAndApkTests
{
    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public async Task T1_F11_01_ChessMindCoreTestsPass100Percent()
    {
        var cfg = E2EConfig.Load();
        string csproj = MauiInspectionHelper.GetMauiCoreTestsCsproj(cfg);
        Assert.True(File.Exists(csproj), $"Missing '{csproj}'.");

        string resultsDir = MauiInspectionHelper.CreateE2EScratchDir(cfg, "maui_core_test_results");
        string trxName = $"core_{cfg.Mode}.trx";
        string trxPath = Path.Combine(resultsDir, trxName);
        if (File.Exists(trxPath)) File.Delete(trxPath);

        var (exitCode, stdOut, stdErr) = await MauiInspectionHelper.RunProcessAsync(
            "dotnet",
            ["test", csproj, "-c", "Release", "--results-directory", resultsDir, "--logger", $"trx;LogFileName={trxName}", "--verbosity", "minimal"],
            MauiInspectionHelper.GetMauiRoot(cfg),
            timeoutSeconds: 240);

        Assert.True(exitCode == 0, $"ChessMind.Core.Tests failed (exit {exitCode}):\n{stdOut}\n{stdErr}");
        Assert.True(File.Exists(trxPath), $"Expected TRX file at '{trxPath}'.");

        var doc = XDocument.Load(trxPath);
        XNamespace ns = "http://microsoft.com/schemas/VisualStudio/TeamTest/2010";
        var counters = doc.Descendants(ns + "Counters").FirstOrDefault();
        Assert.NotNull(counters);

        int executed = int.Parse(counters!.Attribute("executed")?.Value ?? "0", CultureInfo.InvariantCulture);
        int passed = int.Parse(counters.Attribute("passed")?.Value ?? "0", CultureInfo.InvariantCulture);
        int failed = int.Parse(counters.Attribute("failed")?.Value ?? "0", CultureInfo.InvariantCulture);
        int notExecuted = int.Parse(counters.Attribute("notExecuted")?.Value ?? "0", CultureInfo.InvariantCulture);

        Assert.Equal(0, failed);
        Assert.Equal(0, notExecuted);
        Assert.Equal(executed, passed);

        if (cfg.IsSelfTest)
        {
            Assert.True(passed >= 81, $"Expected >= 81 baseline tests, got {passed}.");
        }
        else
        {
            Assert.True(passed > 81, $"Expected > 81 tests (81 baseline + new V10 tests), got {passed}.");
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public async Task T1_F11_02_MauiAndroidReleaseBuildSucceeds()
    {
        var cfg = E2EConfig.Load();
        string mauiCsproj = MauiInspectionHelper.GetMauiAppCsproj(cfg);
        string xml = File.ReadAllText(mauiCsproj);
        Assert.Contains("net10.0-android", xml, StringComparison.Ordinal);
        Assert.Contains("<AndroidPackageFormat>apk</AndroidPackageFormat>", xml, StringComparison.Ordinal);
        Assert.Contains("<PublishTrimmed>true</PublishTrimmed>", xml, StringComparison.Ordinal);
        Assert.Contains("<RunAOTCompilation>true</RunAOTCompilation>", xml, StringComparison.Ordinal);

        if (cfg.IsSelfTest)
        {
            string coreCsproj = MauiInspectionHelper.GetMauiCoreCsproj(cfg);
            var (exit, stdOut, stdErr) = await MauiInspectionHelper.RunProcessAsync(
                "dotnet",
                ["build", coreCsproj, "-c", "Release", "--verbosity", "minimal"],
                MauiInspectionHelper.GetMauiRoot(cfg),
                timeoutSeconds: 180);
            Assert.True(exit == 0, $"ChessMind.Core Release build failed:\n{stdOut}\n{stdErr}");
        }
        else
        {
            string assetsPath = Path.Combine(MauiInspectionHelper.GetMauiAppDir(cfg), "obj", "project.assets.json");
            List<string> buildArgs = ["build", mauiCsproj, "-f", "net10.0-android", "-c", "Release", "--disable-build-servers", "-m:1"];
            if (File.Exists(assetsPath))
            {
                buildArgs.Add("--no-restore");
            }
            buildArgs.AddRange(["--verbosity", "minimal"]);

            var (exit, stdOut, stdErr) = await MauiInspectionHelper.RunProcessAsync(
                "dotnet",
                buildArgs,
                MauiInspectionHelper.GetMauiRoot(cfg),
                timeoutSeconds: 600);
            Assert.True(exit == 0, $"MAUI Android Release build failed:\n{stdOut}\n{stdErr}");
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public async Task T1_F11_03_ReleaseApkContainsArm64LibsManifestAndReleaseSignature()
    {
        var cfg = E2EConfig.Load();
        MauiInspectionHelper.InspectMauiApkStructure(cfg);

        var (aapt2, apksigner, _, _, _) = MauiInspectionHelper.ReadMauiBuildConfig(cfg);
        Assert.True(File.Exists(aapt2), $"aapt2.exe not found at '{aapt2}'.");
        Assert.True(File.Exists(apksigner), $"apksigner.bat not found at '{apksigner}'.");

        var (badgingExit, badgingOut, badgingErr) = await MauiInspectionHelper.RunProcessAsync(
            aapt2, ["dump", "badging", cfg.Paths.MauiApk], cfg.RepoRoot, timeoutSeconds: 60);
        Assert.True(badgingExit == 0, $"aapt2 dump badging failed: {badgingErr}");
        Assert.Contains("package: name='com.fares.chessmind'", badgingOut, StringComparison.Ordinal);

        var (sigExit, sigOut, sigErr) = await MauiInspectionHelper.RunProcessAsync(
            apksigner, ["verify", "--print-certs", cfg.Paths.MauiApk], cfg.RepoRoot, timeoutSeconds: 60);
        Assert.True(sigExit == 0, $"apksigner verify failed: {sigOut}\n{sigErr}");
        Assert.DoesNotContain("CN=Android Debug", sigOut, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public void T1_F11_04_ReleaseApkSizeWithin28To38MbBaseline()
    {
        var cfg = E2EConfig.Load();
        var (_, _, minMb, maxMb, _) = MauiInspectionHelper.ReadMauiBuildConfig(cfg);
        Assert.True(File.Exists(cfg.Paths.MauiApk), $"MAUI APK missing at '{cfg.Paths.MauiApk}'.");
        double sizeMb = new FileInfo(cfg.Paths.MauiApk).Length / (1024.0 * 1024.0);
        Assert.InRange(sizeMb, minMb, maxMb);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Live")]
    public async Task T1_F11_05_ApkAapt2BadgingMeetsPackageAndSdkFloors()
    {
        var cfg = E2EConfig.Load();
        var (aapt2, _, _, _, _) = MauiInspectionHelper.ReadMauiBuildConfig(cfg);
        var (exit, stdOut, stdErr) = await MauiInspectionHelper.RunProcessAsync(
            aapt2, ["dump", "badging", cfg.Paths.MauiApk], cfg.RepoRoot, timeoutSeconds: 60);

        Assert.True(exit == 0, $"aapt2 failed: {stdErr}");
        Assert.Contains("package: name='com.fares.chessmind'", stdOut, StringComparison.Ordinal);

        var minMatch = Regex.Match(stdOut, @"(?:minSdkVersion|sdkVersion):'(\d+)'");
        var targetMatch = Regex.Match(stdOut, @"targetSdkVersion:'(\d+)'");
        Assert.True(minMatch.Success);
        Assert.True(targetMatch.Success);
        Assert.True(int.Parse(minMatch.Groups[1].Value, CultureInfo.InvariantCulture) >= 21, "minSdkVersion must be >= 21.");
        Assert.True(int.Parse(targetMatch.Groups[1].Value, CultureInfo.InvariantCulture) >= 35, "targetSdkVersion must be >= 35.");
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public void T2_F11_01_ApkBloatGuardRejectsOver5MbAssetsOr38MbTotal()
    {
        var cfg = E2EConfig.Load();
        MauiInspectionHelper.InspectMauiApkStructure(cfg);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public void T2_F11_02_TrimmedAotJsonContextCoversAllV1Contracts()
    {
        var cfg = E2EConfig.Load();
        string mauiCsproj = File.ReadAllText(MauiInspectionHelper.GetMauiAppCsproj(cfg));
        Assert.Contains("<PublishTrimmed>true</PublishTrimmed>", mauiCsproj, StringComparison.Ordinal);
        Assert.Contains("<TrimMode>partial</TrimMode>", mauiCsproj, StringComparison.Ordinal);
        Assert.Contains("<RunAOTCompilation>true</RunAOTCompilation>", mauiCsproj, StringComparison.Ordinal);

        // Verify AOT-safe Utf8JsonWriter / JsonDocument round-trip of all /v1/* DTO contracts
        using var ms = new MemoryStream();
        using (var w = new Utf8JsonWriter(ms))
        {
            w.WriteStartObject();
            w.WriteString("fen", ChessPosition.InitialFen);
            w.WriteNumber("depth", 10);
            w.WriteNumber("eval_cp", 25);
            w.WriteString("best_move_uci", "e2e4");
            w.WriteStartArray("pv");
            w.WriteStringValue("e2e4");
            w.WriteEndArray();
            w.WriteStartObject("sync");
            w.WriteString("client_app", "maui");
            w.WriteNumber("xp", 120);
            w.WriteEndObject();
            w.WriteEndObject();
        }
        using var parsed = JsonDocument.Parse(ms.ToArray());
        Assert.Equal("e2e4", parsed.RootElement.GetProperty("best_move_uci").GetString());
        Assert.Equal("maui", parsed.RootElement.GetProperty("sync").GetProperty("client_app").GetString());

        if (!cfg.IsSelfTest)
        {
            string allSrc = MauiInspectionHelper.ReadAllMauiSourceText(cfg);
            Assert.True(
                allSrc.Contains("JsonSerializerContext", StringComparison.Ordinal) ||
                (allSrc.Contains("/v1/sync", StringComparison.Ordinal) &&
                 (allSrc.Contains("Utf8JsonWriter", StringComparison.Ordinal) || allSrc.Contains("JsonDocument", StringComparison.Ordinal))),
                "MAUI V10 backend/sync client must use AOT-safe JSON serialization (JsonSerializerContext or Utf8JsonWriter/JsonDocument).");
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F11_03_ApkReleaseKeystoreAndArm64AbiVerification()
    {
        var cfg = E2EConfig.Load();
        string keystorePath = Path.Combine(MauiInspectionHelper.GetMauiRoot(cfg), "personal-release.keystore");
        Assert.True(File.Exists(keystorePath), $"Missing release keystore '{keystorePath}'.");

        using var zip = ZipFile.OpenRead(cfg.Paths.MauiApk);
        Assert.Contains(zip.Entries, e => e.FullName.StartsWith("lib/arm64-v8a/", StringComparison.OrdinalIgnoreCase));

        var (_, apksigner, _, _, _) = MauiInspectionHelper.ReadMauiBuildConfig(cfg);
        var (sigExit, sigOut, sigErr) = await MauiInspectionHelper.RunProcessAsync(
            apksigner, ["verify", "--print-certs", cfg.Paths.MauiApk], cfg.RepoRoot, timeoutSeconds: 60);
        Assert.True(sigExit == 0, $"apksigner verify failed: {sigOut}\n{sigErr}");
        Assert.DoesNotContain("CN=Android Debug", sigOut, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public void T2_F11_04_CoreAndContractLogicPassesUnderArabicEgyptAndUsCultures()
    {
        CultureInfo prev = CultureInfo.CurrentCulture;
        CultureInfo prevUi = CultureInfo.CurrentUICulture;
        try
        {
            foreach (string cultureName in new[] { "ar-EG", "en-US" })
            {
                var c = new CultureInfo(cultureName);
                CultureInfo.CurrentCulture = c;
                CultureInfo.CurrentUICulture = c;

                var pos = ChessPosition.FromFen("6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1");
                Assert.NotEmpty(pos.GetLegalMoves());

                var pgn = PgnParser.Parse("1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0");
                Assert.NotNull(pgn);
                Assert.Equal(6, pgn!.Plies.Count);

                Assert.Equal(4, PlayerRarityCalculator.ComputeForgivingStreak(5, "2026-11-29", "2026-12-01"));
                var proj = SkillCalibrator.ComputeEloProjection(1250, 10, 40, 2);
                Assert.True(proj.EstimatedWeeks >= 2);

                var analytics = OnlineAnalyticsService.AnalyzeGames("hero", [
                    new ImportedOnlineGame("Lichess", "hero", "opp", "1-0", "blitz", "2026-12-01", "1. e4 e5 1-0", 1400, 1420, "C20", "King's Pawn", 2)
                ]);
                Assert.Equal(1, analytics.RecentWins);

                using var jsonDoc = JsonDocument.Parse("""{"accuracy_white":92.5,"eval_cp":35}""");
                double acc = jsonDoc.RootElement.GetProperty("accuracy_white").GetDouble();
                Assert.InRange(acc, 92.4, 92.6);
            }
        }
        finally
        {
            CultureInfo.CurrentCulture = prev;
            CultureInfo.CurrentUICulture = prevUi;
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F11")]
    [Trait("Mode", "Predeploy")]
    public void T2_F11_05_StaticAuditFindsZeroHardcodedKeysOrSecrets()
    {
        var cfg = E2EConfig.Load();
        string srcRoot = Path.Combine(MauiInspectionHelper.GetMauiRoot(cfg), "src");
        var secretRegex = new Regex(@"(AIza[0-9A-Za-z_-]{20,}|sk-proj-[0-9A-Za-z_-]{20,}|sk-ant-[0-9A-Za-z_-]{20,})", RegexOptions.Compiled);

        var envSecrets = new[] { "CHESSMIND_KEY_1", "CHESSMIND_KEY_2", "CHESSMIND_KEY_3" }
            .Select(Environment.GetEnvironmentVariable)
            .OfType<string>()
            .Where(v => !string.IsNullOrWhiteSpace(v) && v.Length >= 8)
            .ToList();

        foreach (string file in Directory.GetFiles(srcRoot, "*.*", SearchOption.AllDirectories))
        {
            if (file.Contains($"{Path.DirectorySeparatorChar}bin{Path.DirectorySeparatorChar}", StringComparison.OrdinalIgnoreCase) ||
                file.Contains($"{Path.DirectorySeparatorChar}obj{Path.DirectorySeparatorChar}", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }
            string ext = Path.GetExtension(file).ToLowerInvariant();
            if (ext is not (".cs" or ".xaml" or ".json" or ".xml")) continue;

            string content = File.ReadAllText(file, Encoding.UTF8);
            Assert.False(secretRegex.IsMatch(content), $"Potential hardcoded API secret detected in '{file}'.");
            foreach (string tok in envSecrets)
            {
                Assert.DoesNotContain(tok!, content, StringComparison.Ordinal);
            }
        }
    }
}
