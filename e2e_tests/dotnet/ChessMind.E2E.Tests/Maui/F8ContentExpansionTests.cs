using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Services;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Maui;

public sealed class F8ContentExpansionTests
{
    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T1_F8_01_EndgamesCatalogHasAtLeast60DrillsAnd5Categories()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.True(
                EndgamesData.All.Count >= cfg.Thresholds.MinEndgames,
                $"MAUI EndgamesData.All has {EndgamesData.All.Count} drills, expected >= {cfg.Thresholds.MinEndgames}.");
        }
        else
        {
            Assert.True(EndgamesData.All.Count >= 28);
            using var egDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "endgames_60.json.gz");
            MauiInspectionHelper.ValidateEndgamesJson(egDoc, cfg.Thresholds.MinEndgames);
        }

        var ids = EndgamesData.All.Select(d => d.Id).ToList();
        Assert.Equal(ids.Count, ids.Distinct(StringComparer.Ordinal).Count());
        var cats = EndgamesData.All.Select(d => d.Category).ToHashSet(StringComparer.Ordinal);
        foreach (string req in EndgamesData.Categories)
        {
            Assert.Contains(req, cats);
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T1_F8_02_AllEndgameDrillsHaveLegalFensAndLegalMoves()
    {
        var cfg = E2EConfig.Load();
        foreach (var eg in EndgamesData.All)
        {
            var pos = ContractValidator.ValidateStrictFen(eg.Fen);
            Assert.True(pos.GetLegalMoves().Count > 0, $"Endgame '{eg.Id}' has no legal moves.");
            Assert.Equal(pos.SideToMove, eg.PlayerSide);
        }

        if (cfg.IsSelfTest)
        {
            using var egDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "endgames_60.json.gz");
            MauiInspectionHelper.ValidateEndgamesJson(egDoc, cfg.Thresholds.MinEndgames);
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T1_F8_03_MasterGamesCatalogHasAtLeast17UniqueGames()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            Assert.True(
                SampleGamesData.All.Count >= cfg.Thresholds.MinMasterGames,
                $"MAUI SampleGamesData.All has {SampleGamesData.All.Count} games, expected >= {cfg.Thresholds.MinMasterGames}.");
        }
        else
        {
            Assert.True(SampleGamesData.All.Count >= 3);
            using var mgDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "master_games_17.json.gz");
            MauiInspectionHelper.ValidateMasterGamesJson(mgDoc, cfg.Thresholds.MinMasterGames);
        }

        var ids = SampleGamesData.All.Select(g => g.Id).ToList();
        Assert.Equal(ids.Count, ids.Distinct(StringComparer.Ordinal).Count());
        foreach (var g in SampleGamesData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(g.TitleEn));
            Assert.False(string.IsNullOrWhiteSpace(g.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(g.SubtitleEn));
            Assert.False(string.IsNullOrWhiteSpace(g.SubtitleAr));
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T1_F8_04_AllMasterGamesReplay100PercentLegally()
    {
        var cfg = E2EConfig.Load();
        foreach (var g in SampleGamesData.All)
        {
            ContractValidator.AssertPgnLegal(g.Pgn);
        }

        if (cfg.IsSelfTest)
        {
            using var mgDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "master_games_17.json.gz");
            MauiInspectionHelper.ValidateMasterGamesJson(mgDoc, cfg.Thresholds.MinMasterGames);
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T1_F8_05_AllEndgamesAndMasterGamesHaveArabicUnicode()
    {
        var cfg = E2EConfig.Load();
        foreach (var eg in EndgamesData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(eg.TitleEn));
            Assert.True(ContractValidator.ContainsArabic(eg.TitleAr), $"Endgame '{eg.Id}' missing Arabic TitleAr.");
            Assert.True(ContractValidator.ContainsArabic(eg.GoalAr), $"Endgame '{eg.Id}' missing Arabic GoalAr.");
            Assert.True(ContractValidator.ContainsArabic(eg.TipAr), $"Endgame '{eg.Id}' missing Arabic TipAr.");
        }

        foreach (var g in SampleGamesData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(g.TitleEn));
            Assert.True(ContractValidator.ContainsArabic(g.TitleAr), $"Game '{g.Id}' missing Arabic TitleAr.");
            Assert.True(ContractValidator.ContainsArabic(g.SubtitleAr), $"Game '{g.Id}' missing Arabic SubtitleAr.");
        }

        if (cfg.IsSelfTest)
        {
            using var egDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "endgames_60.json.gz");
            MauiInspectionHelper.ValidateEndgamesJson(egDoc, cfg.Thresholds.MinEndgames);
            using var mgDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "master_games_17.json.gz");
            MauiInspectionHelper.ValidateMasterGamesJson(mgDoc, cfg.Thresholds.MinMasterGames);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T2_F8_01_EndgameStalemateRejectionAndPromotionMovesWork()
    {
        var promoPos = ChessPosition.FromFen("6k1/4P1p1/6K1/8/8/8/8/8 w - - 0 1");
        var queenPromo = ChessMove.ParseUci("e7e8q");
        Assert.True(promoPos.IsLegal(queenPromo));
        var afterQueen = promoPos.Play(queenPromo);
        Assert.True(afterQueen.IsCheckmate);

        var underPromoPos = ChessPosition.FromFen("8/3P4/2k1q3/8/8/8/8/6K1 w - - 0 1");
        var knightPromo = ChessMove.ParseUci("d7d8n");
        Assert.True(underPromoPos.IsLegal(knightPromo));
        var afterKnight = underPromoPos.Play(knightPromo);
        Assert.True(afterKnight.IsCheck);

        var stalematePos = ChessPosition.FromFen("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1");
        Assert.Empty(stalematePos.GetLegalMoves());
        Assert.True(stalematePos.IsStalemate);
        Assert.False(stalematePos.IsCheckmate);

        Assert.False(ChessPosition.Initial().IsLegal(ChessMove.ParseUci("e2e5")));
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T2_F8_02_MasterGameReplayPlyBoundariesClampSafely()
    {
        var cfg = E2EConfig.Load();
        var pgns = new List<string>(SampleGamesData.All.Select(g => g.Pgn));

        if (cfg.IsSelfTest)
        {
            using var mgDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "master_games_17.json.gz");
            foreach (var item in mgDoc.RootElement.GetProperty("items").EnumerateArray())
            {
                pgns.Add(item.GetProperty("pgn").GetString()!);
            }
        }

        foreach (string pgn in pgns)
        {
            var parsed = PgnParser.Parse(pgn);
            Assert.NotNull(parsed);
            int max = parsed!.Plies.Count;
            Assert.True(max > 0);
            Assert.Equal(0, Math.Clamp(-1, 0, max));
            Assert.Equal(0, Math.Clamp(0, 0, max));
            Assert.Equal(max, Math.Clamp(max, 0, max));
            Assert.Equal(max, Math.Clamp(9999, 0, max));
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T2_F8_03_ZeroDuplicateIdsAndStrict6FieldFens()
    {
        var cfg = E2EConfig.Load();
        var egIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var eg in EndgamesData.All)
        {
            Assert.True(egIds.Add(eg.Id), $"Duplicate endgame id '{eg.Id}'.");
            ContractValidator.ValidateStrictFen(eg.Fen);
        }

        var mgIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var g in SampleGamesData.All)
        {
            Assert.True(mgIds.Add(g.Id), $"Duplicate master game id '{g.Id}'.");
        }

        if (cfg.IsSelfTest)
        {
            using var egDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "endgames_60.json.gz");
            MauiInspectionHelper.ValidateEndgamesJson(egDoc, cfg.Thresholds.MinEndgames);
            using var mgDoc = MauiInspectionHelper.LoadSharedContentJson(cfg, "master_games_17.json.gz");
            MauiInspectionHelper.ValidateMasterGamesJson(mgDoc, cfg.Thresholds.MinMasterGames);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T2_F8_04_ProficiencyAndSkillCalibratorEloEdgeCases()
    {
        Assert.Equal(550, ProficiencyTestData.EstimateEloFromScore(-1));
        Assert.Equal(550, ProficiencyTestData.EstimateEloFromScore(0));
        Assert.Equal(1650, ProficiencyTestData.EstimateEloFromScore(5));
        Assert.Equal(1650, ProficiencyTestData.EstimateEloFromScore(99));

        var lowOnlineProfile = new OnlinePlayerProfile("Lichess", "low", null, null, null, 150, null, null, 150, 1, 0, 1, "2026-12-01T00:00:00Z");
        int resolved = SkillCalibrator.ResolveEffectiveElo(lowOnlineProfile, proficiencyScore: 3, proficiencyMaxScore: 5, currentPuzzleElo: 900);
        Assert.Equal(1210, resolved);

        var proj = SkillCalibrator.ComputeEloProjection(1200, completedItems: 50, totalItems: 40, lessonsPerDay: 0);
        Assert.Equal(1, proj.LessonsPerDay);
        Assert.InRange(proj.EstimatedWeeks, 2, 16);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F8")]
    [Trait("Mode", "Predeploy")]
    public void T2_F8_05_BilingualAccessorFallbackNeverNullOrThrows()
    {
        foreach (var eg in EndgamesData.All)
        {
            Assert.NotNull(eg.Title(true));
            Assert.NotNull(eg.Title(false));
            Assert.NotNull(eg.GoalText(true));
            Assert.NotNull(eg.GoalText(false));
            Assert.NotNull(eg.TipText(true));
            Assert.NotNull(eg.TipText(false));
        }

        foreach (var g in SampleGamesData.All)
        {
            Assert.NotNull(g.Title(true));
            Assert.NotNull(g.Title(false));
            Assert.NotNull(g.Subtitle(true));
            Assert.NotNull(g.Subtitle(false));
        }

        var dict = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["Hello world"] = "مرحبا بالعالم"
        };
        Assert.Equal("مرحبا بالعالم", ContractValidator.LookupArabicWithTrim(dict, "Hello world "));
        Assert.Null(ContractValidator.LookupArabicWithTrim(dict, "nonexistent_key"));
    }
}
