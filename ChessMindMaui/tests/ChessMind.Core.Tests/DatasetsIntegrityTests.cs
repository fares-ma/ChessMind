using System.Text;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Services;

namespace ChessMind.Core.Tests;

public sealed class DatasetsIntegrityTests
{
    [Fact]
    public void PuzzlesData_HasExpandedValidPuzzlesAcross24Themes_AndMatePuzzlesEndInCheckmate()
    {
        Assert.True(PuzzlesData.All.Count >= 315, $"Expected >= 315 puzzles, got {PuzzlesData.All.Count}");
        Assert.Equal(24, PuzzlesData.Themes.Count);

        var byTheme = PuzzlesData.All.GroupBy(p => p.Theme).ToDictionary(g => g.Key, g => g.Count());
        foreach (string theme in PuzzlesData.Themes)
        {
            Assert.True(byTheme.TryGetValue(theme, out int count), $"Missing theme '{theme}'.");
            Assert.True(count >= 4, $"Theme '{theme}' expected >= 4 puzzles, got {count}.");
        }

        HashSet<string> seenFens = new(StringComparer.Ordinal);
        List<string> errors = [];
        foreach (var puzzle in PuzzlesData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(puzzle.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(puzzle.TitleEn));
            Assert.True(puzzle.MovesUci.Count >= 2, $"Puzzle {puzzle.Id} must have at least 2 plies (setup + response).");
            string uniqKey = $"{puzzle.Fen}|{string.Join(" ", puzzle.MovesUci)}";
            if (!seenFens.Add(uniqKey))
                errors.Add($"DUP {puzzle.Id}");

            var pos = ChessPosition.FromFen(puzzle.Fen);
            bool ok = true;
            foreach (string uci in puzzle.MovesUci)
            {
                var move = ChessMove.ParseUci(uci);
                if (!pos.IsLegal(move))
                {
                    errors.Add($"ILLEGAL {puzzle.Id}: '{uci}' in '{pos.ToFen()}'");
                    ok = false;
                    break;
                }
                pos = pos.Play(move);
            }

            if (ok && puzzle.Theme is "mateIn1" or "mateIn2" or "mateIn3" && !pos.IsCheckmate)
            {
                errors.Add($"NOTMATE {puzzle.Id} ({puzzle.Theme})");
            }
        }
        Assert.True(errors.Count == 0, string.Join(Environment.NewLine, errors));
    }

    [Fact]
    public void EndgamesData_HasExpandedNonTerminalDrills()
    {
        Assert.True(EndgamesData.All.Count >= 24, $"Expected >= 24 endgames, got {EndgamesData.All.Count}");

        foreach (var drill in EndgamesData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(drill.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(drill.TitleEn));
            var pos = ChessPosition.FromFen(drill.Fen);
            Assert.False(pos.IsGameOver, $"Endgame drill {drill.Id} starts in a terminal position.");
            Assert.NotEmpty(pos.GetLegalMoves());
        }
    }

    [Fact]
    public void OpeningsData_Has12BalancedCoursesWithCrushingLinesAndLegalMoves()
    {
        Assert.Equal(12, OpeningsData.All.Count);
        Assert.Equal(6, OpeningsData.All.Count(c => c.PlayerSide == Side.White));
        Assert.Equal(6, OpeningsData.All.Count(c => c.PlayerSide == Side.Black));
        Assert.True(OpeningsData.All.SelectMany(c => c.Lines).Count(l => l.IsCrushingLine) >= 10);

        foreach (var course in OpeningsData.All)
        {
            Assert.NotEmpty(course.Lines);
            foreach (var line in course.Lines)
            {
                Assert.NotEmpty(line.Steps);
                var pos = ChessPosition.Initial();
                foreach (var step in line.Steps)
                {
                    Assert.False(string.IsNullOrWhiteSpace(step.ExplanationAr), $"Course {course.Id}/{line.Id} step {step.Uci} missing AR explanation.");
                    Assert.False(string.IsNullOrWhiteSpace(step.ExplanationEn), $"Course {course.Id}/{line.Id} step {step.Uci} missing EN explanation.");

                    var move = ChessMove.ParseUci(step.Uci);
                    Assert.True(pos.IsLegal(move), $"Course {course.Id}/{line.Id}: illegal move '{step.Uci}'.");
                    pos = pos.Play(move);
                }
            }
        }
    }

    [Fact]
    public void FoundationsData_AllLessonsHaveLegalMovesAndBilingualText()
    {
        Assert.Equal(12, FoundationsData.All.Count);
        foreach (var lesson in FoundationsData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(lesson.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(lesson.TitleEn));
            Assert.NotEmpty(lesson.Steps);

            var pos = ChessPosition.FromFen(lesson.InitialFen);
            foreach (var step in lesson.Steps)
            {
                Assert.False(string.IsNullOrWhiteSpace(step.ExplanationAr));
                Assert.False(string.IsNullOrWhiteSpace(step.ExplanationEn));
                var move = ChessMove.ParseUci(step.Uci);
                Assert.True(pos.IsLegal(move), $"Foundation {lesson.Id}: illegal move '{step.Uci}'.");
                pos = pos.Play(move);
            }
        }
    }

    [Fact]
    public void SampleGamesData_AllGamesParseCleanly()
    {
        Assert.NotEmpty(SampleGamesData.All);
        foreach (var game in SampleGamesData.All)
        {
            var parsed = PgnParser.Parse(game.Pgn);
            Assert.NotNull(parsed);
            Assert.NotEmpty(parsed.Plies);
        }
    }

    [Theory]
    [InlineData(SoundType.Move)]
    [InlineData(SoundType.Capture)]
    [InlineData(SoundType.Castle)]
    [InlineData(SoundType.Check)]
    [InlineData(SoundType.Correct)]
    [InlineData(SoundType.Wrong)]
    [InlineData(SoundType.GameEnd)]
    public void SoundSynthesizer_GeneratesValid16kHzMono16BitPcmWav(SoundType type)
    {
        byte[] wav = SoundSynthesizer.SynthesizeWav(type);

        Assert.True(wav.Length > 44);
        Assert.Equal("RIFF", Encoding.ASCII.GetString(wav, 0, 4));
        Assert.Equal("WAVE", Encoding.ASCII.GetString(wav, 8, 4));
        Assert.Equal("fmt ", Encoding.ASCII.GetString(wav, 12, 4));
        Assert.Equal("data", Encoding.ASCII.GetString(wav, 36, 4));

        int riffSize = BitConverter.ToInt32(wav, 4);
        int fmtSize = BitConverter.ToInt32(wav, 16);
        short audioFormat = BitConverter.ToInt16(wav, 20);
        short channels = BitConverter.ToInt16(wav, 22);
        int sampleRate = BitConverter.ToInt32(wav, 24);
        short bitsPerSample = BitConverter.ToInt16(wav, 34);
        int dataSize = BitConverter.ToInt32(wav, 40);

        Assert.Equal(wav.Length - 8, riffSize);
        Assert.Equal(16, fmtSize);
        Assert.Equal(1, audioFormat);
        Assert.Equal(1, channels);
        Assert.Equal(16_000, sampleRate);
        Assert.Equal(16, bitsPerSample);
        Assert.Equal(wav.Length - 44, dataSize);
        Assert.Equal(0, dataSize % 2);
    }
}
