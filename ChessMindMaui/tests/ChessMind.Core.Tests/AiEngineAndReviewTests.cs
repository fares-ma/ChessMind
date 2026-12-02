using System.Net;
using System.Text;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;

namespace ChessMind.Core.Tests;

public sealed class AiEngineAndReviewTests
{
    [Fact]
    public async Task Engine_FindsMateIn1()
    {
        const string fen = "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4";
        var engine = new ChessAiEngine();

        var eval = await engine.EvaluateAsync(fen, maxDepth: 3, timeBudgetMs: 1000);

        Assert.Equal("f3f7", eval.BestMoveUci);
        Assert.NotNull(eval.MateIn);
        Assert.True(eval.MateIn > 0);
    }

    [Fact]
    public async Task Engine_FindsMateIn2()
    {
        const string fen = "2r3k1/5ppp/p7/8/8/8/4RPPP/4R1K1 w - - 0 1";
        var engine = new ChessAiEngine();

        var eval = await engine.EvaluateAsync(fen, maxDepth: 4, timeBudgetMs: 1500);

        Assert.Equal("e2e8", eval.BestMoveUci);
        Assert.NotNull(eval.MateIn);
        Assert.True(eval.MateIn > 0);
    }

    [Fact]
    public async Task Engine_EvaluatesQueenUpAbovePlus500Cp()
    {
        const string fen = "4k3/8/8/8/8/8/3Q4/4K3 w - - 0 1";
        var engine = new ChessAiEngine();

        var eval = await engine.EvaluateAsync(fen, maxDepth: 3, timeBudgetMs: 800);

        Assert.True(eval.EffectiveCentipawns() > 500, $"Expected > 500 cp, got {eval.EffectiveCentipawns()}");
    }

    [Fact]
    public async Task GameReviewService_AnalyzesOperaGame_WithExpectedMetadataAndAccuracies()
    {
        var opera = SampleGamesData.All[0];
        var engine = new ChessAiEngine();
        var progressUpdates = new List<(int Done, int Total)>();
        var progress = new Progress<(int Done, int Total)>(p => progressUpdates.Add(p));

        var report = await GameReviewService.AnalyzePgnAsync(
            opera.Pgn,
            engine,
            depth: 2,
            timePerMoveMs: 120,
            progress: progress);

        Assert.Equal("Paul Morphy", report.WhiteName);
        Assert.Equal(33, report.Moves.Count);
        Assert.Equal("Rd8#", report.Moves[^1].San);
        Assert.InRange(report.WhiteAccuracy, 0.0, 100.0);
        Assert.InRange(report.BlackAccuracy, 0.0, 100.0);
        Assert.Equal(17, report.Moves.Count(m => m.MoverSide == Chess.Side.White));
        Assert.Equal(16, report.Moves.Count(m => m.MoverSide == Chess.Side.Black));
    }

    [Fact]
    public async Task GameReviewService_ThrowsFormatException_OnInvalidPgn()
    {
        var engine = new ChessAiEngine();
        var ex = await Assert.ThrowsAsync<FormatException>(
            () => GameReviewService.AnalyzePgnAsync("not a valid pgn", engine));
        Assert.Equal("invalid_pgn", ex.Message);
    }

    [Fact]
    public void MoveClassificationExtensions_ReturnsExpectedMetadata()
    {
        Assert.Equal("brilliant", MoveClassification.Brilliant.Key());
        Assert.Equal("!!", MoveClassification.Brilliant.Symbol());
        Assert.Equal("#40A9FF", MoveClassification.Brilliant.HexColor());

        Assert.Equal("best", MoveClassification.Best.Key());
        Assert.Equal("★", MoveClassification.Best.Symbol());
        Assert.Equal("#52C41A", MoveClassification.Best.HexColor());

        Assert.Equal("book", MoveClassification.Book.Key());
        Assert.Equal("B", MoveClassification.Book.Symbol());
        Assert.Equal("#9254DE", MoveClassification.Book.HexColor());

        Assert.Equal("good", MoveClassification.Good.Key());
        Assert.Equal("✓", MoveClassification.Good.Symbol());
        Assert.Equal("#73D13D", MoveClassification.Good.HexColor());

        Assert.Equal("inaccuracy", MoveClassification.Inaccuracy.Key());
        Assert.Equal("?!", MoveClassification.Inaccuracy.Symbol());
        Assert.Equal("#FFA940", MoveClassification.Inaccuracy.HexColor());

        Assert.Equal("mistake", MoveClassification.Mistake.Key());
        Assert.Equal("?", MoveClassification.Mistake.Symbol());
        Assert.Equal("#FF7A45", MoveClassification.Mistake.HexColor());

        Assert.Equal("blunder", MoveClassification.Blunder.Key());
        Assert.Equal("??", MoveClassification.Blunder.Symbol());
        Assert.Equal("#FF3546", MoveClassification.Blunder.HexColor());
    }

    [Fact]
    public async Task OnlineGameImporter_ParsesChessComAndLichessResponses()
    {
        var handler = new StubHttpMessageHandler(req =>
        {
            string url = req.RequestUri!.ToString();
            if (url == "https://api.chess.com/pub/player/hikaru/games/archives")
            {
                return JsonResponse("""{"archives":["https://api.chess.com/pub/player/hikaru/games/2026/10","https://api.chess.com/pub/player/hikaru/games/2026/11"]}""");
            }
            if (url == "https://api.chess.com/pub/player/hikaru/games/2026/11")
            {
                return JsonResponse("""
                {
                  "games": [
                    { "pgn": "", "white": { "username": "Hikaru", "result": "win" }, "black": { "username": "Opp1", "result": "resigned" }, "time_class": "blitz", "end_time": 1700000000 },
                    { "pgn": "[Result \"1-0\"]\n\n1. e4 e5 1-0", "white": { "username": "Hikaru", "result": "win" }, "black": { "username": "Opp2", "result": "checkmated" }, "time_class": "blitz", "end_time": 1700000100 },
                    { "pgn": "[Result \"0-1\"]\n\n1. d4 d5 0-1", "white": { "username": "Opp3", "result": "resigned" }, "black": { "username": "Hikaru", "result": "win" }, "time_class": "rapid", "end_time": 1700000200 }
                  ]
                }
                """);
            }
            if (url.StartsWith("https://lichess.org/api/games/user/DrNykterstein", StringComparison.Ordinal))
            {
                string ndjson =
                    """{"id":"g1","speed":"bullet","createdAt":1700000000000,"status":"mate","winner":"white","players":{"white":{"user":{"name":"DrNykterstein"}},"black":{"user":{"name":"Foe1"}}},"pgn":"1. e4 e5 1-0"}""" + "\n" +
                    """{"id":"g2","speed":"blitz","createdAt":1700000500000,"status":"draw","players":{"white":{"user":{"name":"Foe2"}},"black":{"user":{"name":"DrNykterstein"}}},"pgn":"1. d4 d5 1/2-1/2"}""" + "\n";
                return new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent(ndjson, Encoding.UTF8, "application/x-ndjson"),
                };
            }
            return new HttpResponseMessage(HttpStatusCode.NotFound);
        });

        using var http = new HttpClient(handler);
        var importer = new OnlineGameImporter(http);

        var chessCom = await importer.FetchChessComGamesAsync("Hikaru", max: 2);
        Assert.Equal(2, chessCom.Count);
        Assert.Equal("Chess.com", chessCom[0].Source);
        Assert.Equal("Opp3", chessCom[0].White);
        Assert.Equal("Hikaru", chessCom[0].Black);
        Assert.Equal("0-1", chessCom[0].Result);
        Assert.Equal("rapid", chessCom[0].TimeClass);
        Assert.Equal("Hikaru", chessCom[1].White);
        Assert.Equal("1-0", chessCom[1].Result);

        var lichess = await importer.FetchLichessGamesAsync("DrNykterstein", max: 5);
        Assert.Equal(2, lichess.Count);
        Assert.Equal("Lichess", lichess[0].Source);
        Assert.Equal("DrNykterstein", lichess[0].White);
        Assert.Equal("1-0", lichess[0].Result);
        Assert.Equal("bullet", lichess[0].TimeClass);
        Assert.Equal("1/2-1/2", lichess[1].Result);
        Assert.Equal("blitz", lichess[1].TimeClass);

        // Online profile + analytics verification
        var analytics = OnlineAnalyticsService.AnalyzeGames("Hikaru", chessCom);
        Assert.Equal(2, analytics.RecentWins);
        Assert.Equal(0, analytics.RecentLosses);
        Assert.NotEmpty(analytics.OpeningStats);
    }

    private static HttpResponseMessage JsonResponse(string json) => new(HttpStatusCode.OK)
    {
        Content = new StringContent(json, Encoding.UTF8, "application/json"),
    };

    private sealed class StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(responder(request));
    }
}
