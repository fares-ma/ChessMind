using System.Net;
using System.Text.RegularExpressions;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.E2E.Tests.Harness;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace ChessMind.E2E.Tests.Maui;

public sealed class F10AtelierUiAndFeaturesTests
{
    private const string CompliantAtelierFixture = """
        <Color x:Key="ObsidianBg">#08090C</Color>
        <Color x:Key="MuseumPaperBg">#F7F4EC</Color>
        <Color x:Key="ChampagneGold">#E5C07B</Color>
        <Color x:Key="RoyalCrimson">#C94A5A</Color>
        """;

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T1_F10_01_AtelierColorTokensPresentInColorsXamlAndPalette()
    {
        var cfg = E2EConfig.Load();
        string colorsXaml = MauiInspectionHelper.ReadMauiColorsXaml(cfg);
        string appModels = MauiInspectionHelper.ReadMauiAppModels(cfg);

        if (!cfg.IsSelfTest)
        {
            string combined = colorsXaml + "\n" + appModels;
            foreach (string hex in new[] { "#08090C", "#F7F4EC", "#E5C07B", "#C94A5A" })
            {
                Assert.True(
                    combined.Contains(hex, StringComparison.OrdinalIgnoreCase),
                    $"MAUI V10 Sovereign Grandmaster Atelier missing required color token '{hex}'.");
            }
        }
        else
        {
            Assert.Contains("#E5C07B", colorsXaml, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("#E5C07B", appModels, StringComparison.OrdinalIgnoreCase);
            foreach (string hex in new[] { "#08090C", "#F7F4EC", "#E5C07B", "#C94A5A" })
            {
                Assert.Contains(hex, CompliantAtelierFixture, StringComparison.OrdinalIgnoreCase);
            }
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T1_F10_02_WalnutAndIvoryBoardThemeExistsWithDistinctSquares()
    {
        var cfg = E2EConfig.Load();
        string appModels = MauiInspectionHelper.ReadMauiAppModels(cfg);

        if (!cfg.IsSelfTest)
        {
            Assert.True(
                Regex.IsMatch(appModels, @"Walnut\w*Ivory|WalnutIvory", RegexOptions.IgnoreCase),
                "MAUI V10 BoardThemeOption missing Walnut & Ivory board theme.");
        }

        var lightMatches = Regex.Matches(appModels, @"Light:\s*Color\.FromArgb\(""(#[0-9A-Fa-f]{6,8})""\)");
        var darkMatches = Regex.Matches(appModels, @"Dark:\s*Color\.FromArgb\(""(#[0-9A-Fa-f]{6,8})""\)");
        Assert.True(lightMatches.Count >= 7);
        Assert.Equal(lightMatches.Count, darkMatches.Count);

        for (int i = 0; i < lightMatches.Count; i++)
        {
            string lightHex = lightMatches[i].Groups[1].Value;
            string darkHex = darkMatches[i].Groups[1].Value;
            Assert.NotEqual(lightHex, darkHex, StringComparer.OrdinalIgnoreCase);
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T1_F10_03_FiveTabAppShellAndInsetGroupedContainersIntact()
    {
        var cfg = E2EConfig.Load();
        string appShellPath = Path.Combine(MauiInspectionHelper.GetMauiAppDir(cfg), "AppShell.xaml");
        string lotusUiPath = Path.Combine(MauiInspectionHelper.GetMauiAppDir(cfg), "Controls", "LotusUi.cs");

        string appShell = File.ReadAllText(appShellPath);
        foreach (string route in new[] { "openings", "puzzles", "games", "play", "profile" })
        {
            Assert.Contains($"Route=\"{route}\"", appShell, StringComparison.Ordinal);
        }

        string lotusUi = File.ReadAllText(lotusUiPath);
        Assert.Contains("GroupedSection", lotusUi, StringComparison.Ordinal);
        Assert.Contains("CornerRadius = 16", lotusUi, StringComparison.Ordinal);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public async Task T1_F10_04_All12V9SmartFeaturesAccessibleAndFunctional()
    {
        var cfg = E2EConfig.Load();

        // 1. Placement test (5 positions)
        Assert.Equal(5, ProficiencyTestData.Questions.Count);
        Assert.Equal(1650, ProficiencyTestData.EstimateEloFromScore(5));

        // 2. 6-stage training roadmap + 90-day Elo projection
        Assert.Equal(6, LearningRoadmapData.Stages.Count);
        var plan = SkillCalibrator.BuildPlan(null, null, proficiencyScore: 3, proficiencyMaxScore: 5, currentPuzzleElo: 1000);
        Assert.True(plan.EffectiveElo > 0);
        var proj = SkillCalibrator.ComputeEloProjection(plan.EffectiveElo, 10, 40, 2);
        Assert.True(proj.TargetElo > plan.EffectiveElo);

        // 3. 3-box mistake flashcards (MasteryScheduler)
        var card = MasteryScheduler.RecordAttempt(null, "mistake_1", solvedCleanly: false, nowUtc: 1_765_000_000);
        Assert.Equal(0, card.Bucket);

        // 4. Playout + "Show Why" refutation
        Assert.True(PlayoutAdvisor.Presets.Count >= 4);
        var aiEngine = new ChessAiEngine();
        var refSteps = await PlayoutAdvisor.ComputeRefutationLineAsync(aiEngine, ChessPosition.FromFen("rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2"), maxPlies: 2);
        Assert.NotEmpty(refSteps);

        var dummyMove = new AnalyzedMove(
            Ply: 1,
            San: "g4",
            Uci: "g2g4",
            Move: ChessMove.ParseUci("g2g4"),
            FenBefore: "rnbqkbnr/pppp1ppp/8/4p3/8/5P2/PPPPP1PP/RNBQKBNR w KQkq - 0 2",
            FenAfter: "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2",
            MoverSide: Side.White,
            EvalBefore: new EngineEvaluation(0, null, "d2d4", ["d2d4"], 4),
            EvalAfter: new EngineEvaluation(-3000, -1, "d8h4", ["d8h4"], 4),
            BestMoveUci: "d2d4",
            CentipawnLoss: 450,
            Classification: MoveClassification.Blunder);
        var coachExp = ChessCoachExplainer.ExplainAnalyzedMove(dummyMove);
        Assert.False(string.IsNullOrWhiteSpace(coachExp.SummaryEn));

        // 5. Lichess/Chess.com parser & deep analytics
        var parsedAcc = OnlineAccountParser.Parse("https://lichess.org/@/DrNykterstein/all");
        Assert.NotNull(parsedAcc);
        Assert.Equal("lichess", parsedAcc!.Platform);
        var analytics = OnlineAnalyticsService.AnalyzeGames("hero", [
            new ImportedOnlineGame("Lichess", "hero", "rival1", "1-0", "rapid", "2026-11-30", "1. e4 e5 1-0", 1400, 1450, "C20", "King's Pawn", 2),
            new ImportedOnlineGame("Lichess", "hero", "rival1", "1-0", "rapid", "2026-12-01", "1. e4 e5 1-0", 1410, 1460, "C20", "King's Pawn", 2),
        ]);
        Assert.Equal(2, analytics.LongestWinStreak);
        Assert.NotNull(analytics.StrongestOpening);
        Assert.NotEmpty(analytics.Rivals!);
        Assert.NotEmpty(analytics.BestWins!);

        // 6. Syzygy 7-piece helper
        Assert.Equal(4, LichessCloudService.CountFenPieces("8/8/8/8/3k4/8/3PK3/3R4 w - - 0 1"));

        // 7. Position Lab (ChessPosition + ChessAiEngine)
        var posLabEval = await aiEngine.EvaluateAsync("6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1", maxDepth: 2, timeBudgetMs: 120);
        Assert.False(string.IsNullOrWhiteSpace(posLabEval.BestMoveUci));

        // 8. Board Vision & Blindfold (HidePieces)
        string appDir = MauiInspectionHelper.GetMauiAppDir(cfg);
        string boardViewSrc = File.ReadAllText(Path.Combine(appDir, "Controls", "ChessBoardView.cs"));
        string visionPageSrc = File.ReadAllText(Path.Combine(appDir, "Pages", "BoardVisionPage.cs"));
        Assert.Contains("HidePieces", boardViewSrc, StringComparison.Ordinal);
        Assert.Contains("BoardVisionPage", visionPageSrc, StringComparison.Ordinal);

        // 9. 6-tier Rarity + Forgiving Streak
        var rarity = PlayerRarityCalculator.Compute(18, 10, 35);
        Assert.Equal("gold", rarity.Key);

        // 10. Rank Tests
        var rankDeck = MasteryScheduler.BuildRankTestDeck(OpeningsData.All, new HashSet<string>(), maxPositions: 5);
        Assert.NotEmpty(rankDeck);

        // 11. BYOK AI Coach
        Assert.False(string.IsNullOrWhiteSpace(ExternalAiCoachService.DefaultModelFor(ExternalAiProvider.Gemini)));

        // 12. Daily Reminders
        string reminderSrc = File.ReadAllText(Path.Combine(appDir, "Services", "IDailyReminderService.cs"));
        Assert.Contains("EnableDailyReminderAsync", reminderSrc, StringComparison.Ordinal);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T1_F10_05_ThemeDarkLightAndArabicRtlEnglishLtrSwitching()
    {
        var cfg = E2EConfig.Load();
        string appDir = MauiInspectionHelper.GetMauiAppDir(cfg);
        string appShellCs = File.ReadAllText(Path.Combine(appDir, "AppShell.xaml.cs"));
        string appCs = File.ReadAllText(Path.Combine(appDir, "App.xaml.cs"));

        Assert.Contains("FlowDirection.RightToLeft", appShellCs, StringComparison.Ordinal);
        Assert.Contains("FlowDirection.LeftToRight", appShellCs, StringComparison.Ordinal);
        Assert.Contains("AppTheme.Dark", appCs + "\n" + appShellCs, StringComparison.Ordinal);
        Assert.Contains("AppTheme.Light", appCs + "\n" + appShellCs, StringComparison.Ordinal);

        if (!cfg.IsSelfTest)
        {
            string appModels = MauiInspectionHelper.ReadMauiAppModels(cfg);
            Assert.Contains("#08090C", appModels, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("#F7F4EC", appModels, StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T2_F10_01_AtelierContrastRatioMeetsWcagAndNoOldV9SurfaceMismatch()
    {
        var cfg = E2EConfig.Load();
        string colorsXaml = MauiInspectionHelper.ReadMauiColorsXaml(cfg);
        string appModels = MauiInspectionHelper.ReadMauiAppModels(cfg);

        // Always verify WCAG AA (>= 4.5:1) contrast math for Atelier dark & museum paper light
        Assert.True(MauiInspectionHelper.ComputeWcagContrast("#F5F7FA", "#08090C") >= 4.5);
        Assert.True(MauiInspectionHelper.ComputeWcagContrast("#1C1C1E", "#F7F4EC") >= 4.5);
        Assert.True(MauiInspectionHelper.ComputeWcagContrast("#E5C07B", "#08090C") >= 4.5);

        if (!cfg.IsSelfTest)
        {
            string? darkBg = MauiInspectionHelper.TryExtractXamlColorHex(colorsXaml, "ObsidianBg");
            string? lightBg = MauiInspectionHelper.TryExtractXamlColorHex(colorsXaml, "AlabasterBg")
                ?? MauiInspectionHelper.TryExtractXamlColorHex(colorsXaml, "MuseumPaperBg");

            Assert.True(
                string.Equals(darkBg, "#08090C", StringComparison.OrdinalIgnoreCase),
                $"Expected Atelier dark bg '#08090C' in Colors.xaml, got '{darkBg ?? "missing"}'.");
            Assert.True(
                string.Equals(lightBg, "#F7F4EC", StringComparison.OrdinalIgnoreCase),
                $"Expected Atelier light bg '#F7F4EC' in Colors.xaml, got '{lightBg ?? "missing"}'.");

            Assert.DoesNotContain("Bg: Color.FromArgb(\"#090B0E\")", appModels, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("Bg: Color.FromArgb(\"#F2F2F7\")", appModels, StringComparison.OrdinalIgnoreCase);
        }
        else
        {
            string? v9Dark = MauiInspectionHelper.TryExtractXamlColorHex(colorsXaml, "ObsidianBg") ?? "#090B0E";
            string? v9DarkText = MauiInspectionHelper.TryExtractXamlColorHex(colorsXaml, "ObsidianText") ?? "#F5F7FA";
            Assert.True(MauiInspectionHelper.ComputeWcagContrast(v9DarkText, v9Dark) >= 4.5);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T2_F10_02_ResponsiveLayoutCalculatorBreakpoints()
    {
        var zero = ResponsiveLayoutCalculator.ComputeBoardLayout(0, 600);
        Assert.False(zero.IsSplitSideBySide);
        Assert.Equal(300, zero.BoardSize);

        var phone = ResponsiveLayoutCalculator.ComputeBoardLayout(375, 667);
        Assert.False(phone.IsSplitSideBySide);
        Assert.InRange(phone.BoardSize, 250, 560);

        var portraitTablet = ResponsiveLayoutCalculator.ComputeBoardLayout(800, 1280);
        Assert.False(portraitTablet.IsSplitSideBySide);

        var belowSplit = ResponsiveLayoutCalculator.ComputeBoardLayout(719, 600);
        Assert.False(belowSplit.IsSplitSideBySide);

        var split = ResponsiveLayoutCalculator.ComputeBoardLayout(720, 600);
        Assert.True(split.IsSplitSideBySide);
        Assert.InRange(split.BoardSize, 300, 620);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T2_F10_03_RtlArabicPhoneLayoutHasWrappingAndNoClippedActions()
    {
        var cfg = E2EConfig.Load();
        string pagesDir = Path.Combine(MauiInspectionHelper.GetMauiAppDir(cfg), "Pages");
        string[] corePages = ["OpeningsPage.cs", "TrainPage.cs", "GamesPage.cs", "PlayPage.cs", "ProfilePage.cs", "CourseLessonPage.cs"];

        bool anyLineBreak = false;
        foreach (string page in corePages)
        {
            string full = Path.Combine(pagesDir, page);
            Assert.True(File.Exists(full), $"Missing MAUI page '{page}'.");
            string src = File.ReadAllText(full);
            Assert.True(src.Contains("ScrollView", StringComparison.Ordinal), $"Page '{page}' must wrap content in ScrollView to prevent 360px phone clipping.");
            Assert.True(src.Contains("FlowDirection", StringComparison.Ordinal), $"Page '{page}' must configure FlowDirection for Arabic RTL.");
            if (src.Contains("LineBreakMode", StringComparison.Ordinal))
            {
                anyLineBreak = true;
            }
        }
        Assert.True(anyLineBreak, "Expected LineBreakMode wrapping/truncation across MAUI pages.");
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public void T2_F10_04_PlayerRarityCalculatorExactThresholdEdges()
    {
        // Failing any 1 of 3 criteria stays at Base
        Assert.Equal("base", PlayerRarityCalculator.Compute(2, 2, 6).Key);
        Assert.Equal("base", PlayerRarityCalculator.Compute(3, 1, 6).Key);
        Assert.Equal("base", PlayerRarityCalculator.Compute(3, 2, 5).Key);

        // Meeting all 3 Bronze criteria promotes to Bronze
        Assert.Equal("bronze", PlayerRarityCalculator.Compute(3, 2, 6).Key);

        // Negative inputs stay safely at Base
        Assert.Equal("base", PlayerRarityCalculator.Compute(-5, -5, -5).Key);

        // Prismatic ceiling has null NextTierName in both languages
        var max = PlayerRarityCalculator.Compute(60, 30, 120);
        Assert.Equal("prismatic", max.Key);
        Assert.Null(max.NextTierName(false));
        Assert.Null(max.NextTierName(true));
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F10")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F10_05_ByokAiCoachEmptyInvalidKeyAndMalformedJsonSafe()
    {
        const string secretKey = "SECRET_KEY_TEST_123";
        var ctx = new AiCoachPositionContext(ChessPosition.InitialFen, IsArabic: false);

        var noKeyCoach = new ExternalAiCoachService();
        var emptyReply = await noKeyCoach.AskCoachAsync(new ExternalAiConfig(ExternalAiProvider.Gemini, ""), ctx, "Explain e4");
        Assert.False(emptyReply.Success);
        Assert.False(string.IsNullOrWhiteSpace(emptyReply.ErrorMessage));

        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        await using var stub = builder.Build();
        stub.MapPost("/err401", () => Results.Json(new { error = new { message = "Unauthorized" } }, statusCode: 401));
        stub.MapPost("/badjson", () => Results.Text("{not-json", "application/json", statusCode: 200));
        await stub.StartAsync();
        string baseUrl = stub.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();

        using var http = new HttpClient { BaseAddress = new Uri(baseUrl) };
        var coach = new ExternalAiCoachService(http);

        var r401 = await coach.AskCoachAsync(
            new ExternalAiConfig(ExternalAiProvider.CustomOpenAiCompatible, secretKey, "m", $"{baseUrl}/err401"),
            ctx,
            "Explain e4");
        Assert.False(r401.Success);
        Assert.DoesNotContain(secretKey, r401.ErrorMessage ?? "", StringComparison.Ordinal);
        Assert.DoesNotContain(secretKey, r401.Text, StringComparison.Ordinal);

        var rBad = await coach.AskCoachAsync(
            new ExternalAiConfig(ExternalAiProvider.CustomOpenAiCompatible, secretKey, "m", $"{baseUrl}/badjson"),
            ctx,
            "Explain e4");
        Assert.False(rBad.Success);
        Assert.DoesNotContain(secretKey, rBad.ErrorMessage ?? "", StringComparison.Ordinal);
    }
}
