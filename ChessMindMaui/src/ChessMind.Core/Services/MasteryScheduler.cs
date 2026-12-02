using ChessMind.Core.Chess;
using ChessMind.Core.Data;

namespace ChessMind.Core.Services;

/// <summary>
/// 0..10 Lotus Pro mastery progression with spaced intervals:
/// 5 min -> 30 min -> 2 h -> 8 h -> 24 h -> 3 d -> 7 d -> 30 d (Mastered 10/10).
/// Bucket: 0 = Mistake, 1 = Unsure, 2 = Done.
/// </summary>
public sealed record MasteryProgress(
    string ItemId,
    int Points,
    int Streak,
    long NextDueUtc,
    int MistakeCount,
    int Bucket);

public sealed record DrillChallengeCard(
    string Id,
    string TitleAr,
    string TitleEn,
    string Fen,
    Side PlayerSide,
    string ExpectedUci,
    string HintAr,
    string HintEn)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string Hint(bool isArabic) => isArabic ? HintAr : HintEn;
}

public static class MasteryScheduler
{
    public static MasteryProgress RecordAttempt(MasteryProgress? current, string itemId, bool solvedCleanly, long? nowUtc = null)
    {
        long now = nowUtc ?? DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        int curPts = current?.Points ?? 0;
        int curStreak = current?.Streak ?? 0;
        int curMistakes = current?.MistakeCount ?? 0;

        if (!solvedCleanly)
        {
            return new MasteryProgress(
                ItemId: itemId,
                Points: Math.Max(0, curPts - 2),
                Streak: 0,
                NextDueUtc: now + 300,
                MistakeCount: curMistakes + 1,
                Bucket: 0);
        }

        int nextPts = curPts switch
        {
            < 2 => 2,
            < 4 => 4,
            4 => 5,
            5 => 6,
            6 => 7,
            7 => 8,
            8 => 9,
            _ => 10
        };

        long delaySeconds = nextPts switch
        {
            <= 2 => 5 * 60L,
            4 => 30 * 60L,
            5 => 2 * 3600L,
            6 => 8 * 3600L,
            7 => 24 * 3600L,
            8 => 3 * 86400L,
            9 => 7 * 86400L,
            _ => 30 * 86400L
        };

        int bucket = nextPts >= 6 ? 2 : 1;
        return new MasteryProgress(
            ItemId: itemId,
            Points: nextPts,
            Streak: curStreak + 1,
            NextDueUtc: now + delaySeconds,
            MistakeCount: curMistakes,
            Bucket: bucket);
    }

    public static bool IsDue(MasteryProgress? progress, long? nowUtc = null)
    {
        if (progress is null || progress.Points == 0) return false;
        long now = nowUtc ?? DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        return now >= progress.NextDueUtc;
    }

    public static string NextIntervalLabel(MasteryProgress? progress, bool isArabic, long? nowUtc = null)
    {
        if (progress is null || progress.Points == 0)
            return isArabic ? "جديد (0/10)" : "New (0/10)";
        if (progress.Points >= 10)
            return isArabic ? "إتقان كامل 10/10" : "Mastered 10/10";

        long now = nowUtc ?? DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        long rem = Math.Max(0, progress.NextDueUtc - now);
        if (rem == 0)
            return isArabic ? "مستحق للمراجعة الآن" : "Due for review now";
        if (rem < 3600)
            return isArabic ? $"خلال {Math.Max(1, rem / 60)} د" : $"in {Math.Max(1, rem / 60)}m";
        if (rem < 86400)
            return isArabic ? $"خلال {Math.Max(1, rem / 3600)} س" : $"in {Math.Max(1, rem / 3600)}h";
        return isArabic ? $"خلال {Math.Max(1, rem / 86400)} ي" : $"in {Math.Max(1, rem / 86400)}d";
    }

    public static IReadOnlyList<DrillChallengeCard> BuildRankTestDeck(
        IReadOnlyList<OpeningCourse> courses,
        IReadOnlySet<string> masteredLineIds,
        int maxPositions = 10)
    {
        var cards = new List<DrillChallengeCard>(maxPositions);

        // Prefer mastered/in-progress courses first, then fill from full catalog.
        var ordered = courses
            .OrderByDescending(c => c.Lines.Any(l => masteredLineIds.Contains(l.Id)) ? 1 : 0)
            .ThenBy(c => c.Difficulty);

        foreach (OpeningCourse course in ordered)
        {
            foreach (OpeningLine line in course.Lines)
            {
                if (cards.Count >= maxPositions) break;

                ChessPosition pos = ChessPosition.Initial();
                OpeningStep? targetStep = null;
                ChessPosition? targetPos = null;

                // Pick a mid-line critical decision for the player's side (e.g. step 4..last).
                for (int i = 0; i < line.Steps.Count; i++)
                {
                    OpeningStep step = line.Steps[i];
                    ChessMove mv = ChessMove.ParseUci(step.Uci);
                    if (!pos.IsLegal(mv)) break;

                    if (pos.SideToMove == course.PlayerSide && i >= 3)
                    {
                        targetStep = step;
                        targetPos = pos;
                    }

                    pos = pos.Play(mv);
                }

                if (targetStep is not null && targetPos is not null)
                {
                    cards.Add(new DrillChallengeCard(
                        Id: $"rt_{course.Id}_{line.Id}",
                        TitleAr: $"{course.NameAr} — {line.NameAr}",
                        TitleEn: $"{course.NameEn} — {line.NameEn}",
                        Fen: targetPos.ToFen(),
                        PlayerSide: course.PlayerSide,
                        ExpectedUci: targetStep.Uci,
                        HintAr: targetStep.ExplanationAr,
                        HintEn: targetStep.ExplanationEn));
                }
            }
            if (cards.Count >= maxPositions) break;
        }

        return cards;
    }

    public static IReadOnlyList<DrillChallengeCard> BuildSectionCupDeck(
        IReadOnlyList<FoundationLesson> lessons,
        int maxPositions = 8)
    {
        var cards = new List<DrillChallengeCard>(maxPositions);
        foreach (FoundationLesson lesson in lessons.OrderBy(l => l.Order))
        {
            if (cards.Count >= maxPositions) break;

            ChessPosition pos = ChessPosition.FromFen(lesson.InitialFen);
            OpeningStep? targetStep = null;
            ChessPosition? targetPos = null;

            foreach (OpeningStep step in lesson.Steps)
            {
                ChessMove mv = ChessMove.ParseUci(step.Uci);
                if (!pos.IsLegal(mv)) break;
                if (pos.SideToMove == lesson.PlayerSide && targetStep is null)
                {
                    targetStep = step;
                    targetPos = pos;
                }
                else if (pos.SideToMove == lesson.PlayerSide && lesson.Steps.Count >= 3)
                {
                    targetStep = step;
                    targetPos = pos;
                }
                pos = pos.Play(mv);
            }

            if (targetStep is not null && targetPos is not null)
            {
                cards.Add(new DrillChallengeCard(
                    Id: $"cup_{lesson.Id}",
                    TitleAr: lesson.TitleAr,
                    TitleEn: lesson.TitleEn,
                    Fen: targetPos.ToFen(),
                    PlayerSide: lesson.PlayerSide,
                    ExpectedUci: targetStep.Uci,
                    HintAr: targetStep.ExplanationAr,
                    HintEn: targetStep.ExplanationEn));
            }
        }
        return cards;
    }
}
