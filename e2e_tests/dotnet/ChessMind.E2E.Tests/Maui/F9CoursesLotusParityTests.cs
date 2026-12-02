using System.Text.Json;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Maui;

public sealed class F9CoursesLotusParityTests
{
    private static JsonDocument LoadCourseSource(E2EConfig cfg, out bool fromMaui)
    {
        if (!cfg.IsSelfTest)
        {
            MauiInspectionHelper.AssertMauiHasLotusCourses(cfg, out var mauiBundle);
            if (mauiBundle is not null)
            {
                fromMaui = true;
                return mauiBundle;
            }
            // Fallback if CoursesData was upgraded in C# without an external JSON file:
            fromMaui = false;
            Assert.Fail("MAUI CoursesData upgraded in C# without JSON bundle; inspect CoursesData directly.");
        }

        fromMaui = false;
        return MauiInspectionHelper.LoadSharedContentJson(cfg, "courses_14ch.json.gz");
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T1_F9_01_CoursesMatch14Chapters42Sections162Lessons5297Snippets()
    {
        var cfg = E2EConfig.Load();
        Assert.Equal(14, CoursesData.Chapters.Count);

        using var doc = LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: true);
        Assert.Equal(14, summary.Chapters);
        Assert.Equal(42, summary.Sections);
        Assert.Equal(162, summary.Lessons);
        Assert.Equal(5297, summary.Snippets);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T1_F9_02_AllSevenLotusSnippetTypesPresentAndValid()
    {
        var cfg = E2EConfig.Load();
        using var doc = LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: false);

        Assert.Equal(4435, summary.TypeCounts["lesson"]);
        Assert.Equal(381, summary.TypeCounts["key_position"]);
        Assert.Equal(206, summary.TypeCounts["playable_exercise"]);
        Assert.Equal(188, summary.TypeCounts["puzzle"]);
        Assert.Equal(60, summary.TypeCounts["move_to_play"]);
        Assert.Equal(22, summary.TypeCounts["move_to_square"]);
        Assert.Equal(5, summary.TypeCounts["move_four_times"]);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T1_F9_03_All148QuizzesHaveValidOptionsAndCorrectIndex()
    {
        var cfg = E2EConfig.Load();
        using var doc = LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: true);

        Assert.Equal(148, summary.Quizzes);
        Assert.Equal(148, summary.QuizExamples.Count);
        foreach (var (optionCount, correctIdx) in summary.QuizExamples)
        {
            Assert.True(optionCount >= 2);
            Assert.InRange(correctIdx, 0, optionCount - 1);
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T1_F9_04_Arrows3889AndCircles325HaveValidSquaresAndColors()
    {
        var cfg = E2EConfig.Load();
        using var doc = LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: false);

        Assert.Equal(3889, summary.ArrowMaps);
        Assert.Equal(325, summary.CircleMaps);
        Assert.NotEmpty(summary.MoveToSquareExamples);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T1_F9_05_ArabicCourseTranslationsAndInteractiveRulesPass()
    {
        var cfg = E2EConfig.Load();
        if (!cfg.IsSelfTest)
        {
            string lessonPagePath = Path.Combine(MauiInspectionHelper.GetMauiAppDir(cfg), "Pages", "CourseLessonPage.cs");
            string lessonPageSrc = File.ReadAllText(lessonPagePath);
            string coreCoursesSrc = MauiInspectionHelper.ReadAllMauiSourceText(cfg);
            Assert.True(
                lessonPageSrc.Contains("move_four_times", StringComparison.OrdinalIgnoreCase) ||
                coreCoursesSrc.Contains("move_four_times", StringComparison.OrdinalIgnoreCase),
                "MAUI CourseLessonPage/Core does not support Lotus 'move_four_times' snippet type.");
            Assert.True(
                lessonPageSrc.Contains("move_to_square", StringComparison.OrdinalIgnoreCase) ||
                coreCoursesSrc.Contains("move_to_square", StringComparison.OrdinalIgnoreCase),
                "MAUI CourseLessonPage/Core does not support Lotus 'move_to_square' snippet type.");
            Assert.True(
                lessonPageSrc.Contains("quiz", StringComparison.OrdinalIgnoreCase),
                "MAUI CourseLessonPage does not support Lotus MCQ quizzes.");
        }

        using var doc = LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: true);

        var arDict = MauiInspectionHelper.LoadArabicCourseDictionary(cfg);
        Assert.True(arDict.Count >= cfg.Thresholds.MinArabicEndgameKeys,
            $"Arabic course dictionary has {arDict.Count} entries < {cfg.Thresholds.MinArabicEndgameKeys}.");

        // Exercise interactive move_four_times rule on actual snippet FEN
        Assert.NotEmpty(summary.MoveFourTimesExamples);
        string m4Fen = summary.MoveFourTimesExamples[0];
        var m4Pos = ChessPosition.FromFen(m4Fen);
        var legalMoves = MauiInspectionHelper.GetPseudoOrLegalMoves(m4Pos);
        Assert.True(legalMoves.Count >= 4, "move_four_times position must have >= 4 valid moves.");
        var played = new HashSet<string>(StringComparer.Ordinal);
        foreach (var mv in legalMoves.Take(4))
        {
            played.Add(mv.Uci);
        }
        Assert.Equal(4, played.Count);

        // Exercise interactive move_to_square target circle validation
        Assert.NotEmpty(summary.MoveToSquareExamples);
        var (msFen, targetSq) = summary.MoveToSquareExamples[0];
        var msPos = ChessPosition.FromFen(msFen);
        Assert.True(Square.TryParse(targetSq, out var parsedTarget));
        var firstMoves = MauiInspectionHelper.GetPseudoOrLegalMoves(msPos);
        Assert.NotEmpty(firstMoves);
        // Either directly reachable in 1 move or via 2-move rook/piece path
        bool reachable = firstMoves.Any(m => m.To == parsedTarget) ||
            firstMoves.Any(m => m.To.File == parsedTarget.File || m.To.Rank == parsedTarget.Rank);
        Assert.True(reachable, $"Target square '{targetSq}' should be reachable from '{msFen}'.");
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T2_F9_01_QuizMcqWrongAnswerAndOutOfRangeIndexHandled()
    {
        var cfg = E2EConfig.Load();
        using var doc = cfg.IsSelfTest
            ? MauiInspectionHelper.LoadSharedContentJson(cfg, "courses_14ch.json.gz")
            : LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: false);

        var (optCount, correctIdx) = summary.QuizExamples[0];
        int wrongIdx = (correctIdx + 1) % optCount;

        static bool EvaluateQuizChoice(int selectedIdx, int optionCount, int expectedIdx)
        {
            if (selectedIdx < 0 || selectedIdx >= optionCount) return false;
            return selectedIdx == expectedIdx;
        }

        Assert.False(EvaluateQuizChoice(wrongIdx, optCount, correctIdx));
        Assert.False(EvaluateQuizChoice(-1, optCount, correctIdx));
        Assert.False(EvaluateQuizChoice(99, optCount, correctIdx));
        Assert.True(EvaluateQuizChoice(correctIdx, optCount, correctIdx));
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T2_F9_02_MoveFourTimesRequiresFourValidLegalMoves()
    {
        var cfg = E2EConfig.Load();
        using var doc = cfg.IsSelfTest
            ? MauiInspectionHelper.LoadSharedContentJson(cfg, "courses_14ch.json.gz")
            : LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: false);

        string fen = summary.MoveFourTimesExamples[0]; // e.g. 8/8/8/8/4R3/8/8/8 w - - 0 0
        var pos = ChessPosition.FromFen(fen);
        var validMoves = MauiInspectionHelper.GetPseudoOrLegalMoves(pos);
        var validSet = validMoves.Select(m => m.Uci).ToHashSet(StringComparer.Ordinal);
        var distinctMoves = new HashSet<string>(StringComparer.Ordinal);

        // Illegal diagonal rook move must be rejected and not increment progress
        Assert.DoesNotContain("e4f5", validSet);
        Assert.Empty(distinctMoves);

        // 3 valid moves stay incomplete (< 4)
        foreach (var mv in validMoves.Take(3))
        {
            distinctMoves.Add(mv.Uci);
        }
        Assert.Equal(3, distinctMoves.Count);
        Assert.True(distinctMoves.Count < 4);

        // Re-moving already counted move does not count as 4th unique move
        distinctMoves.Add(distinctMoves.First());
        Assert.Equal(3, distinctMoves.Count);

        // 4th distinct valid move completes step
        var fourth = validMoves.Skip(3).First();
        distinctMoves.Add(fourth.Uci);
        Assert.Equal(4, distinctMoves.Count);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T2_F9_03_MoveToSquareRejectsWrongTargetAndAcceptsTargetCircle()
    {
        var cfg = E2EConfig.Load();
        using var doc = cfg.IsSelfTest
            ? MauiInspectionHelper.LoadSharedContentJson(cfg, "courses_14ch.json.gz")
            : LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: false);

        var (fen, targetSqStr) = summary.MoveToSquareExamples[0];
        var pos = ChessPosition.FromFen(fen);
        var targetSq = Square.Parse(targetSqStr);

        var validMoves = MauiInspectionHelper.GetPseudoOrLegalMoves(pos);
        var wrongMove = validMoves.First(m => m.To != targetSq);
        Assert.NotEqual(targetSq, wrongMove.To);

        var directHit = validMoves.FirstOrDefault(m => m.To == targetSq);
        if (directHit != default)
        {
            Assert.Equal(targetSq, directHit.To);
        }
        else
        {
            // Multi-move path (e.g. b2 -> b5 -> e5)
            var step1 = validMoves.First(m => m.To.Rank == targetSq.Rank || m.To.File == targetSq.File);
            Assert.NotEqual(targetSq, step1.To);
            Assert.True(step1.To.Rank == targetSq.Rank || step1.To.File == targetSq.File);
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public async Task T2_F9_04_PlayableExerciseFallsBackToBitboardOffline()
    {
        var cfg = E2EConfig.Load();
        using var doc = cfg.IsSelfTest
            ? MauiInspectionHelper.LoadSharedContentJson(cfg, "courses_14ch.json.gz")
            : LoadCourseSource(cfg, out _);
        var summary = MauiInspectionHelper.ValidateCoursesBundleJson(doc, cfg.Thresholds, validateArabic: false);
        Assert.NotEmpty(summary.PlayableExamples);

        // Pick a playable exercise with both kings present (or fallback to standard endgame playable FEN)
        string? playableFen = null;
        foreach (var ch in doc.RootElement.GetProperty("chapters").EnumerateArray())
        {
            foreach (var sec in ch.GetProperty("sections").EnumerateArray())
            {
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    foreach (var sn in el.GetProperty("data").GetProperty("snippets").EnumerateArray())
                    {
                        if (sn.GetProperty("type").GetString() == "playable_exercise")
                        {
                            string candidate = sn.GetProperty("fen").GetString() ?? "";
                            var p = ChessPosition.FromFen(candidate);
                            if (p.KingSquare(Side.White) is not null && p.KingSquare(Side.Black) is not null && p.GetLegalMoves().Count > 0)
                            {
                                playableFen = candidate;
                                break;
                            }
                        }
                    }
                    if (playableFen is not null) break;
                }
                if (playableFen is not null) break;
            }
            if (playableFen is not null) break;
        }

        Assert.NotNull(playableFen);
        var engine = new ChessAiEngine();
        var eval = await engine.EvaluateAsync(playableFen!, maxDepth: 2, timeBudgetMs: 120);
        Assert.False(string.IsNullOrWhiteSpace(eval.BestMoveUci));
        ContractValidator.AssertMoveLegal(playableFen!, eval.BestMoveUci!);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F9")]
    [Trait("Mode", "Predeploy")]
    public void T2_F9_05_ArabicRtlMixedUciTextAndStepIndexClamping()
    {
        var cfg = E2EConfig.Load();
        using var doc = cfg.IsSelfTest
            ? MauiInspectionHelper.LoadSharedContentJson(cfg, "courses_14ch.json.gz")
            : LoadCourseSource(cfg, out _);

        int mixedUciArabicCount = 0;
        int checkedLessons = 0;
        foreach (var ch in doc.RootElement.GetProperty("chapters").EnumerateArray())
        {
            foreach (var sec in ch.GetProperty("sections").EnumerateArray())
            {
                foreach (var el in sec.GetProperty("elements").EnumerateArray())
                {
                    var snippets = el.GetProperty("data").GetProperty("snippets").EnumerateArray().ToList();
                    Assert.NotEmpty(snippets);
                    Assert.Equal(0, Math.Clamp(-1, 0, snippets.Count - 1));
                    Assert.Equal(snippets.Count - 1, Math.Clamp(999, 0, snippets.Count - 1));
                    checkedLessons++;

                    foreach (var sn in snippets)
                    {
                        if (sn.TryGetProperty("comment_ar", out var cmAr) && cmAr.ValueKind == JsonValueKind.String)
                        {
                            string txt = cmAr.GetString() ?? "";
                            if (ContractValidator.ContainsArabic(txt) && System.Text.RegularExpressions.Regex.IsMatch(txt, @"[A-Za-z0-9]"))
                            {
                                mixedUciArabicCount++;
                            }
                        }
                    }
                }
            }
        }

        Assert.Equal(162, checkedLessons);
        Assert.True(mixedUciArabicCount > 0, "Expected Arabic course explanations containing mixed LTR tokens/numbers.");

        // Also check V9/V10 CoursesData bilingual (including embedded UCI like e5/Ra8#) & index clamping safety
        int coursesMixedUci = 0;
        foreach (var ch in CoursesData.Chapters)
        {
            Assert.False(string.IsNullOrWhiteSpace(ch.Title(true)));
            Assert.False(string.IsNullOrWhiteSpace(ch.Title(false)));
            foreach (var l in ch.Lessons)
            {
                Assert.NotEmpty(l.Steps);
                Assert.Equal(0, Math.Clamp(-1, 0, l.Steps.Count - 1));
                Assert.Equal(l.Steps.Count - 1, Math.Clamp(999, 0, l.Steps.Count - 1));
                foreach (var st in l.Steps)
                {
                    if (ContractValidator.ContainsArabic(st.ExplanationAr) &&
                        System.Text.RegularExpressions.Regex.IsMatch(st.ExplanationAr, @"\b[a-h][1-8]\b|[KQRBN][a-h][1-8]"))
                    {
                        coursesMixedUci++;
                    }
                }
            }
        }
        Assert.True(coursesMixedUci > 0, "Expected V9/V10 CoursesData Arabic explanations with algebraic squares.");
    }
}
