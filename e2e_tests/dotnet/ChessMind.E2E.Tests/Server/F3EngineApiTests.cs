using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class F3EngineApiTests
{
    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F3_01_AnalyzePositionReturnsEvalBestMovePvAndMultiPvLines()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        const string fen = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1";
        var resp = await client.PostAsJsonAsync("/v1/engine/analyze", new
        {
            fen,
            depth = 10,
            multipv = 2
        });

        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertAnalyzeResponse(doc.RootElement, fen, expectedMultiPv: 2);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F3_02_AnalyzeMateInOneReturnsMate1AndWinningMove()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        const string fen = "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1";
        var resp = await client.PostAsJsonAsync("/v1/engine/analyze", new
        {
            fen,
            depth = 8,
            multipv = 1
        });

        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        var root = doc.RootElement;
        ContractValidator.AssertAnalyzeResponse(root, fen, expectedMultiPv: 1);
        Assert.Equal(1, root.GetProperty("mate_in").GetInt32());
        Assert.Equal("a1a8", root.GetProperty("best_move_uci").GetString());
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F3_03_AnalyzeGameReturnsPliesAndBoundedAccuracies()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var resp = await client.PostAsJsonAsync("/v1/engine/game", new
        {
            moves_uci = new[] { "e2e4", "e7e5", "g1f3", "b8c6", "f1b5" },
            depth = 8,
            sample_rate = 1
        });

        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertGameResponse(doc.RootElement, expectedPlies: 5);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F3_04_PlayoutWithExplainReturnsLegalMoveEvalPvAndKey()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        const string fen = "4k3/8/4K3/4P3/8/8/8/8 w - - 0 1";
        var resp = await client.PostAsJsonAsync("/v1/engine/playout", new
        {
            fen,
            skill_level = 10,
            movetime_ms = 200,
            explain = true
        });

        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        var root = doc.RootElement;
        string moveUci = root.GetProperty("move_uci").GetString() ?? "";
        ContractValidator.AssertMoveLegal(fen, moveUci);
        Assert.True(root.GetProperty("pv").GetArrayLength() >= 1);
        Assert.False(string.IsNullOrWhiteSpace(root.GetProperty("explanation_key").GetString()));
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F3_05_BotReturnsLegalMoveAtTargetElo()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        const string fen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";
        var resp = await client.PostAsJsonAsync("/v1/engine/bot", new
        {
            fen,
            elo = 1200,
            movetime_ms = 200
        });

        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        var root = doc.RootElement;
        string moveUci = root.GetProperty("move_uci").GetString() ?? "";
        ContractValidator.AssertMoveLegal(fen, moveUci);
        Assert.Equal(JsonValueKind.Number, root.GetProperty("eval_cp").ValueKind);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F3_01_AnalyzeRejectsMalformedAndKinglessFensWithoutCrashingPool()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        string[] badFens =
        [
            "",
            "8/8/8/8",
            "invalid fen",
            "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0",
            "8/8/8/8/8/8/8/8 w - - 0 1"
        ];

        foreach (string badFen in badFens)
        {
            var resp = await client.PostAsJsonAsync("/v1/engine/analyze", new { fen = badFen });
            Assert.True(resp.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity,
                $"Expected 400/422 for bad FEN '{badFen}', got {(int)resp.StatusCode}.");
        }

        var healthResp = await client.GetAsync("/v1/health");
        Assert.Equal(HttpStatusCode.OK, healthResp.StatusCode);
        using var hDoc = JsonDocument.Parse(await healthResp.Content.ReadAsStringAsync());
        Assert.True(hDoc.RootElement.GetProperty("stockfish_ready").GetBoolean());
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F3_02_GameRejectsInvalidPgnAndIllegalUciMoves()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var badPgnResp = await client.PostAsJsonAsync("/v1/engine/game", new
        {
            pgn = "[Event \"x\"] 1. e4 Qxe8#"
        });
        Assert.True(badPgnResp.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var badUciResp = await client.PostAsJsonAsync("/v1/engine/game", new
        {
            moves_uci = new[] { "e2e4", "e7e2" }
        });
        Assert.True(badUciResp.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var healthResp = await client.GetAsync("/v1/health");
        Assert.Equal(HttpStatusCode.OK, healthResp.StatusCode);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F3_03_AnalyzeHandlesTerminalCheckmateAndStalematePositions()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        string[] terminalFens =
        [
            "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1",
            "6Rk/5ppp/8/8/8/8/5PPP/6K1 b - - 0 1"
        ];

        foreach (string fen in terminalFens)
        {
            var resp = await client.PostAsJsonAsync("/v1/engine/analyze", new { fen, depth = 4 });
            Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
            ContractValidator.AssertAnalyzeResponse(doc.RootElement, fen, allowTerminal: true);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F3_04_EngineBoundaryParametersClampedOrRejectedWithinBudget()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");
        const string startFen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

        var analyzePayloads = new object[]
        {
            new { fen = startFen, depth = 0 },
            new { fen = startFen, depth = 99, movetime_ms = 999999 },
            new { fen = startFen, multipv = 0 },
            new { fen = startFen, multipv = 50 }
        };

        foreach (var payload in analyzePayloads)
        {
            var resp = await client.PostAsJsonAsync("/v1/engine/analyze", payload);
            Assert.True(resp.StatusCode is HttpStatusCode.OK or HttpStatusCode.UnprocessableEntity or HttpStatusCode.BadRequest,
                $"Unexpected status {(int)resp.StatusCode} on analyze boundary.");
        }

        foreach (int elo in new[] { 100, 3500 })
        {
            var botResp = await client.PostAsJsonAsync("/v1/engine/bot", new { fen = startFen, elo });
            Assert.True(botResp.StatusCode is HttpStatusCode.OK or HttpStatusCode.UnprocessableEntity or HttpStatusCode.BadRequest,
                $"Unexpected status {(int)botResp.StatusCode} on bot elo={elo}.");
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F3_05_ConcurrentBurstAboveLimitQueuesOrRejectsWithout500()
    {
        await using var scope = await E2ETargetScope.CreateAsync(maxConcurrentAnalyses: 2);
        if (scope.MockServer is not null)
        {
            scope.MockServer.EngineDelayMs = 80;
            scope.MockServer.QueueLimit = 6;
        }

        using var client = scope.CreateClient("u1");
        const string fen = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1";

        var tasks = Enumerable.Range(0, 12).Select(_ =>
            client.PostAsJsonAsync("/v1/engine/analyze", new { fen, depth = 12 })).ToArray();

        var responses = await Task.WhenAll(tasks);

        foreach (var resp in responses)
        {
            Assert.True(
                resp.StatusCode is HttpStatusCode.OK or HttpStatusCode.TooManyRequests or HttpStatusCode.ServiceUnavailable,
                $"Concurrent burst returned unexpected HTTP {(int)resp.StatusCode}.");
        }

        if (scope.MockServer is not null)
        {
            Assert.True(scope.MockServer.PeakObservedActiveAnalyses <= scope.Config.Thresholds.MaxConcurrentAnalyses,
                $"Peak active analyses {scope.MockServer.PeakObservedActiveAnalyses} exceeded limit {scope.Config.Thresholds.MaxConcurrentAnalyses}.");
        }

        var healthResp = await client.GetAsync("/v1/health");
        Assert.Equal(HttpStatusCode.OK, healthResp.StatusCode);
        using var hDoc = JsonDocument.Parse(await healthResp.Content.ReadAsStringAsync());
        Assert.True(hDoc.RootElement.GetProperty("stockfish_ready").GetBoolean());
        Assert.True(hDoc.RootElement.GetProperty("active_analyses").GetInt32() <= hDoc.RootElement.GetProperty("max_concurrent_analyses").GetInt32());
    }
}
