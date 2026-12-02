using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using Xunit;

namespace ChessMind.Core.Tests;

public sealed class V6UltimateMergeTests
{
    [Fact]
    public void CoursesData_Has14Chapters_42Lessons_5Checkpoints_AllLegalSteps()
    {
        Assert.Equal(14, CoursesData.Chapters.Count);
        Assert.Equal(42, CoursesData.AllLessons.Count);
        Assert.Equal(5, CoursesData.Chapters.Count(c => c.IsCheckpoint));

        foreach (CourseChapter ch in CoursesData.Chapters)
        {
            Assert.False(string.IsNullOrWhiteSpace(ch.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(ch.TitleEn));
            Assert.NotEmpty(ch.Lessons);

            foreach (CourseLesson lesson in ch.Lessons)
            {
                Assert.False(string.IsNullOrWhiteSpace(lesson.TitleAr));
                Assert.False(string.IsNullOrWhiteSpace(lesson.TitleEn));
                Assert.NotEmpty(lesson.Steps);

                foreach (CourseLessonStep step in lesson.Steps)
                {
                    Assert.False(string.IsNullOrWhiteSpace(step.ExplanationAr));
                    Assert.False(string.IsNullOrWhiteSpace(step.ExplanationEn));
                    ChessPosition pos = ChessPosition.FromFen(step.Fen);
                    foreach (string uci in step.ExpectedMovesUci)
                    {
                        ChessMove move = ChessMove.ParseUci(uci);
                        Assert.True(pos.IsLegal(move), $"Course {ch.Id}/{lesson.Id}: illegal move '{uci}' in FEN '{step.Fen}'.");
                        pos = pos.Play(move);
                    }
                }
            }
        }
    }

    [Fact]
    public void EcoOpeningsData_All78LinesHaveLegalMovesAndBilingualContent()
    {
        Assert.True(EcoOpeningsData.All.Count >= 75, $"Expected >= 75 ECO lines, got {EcoOpeningsData.All.Count}");
        Assert.Equal(5, EcoOpeningsData.Categories.Count);

        foreach (string cat in EcoOpeningsData.Categories)
        {
            Assert.Contains(EcoOpeningsData.All, l => l.Category == cat);
        }

        foreach (EcoOpeningLine line in EcoOpeningsData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(line.Eco));
            Assert.False(string.IsNullOrWhiteSpace(line.NameAr));
            Assert.False(string.IsNullOrWhiteSpace(line.NameEn));
            Assert.NotEmpty(line.MovesUci);

            ChessPosition pos = ChessPosition.Initial();
            foreach (string uci in line.MovesUci)
            {
                ChessMove move = ChessMove.ParseUci(uci);
                Assert.True(pos.IsLegal(move), $"ECO {line.Id}: illegal move '{uci}'.");
                pos = pos.Play(move);
            }
        }
    }

    [Fact]
    public void OpeningBook_AbsorbedEcoLines_AndIdentifiesLongestPrefix()
    {
        Assert.True(OpeningBook.PositionCount >= 180, $"Expected expanded OpeningBook >= 180 positions, got {OpeningBook.PositionCount}");

        EcoOpeningLine? italian = OpeningBook.IdentifyEcoOpening(["e2e4", "e7e5", "g1f3", "b8c6", "f1c4"]);
        Assert.NotNull(italian);
        Assert.Equal("italian_game", italian!.Id);

        EcoOpeningLine? giuoco = OpeningBook.IdentifyEcoOpening(["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "c2c3", "d7d6"]);
        Assert.NotNull(giuoco);
        Assert.Equal("giuoco_piano", giuoco!.Id);
    }

    [Fact]
    public void AchievementsCatalog_Evaluates12BadgesAndBuilds16WeekHeatmap()
    {
        var empty = new AchievementSnapshot(0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
        IReadOnlyList<AchievementBadgeInfo> emptyBadges = AchievementsCatalog.Evaluate(empty);
        Assert.Equal(12, emptyBadges.Count);
        Assert.All(emptyBadges, b => Assert.False(b.IsUnlocked));

        var master = new AchievementSnapshot(80, 10, 8, 15, 18, 12, 2, 8, 5, 25);
        IReadOnlyList<AchievementBadgeInfo> fullBadges = AchievementsCatalog.Evaluate(master);
        Assert.Equal(12, fullBadges.Count);
        Assert.All(fullBadges, b => Assert.True(b.IsUnlocked));

        var today = new DateOnly(2026, 11, 30);
        var activity = new Dictionary<string, int>
        {
            ["2026-11-30"] = 8,
            ["2026-11-29"] = 5,
            ["2026-11-28"] = 2,
            ["2026-11-27"] = 1,
        };
        IReadOnlyList<IReadOnlyList<StreakHeatmapCell>> cols = AchievementsCatalog.Build16WeekHeatmap(activity, today);
        Assert.Equal(16, cols.Count);
        Assert.All(cols, c => Assert.Equal(7, c.Count));
        Assert.Equal(112, cols.SelectMany(c => c).Count());

        StreakHeatmapCell last = cols[^1][^1];
        Assert.Equal("2026-11-30", last.DateKey);
        Assert.Equal(4, last.Level);
        Assert.Equal(3, cols[^1][^2].Level);
        Assert.Equal(2, cols[^1][^3].Level);
        Assert.Equal(1, cols[^1][^4].Level);
        Assert.Equal(0, cols[0][0].Level);
    }
}
