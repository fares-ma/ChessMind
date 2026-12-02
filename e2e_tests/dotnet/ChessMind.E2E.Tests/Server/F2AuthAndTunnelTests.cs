using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class F2AuthAndTunnelTests
{
    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "Live")]
    public async Task T1_F2_01_PublicHttpsHealthSucceedsWithoutApiKey()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var anonClient = scope.CreateClient(userOrKey: null);

        var resp = await anonClient.GetAsync("/v1/health");
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertHealthPayload(doc.RootElement, scope.Config.Thresholds.MinPuzzlesCount, scope.Config.Thresholds.MinOpeningsCount);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F2_02_SyncGetWithValidKeyReturnsUserScopedState()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var resp = await client.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        ContractValidator.AssertSyncResponse(doc.RootElement);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F2_03_ThreeKeysMaintainStrictUserPartitionIsolation()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var c1 = scope.CreateClient("u1");
        using var c2 = scope.CreateClient("u2");
        using var c3 = scope.CreateClient("u3");

        string uniqueMarker = $"e2e-iso-{Guid.NewGuid():N}";
        var stateU1 = MockChessMindServer.CreateDefaultSyncState();
        stateU1["xp"] = 420;
        stateU1["solved_puzzles"] = new JsonArray(uniqueMarker);

        var pushPayload = new JsonObject
        {
            ["schema_version"] = 1,
            ["client_app"] = "maui",
            ["device_id"] = "e2e-u1-device",
            ["platform"] = "android",
            ["client_updated_at"] = DateTimeOffset.UtcNow.ToString("O"),
            ["state"] = stateU1
        };

        var pushResp = await c1.PostAsJsonAsync("/v1/sync", pushPayload);
        Assert.Equal(HttpStatusCode.OK, pushResp.StatusCode);

        var r1 = await c1.GetAsync("/v1/sync");
        var r2 = await c2.GetAsync("/v1/sync");
        var r3 = await c3.GetAsync("/v1/sync");
        Assert.Equal(HttpStatusCode.OK, r1.StatusCode);
        Assert.Equal(HttpStatusCode.OK, r2.StatusCode);
        Assert.Equal(HttpStatusCode.OK, r3.StatusCode);

        string s1 = await r1.Content.ReadAsStringAsync();
        string s2 = await r2.Content.ReadAsStringAsync();
        string s3 = await r3.Content.ReadAsStringAsync();

        Assert.Contains(uniqueMarker, s1);
        Assert.DoesNotContain(uniqueMarker, s2);
        Assert.DoesNotContain(uniqueMarker, s3);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "Live")]
    public async Task T1_F2_04_CloudflaredTunnelActiveAndRoutesDomain()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"systemctl is-active cloudflared && grep -E '{cfg.TunnelDomain}|127\\.0\\.0\\.1:{cfg.RemoteContainerPort}' /etc/cloudflared/config.yml");

        Assert.True(exit == 0, $"SSH cloudflared check failed: {stderr}");
        Assert.Contains("active", stdout);
        Assert.Contains(cfg.TunnelDomain, stdout);
        Assert.Contains($"127.0.0.1:{cfg.RemoteContainerPort}", stdout);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F2_05_AllThreeProvisionedKeysAccessProtectedEndpoints()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        foreach (string user in new[] { "u1", "u2", "u3" })
        {
            using var client = scope.CreateClient(user);
            var resp = await client.GetAsync("/v1/puzzles/daily");
            Assert.Equal(HttpStatusCode.OK, resp.StatusCode);

            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
            var root = doc.RootElement;
            Assert.True(root.TryGetProperty("puzzle", out var puzzle));
            ContractValidator.AssertPuzzleItem(puzzle);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F2_01_MissingApiKeyRejectedWith401Or403OnAllProtectedRoutes()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var anonClient = scope.CreateClient(userOrKey: null);

        var responses = new List<HttpResponseMessage>
        {
            await anonClient.GetAsync("/v1/sync"),
            await anonClient.PostAsJsonAsync("/v1/engine/analyze", new { fen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1" }),
            await anonClient.GetAsync("/v1/puzzles/query?limit=1"),
            await anonClient.GetAsync("/v1/openings/search?q=Sicilian"),
            await anonClient.GetAsync("/v1/syzygy/probe?fen=8/8/8/8/8/4k3/4P3/4K3%20w%20-%20-%200%201")
        };

        foreach (var resp in responses)
        {
            Assert.True(resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden,
                $"Expected 401/403 on missing key, got {(int)resp.StatusCode} ({resp.RequestMessage?.RequestUri}).");
            string body = await resp.Content.ReadAsStringAsync();
            Assert.DoesNotContain("solved_puzzles", body);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F2_02_InvalidAndInjectionApiKeysRejectedWithout500()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        string[] badKeys =
        [
            "",
            "   ",
            "invalid-key",
            "'; DROP TABLE users;--",
            "../etc/passwd",
            new string('A', 2048)
        ];

        foreach (string badKey in badKeys)
        {
            using var client = scope.CreateClient(userOrKey: null);
            client.DefaultRequestHeaders.TryAddWithoutValidation(scope.Config.AuthHeaderName, badKey);
            var resp = await client.GetAsync("/v1/sync");
            Assert.True(resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden,
                $"Bad key '{badKey[..Math.Min(badKey.Length, 20)]}' returned {(int)resp.StatusCode}.");
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F2_03_HeaderNameCaseInsensitiveButKeyValueCaseSensitive()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        string validKey = scope.Config.KeyU1;

        using (var lowerHeaderClient = scope.CreateClient(userOrKey: null))
        {
            lowerHeaderClient.DefaultRequestHeaders.TryAddWithoutValidation("x-chessmind-key", validKey);
            var okResp = await lowerHeaderClient.GetAsync("/v1/sync");
            Assert.Equal(HttpStatusCode.OK, okResp.StatusCode);
        }

        string alteredCaseKey = new string(validKey.Select(c =>
            char.IsLetter(c) ? (char.IsUpper(c) ? char.ToLowerInvariant(c) : char.ToUpperInvariant(c)) : c).ToArray());

        if (!string.Equals(alteredCaseKey, validKey, StringComparison.Ordinal))
        {
            using var wrongCaseClient = scope.CreateClient(userOrKey: null);
            wrongCaseClient.DefaultRequestHeaders.TryAddWithoutValidation("X-ChessMind-Key", alteredCaseKey);
            var rejectResp = await wrongCaseClient.GetAsync("/v1/sync");
            Assert.True(rejectResp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden,
                $"Altered-case key value must be rejected, got {(int)rejectResp.StatusCode}.");
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "Live")]
    public async Task T2_F2_04_OversizedRequestBodyRejectedGracefully()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        string hugePgn = string.Join(" ", Enumerable.Repeat("1. e4 e5 2. Nf3 Nc6", 120000));
        var resp = await client.PostAsJsonAsync("/v1/engine/game", new { pgn = hugePgn });
        Assert.True((int)resp.StatusCode is 413 or 422 or 400, $"Expected 413/422/400 on >2MB payload, got {(int)resp.StatusCode}.");

        var healthResp = await client.GetAsync("/v1/health");
        Assert.Equal(HttpStatusCode.OK, healthResp.StatusCode);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F2")]
    [Trait("Mode", "Live")]
    public async Task T2_F2_05_PlainHttpAndUnknownSubdomainHandledCleanlyByEdge()
    {
        var cfg = E2EConfig.Load();
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(15) };

        var plainResp = await http.GetAsync($"http://{cfg.TunnelDomain}/v1/health");
        Assert.Equal(HttpStatusCode.OK, plainResp.StatusCode);

        try
        {
            var unknownResp = await http.GetAsync("https://nonexistent-e2e-check.digitbox.tech/v1/health");
            string body = await unknownResp.Content.ReadAsStringAsync();
            Assert.DoesNotContain(":8090", body);
        }
        catch (HttpRequestException)
        {
            // DNS NXDOMAIN / TLS refusal for nonexistent subdomain is also clean edge behavior
        }
    }
}
