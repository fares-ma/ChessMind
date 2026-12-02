using ChessMind.Core.Chess;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public enum SwitchMoveVerdict
{
    GoodAlternative,
    SlightMistake,
    Blunder,
}

public sealed record CustomMoveChoice(
    string FenKey,
    string ChosenUci,
    string ChosenSan,
    string OriginalUci,
    string CourseId,
    string SavedAtIso);

public sealed record SwitchMoveEvaluation(
    SwitchMoveVerdict Verdict,
    string PlayedSan,
    string RecommendedSan,
    int CentipawnDiff,
    string MessageAr,
    string MessageEn)
{
    public string Message(bool isArabic) => isArabic ? MessageAr : MessageEn;
}

/// <summary>
/// Evaluates custom player opening alternatives ("Adopt New / Switch Move")
/// against the course's recommended line using the live Bitboard engine.
/// </summary>
public static class RepertoireService
{
    public static string NormalizeFenKey(string fen)
    {
        if (string.IsNullOrWhiteSpace(fen)) return string.Empty;
        string[] parts = fen.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return parts.Length >= 2 ? $"{parts[0]} {parts[1]}" : fen.Trim();
    }

    public static async Task<SwitchMoveEvaluation> EvaluateSwitchCandidateAsync(
        ChessAiEngine engine,
        ChessPosition pos,
        string recommendedUci,
        string userUci,
        CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(engine);
        ArgumentNullException.ThrowIfNull(pos);

        ChessMove recMove = ChessMove.ParseUci(recommendedUci);
        ChessMove usrMove = ChessMove.ParseUci(userUci);

        string recSan = pos.IsLegal(recMove) ? pos.ToSan(recMove) : recommendedUci;
        string usrSan = pos.IsLegal(usrMove) ? pos.ToSan(usrMove) : userUci;

        if (!pos.IsLegal(usrMove))
        {
            return new SwitchMoveEvaluation(
                SwitchMoveVerdict.Blunder,
                usrSan,
                recSan,
                999,
                $"النقلة {usrSan} غير قانونية في هذا الموقف.",
                $"{usrSan} is not a legal move here.");
        }

        ChessPosition recAfter = pos.Play(recMove);
        ChessPosition usrAfter = pos.Play(usrMove);

        var recEvalTask = engine.EvaluateAsync(recAfter.ToFen(), maxDepth: 3, timeBudgetMs: 140, ct);
        var usrEvalTask = engine.EvaluateAsync(usrAfter.ToFen(), maxDepth: 3, timeBudgetMs: 140, ct);
        await Task.WhenAll(recEvalTask, usrEvalTask);

        int recWhite = recEvalTask.Result.EffectiveCentipawns();
        int usrWhite = usrEvalTask.Result.EffectiveCentipawns();

        // Difference from the mover's perspective (>= 0 means user lost cp vs recommended)
        int diff = pos.SideToMove == Side.White
            ? recWhite - usrWhite
            : usrWhite - recWhite;

        if (diff <= 45)
        {
            return new SwitchMoveEvaluation(
                SwitchMoveVerdict.GoodAlternative,
                usrSan,
                recSan,
                Math.Max(0, diff),
                $"النقلة {usrSan} بديل قوي ومقارب لـ {recSan}! هل تريد اعتمادها في خطتك الخاصة؟",
                $"{usrSan} is a solid alternative to {recSan}! Adopt it in your custom repertoire?");
        }

        if (diff <= 130)
        {
            return new SwitchMoveEvaluation(
                SwitchMoveVerdict.SlightMistake,
                usrSan,
                recSan,
                diff,
                $"نوصي بـ {recSan}، بينما {usrSan} تضعف الأفضلية قليلاً (-{diff / 100.0:F1} بيدق). هل تفضّل اعتمادها رغم ذلك؟",
                $"We recommend {recSan}. {usrSan} gives up a slight edge (-{diff / 100.0:F1}). Still switch?");
        }

        return new SwitchMoveEvaluation(
            SwitchMoveVerdict.Blunder,
            usrSan,
            recSan,
            diff,
            $"{usrSan} خطأ تكتيكي مؤثر (-{diff / 100.0:F1} بيدق). النقلة الأفضل بكثير هي {recSan}.",
            $"{usrSan} is a clear mistake (-{diff / 100.0:F1}). {recSan} is much stronger.");
    }
}
