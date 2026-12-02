using System.Net;
using System.Text;
using ChessMind.Core.Services;
using Xunit;

namespace ChessMind.Core.Tests;

public class V4PublicApisTests
{
    [Fact]
    public async Task LichessCloudService_Tablebase_Parses_Endgame_And_Skips_MoreThan_7_Pieces()
    {
        int calls = 0;
        var handler = new StubHandler(url =>
        {
            calls++;
            return """
            {
              "category": "win",
              "dtz": 3,
              "dtm": 21,
              "moves": [
                { "uci": "e6d6", "san": "Kd6", "category": "loss", "dtz": -2, "dtm": -20 },
                { "uci": "e6f6", "san": "Kf6", "category": "loss", "dtz": -2, "dtm": -20 }
              ]
            }
            """;
        });

        var svc = new LichessCloudService(new HttpClient(handler));

        // 3 pieces -> queries tablebase cleanly
        TablebaseResult? tb = await svc.GetTablebaseAsync("4k3/8/4K3/4P3/8/8/8/8 w - - 0 1");
        Assert.NotNull(tb);
        Assert.Equal("win", tb!.Category);
        Assert.Equal(3, tb.Dtz);
        Assert.Equal(21, tb.Dtm);
        Assert.Equal(2, tb.Moves.Count);
        Assert.Equal("e6d6", tb.Moves[0].Uci);
        Assert.Equal("Kd6", tb.Moves[0].San);
        Assert.Equal(1, calls);

        // 32 pieces -> instant client-side skip (no HTTP call!)
        TablebaseResult? full = await svc.GetTablebaseAsync("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1");
        Assert.Null(full);
        Assert.Equal(1, calls);
    }

    [Fact]
    public async Task LichessCloudService_DailyPuzzle_Parses_And_Caches()
    {
        int calls = 0;
        var handler = new StubHandler(_ =>
        {
            calls++;
            return """
            {
              "game": { "id": "fF6RctjO" },
              "puzzle": {
                "id": "qbMtk",
                "rating": 2061,
                "solution": ["e7e8", "g6g5", "f6f7"],
                "themes": ["endgame", "rookEndgame"],
                "fen": "8/4R3/4pPpk/4r2p/3p3P/6K1/6P1/8 w - - 0 1",
                "lastMove": "d5d4"
              }
            }
            """;
        });

        var svc = new LichessCloudService(new HttpClient(handler));
        DailyLichessPuzzle? first = await svc.GetDailyPuzzleAsync();
        DailyLichessPuzzle? second = await svc.GetDailyPuzzleAsync();

        Assert.NotNull(first);
        Assert.Equal("qbMtk", first!.Id);
        Assert.Equal(2061, first.Rating);
        Assert.Equal(3, first.SolutionUcis.Count);
        Assert.Equal("e7e8", first.SolutionUcis[0]);
        Assert.Equal("d5d4", first.LastMoveUci);
        Assert.Same(first, second);
        Assert.Equal(1, calls);
    }

    [Fact]
    public async Task TourneyRadarService_Parses_Tournaments_And_Handles_Offline_Gracefully()
    {
        var okHandler = new StubHandler(_ =>
        """
        {
          "data": [
            {
              "id": "cr_100",
              "name": "Cairo International Rapid Open",
              "city": "Cairo",
              "country": "Egypt",
              "date": "2026-12-15",
              "category": "Rapid",
              "fide_rated": true
            }
          ]
        }
        """);

        var svc = new TourneyRadarService(new HttpClient(okHandler));
        IReadOnlyList<ChessTournamentInfo> list = await svc.GetUpcomingTournamentsAsync();

        Assert.Single(list);
        Assert.Equal("Cairo International Rapid Open", list[0].Name);
        Assert.Equal("Cairo", list[0].City);
        Assert.Equal("Egypt", list[0].Country);
        Assert.True(list[0].FideRated);

        var offline = new TourneyRadarService(new HttpClient(new StubHandler(_ => null)));
        Assert.Empty(await offline.GetUpcomingTournamentsAsync("Egypt"));
    }

    private sealed class StubHandler(Func<string, string?> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            string? json = responder(request.RequestUri?.ToString() ?? string.Empty);
            if (json is null)
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable));

            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json")
            });
        }
    }
}
