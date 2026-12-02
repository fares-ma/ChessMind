using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using Xunit;

namespace ChessMind.Core.Tests;

public sealed class V7LotusParityTests
{
    [Fact]
    public void MaterialBalanceHelper_ComputesCapturesAndAdvantage()
    {
        MaterialSummary init = MaterialBalanceHelper.Compute(ChessPosition.Initial());
        Assert.Equal(39, init.WhiteScore);
        Assert.Equal(39, init.BlackScore);
        Assert.Equal(0, init.DiffForWhite);
        Assert.Empty(init.CapturedByWhite);
        Assert.Empty(init.CapturedByBlack);

        // White up a rook (+5) after capturing black rook on a8
        ChessPosition upRook = ChessPosition.FromFen("1nbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQk - 0 1");
        MaterialSummary sum = MaterialBalanceHelper.Compute(upRook);
        Assert.Equal(39, sum.WhiteScore);
        Assert.Equal(34, sum.BlackScore);
        Assert.Equal(5, sum.DiffForWhite);
        Assert.Single(sum.CapturedByWhite, PieceRole.Rook);
        Assert.False(string.IsNullOrEmpty(sum.WhiteCapturedGlyphs));
    }

    [Fact]
    public async Task GameReviewService_ComputeSideStats_MatchesReportCounts()
    {
        const string samplePgn = """
        [Event "Test"]
        [White "Alice"]
        [Black "Bob"]
        [Result "1-0"]

        1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. O-O 1-0
        """;

        var engine = new ChessAiEngine();
        GameReviewReport? report = await GameReviewService.AnalyzePgnAsync(samplePgn, engine, depth: 2);
        Assert.NotNull(report);

        SideMoveStats wStats = GameReviewService.ComputeSideStats(report!, Side.White);
        int sumWhite = wStats.Brilliant + wStats.Best + wStats.Book + wStats.Good + wStats.Inaccuracy + wStats.Mistake + wStats.Blunder;
        Assert.Equal(4, sumWhite);
        Assert.InRange(wStats.EstimatedPerformanceElo, 400, 2650);
    }

    [Fact]
    public void OnlineAnalyticsService_LookbackFilterAndBestWinsWorkCleanly()
    {
        string recentDate = DateOnly.FromDateTime(DateTime.UtcNow).AddDays(-5).ToString("yyyy-MM-dd");
        string oldDate = DateOnly.FromDateTime(DateTime.UtcNow).AddDays(-60).ToString("yyyy-MM-dd");

        List<ImportedOnlineGame> games =
        [
            new("Chess.com", "Fares", "RivalA", "1-0", "rapid", recentDate, "1. e4 e5 1-0", 1450, 1520, "C50", "Italian Game", 20),
            new("Chess.com", "Fares", "RivalB", "1-0", "blitz", oldDate, "1. d4 d5 1-0", 1460, 1680, "D00", "Queen's Pawn Game", 25),
        ];

        OnlineAnalyticsResult allTime = OnlineAnalyticsService.AnalyzeGames("Fares", games, lookbackDays: null);
        Assert.Equal(2, allTime.RecentWins);
        Assert.NotNull(allTime.BestWins);
        Assert.Equal(2, allTime.BestWins!.Count);
        Assert.Equal("RivalB", allTime.BestWins[0].OpponentName);
        Assert.Equal(1680, allTime.BestWins[0].OpponentRating);

        OnlineAnalyticsResult last30 = OnlineAnalyticsService.AnalyzeGames("Fares", games, lookbackDays: 30);
        Assert.Equal(1, last30.RecentWins);
        Assert.Single(last30.BestWins!);
        Assert.Equal("RivalA", last30.BestWins![0].OpponentName);
    }

    [Fact]
    public void FlashPositionsDeckBuilder_BuildsLegalDeckPrioritizingLearnedAndCustomLines()
    {
        var custom = new EcoOpeningLine(
            "my_italian",
            "CUST",
            "إيطالي مخصص",
            "My Italian",
            Side.White,
            "custom",
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4"],
            ["e4", "e5", "Nf3", "Nc6", "Bc4"],
            "فكرة مخصصة",
            "Custom idea",
            string.Empty,
            string.Empty,
            2,
            IsCustom: true);

        IReadOnlyList<FlashPositionCard> deck = FlashPositionsDeckBuilder.BuildDeck(
            new HashSet<string>(["it_main"]),
            [custom],
            maxCards: 12);

        Assert.Equal(12, deck.Count);
        Assert.Equal($"flash_eco_{custom.Id}", deck[0].Id);

        foreach (FlashPositionCard card in deck)
        {
            ChessPosition pos = ChessPosition.FromFen(card.Fen);
            ChessMove move = ChessMove.ParseUci(card.ExpectedUci);
            Assert.True(pos.IsLegal(move), $"Flash card {card.Id} has illegal move {card.ExpectedUci} for FEN {card.Fen}");
            Assert.False(string.IsNullOrWhiteSpace(card.ExpectedSan));
        }
    }
}
