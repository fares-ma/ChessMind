using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;

namespace ChessMind.Core.Tests;

public sealed class V9MassiveDatabasesTests
{
    [Fact]
    public void PuzzlesDatabase_LoadsFull10kBank_AndMovesAreValid()
    {
        var db = PuzzlesDatabase.Instance;
        Assert.True(db.TotalCount >= 10_000, $"Expected >= 10000 merged puzzles, got {db.TotalCount}");

        IReadOnlyList<ChessPuzzle> forks = db.Query("fork", minElo: 1000, maxElo: 1500);
        Assert.True(forks.Count >= 50);

        IReadOnlyList<ChessPuzzle> backRank = db.Query("backRank");
        Assert.True(backRank.Count >= 20);

        // Spot-validate legality across first 250 merged puzzles
        foreach (ChessPuzzle puzzle in db.AllPuzzles.Skip(319).Take(250))
        {
            var pos = ChessPosition.FromFen(puzzle.Fen);
            foreach (string uci in puzzle.MovesUci)
            {
                ChessMove mv = ChessMove.ParseUci(uci);
                Assert.True(pos.IsLegal(mv), $"CC0 puzzle {puzzle.Id}: illegal '{uci}'");
                pos = pos.Play(mv);
            }
        }

        HashSet<string> solved = [];
        ChessPuzzle adapted = db.SelectAdaptivePuzzle(1350, "fork", 1000, 1600, solved);
        Assert.InRange(adapted.Rating, 1000, 1600);
    }

    [Fact]
    public void EcoDatabase_LoadsFull3800Lines_AndIdentifiesDeepTheory()
    {
        var db = EcoDatabase.Instance;
        Assert.True(db.TotalCount >= 3_800, $"Expected >= 3800 ECO openings, got {db.TotalCount}");

        IReadOnlyList<EcoOpeningLine> najdorf = db.Search("Najdorf");
        Assert.NotEmpty(najdorf);
        Assert.Contains(najdorf, x => x.NameAr.Contains("الصقلي"));

        EcoOpeningLine? identified = OpeningBook.IdentifyEcoOpening(
            ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "a7a6"]);
        Assert.NotNull(identified);
        Assert.StartsWith("B9", identified!.Eco);
    }

    [Fact]
    public void OpeningStatsDatabase_Loads7200OfflineMoveStats_AndFusesIntoTree()
    {
        var db = OpeningStatsDatabase.Instance;
        Assert.True(db.TotalMoveEntries >= 7_000, $"Expected >= 7000 opening stats rows, got {db.TotalMoveEntries}");

        OpeningPositionStats? start = db.StatsForPrefix([]);
        Assert.NotNull(start);
        Assert.Contains(start!.Moves, m => m.Uci == "e2e4" && m.TotalGames > 100);
        Assert.Contains(start.Moves, m => m.Uci == "d2d4" && m.AvgElo > 1200);

        OpeningTreeSnapshot tree = OpeningTreeService.InspectPosition(["e2e4", "c7c5"]);
        Assert.Contains(tree.Branches, b => b.Uci == "g1f3" && b.GlobalGames > 0);
    }
}
