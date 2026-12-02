using ChessMind.Core.Chess;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public enum PlayoutChallengeMode
{
    FreeCoach = 0,
    PlayWithAdvantage = 1,
    EqualPosition = 2,
    SurviveDraw25 = 3,
}

public sealed record PlayoutChallengePreset(
    PlayoutChallengeMode Mode,
    string TitleAr,
    string TitleEn,
    string GoalAr,
    string GoalEn,
    string Fen,
    Side PlayerSide,
    int SurviveMovesTarget = 0)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string Goal(bool isArabic) => isArabic ? GoalAr : GoalEn;
}

public sealed record RefutationStep(
    ChessMove Move,
    string San,
    string FenAfter,
    Side MoverSide);

/// <summary>
/// Powers Lotus Pro Playout modes (Advantage / Equal / Survive 25) and
/// interactive "Show Why" engine refutation sequences after a mistake.
/// </summary>
public static class PlayoutAdvisor
{
    public static IReadOnlyList<PlayoutChallengePreset> Presets { get; } =
    [
        new(
            PlayoutChallengeMode.FreeCoach,
            "حُر مع المدرب",
            "Coach Free Playout",
            "العب الموقف بحرية وسيراقب المدرب نقلاتك فوراً.",
            "Play freely with live coach oversight and blunder detection.",
            ChessPosition.InitialFen,
            Side.White),

        new(
            PlayoutChallengeMode.PlayWithAdvantage,
            "اللعب بميزة (تحويل الفوز)",
            "Play with Advantage",
            "تتقدّم بجودة كاملة (+2.5) — بسّط القطع وحوّل الأفضلية لفوز نظيف.",
            "Convert a clean extra exchange against best engine resistance.",
            "2r2rk1/pp2ppbp/3p2p1/3P4/4P3/2N2N2/PP3PPP/R2QR1K1 w - - 0 15",
            Side.White),

        new(
            PlayoutChallengeMode.EqualPosition,
            "موقف متعادل ديناميكي",
            "Equal Middlegame Battle",
            "موقف متوازن تماماً (~0.0) — تفوّق استراتيجياً بالقطع النشطة.",
            "Play a balanced middlegame without dropping tactical precision.",
            "r1bq1rk1/pp1nbppp/2p1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 w - - 4 8",
            Side.White),

        new(
            PlayoutChallengeMode.SurviveDraw25,
            "صمود التعادل 25 نقلة",
            "Survive 25 Moves (Draw)",
            "أنت تدافع في نهاية رخ بيدق أقل — اصمد لـ 25 نقلة أو حقق التعادل!",
            "Defend a tricky rook endgame down a pawn and survive 25 moves!",
            "8/8/4k3/4p3/8/4K3/r7/5R2 b - - 0 1",
            Side.Black,
            SurviveMovesTarget: 25),
    ];

    public static async Task<IReadOnlyList<RefutationStep>> ComputeRefutationLineAsync(
        ChessAiEngine engine,
        ChessPosition posAfterMistake,
        int maxPlies = 4,
        CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(engine);
        ArgumentNullException.ThrowIfNull(posAfterMistake);

        var steps = new List<RefutationStep>(maxPlies);
        ChessPosition cur = posAfterMistake;

        for (int i = 0; i < maxPlies && !cur.IsGameOver; i++)
        {
            ct.ThrowIfCancellationRequested();
            EngineEvaluation eval = await engine.EvaluateAsync(cur.ToFen(), maxDepth: 3, timeBudgetMs: 110, ct);

            ChessMove? nextMove = null;
            if (!string.IsNullOrWhiteSpace(eval.BestMoveUci))
            {
                ChessMove parsed = ChessMove.ParseUci(eval.BestMoveUci);
                if (cur.IsLegal(parsed)) nextMove = parsed;
            }
            nextMove ??= cur.GetLegalMoves().FirstOrDefault();
            if (nextMove is not { } mv) break;

            string san = cur.ToSan(mv);
            Side mover = cur.SideToMove;
            cur = cur.Play(mv);
            steps.Add(new RefutationStep(mv, san, cur.ToFen(), mover));
        }

        return steps;
    }
}
