using System.Diagnostics;
using ChessMind.Core.Chess;
using ChessMind.Core.Engine;
using Xunit;

namespace ChessMind.Core.Tests;

public class BitboardEngineTests
{
    [Theory]
    [InlineData(ChessPosition.InitialFen, 1, 20UL)]
    [InlineData(ChessPosition.InitialFen, 2, 400UL)]
    [InlineData(ChessPosition.InitialFen, 3, 8902UL)]
    [InlineData(ChessPosition.InitialFen, 4, 197281UL)]
    [InlineData("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 1, 48UL)]
    [InlineData("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 2, 2039UL)]
    [InlineData("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97862UL)]
    public void BitboardBoard_Perft_Matches_Exact_Counts(string fen, int depth, ulong expectedNodes)
    {
        var board = BitboardBoard.FromFen(fen);
        ulong actual = board.Perft(depth);
        Assert.Equal(expectedNodes, actual);
    }

    [Fact]
    public void BitboardBoard_Perft_Endgame_EnPassant_And_Promotion_Positions()
    {
        // Position 3 from Chess Programming Wiki (heavy en-passant & pins)
        var pos3 = BitboardBoard.FromFen("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1");
        Assert.Equal(14UL, pos3.Perft(1));
        Assert.Equal(191UL, pos3.Perft(2));
        Assert.Equal(2812UL, pos3.Perft(3));

        // Promotion + castling mirror position (Position 4)
        var pos4 = BitboardBoard.FromFen("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1");
        Assert.Equal(6UL, pos4.Perft(1));
        Assert.Equal(264UL, pos4.Perft(2));
        Assert.Equal(9467UL, pos4.Perft(3));
    }

    [Fact]
    public async Task BitboardEngine_Achieves_High_Nps_And_Fast_Depth5_Search()
    {
        var engine = new ChessAiEngine();
        var sw = Stopwatch.StartNew();
        EngineEvaluation eval = await engine.EvaluateAsync("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3", maxDepth: 5, timeBudgetMs: 1200);
        sw.Stop();

        Assert.NotNull(eval.BestMoveUci);
        Assert.True(eval.Depth >= 5, $"Expected >=5 depth, got {eval.Depth}");
        Assert.True(engine.LastSearchNodes > 100);
        Assert.True(sw.ElapsedMilliseconds < 1200, $"Expected fast search, took {sw.ElapsedMilliseconds}ms");
    }
}
