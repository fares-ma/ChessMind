using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;

namespace ChessMind.Core.Tests;

public sealed class V8MasterUpgradeTests
{
    [Fact]
    public void UciProtocolParser_ParsesInfoAndBestMoveAndFlipsPerspective()
    {
        UciInfoLine? info = UciProtocolParser.ParseInfoLine(
            "info depth 18 seldepth 25 multipv 2 score cp -145 nodes 845120 nps 1200000 pv e7e5 g1f3 b8c6");
        Assert.NotNull(info);
        Assert.Equal(18, info!.Depth);
        Assert.Equal(2, info.MultiPv);
        Assert.Equal(-145, info.ScoreCp);
        Assert.Null(info.ScoreMate);
        Assert.Equal(845120, info.Nodes);
        Assert.Equal(["e7e5", "g1f3", "b8c6"], info.Pv);

        Assert.Equal(-145, UciProtocolParser.ToWhitePerspective(-145, sideToMoveIsWhite: true));
        Assert.Equal(145, UciProtocolParser.ToWhitePerspective(-145, sideToMoveIsWhite: false));
        Assert.Equal("g1f3", UciProtocolParser.ParseBestMove("bestmove g1f3 ponder d7d5"));
        Assert.Null(UciProtocolParser.ParseBestMove("bestmove (none)"));
    }

    [Fact]
    public async Task ChessAiEngine_V4_AttachDetachAndFallbackWorkCleanly()
    {
        var engine = new ChessAiEngine();
        Assert.Contains("v4", engine.EngineDisplayName);

        var stub = new StubUciBackend("Stockfish 17 Test");
        engine.AttachExternalUciBackend(stub);
        Assert.True(engine.IsExternalUciActive);
        Assert.Equal("Stockfish 17 Test", engine.EngineDisplayName);

        EngineEvaluation extEval = await engine.EvaluateAsync("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", maxDepth: 4, timeBudgetMs: 200);
        Assert.Equal("d2d4", extEval.BestMoveUci);

        engine.DetachExternalUciBackend();
        Assert.False(engine.IsExternalUciActive);

        // Built-in v4 engine still finds Mate in 2 accurately
        EngineEvaluation eval = await engine.EvaluateAsync("6k1/5ppp/8/8/8/1Q6/5PPP/4R1K1 w - - 0 1", maxDepth: 4, timeBudgetMs: 400);
        Assert.Equal(1, eval.MateIn);
        Assert.Equal("e1e8", eval.BestMoveUci);
    }

    [Fact]
    public void OpeningBook_ExpandedCountCoversOver250Positions()
    {
        Assert.True(OpeningBook.PositionCount >= 250, $"Expected >= 250 book positions, got {OpeningBook.PositionCount}");
    }

    [Fact]
    public void OpeningTreeService_InspectsStartAndAggregatesOnlineStats()
    {
        OpeningTreeSnapshot start = OpeningTreeService.InspectPosition([]);
        Assert.True(start.Branches.Count >= 4);
        Assert.Contains(start.Branches, b => b.Uci == "e2e4");
        Assert.Contains(start.Branches, b => b.Uci == "d2d4");

        List<ImportedOnlineGame> sampleGames =
        [
            new("Lichess", "Fares", "Rival1", "1-0", "rapid", "2026-11-28", "1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 1-0", 1500, 1510, "C50", "Italian Game", 6),
            new("Lichess", "Rival2", "Fares", "0-1", "blitz", "2026-11-29", "1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 0-1", 1520, 1505, "C70", "Ruy Lopez", 6),
        ];

        OpeningTreeSnapshot afterE4E5 = OpeningTreeService.InspectPosition(["e2e4", "e7e5"], onlineGames: sampleGames, username: "Fares");
        OpeningTreeBranch? nf3 = afterE4E5.Branches.FirstOrDefault(b => b.Uci == "g1f3");
        Assert.NotNull(nf3);
        Assert.Equal(2, nf3!.UserGames);
        Assert.Equal(2, nf3.UserWins);
        Assert.Equal(100.0, nf3.UserWinRatePct);
    }

    [Fact]
    public void PuzzlesData_SelectAdaptivePuzzlePrefersUnsolvedCloseToUserElo()
    {
        HashSet<string> solved = new(StringComparer.Ordinal);
        ChessPuzzle p1 = PuzzlesData.SelectAdaptivePuzzle(userElo: 1200, themeFilter: "all", solvedIds: solved);
        Assert.InRange(p1.Rating, 900, 1500);

        solved.Add(p1.Id);
        ChessPuzzle p2 = PuzzlesData.SelectAdaptivePuzzle(userElo: 1200, themeFilter: "all", solvedIds: solved, excludeId: p1.Id);
        Assert.NotEqual(p1.Id, p2.Id);
    }

    private sealed class StubUciBackend(string name) : IUciEngineBackend
    {
        public bool IsReady => true;
        public string EngineName => name;

        public Task<EngineEvaluation?> EvaluateAsync(string fen, int maxDepth, int timeBudgetMs, CancellationToken ct = default) =>
            Task.FromResult<EngineEvaluation?>(new EngineEvaluation(35, null, "d2d4", ["d2d4", "d7d5"], maxDepth));

        public Task<IReadOnlyList<CandidateMoveLine>?> GetTopMovesAsync(string fen, int maxLines, int maxDepth, int timeBudgetMs, CancellationToken ct = default) =>
            Task.FromResult<IReadOnlyList<CandidateMoveLine>?>(
                [new CandidateMoveLine("d2d4", "d4", 35, null, ["d2d4", "d7d5"])]);

        public Task<string?> ChooseBestMoveAsync(string fen, int skillLevel, int maxDepth, int timeBudgetMs, CancellationToken ct = default) =>
            Task.FromResult<string?>("d2d4");
    }
}
