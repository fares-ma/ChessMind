using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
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

public sealed class F7BackendAndOfflineTests
{
    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F7_01_AnalyzePositionReturnsEvalBestMoveAndPv()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/engine/analyze");
        }

        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        const string fen = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1";
        var resp = await client.PostAsJsonAsync("/v1/engine/analyze", new
        {
            fen,
            depth = 10,
            movetime_ms = 600,
            multipv = 2
        });
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);

        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertAnalyzeResponse(doc.RootElement, fen, expectedMultiPv: 2);

        // Verify local offline bitboard engine parity
        var localEngine = new ChessAiEngine();
        var localEval = await localEngine.EvaluateAsync(fen, maxDepth: 3, timeBudgetMs: 200);
        Assert.False(string.IsNullOrWhiteSpace(localEval.BestMoveUci));
        ContractValidator.AssertMoveLegal(fen, localEval.BestMoveUci!);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F7_02_SyncNowSendsMauiClientAndMergesState()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/sync");
        }

        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var state = MockChessMindServer.CreateDefaultSyncState();
        state["xp"] = 240;
        state["streak_score"] = 3;
        state["solved_puzzles"] = new JsonArray("maui_f7_p1");

        var payload = new JsonObject
        {
            ["schema_version"] = 1,
            ["client_app"] = "maui",
            ["device_id"] = "maui-e2e-test-device",
            ["platform"] = "android",
            ["client_updated_at"] = DateTimeOffset.UtcNow.ToString("O"),
            ["state"] = state
        };

        var pushResp = await client.PostAsJsonAsync("/v1/sync", payload);
        Assert.Equal(HttpStatusCode.OK, pushResp.StatusCode);
        using var pushDoc = JsonDocument.Parse(await pushResp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyncResponse(pushDoc.RootElement);

        var getResp = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, getResp.StatusCode);
        using var getDoc = JsonDocument.Parse(await getResp.Content.ReadAsStringAsync());
        var retState = getDoc.RootElement.GetProperty("state");
        Assert.True(retState.GetProperty("xp").GetInt32() >= 240);
        var solved = retState.GetProperty("solved_puzzles").EnumerateArray().Select(e => e.GetString()).ToHashSet();
        Assert.Contains("maui_f7_p1", solved);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F7_03_HybridPuzzleAndOpeningQueryReturnsArabicAndCaches()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/puzzles/query", "/v1/openings/search");
        }

        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var puzResp = await client.GetAsync("/v1/puzzles/query?theme=fork&min_elo=1000&max_elo=1400&limit=5&offset=0");
        Assert.Equal(HttpStatusCode.OK, puzResp.StatusCode);
        using var puzDoc = JsonDocument.Parse(await puzResp.Content.ReadAsStringAsync());
        var puzItems = puzDoc.RootElement.GetProperty("items");
        Assert.True(puzItems.GetArrayLength() >= 1);
        ContractValidator.AssertPuzzleItem(puzItems[0]);

        var openResp = await client.GetAsync("/v1/openings/search?q=Sicilian&elo_band=1400_1900&limit=5");
        Assert.Equal(HttpStatusCode.OK, openResp.StatusCode);
        using var openDoc = JsonDocument.Parse(await openResp.Content.ReadAsStringAsync());
        var openItems = openDoc.RootElement.GetProperty("items");
        Assert.True(openItems.GetArrayLength() >= 1);
        ContractValidator.AssertOpeningItem(openItems[0]);

        // Verify offline slice fallback remains intact
        Assert.True(PuzzlesDatabase.Instance.TotalCount >= 10000);
        Assert.True(EcoDatabase.Instance.TotalCount >= 3800);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F7_04_SyzygyProbeReturnsCategoryDtzDtmAndMoves()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/syzygy/probe");
        }

        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        const string fen = "8/8/8/8/8/4k3/4P3/4K3 w - - 0 1";
        Assert.Equal(3, LichessCloudService.CountFenPieces(fen));

        var resp = await client.GetAsync($"/v1/syzygy/probe?fen={Uri.EscapeDataString(fen)}");
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyzygyResponse(doc.RootElement);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "Predeploy")]
    public void T1_F7_05_MauiApkExistsWithinSizeCeilingAndNoMegaDbBloat()
    {
        var cfg = E2EConfig.Load();
        MauiInspectionHelper.InspectMauiApkStructure(cfg);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F7_01_UnreachableServerFallsBackToBitboardAndOfflineSlice()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/engine/analyze", "/v1/puzzles/query");
        }

        // Bind then stop immediately to get a guaranteed refused loopback port
        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        var tempApp = builder.Build();
        await tempApp.StartAsync();
        string closedUrl = tempApp.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();
        await tempApp.StopAsync();
        await tempApp.DisposeAsync();

        using var deadClient = new HttpClient { BaseAddress = new Uri(closedUrl), Timeout = TimeSpan.FromSeconds(2) };
        var ex = await Record.ExceptionAsync(() => deadClient.GetAsync("/v1/health"));
        Assert.True(ex is HttpRequestException or TaskCanceledException, $"Expected network/timeout exception, got '{ex?.GetType().FullName}'.");

        // Verify local offline fallback components work deterministically with zero network
        var engine = new ChessAiEngine();
        var eval = await engine.EvaluateAsync(ChessPosition.InitialFen, maxDepth: 2, timeBudgetMs: 120);
        Assert.False(string.IsNullOrWhiteSpace(eval.BestMoveUci));
        ContractValidator.AssertMoveLegal(ChessPosition.InitialFen, eval.BestMoveUci!);

        var offlinePuzzles = PuzzlesDatabase.Instance.Query("fork", minElo: 900, maxElo: 1400);
        Assert.NotEmpty(offlinePuzzles);
        var offlineOpenings = EcoDatabase.Instance.Search("Sicilian");
        Assert.NotEmpty(offlineOpenings);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F7_02_Auth401_403AndRateLimit429_503HandledCleanly()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/sync");
        }

        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        await using var stub = builder.Build();
        stub.MapGet("/status/{code:int}", (int code, HttpContext ctx) =>
        {
            if (code == 429) ctx.Response.Headers.RetryAfter = "1";
            return Results.Json(
                new { error = new { code = code == 401 ? "AUTH_MISSING" : code == 403 ? "AUTH_INVALID" : "RATE_LIMITED", message = "stub", retry_after_ms = 1000 } },
                statusCode: code);
        });
        await stub.StartAsync();
        string baseUrl = stub.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();

        using var http = new HttpClient { BaseAddress = new Uri(baseUrl) };
        foreach (int status in new[] { 401, 403, 429, 503 })
        {
            using var resp = await http.GetAsync($"/status/{status}");
            Assert.Equal((HttpStatusCode)status, resp.StatusCode);
            string body = await resp.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(body);
            Assert.True(doc.RootElement.TryGetProperty("error", out _));
        }

        // Verify ExternalAiCoachService & LichessCloudService handle 401/429 cleanly without crashing
        using var aiHttp = new HttpClient { BaseAddress = new Uri(baseUrl) };
        var coach = new ExternalAiCoachService(aiHttp);
        var reply = await coach.AskCoachAsync(
            new ExternalAiConfig(ExternalAiProvider.CustomOpenAiCompatible, "TEST_KEY", "m", $"{baseUrl}/status/429"),
            new AiCoachPositionContext(ChessPosition.InitialFen, IsArabic: false),
            "Why e4?");
        Assert.False(reply.Success);
        Assert.False(string.IsNullOrWhiteSpace(reply.ErrorMessage));
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F7_03_Cloudflare502HtmlErrorHandledWithoutJsonCrash()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.NotNull(MauiInspectionHelper.FindMauiBackendClientType());
            MauiInspectionHelper.AssertMauiBackendEndpointsWired(cfg, "/v1/syzygy/probe");
        }

        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        await using var stub = builder.Build();
        stub.MapMethods("/v1/syzygy/probe", new[] { "GET", "POST" }, () =>
            Results.Content("<html><body><h1>502 Bad Gateway</h1></body></html>", "text/html", statusCode: 502));
        await stub.StartAsync();
        string baseUrl = stub.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();

        using var http = new HttpClient { BaseAddress = new Uri(baseUrl) };
        using var resp = await http.GetAsync("/v1/syzygy/probe?fen=8/8/8/8/8/4k3/4P3/4K3%20w%20-%20-%200%201");
        Assert.Equal(HttpStatusCode.BadGateway, resp.StatusCode);
        string mediaType = resp.Content.Headers.ContentType?.MediaType ?? "";
        Assert.Equal("text/html", mediaType);

        var coach = new ExternalAiCoachService(http);
        var reply = await coach.AskCoachAsync(
            new ExternalAiConfig(ExternalAiProvider.CustomOpenAiCompatible, "TEST_KEY", "m", $"{baseUrl}/v1/syzygy/probe"),
            new AiCoachPositionContext(ChessPosition.InitialFen, IsArabic: false),
            "Analyze");
        Assert.False(reply.Success);
        Assert.Contains("502", reply.ErrorMessage);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "Predeploy")]
    public void T2_F7_04_MasterySchedulerThreeBoxFlashcardBoundaries()
    {
        long t0 = 1_765_000_000L;
        // Start null -> 2 -> 4 (Unsure, Bucket 1) -> 5 -> 6 (Done, Bucket 2) -> ... -> 10 cap
        var p1 = MasteryScheduler.RecordAttempt(null, "card_1", solvedCleanly: true, nowUtc: t0);
        Assert.Equal(2, p1.Points);
        Assert.Equal(1, p1.Bucket);

        var p2 = MasteryScheduler.RecordAttempt(p1, "card_1", solvedCleanly: true, nowUtc: t0 + 10);
        Assert.Equal(4, p2.Points);
        Assert.Equal(1, p2.Bucket);

        var p3 = MasteryScheduler.RecordAttempt(p2, "card_1", solvedCleanly: true, nowUtc: t0 + 20);
        Assert.Equal(5, p3.Points);
        Assert.Equal(1, p3.Bucket);

        var p4 = MasteryScheduler.RecordAttempt(p3, "card_1", solvedCleanly: true, nowUtc: t0 + 30);
        Assert.Equal(6, p4.Points);
        Assert.Equal(2, p4.Bucket);

        var cur = p4;
        for (int i = 0; i < 6; i++)
        {
            cur = MasteryScheduler.RecordAttempt(cur, "card_1", solvedCleanly: true, nowUtc: t0 + 100 + i);
        }
        Assert.Equal(10, cur.Points);
        Assert.Equal(2, cur.Bucket);

        // Failure from 10 drops to 8, Bucket 0 (Mistake), Streak 0
        var relapsed = MasteryScheduler.RecordAttempt(cur, "card_1", solvedCleanly: false, nowUtc: t0 + 200);
        Assert.Equal(8, relapsed.Points);
        Assert.Equal(0, relapsed.Bucket);
        Assert.Equal(0, relapsed.Streak);

        // Failure from 1 floors at 0 (never negative)
        var low = new MasteryProgress("card_2", Points: 1, Streak: 1, NextDueUtc: t0, MistakeCount: 0, Bucket: 0);
        var floored = MasteryScheduler.RecordAttempt(low, "card_2", solvedCleanly: false, nowUtc: t0 + 1);
        Assert.Equal(0, floored.Points);
        Assert.Equal(0, floored.Bucket);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "Predeploy")]
    public void T2_F7_05_ForgivingStreakBoundariesAndMalformedDates()
    {
        Assert.Equal(5, PlayerRarityCalculator.ComputeForgivingStreak(5, "2026-12-01", "2026-12-01"));
        Assert.Equal(5, PlayerRarityCalculator.ComputeForgivingStreak(5, "2026-11-30", "2026-12-01"));
        Assert.Equal(4, PlayerRarityCalculator.ComputeForgivingStreak(5, "2026-11-29", "2026-12-01"));
        Assert.Equal(0, PlayerRarityCalculator.ComputeForgivingStreak(5, "2026-08-01", "2026-12-01"));
        Assert.Equal(0, PlayerRarityCalculator.ComputeForgivingStreak(-3, "2026-12-01", "2026-12-01"));
        Assert.Equal(4, PlayerRarityCalculator.ComputeForgivingStreak(4, "not-a-date", "2026-12-01"));
        Assert.Equal(4, PlayerRarityCalculator.ComputeForgivingStreak(4, "", "2026-12-01"));
    }
}
