using System.Net;
using System.Text.Json;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class F4MegaDbAndSyzygyTests
{
    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F4_01_HealthAndPuzzlesReportMegaDbThresholds()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var healthResp = await client.GetAsync("/v1/health");
        Assert.Equal(HttpStatusCode.OK, healthResp.StatusCode);
        using var hDoc = JsonDocument.Parse(await healthResp.Content.ReadAsStringAsync());
        ContractValidator.AssertHealthPayload(hDoc.RootElement, scope.Config.Thresholds.MinPuzzlesCount, scope.Config.Thresholds.MinOpeningsCount);

        var puzResp = await client.GetAsync("/v1/puzzles/query?limit=1");
        Assert.Equal(HttpStatusCode.OK, puzResp.StatusCode);
        using var pDoc = JsonDocument.Parse(await puzResp.Content.ReadAsStringAsync());
        Assert.True(pDoc.RootElement.GetProperty("total").GetInt32() >= scope.Config.Thresholds.MinPuzzlesCount);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F4_02_PuzzleQueryFiltersByThemeAndEloRange()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var resp = await client.GetAsync("/v1/puzzles/query?theme=fork&min_elo=1000&max_elo=1400&limit=20&offset=0");
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        var items = doc.RootElement.GetProperty("items");
        Assert.InRange(items.GetArrayLength(), 1, 20);

        foreach (var item in items.EnumerateArray())
        {
            ContractValidator.AssertPuzzleItem(item);
            int rating = item.GetProperty("rating").GetInt32();
            Assert.InRange(rating, 1000, 1400);
            var themes = item.GetProperty("themes").EnumerateArray().Select(t => t.GetString() ?? "").ToArray();
            Assert.Contains(themes, t => string.Equals(t, "fork", StringComparison.OrdinalIgnoreCase));
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F4_03_DailyPuzzleReturnsDeterministicValidPuzzle()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var r1 = await client.GetAsync("/v1/puzzles/daily");
        var r2 = await client.GetAsync("/v1/puzzles/daily");
        Assert.Equal(HttpStatusCode.OK, r1.StatusCode);
        Assert.Equal(HttpStatusCode.OK, r2.StatusCode);

        using var d1 = JsonDocument.Parse(await r1.Content.ReadAsStringAsync());
        using var d2 = JsonDocument.Parse(await r2.Content.ReadAsStringAsync());
        var p1 = d1.RootElement.GetProperty("puzzle");
        var p2 = d2.RootElement.GetProperty("puzzle");
        ContractValidator.AssertPuzzleItem(p1);
        Assert.Equal(p1.GetProperty("id").GetString(), p2.GetProperty("id").GetString());
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F4_04_OpeningSearchReturnsEloBandedEnglishAndArabicResults()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var resp = await client.GetAsync("/v1/openings/search?q=Sicilian&elo_band=1400_1900&limit=10");
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        var items = doc.RootElement.GetProperty("items");
        Assert.True(items.GetArrayLength() >= 1);

        foreach (var item in items.EnumerateArray())
        {
            ContractValidator.AssertOpeningItem(item);
            Assert.Equal("1400_1900", item.GetProperty("elo_band").GetString());
            Assert.Contains("Sicilian", item.GetProperty("name_en").GetString() ?? "", StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T1_F4_05_SyzygyProbeCachesResultOnSecondCall()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        string url = "/v1/syzygy/probe?fen=" + Uri.EscapeDataString("8/8/8/8/8/4k3/4P3/4K3 w - - 0 1");
        var r1 = await client.GetAsync(url);
        var r2 = await client.GetAsync(url);
        Assert.Equal(HttpStatusCode.OK, r1.StatusCode);
        Assert.Equal(HttpStatusCode.OK, r2.StatusCode);

        using var d1 = JsonDocument.Parse(await r1.Content.ReadAsStringAsync());
        using var d2 = JsonDocument.Parse(await r2.Content.ReadAsStringAsync());
        ContractValidator.AssertSyzygyResponse(d1.RootElement, expectCached: scope.MockServer is not null ? false : null);
        ContractValidator.AssertSyzygyResponse(d2.RootElement, expectCached: true);
        Assert.Equal(d1.RootElement.GetProperty("category").GetString(), d2.RootElement.GetProperty("category").GetString());
        Assert.Equal(d1.RootElement.GetProperty("best_move_uci").GetString(), d2.RootElement.GetProperty("best_move_uci").GetString());
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F4_01_PuzzleQueryInvertedAndOutOfRangeEloHandledCleanly()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var inverted = await client.GetAsync("/v1/puzzles/query?min_elo=2000&max_elo=1000");
        Assert.True(inverted.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity or HttpStatusCode.OK);
        if (inverted.StatusCode == HttpStatusCode.OK)
        {
            using var doc = JsonDocument.Parse(await inverted.Content.ReadAsStringAsync());
            Assert.Equal(0, doc.RootElement.GetProperty("items").GetArrayLength());
        }

        var belowFloor = await client.GetAsync("/v1/puzzles/query?min_elo=0&max_elo=200");
        Assert.True(belowFloor.StatusCode is HttpStatusCode.OK or HttpStatusCode.UnprocessableEntity);
        if (belowFloor.StatusCode == HttpStatusCode.OK)
        {
            using var doc2 = JsonDocument.Parse(await belowFloor.Content.ReadAsStringAsync());
            Assert.Equal(0, doc2.RootElement.GetProperty("items").GetArrayLength());
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F4_02_PuzzleQueryClampsHugeLimitAndHandlesHugeOffset()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var resp = await client.GetAsync("/v1/puzzles/query?min_elo=2800&max_elo=3000&limit=5000&offset=9999999");
        Assert.True(resp.StatusCode is HttpStatusCode.OK or HttpStatusCode.UnprocessableEntity,
            $"Unexpected status {(int)resp.StatusCode} on huge limit/offset.");
        if (resp.StatusCode == HttpStatusCode.OK)
        {
            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
            Assert.True(doc.RootElement.GetProperty("items").GetArrayLength() <= 200);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F4_03_Fts5SpecialCharactersSanitizedAndArabicQueryWorks()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var ftsResp = await client.GetAsync("/v1/puzzles/query?q=" + Uri.EscapeDataString("\"***\"'--;OR 1=1"));
        Assert.NotEqual(HttpStatusCode.InternalServerError, ftsResp.StatusCode);

        var arResp = await client.GetAsync("/v1/openings/search?q=" + Uri.EscapeDataString("صقلية"));
        Assert.Equal(HttpStatusCode.OK, arResp.StatusCode);
        using var doc = JsonDocument.Parse(await arResp.Content.ReadAsStringAsync());
        Assert.True(doc.RootElement.GetProperty("items").GetArrayLength() >= 1);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F4_04_OpeningSearchRejectsInvalidBandAndMalformedFen()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var badBand = await client.GetAsync("/v1/openings/search?elo_band=invalid_band");
        Assert.True(badBand.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var badFen = await client.GetAsync("/v1/openings/search?fen=not_a_fen");
        Assert.True(badFen.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var topBand = await client.GetAsync("/v1/openings/search?q=Sicilian&elo_band=1900_plus&limit=5");
        Assert.Equal(HttpStatusCode.OK, topBand.StatusCode);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F4")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F4_05_SyzygyProbeRejectsOver7PiecesAndMalformedFen()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var startResp = await client.GetAsync("/v1/syzygy/probe?fen=" + Uri.EscapeDataString("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"));
        Assert.True(startResp.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var badFenResp = await client.GetAsync("/v1/syzygy/probe?fen=" + Uri.EscapeDataString("bad-fen"));
        Assert.True(badFenResp.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);

        var sevenPieceResp = await client.GetAsync("/v1/syzygy/probe?fen=" + Uri.EscapeDataString("4k3/8/8/4P3/4K3/2R2B2/6r1/8 w - - 0 1"));
        Assert.Equal(HttpStatusCode.OK, sevenPieceResp.StatusCode);
    }
}
