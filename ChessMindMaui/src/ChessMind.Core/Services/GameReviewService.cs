using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public enum MoveClassification
{
    Brilliant,
    Best,
    Book,
    Good,
    Inaccuracy,
    Mistake,
    Blunder,
}

public static class MoveClassificationExtensions
{
    public static string Key(this MoveClassification cls) => cls switch
    {
        MoveClassification.Brilliant => "brilliant",
        MoveClassification.Best => "best",
        MoveClassification.Book => "book",
        MoveClassification.Good => "good",
        MoveClassification.Inaccuracy => "inaccuracy",
        MoveClassification.Mistake => "mistake",
        MoveClassification.Blunder => "blunder",
        _ => "good",
    };

    public static string Symbol(this MoveClassification cls) => cls switch
    {
        MoveClassification.Brilliant => "!!",
        MoveClassification.Best => "★",
        MoveClassification.Book => "B",
        MoveClassification.Good => "✓",
        MoveClassification.Inaccuracy => "?!",
        MoveClassification.Mistake => "?",
        MoveClassification.Blunder => "??",
        _ => "✓",
    };

    public static string HexColor(this MoveClassification cls) => cls switch
    {
        MoveClassification.Brilliant => "#40A9FF",
        MoveClassification.Best => "#52C41A",
        MoveClassification.Book => "#9254DE",
        MoveClassification.Good => "#73D13D",
        MoveClassification.Inaccuracy => "#FFA940",
        MoveClassification.Mistake => "#FF7A45",
        MoveClassification.Blunder => "#FF3546",
        _ => "#73D13D",
    };
}

public sealed record AnalyzedMove(
    int Ply,
    string San,
    string Uci,
    ChessMove Move,
    string FenBefore,
    string FenAfter,
    Side MoverSide,
    EngineEvaluation EvalBefore,
    EngineEvaluation EvalAfter,
    string? BestMoveUci,
    int CentipawnLoss,
    MoveClassification Classification);

public sealed record SideMoveStats(
    int Brilliant,
    int Best,
    int Book,
    int Good,
    int Inaccuracy,
    int Mistake,
    int Blunder,
    int EstimatedPerformanceElo);

public sealed record GameReviewReport(
    string WhiteName,
    string BlackName,
    string Result,
    string InitialFen,
    EngineEvaluation InitialEval,
    IReadOnlyList<AnalyzedMove> Moves,
    double WhiteAccuracy,
    double BlackAccuracy,
    double WhiteOpeningAccuracy = 0,
    double WhiteMiddlegameAccuracy = 0,
    double WhiteEndgameAccuracy = 0,
    double BlackOpeningAccuracy = 0,
    double BlackMiddlegameAccuracy = 0,
    double BlackEndgameAccuracy = 0,
    int? FirstTheoryDeviationPly = null,
    string? FirstTheoryDeviationExpectedUci = null,
    string? FirstTheoryDeviationLineName = null)
{
    public int CountFor(Side side, MoveClassification cls) =>
        Moves.Count(m => m.MoverSide == side && m.Classification == cls);
}

public static class GameReviewService
{
    public static async Task<GameReviewReport> AnalyzePgnAsync(
        string pgn,
        ChessAiEngine engine,
        int depth = 3,
        int timePerMoveMs = 140,
        IProgress<(int Done, int Total)>? progress = null,
        CancellationToken ct = default,
        IReadOnlyDictionary<string, string>? customRepertoireMoves = null)
    {
        ArgumentNullException.ThrowIfNull(engine);

        var parsed = PgnParser.Parse(pgn)
            ?? throw new FormatException("invalid_pgn");

        int totalSteps = parsed.Plies.Count + 1;
        progress?.Report((0, totalSteps));

        var initialEval = await engine.EvaluateAsync(parsed.InitialFen, depth, timePerMoveMs, ct);
        progress?.Report((1, totalSteps));

        var analyzedMoves = new List<AnalyzedMove>(parsed.Plies.Count);
        var whiteAccuracies = new List<double>();
        var blackAccuracies = new List<double>();
        var whiteOpeningAcc = new List<double>();
        var whiteMiddleAcc = new List<double>();
        var whiteEndAcc = new List<double>();
        var blackOpeningAcc = new List<double>();
        var blackMiddleAcc = new List<double>();
        var blackEndAcc = new List<double>();

        bool isStandardStart = parsed.InitialFen == ChessPosition.InitialFen;
        var prevEval = initialEval;

        // Track theory lines matching from move 1 to spot first harmful deviation.
        var activeLines = isStandardStart
            ? OpeningsData.All.SelectMany(c => c.Lines.Select(l => (Course: c, Line: l))).ToList()
            : [];
        int? deviationPly = null;
        string? deviationExpectedUci = null;
        string? deviationLineName = null;

        for (int i = 0; i < parsed.Plies.Count; i++)
        {
            ct.ThrowIfCancellationRequested();

            var ply = parsed.Plies[i];
            var evalAfter = await engine.EvaluateAsync(ply.FenAfter, depth, timePerMoveMs, ct);

            int evalBeforeWhite = prevEval.EffectiveCentipawns();
            int evalAfterWhite = evalAfter.EffectiveCentipawns();

            int rawCpl = ply.Mover == Side.White
                ? evalBeforeWhite - evalAfterWhite
                : evalAfterWhite - evalBeforeWhite;
            int cpl = Math.Max(0, rawCpl);

            double winBeforePct = MoverWinPercent(prevEval, ply.Mover);
            double winAfterPct = MoverWinPercent(evalAfter, ply.Mover);
            double winDrop = Math.Max(0.0, winBeforePct - winAfterPct);

            double moveAccuracy = Math.Clamp(
                (103.1668 * Math.Exp(-0.04354 * winDrop)) - 3.1669,
                0.0,
                100.0);

            if (ply.Mover == Side.White)
                whiteAccuracies.Add(moveAccuracy);
            else
                blackAccuracies.Add(moveAccuracy);

            int nonPawnPieces = CountNonPawnPieces(ply.FenBefore);
            if (i < 16)
            {
                if (ply.Mover == Side.White) whiteOpeningAcc.Add(moveAccuracy);
                else blackOpeningAcc.Add(moveAccuracy);
            }
            else if (nonPawnPieces > 6 && i < 52)
            {
                if (ply.Mover == Side.White) whiteMiddleAcc.Add(moveAccuracy);
                else blackMiddleAcc.Add(moveAccuracy);
            }
            else
            {
                if (ply.Mover == Side.White) whiteEndAcc.Add(moveAccuracy);
                else blackEndAcc.Add(moveAccuracy);
            }

            if (deviationPly is null && i <= 14)
            {
                string? customExpected = null;
                if (customRepertoireMoves is not null)
                {
                    string boardKey = PositionKey(ply.FenBefore);
                    customRepertoireMoves.TryGetValue(boardKey, out customExpected);
                }

                if (!string.IsNullOrWhiteSpace(customExpected) &&
                    !string.Equals(customExpected, ply.Uci, StringComparison.OrdinalIgnoreCase) &&
                    cpl >= 55)
                {
                    deviationPly = i + 1;
                    deviationExpectedUci = customExpected;
                    deviationLineName = "Your Custom Repertoire";
                }
                else if (activeLines.Count > 0)
                {
                    var stillMatching = activeLines
                        .Where(x => i < x.Line.Steps.Count &&
                                    string.Equals(x.Line.Steps[i].Uci, ply.Uci, StringComparison.OrdinalIgnoreCase))
                        .ToList();
                    if (stillMatching.Count > 0)
                    {
                        activeLines = stillMatching;
                    }
                    else
                    {
                        var candidate = activeLines.FirstOrDefault(x => i < x.Line.Steps.Count && x.Course.PlayerSide == ply.Mover);
                        if (candidate.Line is not null && cpl >= 55)
                        {
                            deviationPly = i + 1;
                            deviationExpectedUci = candidate.Line.Steps[i].Uci;
                            deviationLineName = candidate.Line.NameEn;
                        }
                        activeLines.Clear();
                    }
                }
            }

            var classification = ClassifyMove(
                plyIndex: i,
                ply: ply,
                evalBefore: prevEval,
                evalAfter: evalAfter,
                cpl: cpl,
                winDrop: winDrop,
                isStandardStart: isStandardStart);

            analyzedMoves.Add(new AnalyzedMove(
                Ply: i + 1,
                San: ply.San,
                Uci: ply.Uci,
                Move: ply.Move,
                FenBefore: ply.FenBefore,
                FenAfter: ply.FenAfter,
                MoverSide: ply.Mover,
                EvalBefore: prevEval,
                EvalAfter: evalAfter,
                BestMoveUci: prevEval.BestMoveUci,
                CentipawnLoss: cpl,
                Classification: classification));

            prevEval = evalAfter;
            progress?.Report((i + 2, totalSteps));
        }

        double whiteAvg = Math.Clamp(whiteAccuracies.Count > 0 ? whiteAccuracies.Average() : 100.0, 0.0, 100.0);
        double blackAvg = Math.Clamp(blackAccuracies.Count > 0 ? blackAccuracies.Average() : 100.0, 0.0, 100.0);

        return new GameReviewReport(
            WhiteName: parsed.White,
            BlackName: parsed.Black,
            Result: parsed.Result,
            InitialFen: parsed.InitialFen,
            InitialEval: initialEval,
            Moves: analyzedMoves,
            WhiteAccuracy: whiteAvg,
            BlackAccuracy: blackAvg,
            WhiteOpeningAccuracy: whiteOpeningAcc.Count > 0 ? Math.Clamp(whiteOpeningAcc.Average(), 0.0, 100.0) : whiteAvg,
            WhiteMiddlegameAccuracy: whiteMiddleAcc.Count > 0 ? Math.Clamp(whiteMiddleAcc.Average(), 0.0, 100.0) : whiteAvg,
            WhiteEndgameAccuracy: whiteEndAcc.Count > 0 ? Math.Clamp(whiteEndAcc.Average(), 0.0, 100.0) : whiteAvg,
            BlackOpeningAccuracy: blackOpeningAcc.Count > 0 ? Math.Clamp(blackOpeningAcc.Average(), 0.0, 100.0) : blackAvg,
            BlackMiddlegameAccuracy: blackMiddleAcc.Count > 0 ? Math.Clamp(blackMiddleAcc.Average(), 0.0, 100.0) : blackAvg,
            BlackEndgameAccuracy: blackEndAcc.Count > 0 ? Math.Clamp(blackEndAcc.Average(), 0.0, 100.0) : blackAvg,
            FirstTheoryDeviationPly: deviationPly,
            FirstTheoryDeviationExpectedUci: deviationExpectedUci,
            FirstTheoryDeviationLineName: deviationLineName);
    }

    private static int CountNonPawnPieces(string fen)
    {
        int space = fen.IndexOf(' ');
        string board = space > 0 ? fen[..space] : fen;
        int count = 0;
        foreach (char c in board)
        {
            if (c is 'N' or 'B' or 'R' or 'Q' or 'n' or 'b' or 'r' or 'q')
                count++;
        }
        return count;
    }

    private static string PositionKey(string fen)
    {
        string[] parts = fen.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return parts.Length >= 2 ? $"{parts[0]} {parts[1]}" : fen;
    }

    private static double MoverWinPercent(EngineEvaluation eval, Side mover)
    {
        double whiteWinProb = eval.WhiteWinProbability();
        double moverProb = mover == Side.White ? whiteWinProb : (1.0 - whiteWinProb);
        return moverProb * 100.0;
    }

    private static MoveClassification ClassifyMove(
        int plyIndex,
        PgnPly ply,
        EngineEvaluation evalBefore,
        EngineEvaluation evalAfter,
        int cpl,
        double winDrop,
        bool isStandardStart)
    {
        bool isBestMove = !string.IsNullOrEmpty(evalBefore.BestMoveUci) &&
                          string.Equals(ply.Uci, evalBefore.BestMoveUci, StringComparison.OrdinalIgnoreCase);

        bool deliveredMate = ply.San.EndsWith('#');
        if (deliveredMate)
        {
            return IsSacrificeMove(ply) ? MoveClassification.Brilliant : MoveClassification.Best;
        }

        // Missed or walked into forced mate against mover
        int moverEvalAfter = ply.Mover == Side.White
            ? evalAfter.EffectiveCentipawns()
            : -evalAfter.EffectiveCentipawns();

        if (evalAfter.MateIn is { } mateAfter)
        {
            bool mateAgainstMover = (ply.Mover == Side.White && mateAfter < 0) ||
                                    (ply.Mover == Side.Black && mateAfter > 0);
            if (mateAgainstMover && cpl > 150)
                return MoveClassification.Blunder;
        }

        if (isStandardStart && plyIndex < 6 && cpl <= 25 && winDrop <= 3.0 && IsOpeningBookMove(plyIndex, ply.Uci))
        {
            return MoveClassification.Book;
        }

        if ((isBestMove || cpl <= 10) && plyIndex >= 6 && moverEvalAfter >= -50 && IsSacrificeMove(ply))
        {
            return MoveClassification.Brilliant;
        }

        if (isBestMove || (cpl <= 10 && winDrop <= 1.5))
            return MoveClassification.Best;

        if (cpl <= 45 && winDrop <= 5.0)
            return MoveClassification.Good;

        if (cpl <= 100 && winDrop <= 10.0)
            return MoveClassification.Inaccuracy;

        if (cpl <= 220 && winDrop <= 20.0)
            return MoveClassification.Mistake;

        return MoveClassification.Blunder;
    }

    private static bool IsOpeningBookMove(int plyIndex, string uci)
    {
        foreach (var course in OpeningsData.All)
        {
            foreach (var line in course.Lines)
            {
                if (plyIndex < line.Steps.Count &&
                    string.Equals(line.Steps[plyIndex].Uci, uci, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
        }
        return plyIndex < 4;
    }

    private static bool IsSacrificeMove(PgnPly ply)
    {
        var before = ChessPosition.FromFen(ply.FenBefore);
        var movingPiece = before.PieceAt(ply.Move.From);
        if (movingPiece is null || movingPiece.Value.Role is PieceRole.Pawn or PieceRole.King)
            return false;

        var after = ChessPosition.FromFen(ply.FenAfter);
        if (!after.IsSquareAttacked(ply.Move.To, ply.Mover.Opposite()))
            return false;

        var capturedPiece = before.PieceAt(ply.Move.To);
        int movingVal = PieceValue(movingPiece.Value.Role);
        int capturedVal = capturedPiece is null ? 0 : PieceValue(capturedPiece.Value.Role);
        return movingVal - capturedVal >= 200;
    }

    private static int PieceValue(PieceRole role) => role switch
    {
        PieceRole.Pawn => 100,
        PieceRole.Knight => 320,
        PieceRole.Bishop => 330,
        PieceRole.Rook => 500,
        PieceRole.Queen => 900,
        _ => 0,
    };

    public static SideMoveStats ComputeSideStats(GameReviewReport report, Side side)
    {
        ArgumentNullException.ThrowIfNull(report);

        int brilliant = 0, best = 0, book = 0, good = 0, inaccuracy = 0, mistake = 0, blunder = 0;
        foreach (AnalyzedMove m in report.Moves)
        {
            if (m.MoverSide != side) continue;
            switch (m.Classification)
            {
                case MoveClassification.Brilliant: brilliant++; break;
                case MoveClassification.Best: best++; break;
                case MoveClassification.Book: book++; break;
                case MoveClassification.Good: good++; break;
                case MoveClassification.Inaccuracy: inaccuracy++; break;
                case MoveClassification.Mistake: mistake++; break;
                case MoveClassification.Blunder: blunder++; break;
            }
        }

        double acc = side == Side.White ? report.WhiteAccuracy : report.BlackAccuracy;
        int perfElo = Math.Clamp((int)Math.Round(400.0 + acc * 22.0), 400, 2650);
        return new SideMoveStats(brilliant, best, book, good, inaccuracy, mistake, blunder, perfElo);
    }
}
