using ChessMind.Core.Chess;

namespace ChessMind.Core.Tests;

public sealed class ChessRulesPerftTests
{
    private static long Perft(ChessPosition pos, int depth)
    {
        if (depth == 0) return 1;
        var moves = pos.GetLegalMoves();
        if (depth == 1) return moves.Count;

        long nodes = 0;
        for (int i = 0; i < moves.Count; i++)
        {
            nodes += Perft(pos.PlayUnchecked(moves[i]), depth - 1);
        }
        return nodes;
    }

    [Theory]
    [InlineData(1, 20)]
    [InlineData(2, 400)]
    [InlineData(3, 8902)]
    [InlineData(4, 197281)]
    public void Startpos_Perft_MatchesStandardCounts(int depth, long expected)
    {
        var pos = ChessPosition.Initial();
        Assert.Equal(expected, Perft(pos, depth));
    }

    [Theory]
    [InlineData(1, 48)]
    [InlineData(2, 2039)]
    [InlineData(3, 97862)]
    public void Kiwipete_Perft_MatchesStandardCounts(int depth, long expected)
    {
        const string kiwipeteFen = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1";
        var pos = ChessPosition.FromFen(kiwipeteFen);
        Assert.Equal(expected, Perft(pos, depth));
    }

    [Theory]
    [InlineData(1, 14)]
    [InlineData(2, 191)]
    [InlineData(3, 2812)]
    public void EnPassantHorizontalPin_Perft_MatchesStandardCounts(int depth, long expected)
    {
        const string epPinFen = "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1";
        var pos = ChessPosition.FromFen(epPinFen);
        Assert.Equal(expected, Perft(pos, depth));
    }

    [Fact]
    public void SanAndUci_Roundtrip_HandlesCastlingDisambiguationPromotionAndMate()
    {
        // Castling (both O-O and O-O-O)
        var castlePos = ChessPosition.FromFen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1");
        var shortCastle = castlePos.ParseSan("O-O");
        Assert.NotNull(shortCastle);
        Assert.Equal("e1g1", shortCastle.Value.Uci);
        Assert.Equal("O-O", castlePos.ToSan(shortCastle.Value));

        var longCastle = castlePos.ParseSan("O-O-O");
        Assert.NotNull(longCastle);
        Assert.Equal("e1c1", longCastle.Value.Uci);
        Assert.Equal("O-O-O", castlePos.ToSan(longCastle.Value));

        // Disambiguation (two rooks on same rank, same file, and full square disambiguation)
        var rankDisambig = ChessPosition.FromFen("7k/8/8/8/8/8/8/R3R1K1 w - - 0 1");
        var rAe1d1 = ChessMove.ParseUci("a1d1");
        Assert.Equal("Rad1", rankDisambig.ToSan(rAe1d1));
        Assert.Equal(rAe1d1, rankDisambig.ParseSan("Rad1"));

        var fileDisambig = ChessPosition.FromFen("7k/8/8/R7/8/8/8/R5K1 w - - 0 1");
        var rA5a3 = ChessMove.ParseUci("a5a3");
        Assert.Equal("R5a3", fileDisambig.ToSan(rA5a3));
        Assert.Equal(rA5a3, fileDisambig.ParseSan("R5a3"));

        var fullDisambig = ChessPosition.FromFen("2k5/8/8/Q7/8/8/8/Q3Q1K1 w - - 0 1");
        var qA1e5 = ChessMove.ParseUci("a1e5");
        Assert.Equal("Qa1e5", fullDisambig.ToSan(qA1e5));
        Assert.Equal(qA1e5, fullDisambig.ParseSan("Qa1e5"));

        // Promotion with checkmate (#)
        var promoMatePos = ChessPosition.FromFen("6k1/4P3/6K1/8/8/8/8/8 w - - 0 1");
        var promoMove = promoMatePos.ParseSan("e8=Q#");
        Assert.NotNull(promoMove);
        Assert.Equal("e7e8q", promoMove.Value.Uci);
        Assert.Equal("e8=Q#", promoMatePos.ToSan(promoMove.Value));

        var afterPromo = promoMatePos.Play(promoMove.Value);
        Assert.True(afterPromo.IsCheckmate);
    }

    [Fact]
    public void Pgn_BuildAndParse_RoundtripsWithHeadersAndMoves()
    {
        var sanMoves = new[] { "e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "O-O" };
        // Play O-O isn't legal from Bb5 a6 yet without moving bishop/knight, let's use a valid sequence:
        var validMoves = new[] { "e4", "e5", "Nf3", "Nc6", "Bc4", "Bc5", "O-O" };
        string pgn = PgnParser.BuildPgn("Test Event", "Test Site", "Alice", "Bob", "*", validMoves);

        var parsed = PgnParser.Parse(pgn);
        Assert.NotNull(parsed);
        Assert.Equal("Alice", parsed.White);
        Assert.Equal("Bob", parsed.Black);
        Assert.Equal("*", parsed.Result);
        Assert.Equal(validMoves.Length, parsed.Plies.Count);
        Assert.Equal(validMoves, parsed.Plies.Select(p => p.San).ToArray());

        // Verify FEN roundtrip on final position
        var finalFromFen = ChessPosition.FromFen(parsed.Plies[^1].FenAfter);
        Assert.Equal(parsed.Plies[^1].FenAfter, finalFromFen.ToFen());
    }
}
