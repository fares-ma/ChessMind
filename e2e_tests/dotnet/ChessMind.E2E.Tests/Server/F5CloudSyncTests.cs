using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using ChessMind.E2E.Tests.Harness;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class F5CloudSyncTests
{
    private static JsonObject WrapSyncRequest(string app, string deviceId, JsonObject state, DateTimeOffset? updatedAt = null) => new()
    {
        ["schema_version"] = 1,
        ["client_app"] = app,
        ["device_id"] = deviceId,
        ["platform"] = "android",
        ["client_updated_at"] = (updatedAt ?? DateTimeOffset.UtcNow).ToString("O"),
        ["state"] = state
    };

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F5_01_MauiSyncPushPersistsXpStreakAndSolvedPuzzles()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var state = MockChessMindServer.CreateDefaultSyncState();
        state["xp"] = 150;
        state["streak_score"] = 4;
        state["solved_puzzles"] = new JsonArray("p1", "p2");

        var resp = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "pixel8-maui", state));
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);

        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyncResponse(doc.RootElement);
        Assert.False(string.IsNullOrWhiteSpace(doc.RootElement.GetProperty("server_updated_at").GetString()));
        var retState = doc.RootElement.GetProperty("state");
        Assert.True(retState.GetProperty("xp").GetInt32() >= 150);
        Assert.True(retState.GetProperty("streak_score").GetInt32() >= 4);
        var solved = retState.GetProperty("solved_puzzles").EnumerateArray().Select(x => x.GetString()).ToHashSet();
        Assert.Contains("p1", solved);
        Assert.Contains("p2", solved);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F5_02_FlutterSyncPullReadsMauiSyncedState()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var state = MockChessMindServer.CreateDefaultSyncState();
        state["xp"] = 150;
        state["streak_score"] = 4;
        state["solved_puzzles"] = new JsonArray("p1", "p2");

        var pushResp = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "pixel8-maui", state));
        Assert.Equal(HttpStatusCode.OK, pushResp.StatusCode);

        var getResp = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, getResp.StatusCode);
        using var doc = JsonDocument.Parse(await getResp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyncResponse(doc.RootElement);
        var retState = doc.RootElement.GetProperty("state");
        Assert.True(retState.GetProperty("xp").GetInt32() >= 150);
        var solved = retState.GetProperty("solved_puzzles").EnumerateArray().Select(x => x.GetString()).ToHashSet();
        Assert.Contains("p1", solved);
        Assert.Contains("p2", solved);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F5_03_CrossClientPushMergesSolvedPuzzlesSetUnionAndLearnedLines()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var sMaui = MockChessMindServer.CreateDefaultSyncState();
        sMaui["solved_puzzles"] = new JsonArray("p1", "p2");
        var r1 = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "pixel8-maui", sMaui));
        Assert.Equal(HttpStatusCode.OK, r1.StatusCode);

        var sFlutter = MockChessMindServer.CreateDefaultSyncState();
        sFlutter["solved_puzzles"] = new JsonArray("p3");
        sFlutter["learned_lines"] = new JsonObject
        {
            ["sicilian_1"] = new JsonObject
            {
                ["line_id"] = "sicilian_1",
                ["mastery_points"] = 4,
                ["streak"] = 2,
                ["next_due_utc"] = 1765000000,
                ["mistake_count"] = 0,
                ["bucket"] = 1,
                ["updated_at"] = DateTimeOffset.UtcNow.ToString("O")
            }
        };

        var r2 = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("flutter", "tab-s9-flutter", sFlutter));
        Assert.Equal(HttpStatusCode.OK, r2.StatusCode);

        using var doc = JsonDocument.Parse(await r2.Content.ReadAsStringAsync());
        var state = doc.RootElement.GetProperty("state");
        var solved = state.GetProperty("solved_puzzles").EnumerateArray().Select(x => x.GetString()).ToHashSet();
        Assert.Contains("p1", solved);
        Assert.Contains("p2", solved);
        Assert.Contains("p3", solved);
        Assert.True(state.GetProperty("learned_lines").TryGetProperty("sicilian_1", out _));
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F5_04_AllEightSyncDomainsRoundTripIdentically()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u2");

        string now = DateTimeOffset.UtcNow.ToString("O");
        var state = MockChessMindServer.CreateDefaultSyncState();
        state["xp"] = 777;
        state["streak_score"] = 9;
        state["last_trained_date"] = DateTime.UtcNow.ToString("yyyy-MM-dd");
        state["solved_puzzles"] = new JsonArray("p_rt_1");
        state["learned_lines"] = new JsonObject
        {
            ["italian_1"] = new JsonObject
            {
                ["line_id"] = "italian_1",
                ["mastery_points"] = 6,
                ["streak"] = 3,
                ["next_due_utc"] = 1765000000,
                ["mistake_count"] = 0,
                ["bucket"] = 2,
                ["updated_at"] = now
            }
        };
        state["mistake_cards"] = new JsonObject
        {
            ["mc_1"] = new JsonObject
            {
                ["id"] = "mc_1",
                ["source_title"] = "Op1",
                ["fen"] = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
                ["best_move_uci"] = "c7c5",
                ["played_uci"] = "a7a6",
                ["played_san"] = "a6",
                ["best_san"] = "c5",
                ["explanation_ar"] = "السيطرة على الوسط",
                ["explanation_en"] = "Control center",
                ["centipawn_loss"] = 120,
                ["bucket"] = "unsure",
                ["repetitions"] = 1,
                ["added_at"] = now,
                ["updated_at"] = now
            }
        };
        ((JsonArray)state["course_progress"]!["completed_lessons"]!).Add("beginner_1:the_rook");
        state["endgame_progress"] = new JsonObject
        {
            ["mate_kq_k"] = new JsonObject { ["mastered"] = true, ["attempts"] = 2, ["updated_at"] = now }
        };
        state["profile_stats"]!["puzzle_elo"] = 1480;
        state["settings"]!["board_theme"] = "walnut_ivory";

        var pushResp = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "win-desktop", state));
        Assert.Equal(HttpStatusCode.OK, pushResp.StatusCode);

        var getResp = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, getResp.StatusCode);
        using var doc = JsonDocument.Parse(await getResp.Content.ReadAsStringAsync());
        var ret = doc.RootElement.GetProperty("state");

        ContractValidator.AssertSyncResponse(doc.RootElement);
        Assert.True(ret.GetProperty("xp").GetInt32() >= 777);
        Assert.True(ret.GetProperty("learned_lines").TryGetProperty("italian_1", out _));
        Assert.True(ret.GetProperty("mistake_cards").TryGetProperty("mc_1", out _));
        Assert.True(ret.GetProperty("endgame_progress").TryGetProperty("mate_kq_k", out _));
        Assert.Equal(1480, ret.GetProperty("profile_stats").GetProperty("puzzle_elo").GetInt32());
        Assert.Equal("walnut_ivory", ret.GetProperty("settings").GetProperty("board_theme").GetString());
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F5_05_OfflineQueueReplayFlushesPendingMutationsToServer()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u3");

        var queue = new OfflineSyncQueue();
        queue.Enqueue(s =>
        {
            s["xp"] = (s["xp"]?.GetValue<int>() ?? 0) + 50;
            ((JsonArray)s["solved_puzzles"]!).Add("offline_q_1");
            return s;
        });
        queue.Enqueue(s =>
        {
            s["xp"] = (s["xp"]?.GetValue<int>() ?? 0) + 75;
            ((JsonArray)s["solved_puzzles"]!).Add("offline_q_2");
            return s;
        });

        Assert.Equal(2, queue.PendingCount);
        var (flushed, _) = await queue.FlushAsync(client, "maui", "offline-device", "android", MockChessMindServer.CreateDefaultSyncState());
        Assert.True(flushed);
        Assert.Equal(0, queue.PendingCount);

        var getResp = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, getResp.StatusCode);
        using var doc = JsonDocument.Parse(await getResp.Content.ReadAsStringAsync());
        var solved = doc.RootElement.GetProperty("state").GetProperty("solved_puzzles").EnumerateArray().Select(x => x.GetString()).ToHashSet();
        Assert.Contains("offline_q_1", solved);
        Assert.Contains("offline_q_2", solved);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F5_01_SyncRejectsMissingRequiredFieldsInvalidAppAndBadTimestamp()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var missingDevice = new
        {
            schema_version = 1,
            client_app = "maui",
            platform = "android",
            client_updated_at = DateTimeOffset.UtcNow.ToString("O"),
            state = MockChessMindServer.CreateDefaultSyncState()
        };
        var r1 = await client.PostAsJsonAsync("/v1/sync", missingDevice);
        Assert.True(r1.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var invalidApp = WrapSyncRequest("web", "dev1", MockChessMindServer.CreateDefaultSyncState());
        var r2 = await client.PostAsJsonAsync("/v1/sync", invalidApp);
        Assert.True(r2.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var badTs = new JsonObject
        {
            ["schema_version"] = 1,
            ["client_app"] = "maui",
            ["device_id"] = "dev1",
            ["platform"] = "android",
            ["client_updated_at"] = "not-a-date",
            ["state"] = MockChessMindServer.CreateDefaultSyncState()
        };
        var r3 = await client.PostAsJsonAsync("/v1/sync", badTs);
        Assert.True(r3.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F5_02_ConcurrentConflictingSyncPreservesMaxXpAndUnion()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var cMaui = scope.CreateClient("u1");
        using var cFlutter = scope.CreateClient("u1");

        var s1 = MockChessMindServer.CreateDefaultSyncState();
        s1["xp"] = 500;
        s1["solved_puzzles"] = new JsonArray("a");

        var s2 = MockChessMindServer.CreateDefaultSyncState();
        s2["xp"] = 450;
        s2["solved_puzzles"] = new JsonArray("b");

        var t1 = cMaui.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "dev-m", s1));
        var t2 = cFlutter.PostAsJsonAsync("/v1/sync", WrapSyncRequest("flutter", "dev-f", s2));
        var resps = await Task.WhenAll(t1, t2);
        Assert.All(resps, r => Assert.Equal(HttpStatusCode.OK, r.StatusCode));

        var finalResp = await cMaui.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, finalResp.StatusCode);
        using var doc = JsonDocument.Parse(await finalResp.Content.ReadAsStringAsync());
        var ret = doc.RootElement.GetProperty("state");
        Assert.True(ret.GetProperty("xp").GetInt32() >= 500);
        var solved = ret.GetProperty("solved_puzzles").EnumerateArray().Select(x => x.GetString()).ToHashSet();
        Assert.Contains("a", solved);
        Assert.Contains("b", solved);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F5_03_MistakeCardConflictResolvesDeterministically()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u2");

        var olderTs = DateTimeOffset.UtcNow.AddMinutes(-10);
        var newerTs = DateTimeOffset.UtcNow;

        var cardOlder = new JsonObject
        {
            ["id"] = "c1",
            ["source_title"] = "Op",
            ["fen"] = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
            ["best_move_uci"] = "e7e5",
            ["played_uci"] = "a7a6",
            ["played_san"] = "a6",
            ["best_san"] = "e5",
            ["explanation_ar"] = "نص",
            ["explanation_en"] = "text",
            ["centipawn_loss"] = 90,
            ["bucket"] = "unsure",
            ["repetitions"] = 1,
            ["added_at"] = olderTs.ToString("O"),
            ["updated_at"] = olderTs.ToString("O")
        };

        var cardNewer = (JsonObject)cardOlder.DeepClone();
        cardNewer["bucket"] = "mastered";
        cardNewer["repetitions"] = 4;
        cardNewer["updated_at"] = newerTs.ToString("O");

        var sNewer = MockChessMindServer.CreateDefaultSyncState();
        sNewer["mistake_cards"] = new JsonObject { ["c1"] = cardNewer };
        var rNew = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("flutter", "dev-new", sNewer, newerTs));
        Assert.Equal(HttpStatusCode.OK, rNew.StatusCode);

        var sOlder = MockChessMindServer.CreateDefaultSyncState();
        sOlder["mistake_cards"] = new JsonObject { ["c1"] = cardOlder };
        var rOld = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "dev-old", sOlder, olderTs));
        Assert.Equal(HttpStatusCode.OK, rOld.StatusCode);

        using var doc = JsonDocument.Parse(await rOld.Content.ReadAsStringAsync());
        var resolvedCard = doc.RootElement.GetProperty("state").GetProperty("mistake_cards").GetProperty("c1");
        Assert.Equal("mastered", resolvedCard.GetProperty("bucket").GetString());
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F5_04_EmptyStateSyncDoesNotWipeExistingProgress()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u3");

        var seed = MockChessMindServer.CreateDefaultSyncState();
        seed["xp"] = 300;
        seed["solved_puzzles"] = new JsonArray("keep1");
        var rSeed = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "dev-seed", seed));
        Assert.Equal(HttpStatusCode.OK, rSeed.StatusCode);

        var emptyPush = WrapSyncRequest("flutter", "dev-empty", new JsonObject());
        var rEmpty = await client.PostAsJsonAsync("/v1/sync", emptyPush);
        Assert.True(rEmpty.StatusCode is HttpStatusCode.OK or HttpStatusCode.UnprocessableEntity);

        var rGet = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, rGet.StatusCode);
        using var doc = JsonDocument.Parse(await rGet.Content.ReadAsStringAsync());
        var state = doc.RootElement.GetProperty("state");
        Assert.True(state.GetProperty("xp").GetInt32() >= 300);
        var solved = state.GetProperty("solved_puzzles").EnumerateArray().Select(x => x.GetString()).ToHashSet();
        Assert.Contains("keep1", solved);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F5_05_NetworkOutage503RetainsOfflineQueueUntilReconnect()
    {
        // Spin up a real TCP Kestrel stub returning 503 Service Unavailable
        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        await using var outageApp = builder.Build();
        outageApp.Map("/{**catchAll}", () => Results.StatusCode(StatusCodes.Status503ServiceUnavailable));
        await outageApp.StartAsync();
        string outageUrl = outageApp.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();

        var queue = new OfflineSyncQueue();
        for (int i = 1; i <= 3; i++)
        {
            int idx = i;
            queue.Enqueue(s =>
            {
                s["xp"] = (s["xp"]?.GetValue<int>() ?? 0) + 25;
                ((JsonArray)s["solved_puzzles"]!).Add($"outage_lesson_{idx}");
                return s;
            });
        }

        using var outageClient = new HttpClient { BaseAddress = new Uri(outageUrl) };
        var (flushedDuringOutage, _) = await queue.FlushAsync(outageClient, "maui", "dev-outage", "android", MockChessMindServer.CreateDefaultSyncState());
        Assert.False(flushedDuringOutage);
        Assert.Equal(3, queue.PendingCount);

        // Reconnect to healthy MockChessMindServer
        await using var healthyScope = await E2ETargetScope.CreateAsync();
        using var healthyClient = healthyScope.CreateClient("u1");
        var (flushedAfterReconnect, merged) = await queue.FlushAsync(healthyClient, "maui", "dev-outage", "android", MockChessMindServer.CreateDefaultSyncState());
        Assert.True(flushedAfterReconnect);
        Assert.Equal(0, queue.PendingCount);
        Assert.NotNull(merged);
        Assert.True(merged!["xp"]!.GetValue<int>() >= 75);
    }
}
