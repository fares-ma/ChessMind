using ChessMind.Core.Chess;
using ChessMind.Core.Data;

namespace ChessMind.Core.Services;

public sealed record FlashPositionCard(
    string Id,
    string SourceTitleAr,
    string SourceTitleEn,
    string Fen,
    Side PlayerSide,
    string ExpectedUci,
    string ExpectedSan,
    string HintAr,
    string HintEn)
{
    public string SourceTitle(bool isArabic) => isArabic ? SourceTitleAr : SourceTitleEn;
    public string Hint(bool isArabic) => isArabic ? HintAr : HintEn;
}

/// <summary>
/// Builds a Lotus-style rapid-recall Flash Positions deck from the player's
/// learned openings, ECO encyclopedia lines, and personal custom lines.
/// </summary>
public static class FlashPositionsDeckBuilder
{
    public static IReadOnlyList<FlashPositionCard> BuildDeck(
        IReadOnlySet<string> masteredLineIds,
        IReadOnlyList<EcoOpeningLine> customLines,
        int maxCards = 12)
    {
        if (maxCards <= 0)
            return Array.Empty<FlashPositionCard>();

        var seenKeys = new HashSet<string>(StringComparer.Ordinal);
        var learnedCards = new List<FlashPositionCard>();
        var starterCards = new List<FlashPositionCard>();

        // 1) Custom ECO lines (highest priority)
        foreach (EcoOpeningLine custom in customLines)
        {
            if (TryBuildFromEco(custom, seenKeys) is { } card)
                learnedCards.Add(card);
        }

        // 2) Core repertoire courses
        foreach (OpeningCourse course in OpeningsData.All)
        {
            foreach (OpeningLine line in course.Lines)
            {
                bool isLearned = masteredLineIds.Contains(line.Id);
                FlashPositionCard? card = TryBuildFromCourseLine(course, line, seenKeys);
                if (card is null) continue;
                if (isLearned) learnedCards.Add(card);
                else starterCards.Add(card);
            }
        }

        // 3) Rich ECO encyclopedia lines as additional recall variety
        foreach (EcoOpeningLine eco in EcoOpeningsData.All)
        {
            if (TryBuildFromEco(eco, seenKeys) is { } card)
                starterCards.Add(card);
        }

        var deck = new List<FlashPositionCard>(Math.Min(maxCards, learnedCards.Count + starterCards.Count));
        foreach (FlashPositionCard c in learnedCards)
        {
            if (deck.Count >= maxCards) break;
            deck.Add(c);
        }
        foreach (FlashPositionCard c in starterCards)
        {
            if (deck.Count >= maxCards) break;
            deck.Add(c);
        }
        return deck;
    }

    private static FlashPositionCard? TryBuildFromCourseLine(
        OpeningCourse course,
        OpeningLine line,
        HashSet<string> seenKeys)
    {
        ChessPosition pos = ChessPosition.Initial();
        OpeningStep? targetStep = null;
        ChessPosition? targetBefore = null;

        for (int i = 0; i < line.Steps.Count; i++)
        {
            OpeningStep st = line.Steps[i];
            if (!ChessMove.TryParseUci(st.Uci, out ChessMove mv) || !pos.IsLegal(mv))
                return null;

            if (pos.SideToMove == course.PlayerSide)
            {
                // Pick the critical deep player step (3rd ply or last player move)
                targetStep = st;
                targetBefore = pos;
            }
            pos = pos.PlayUnchecked(mv);
        }

        if (targetStep is null || targetBefore is null)
            return null;

        ChessMove targetMove = ChessMove.ParseUci(targetStep.Uci);
        string fen = targetBefore.ToFen();
        string sig = $"{fen}|{targetStep.Uci}";
        if (!seenKeys.Add(sig)) return null;

        return new FlashPositionCard(
            Id: $"flash_{line.Id}",
            SourceTitleAr: $"{course.NameAr} • {line.NameAr}",
            SourceTitleEn: $"{course.NameEn} • {line.NameEn}",
            Fen: fen,
            PlayerSide: course.PlayerSide,
            ExpectedUci: targetStep.Uci,
            ExpectedSan: targetBefore.ToSan(targetMove),
            HintAr: targetStep.ExplanationAr,
            HintEn: targetStep.ExplanationEn);
    }

    private static FlashPositionCard? TryBuildFromEco(
        EcoOpeningLine eco,
        HashSet<string> seenKeys)
    {
        ChessPosition pos = ChessPosition.Initial();
        string? targetUci = null;
        ChessPosition? targetBefore = null;

        foreach (string uci in eco.MovesUci)
        {
            if (!ChessMove.TryParseUci(uci, out ChessMove mv) || !pos.IsLegal(mv))
                return null;

            if (pos.SideToMove == eco.PlayerSide)
            {
                targetUci = uci;
                targetBefore = pos;
            }
            pos = pos.PlayUnchecked(mv);
        }

        if (targetUci is null || targetBefore is null)
            return null;

        ChessMove targetMove = ChessMove.ParseUci(targetUci);
        string fen = targetBefore.ToFen();
        string sig = $"{fen}|{targetUci}";
        if (!seenKeys.Add(sig)) return null;

        return new FlashPositionCard(
            Id: $"flash_eco_{eco.Id}",
            SourceTitleAr: $"{eco.Eco} • {eco.NameAr}",
            SourceTitleEn: $"{eco.Eco} • {eco.NameEn}",
            Fen: fen,
            PlayerSide: eco.PlayerSide,
            ExpectedUci: targetUci,
            ExpectedSan: targetBefore.ToSan(targetMove),
            HintAr: eco.IdeaAr,
            HintEn: eco.IdeaEn);
    }
}
