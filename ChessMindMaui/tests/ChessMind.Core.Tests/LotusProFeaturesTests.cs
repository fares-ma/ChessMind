using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;

namespace ChessMind.Core.Tests;

public sealed class LotusProFeaturesTests
{
    [Fact]
    public void OnlineAnalyticsService_ComputesEloImpactRivalsAndStreak()
    {
        var games = new List<ImportedOnlineGame>
        {
            new("Chess.com", "fares", "rival_bob", "1-0", "blitz", "2026-11-01", "1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5", 1250, 1340, "C50", "Italian Game", 3),
            new("Chess.com", "fares", "rival_bob", "1-0", "blitz", "2026-11-02", "1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5", 1260, 1300, "C50", "Italian Game", 3),
            new("Chess.com", "alice", "fares", "1-0", "rapid", "2026-11-03", "1. e4 c5 2. Nf3 d6", 1280, 1255, "B90", "Sicilian Defense", 2),
            new("Chess.com", "alice", "fares", "1-0", "rapid", "2026-11-04", "1. e4 c5 2. Nf3 d6", 1290, 1250, "B90", "Sicilian Defense", 2),
        };

        OnlineAnalyticsResult result = OnlineAnalyticsService.AnalyzeGames("fares", games);
        Assert.Equal(2, result.LongestWinStreak);
        Assert.NotNull(result.StrongestOpening);
        Assert.NotNull(result.WeakestOpening);
        Assert.Equal("Italian Game", result.StrongestOpening!.Name);
        Assert.Equal("Sicilian Defense", result.WeakestOpening!.Name);
        Assert.True(result.StrongestOpening.EloImpactScore > 0);
        Assert.True(result.WeakestOpening.EloImpactScore < 0);
        Assert.True(result.ExpectedEloGain90Days >= 55);
        Assert.NotNull(result.Rivals);
        Assert.Equal(2, result.Rivals!.Count);
        Assert.Equal(2, result.Rivals[0].Games);
    }

    [Fact]
    public void MasteryScheduler_FollowsLotusProSpacedIntervalsAndGeneratesDecks()
    {
        MasteryProgress? p = null;
        int[] expectedPts = [2, 4, 5, 6, 7, 8, 9, 10];
        for (int i = 0; i < expectedPts.Length; i++)
        {
            p = MasteryScheduler.RecordAttempt(p, "italian_giuoco", solvedCleanly: true, nowUtc: 1_700_000_000);
            Assert.Equal(expectedPts[i], p.Points);
        }
        Assert.Equal(2, p!.Bucket);

        p = MasteryScheduler.RecordAttempt(p, "italian_giuoco", solvedCleanly: false, nowUtc: 1_700_000_000);
        Assert.Equal(8, p.Points);
        Assert.Equal(0, p.Bucket);

        var rankDeck = MasteryScheduler.BuildRankTestDeck(OpeningsData.All, new HashSet<string>(), 10);
        Assert.Equal(10, rankDeck.Count);
        foreach (var card in rankDeck)
        {
            var pos = ChessPosition.FromFen(card.Fen);
            Assert.True(pos.IsLegal(ChessMove.ParseUci(card.ExpectedUci)));
        }

        var cupDeck = MasteryScheduler.BuildSectionCupDeck(FoundationsData.All, 8);
        Assert.Equal(8, cupDeck.Count);
        foreach (var card in cupDeck)
        {
            var pos = ChessPosition.FromFen(card.Fen);
            Assert.True(pos.IsLegal(ChessMove.ParseUci(card.ExpectedUci)));
        }
    }

    [Fact]
    public async Task RepertoireAndPlayoutAdvisor_EvaluateAlternativesAndShowWhyRefutation()
    {
        var engine = new ChessAiEngine();
        ChessPosition start = ChessPosition.Initial();

        SwitchMoveEvaluation d4Switch = await RepertoireService.EvaluateSwitchCandidateAsync(engine, start, "e2e4", "d2d4");
        Assert.Equal(SwitchMoveVerdict.GoodAlternative, d4Switch.Verdict);

        // White exposes the queen or drops material on move 2 -> opponent refutation is generated cleanly
        ChessPosition afterMistake = ChessPosition.FromFen("rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3");
        IReadOnlyList<RefutationStep> steps = await PlayoutAdvisor.ComputeRefutationLineAsync(engine, afterMistake, maxPlies: 2);
        Assert.NotNull(steps);

        foreach (PlayoutChallengePreset preset in PlayoutAdvisor.Presets)
        {
            ChessPosition p = ChessPosition.FromFen(preset.Fen);
            Assert.False(p.IsGameOver, $"Preset {preset.Mode} should not be terminal.");
        }
    }

    [Fact]
    public void PlayerRarityAndSkillCalibrator_ComputeTiersAndEloProjection()
    {
        PlayerRarityInfo gold = PlayerRarityCalculator.Compute(totalGames: 20, streakScore: 12, masteryPointsTotal: 40);
        Assert.Equal("gold", gold.Key);
        Assert.Equal("Blooming", gold.NextTierNameEn);

        int decayed = PlayerRarityCalculator.ComputeForgivingStreak(5, "2026-11-25", "2026-11-28");
        Assert.Equal(3, decayed); // missed 26th & 27th -> -2

        EloProjection proj = SkillCalibrator.ComputeEloProjection(880, completedItems: 4, totalItems: 40, lessonsPerDay: 2);
        Assert.Equal(1000, proj.TargetElo);
        Assert.InRange(proj.EstimatedWeeks, 2, 16);
    }

    [Fact]
    public async Task GameReviewService_ComputesPhaseAccuracyAndTheoryDeviation()
    {
        string pgn = """
            [White "Learner"]
            [Black "Opponent"]
            [Result "0-1"]

            1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. Nxe5 Nxe5 6. d4 Nc6 0-1
            """;

        var engine = new ChessAiEngine();
        GameReviewReport report = await GameReviewService.AnalyzePgnAsync(pgn, engine, depth: 2, timePerMoveMs: 60);
        Assert.True(report.WhiteOpeningAccuracy is >= 0 and <= 100);
        Assert.True(report.BlackOpeningAccuracy is >= 0 and <= 100);
        Assert.NotNull(report.FirstTheoryDeviationPly);
    }
}
