using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class Tier4ResilienceAndStressTests
{
    private static readonly string[] BurstFens =
    [
        "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
        "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2",
        "rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2",
        "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3",
        "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
        "r1bqkbnr/1ppp1ppp/p1n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 0 4"
    ];

    [Fact]
    [Trait("Tier", "Tier4")]
    [Trait("Feature", "F3")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T4_01_BurstConcurrentEngineAnalyzeRequestsRemainStable()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var tasks = BurstFens.Select(async fen =>
        {
            var resp = await client.PostAsJsonAsync("/v1/engine/analyze", new
            {
                fen,
                depth = 8,
                multipv = 1
            });
            Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
            ContractValidator.AssertAnalyzeResponse(doc.RootElement, fen);
        });

        await Task.WhenAll(tasks);
    }

    [Fact]
    [Trait("Tier", "Tier4")]
    [Trait("Feature", "F7")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T4_02_OfflineFirstFallbackWhenBackendIsUnreachable()
    {
        var unreachableClient = new ChessMindApiClient();
        unreachableClient.Configure("http://127.0.0.1:1", "invalid-key");
        var localEngine = new ChessAiEngine();
        var (moveUci, _, _) = await unreachableClient.GetPlayoutMoveWithFallbackAsync(
            "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
            BotCatalog.All[0],
            localEngine);

        Assert.False(string.IsNullOrWhiteSpace(moveUci));
    }
}
