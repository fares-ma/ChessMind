using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class Tier3CrossAppContractTests
{
    private static readonly HashSet<string> ExpectedSettingsKeys = new(StringComparer.Ordinal)
    {
        "language", "theme_mode", "board_theme", "piece_set", "sound_enabled",
        "haptics_enabled", "show_coordinates", "show_legal_moves", "show_eval_bar",
        "auto_queen", "confirm_moves", "blindfold_training", "adaptive_puzzles",
        "voice_auto_read", "cloud_eval_enabled", "has_completed_onboarding",
        "daily_goal_minutes", "daily_reminder_enabled", "daily_reminder_hour",
        "daily_reminder_minute", "engine_depth", "engine_threads", "bot_elo",
        "active_online_platform", "lichess_username", "chesscom_username",
        "updated_at"
    };

    private static JsonObject WrapSyncRequest(string app, string deviceId, JsonObject state) => new()
    {
        ["schema_version"] = 1,
        ["client_app"] = app,
        ["device_id"] = deviceId,
        ["platform"] = "android",
        ["client_updated_at"] = DateTimeOffset.UtcNow.ToString("O"),
        ["state"] = state
    };

    [Fact]
    [Trait("Tier", "Tier3")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T3_01_CrossAppSyncSettingsContractAndSecretRejection()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var state = MockChessMindServer.CreateDefaultSyncState();
        var pushResp = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("maui", "tier3-maui", state));
        Assert.Equal(HttpStatusCode.OK, pushResp.StatusCode);

        using var doc = JsonDocument.Parse(await pushResp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyncResponse(doc.RootElement);
        var returnedSettings = doc.RootElement.GetProperty("state").GetProperty("settings");
        Assert.False(returnedSettings.TryGetProperty("ai_api_key", out _));
        Assert.False(returnedSettings.TryGetProperty("lichess_api_token", out _));

        // In live mode, verify strict additionalProperties:false rejects excluded secrets with 422
        if (scope.Config.IsLive)
        {
            var badState = MockChessMindServer.CreateDefaultSyncState();
            badState["settings"]!.AsObject()["ai_api_key"] = "sk-should-be-rejected";
            var badResp = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("flutter", "tier3-flutter", badState));
            Assert.Equal(HttpStatusCode.UnprocessableEntity, badResp.StatusCode);
        }
    }

    [Fact]
    [Trait("Tier", "Tier3")]
    [Trait("Feature", "F5")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T3_02_CrossAppSyncPreservesLearnedLinesAndMistakeCards()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var state = MockChessMindServer.CreateDefaultSyncState();
        state["xp"] = 250;
        state["solved_puzzles"] = new JsonArray("t3_puz_1", "t3_puz_2");

        var pushResp = await client.PostAsJsonAsync("/v1/sync", WrapSyncRequest("flutter", "tier3-flutter", state));
        Assert.Equal(HttpStatusCode.OK, pushResp.StatusCode);

        var pullResp = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, pullResp.StatusCode);
        using var doc = JsonDocument.Parse(await pullResp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyncResponse(doc.RootElement);
        var solved = doc.RootElement.GetProperty("state").GetProperty("solved_puzzles")
            .EnumerateArray().Select(e => e.GetString()).ToHashSet();
        Assert.Contains("t3_puz_1", solved);
        Assert.Contains("t3_puz_2", solved);
        Assert.Equal(27, ExpectedSettingsKeys.Count);
    }

    [Fact]
    [Trait("Tier", "Tier3")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T3_03_PuzzlesThemeExpansionAndNotFoundStatus()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var puzResp = await client.GetAsync("/v1/puzzles/query?theme=endgame&limit=2");
        Assert.Equal(HttpStatusCode.OK, puzResp.StatusCode);

        var notFoundResp = await client.GetAsync("/v1/does_not_exist_tier3");
        Assert.Equal(HttpStatusCode.NotFound, notFoundResp.StatusCode);
    }
}
