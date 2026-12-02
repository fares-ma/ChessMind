using System.Net;
using System.Text;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using Xunit;

namespace ChessMind.Core.Tests;

public class V2CoachAndCoreTests
{
    [Fact]
    public void OpeningBook_Builds_Rich_Legal_Book()
    {
        Assert.True(OpeningBook.PositionCount >= 55, $"Expected >=55 book positions, got {OpeningBook.PositionCount}");

        ChessPosition start = ChessPosition.Initial();
        IReadOnlyList<BookMoveOption> startMoves = OpeningBook.GetBookMoves(start.ToFen());
        Assert.True(startMoves.Count >= 3);

        string? sampled = OpeningBook.Probe(start, new Random(42));
        Assert.NotNull(sampled);
        Assert.True(ChessMove.TryParseUci(sampled!, out ChessMove move) && start.IsLegal(move));
    }

    [Theory]
    [InlineData("https://www.chess.com/member/hikaru", "lichess", "chesscom", "hikaru", true)]
    [InlineData("chess.com/stats/live/rapid/MagnusCarlsen", "chesscom", "chesscom", "MagnusCarlsen", true)]
    [InlineData("https://lichess.org/@/DrNykterstein/all", "chesscom", "lichess", "DrNykterstein", true)]
    [InlineData("lichess:danielnaroditsky", "chesscom", "lichess", "danielnaroditsky", true)]
    [InlineData("@AlirezaFirouzja", "chesscom", "chesscom", "AlirezaFirouzja", false)]
    public void OnlineAccountParser_Resolves_Urls_And_Usernames(
        string raw,
        string fallback,
        string expectedPlatform,
        string expectedUser,
        bool expectedUrlFlag)
    {
        ParsedOnlineAccount? parsed = OnlineAccountParser.Parse(raw, fallback);
        Assert.NotNull(parsed);
        Assert.Equal(expectedPlatform, parsed!.Platform);
        Assert.Equal(expectedUser, parsed.Username);
        Assert.Equal(expectedUrlFlag, parsed.WasUrlOrPrefix);
    }

    [Fact]
    public void ProficiencyTestData_All_Positions_And_Solutions_Are_Valid_And_Legal()
    {
        Assert.Equal(5, ProficiencyTestData.Questions.Count);
        foreach (ProficiencyQuestion q in ProficiencyTestData.Questions)
        {
            ChessPosition pos = ChessPosition.FromFen(q.Fen);
            Assert.NotEmpty(q.AcceptedBestUcis);
            foreach (string uci in q.AcceptedBestUcis)
            {
                Assert.True(ChessMove.TryParseUci(uci, out ChessMove move), $"Bad UCI {uci} in {q.Id}");
                Assert.True(pos.IsLegal(move), $"Illegal UCI {uci} in {q.Id}");
            }
        }
    }

    [Fact]
    public void SkillCalibrator_Identifies_Weakest_Opening_And_Recommended_Bot()
    {
        OnlinePlayerProfile profile = new(
            Platform: "chesscom",
            Username: "fares_test",
            DisplayName: "Fares",
            Title: null,
            CountryCode: "EG",
            RapidRating: 1180,
            BlitzRating: 1090,
            BulletRating: 980,
            BestRating: 1210,
            TotalWins: 22,
            TotalDraws: 3,
            TotalLosses: 17,
            SyncedAtIso: "2026-11-30T00:00:00Z");

        OnlineAnalyticsResult analytics = new(
            OpeningStats:
            [
                new OpeningStatSummary("Italian Game", "C50", Side.White, 10, 7, 1, 2, 75.0, "italian_white"),
                new OpeningStatSummary("Sicilian Defense", "B90", Side.Black, 8, 2, 0, 6, 25.0, "sicilian_black")
            ],
            Highlights: [],
            RecentWins: 9,
            RecentDraws: 2,
            RecentLosses: 7,
            BestWinOpponentElo: 1320,
            BestWinOpponentName: "rival_player");

        CalibratedTrainingPlan plan = SkillCalibrator.BuildPlan(profile, analytics);

        Assert.Equal(1210, plan.EffectiveElo);
        Assert.Equal(ChessSkillTier.Intermediate, plan.Tier);
        Assert.Equal("bot_1100", plan.RecommendedBotId);
        Assert.Equal("opening", plan.FocusDomain);
        Assert.Equal("sicilian_black", plan.WeakestOpeningId);
        Assert.False(string.IsNullOrWhiteSpace(plan.CoachSummaryAr));
        Assert.False(string.IsNullOrWhiteSpace(plan.CoachSummaryEn));
    }

    [Fact]
    public void ChessCoachExplainer_Detects_Hanging_Piece_And_Forks()
    {
        ChessPosition beforeFork = ChessPosition.FromFen("r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1");
        ChessMove nc7 = ChessMove.ParseUci("d5c7");
        ChessPosition afterFork = beforeFork.PlayUnchecked(nc7);

        AnalyzedMove forkAnalyzed = new(
            Ply: 1,
            San: "Nc7+",
            Uci: "d5c7",
            Move: nc7,
            FenBefore: beforeFork.ToFen(),
            FenAfter: afterFork.ToFen(),
            MoverSide: Side.White,
            EvalBefore: new EngineEvaluation(Centipawns: 500, BestMoveUci: "d5c7"),
            EvalAfter: new EngineEvaluation(Centipawns: 520),
            BestMoveUci: "d5c7",
            CentipawnLoss: 0,
            Classification: MoveClassification.Best);

        MoveCoachExplanation forkExplanation = ChessCoachExplainer.ExplainAnalyzedMove(forkAnalyzed);
        Assert.Contains("fork", forkExplanation.ConceptTags);
        Assert.NotEmpty(forkExplanation.Arrows);

        ChessPosition beforeHang = ChessPosition.FromFen("3rk3/8/8/8/8/8/8/4K2Q w - - 0 1");
        ChessMove badMove = ChessMove.ParseUci("h1d5");
        ChessPosition afterHang = beforeHang.PlayUnchecked(badMove);

        AnalyzedMove hangAnalyzed = new(
            Ply: 1,
            San: "Qd5",
            Uci: "h1d5",
            Move: badMove,
            FenBefore: beforeHang.ToFen(),
            FenAfter: afterHang.ToFen(),
            MoverSide: Side.White,
            EvalBefore: new EngineEvaluation(Centipawns: 900, BestMoveUci: "h1h8"),
            EvalAfter: new EngineEvaluation(Centipawns: -400, Pv: ["d8d5"]),
            BestMoveUci: "h1h8",
            CentipawnLoss: 1300,
            Classification: MoveClassification.Blunder);

        MoveCoachExplanation hangExplanation = ChessCoachExplainer.ExplainAnalyzedMove(hangAnalyzed);
        Assert.Contains("hanging_piece", hangExplanation.ConceptTags);
        Assert.Contains(hangExplanation.Highlights, h => h.IsDanger && h.Square.Algebraic == "d5");
    }

    [Fact]
    public async Task LichessCloudService_Parses_CloudEval_And_Explorer_With_Safe_Fallback()
    {
        StubHttpHandler handler = new(url =>
        {
            if (url.Contains("/api/cloud-eval"))
            {
                return """{"fen":"rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1","knodes":10000,"depth":42,"pvs":[{"moves":"e7e5 g1f3 b8c6","cp":-18}]}""";
            }
            if (url.Contains("explorer.lichess.ovh"))
            {
                return """{"white":500,"draws":100,"black":400,"opening":{"name":"King's Pawn Game"},"moves":[{"uci":"e7e5","san":"e5","white":200,"draws":50,"black":180}]}""";
            }
            return null;
        });

        LichessCloudService svc = new(new HttpClient(handler));

        CloudEvalResult? eval = await svc.GetCloudEvalAsync("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1");
        Assert.NotNull(eval);
        Assert.Equal(42, eval!.Depth);
        Assert.Equal(-18, eval.Centipawns);
        Assert.Equal("e7e5", eval.BestMoveUci);

        OpeningExplorerResult? exp = await svc.GetOpeningExplorerAsync("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1", 1250);
        Assert.NotNull(exp);
        Assert.Equal(1000, exp!.TotalGames);
        Assert.Equal("King's Pawn Game", exp.OpeningName);
        Assert.Single(exp.TopMoves);
        Assert.Equal("e7e5", exp.TopMoves[0].Uci);

        LichessCloudService offlineSvc = new(new HttpClient(new StubHttpHandler(_ => null)));
        Assert.Null(await offlineSvc.GetCloudEvalAsync("8/8/8/8/8/8/8/8 w - - 0 1"));
    }

    private sealed class StubHttpHandler(Func<string, string?> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            string? json = responder(request.RequestUri?.ToString() ?? string.Empty);
            if (json is null)
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound));

            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json")
            });
        }
    }
}
