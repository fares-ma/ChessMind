using System.Net;
using System.Text;
using ChessMind.Core.Chess;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using Xunit;

namespace ChessMind.Core.Tests;

public sealed class V5ProPlusTests
{
    [Fact]
    public async Task GetTopMovesAsync_StartPosition_ReturnsThreeDistinctCandidates()
    {
        var engine = new ChessAiEngine();
        IReadOnlyList<CandidateMoveLine> lines = await engine.GetTopMovesAsync(
            ChessPosition.InitialFen,
            maxLines: 3,
            maxDepth: 3,
            timeBudgetMs: 900);

        Assert.Equal(3, lines.Count);
        Assert.Equal(3, lines.Select(l => l.Uci).Distinct(StringComparer.Ordinal).Count());

        foreach (CandidateMoveLine line in lines)
        {
            Assert.False(string.IsNullOrWhiteSpace(line.Uci));
            Assert.False(string.IsNullOrWhiteSpace(line.San));
            Assert.NotEmpty(line.Pv);
            Assert.True(line.Centipawns.HasValue || line.MateIn.HasValue);
        }
    }

    [Fact]
    public async Task GetTopMovesAsync_MateInOnePosition_RanksMateFirst()
    {
        // Back-rank mate in 1: Re8#
        const string mateInOneFen = "6k1/5ppp/8/8/8/8/5PPP/4R1K1 w - - 0 1";
        var engine = new ChessAiEngine();

        IReadOnlyList<CandidateMoveLine> lines = await engine.GetTopMovesAsync(
            mateInOneFen,
            maxLines: 3,
            maxDepth: 3,
            timeBudgetMs: 800);

        Assert.Equal(3, lines.Count);
        Assert.Equal("e1e8", lines[0].Uci);
        Assert.Equal(1, lines[0].MateIn);
        Assert.DoesNotContain(lines.Skip(1), l => l.MateIn == 1);
    }

    [Fact]
    public async Task GetTopMovesAsync_SingleLegalMove_CapsResultsGracefully()
    {
        // Black king on h8 has only h8g8 legal (Ra7 covers 7th rank).
        const string singleMoveFen = "7k/R7/6K1/8/8/8/8/8 b - - 0 1";
        var engine = new ChessAiEngine();

        IReadOnlyList<CandidateMoveLine> lines = await engine.GetTopMovesAsync(
            singleMoveFen,
            maxLines: 3,
            maxDepth: 3,
            timeBudgetMs: 600);

        Assert.Single(lines);
        Assert.Equal("h8g8", lines[0].Uci);
        Assert.Equal("Kg8", lines[0].San);
    }

    [Fact]
    public async Task GetMastersExplorerAsync_ParsesMastersResponseAndCaches()
    {
        const string sampleJson = """
        {
          "white": 120,
          "draws": 200,
          "black": 80,
          "opening": { "eco": "C65", "name": "Ruy Lopez: Berlin Defense" },
          "moves": [
            { "uci": "g1f3", "san": "Nf3", "white": 70, "draws": 110, "black": 40 },
            { "uci": "f1c4", "san": "Bc4", "white": 30, "draws": 50, "black": 20 }
          ]
        }
        """;

        int requestCount = 0;
        Uri? lastUri = null;
        using var handler = new StubHttpHandler(req =>
        {
            requestCount++;
            lastUri = req.RequestUri;
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(sampleJson, Encoding.UTF8, "application/json")
            };
        });

        using var http = new HttpClient(handler);
        var service = new LichessCloudService(http);

        OpeningExplorerResult? first = await service.GetMastersExplorerAsync(ChessPosition.InitialFen);
        OpeningExplorerResult? second = await service.GetMastersExplorerAsync(ChessPosition.InitialFen);

        Assert.NotNull(first);
        Assert.NotNull(second);
        Assert.Equal(1, requestCount);
        Assert.NotNull(lastUri);
        Assert.Contains("/masters", lastUri!.AbsolutePath, StringComparison.Ordinal);
        Assert.Equal("Ruy Lopez: Berlin Defense", first!.OpeningName);
        Assert.Equal(400, first.TotalGames);
        Assert.Equal(2, first.TopMoves.Count);
        Assert.Equal("Nf3", first.TopMoves[0].San);
        Assert.Equal("g1f3", first.TopMoves[0].Uci);
    }

    private sealed class StubHttpHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(responder(request));
    }
}
