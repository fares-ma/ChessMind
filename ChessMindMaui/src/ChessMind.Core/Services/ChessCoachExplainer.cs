using ChessMind.Core.Chess;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public sealed record CoachBoardArrow(Square From, Square To, bool IsWarning);

public sealed record CoachBoardHighlight(Square Square, bool IsDanger);

public sealed record MoveCoachExplanation(
    string HeadlineAr,
    string HeadlineEn,
    string SummaryAr,
    string SummaryEn,
    IReadOnlyList<string> ConceptTags,
    string? RecommendedUci,
    IReadOnlyList<CoachBoardArrow> Arrows,
    IReadOnlyList<CoachBoardHighlight> Highlights);

/// <summary>
/// Deterministic offline chess coach modeled after Lotus Chess's move explainer:
/// inspects forks, hanging pieces, missed mates, king safety, opening book/master frequencies,
/// and endgame king activity directly on ChessPosition + engine evaluations.
/// </summary>
public static class ChessCoachExplainer
{
    public static MoveCoachExplanation ExplainAnalyzedMove(
        AnalyzedMove move,
        OpeningMasterMove? bestMasterMove = null,
        long? masterPositionGames = null)
    {
        ChessPosition before = ChessPosition.FromFen(move.FenBefore);
        ChessPosition afterPlayed = ChessPosition.FromFen(move.FenAfter);
        ChessMove playedMove = move.Move;
        ChessMove? bestMove = !string.IsNullOrWhiteSpace(move.BestMoveUci) && ChessMove.TryParseUci(move.BestMoveUci, out ChessMove bm)
            ? bm
            : null;

        List<string> tags = [];
        List<CoachBoardArrow> arrows = [];
        List<CoachBoardHighlight> highlights = [];
        List<string> notesAr = [];
        List<string> notesEn = [];

        Side moverSide = before.SideToMove;
        Side oppSide = moverSide.Opposite();

        bool isSevereError = move.Classification is MoveClassification.Blunder or MoveClassification.Mistake or MoveClassification.Inaccuracy;

        if (bestMove is { } best && best.Uci != playedMove.Uci)
            arrows.Add(new CoachBoardArrow(best.From, best.To, IsWarning: false));
        else
            arrows.Add(new CoachBoardArrow(playedMove.From, playedMove.To, IsWarning: isSevereError));

        // 1) Opening Book / Master Human Statistics
        if (move.Classification == MoveClassification.Book)
        {
            tags.Add("opening_book");
            string statsAr = bestMasterMove is not null && masterPositionGames is > 0
                ? $" (لُعبت {(int)Math.Round(100.0 * bestMasterMove.TotalGames / masterPositionGames.Value)}% في أدوار اللاعبين)"
                : string.Empty;
            string statsEn = bestMasterMove is not null && masterPositionGames is > 0
                ? $" (played in {(int)Math.Round(100.0 * bestMasterMove.TotalGames / masterPositionGames.Value)}% of reference games)"
                : string.Empty;

            notesAr.Add($"نقلة افتتاحية معتمدة تحافظ على توازن الانتشار والسيطرة على الوسط{statsAr}.");
            notesEn.Add($"Solid theoretical book move keeping piece development and center control harmonious{statsEn}.");
        }

        // 2) Missed immediate checkmate or walked into mate
        if (move.EvalBefore.MateIn is { } mateBefore &&
            ((moverSide == Side.White && mateBefore > 0) || (moverSide == Side.Black && mateBefore < 0)) &&
            isSevereError)
        {
            tags.Add("missed_mate");
            notesAr.Add($"فوّتَّ إجبار كش مات! النقلة الأدق كانت {FormatMoveShort(before, bestMove)}.");
            notesEn.Add($"Missed a forced checkmate! The winning move was {FormatMoveShort(before, bestMove)}.");
        }
        else if (move.EvalAfter.MateIn is { } mateAfter &&
                 ((moverSide == Side.White && mateAfter < 0) || (moverSide == Side.Black && mateAfter > 0)))
        {
            tags.Add("walked_into_mate");
            notesAr.Add("هذه النقلة تفتح للخصم طريقاً إجبارياً إلى كش مات — فحص الكشّات قبل اللعب ضروري.");
            notesEn.Add("This allows a forced checkmate against your king — always check forcing checks first.");
        }

        // 3) Hanging piece left unprotected after player's move
        if (isSevereError)
        {
            (Square sq, Piece piece)? hung = FindHighestHangingPiece(afterPlayed, moverSide);
            if (hung is { } h)
            {
                tags.Add("hanging_piece");
                highlights.Add(new CoachBoardHighlight(h.sq, IsDanger: true));
                notesAr.Add($"تركت {PieceNameAr(h.piece.Role)} على {h.sq.Algebraic} معرضاً للأخذ بدون حماية كافية.");
                notesEn.Add($"Left your {PieceNameEn(h.piece.Role)} on {h.sq.Algebraic} undefended or under-defended.");
            }
        }

        // 4) Best move / tactical motif detection
        if (bestMove is { } candidateBest &&
            (move.Classification is MoveClassification.Brilliant or MoveClassification.Best || isSevereError))
        {
            ChessPosition afterBest = before.IsLegal(candidateBest) ? before.PlayUnchecked(candidateBest) : before;

            List<(Square Sq, Piece Piece)> forked = DetectForkTargets(afterBest, candidateBest.To, moverSide);
            if (forked.Count >= 2)
            {
                tags.Add("fork");
                Piece? movedPiece = afterBest.PieceAt(candidateBest.To);
                highlights.Add(new CoachBoardHighlight(candidateBest.To, IsDanger: false));
                if (isSevereError)
                {
                    notesAr.Add($"النقلة الأقوى {FormatMoveShort(before, candidateBest)} كانت تصنع شوكة بالـ{PieceNameAr(movedPiece?.Role ?? PieceRole.Knight)} على {string.Join(" و", forked.Select(f => PieceNameAr(f.Piece.Role)))}.");
                    notesEn.Add($"{FormatMoveShort(before, candidateBest)} created a {PieceNameEn(movedPiece?.Role ?? PieceRole.Knight)} fork hitting {string.Join(" and ", forked.Select(f => PieceNameEn(f.Piece.Role)))}.");
                }
                else
                {
                    notesAr.Add($"تضرب هذه النقلة هدفين في آنٍ واحد ({string.Join(" و", forked.Select(f => PieceNameAr(f.Piece.Role)))}) عبر شوكة نظيفة.");
                    notesEn.Add($"Clean tactical fork hitting both {string.Join(" and ", forked.Select(f => PieceNameEn(f.Piece.Role)))} simultaneously.");
                }
            }
            else if (before.PieceAt(candidateBest.To) is { } captured && captured.Side == oppSide)
            {
                int capVal = PieceValue(captured.Role);
                int attVal = PieceValue(before.PieceAt(candidateBest.From)?.Role ?? PieceRole.Pawn);
                int defenders = CountAttackers(afterBest, candidateBest.To, oppSide);
                if (capVal >= 300 && (defenders == 0 || capVal > attVal))
                {
                    tags.Add("winning_capture");
                    notesAr.Add(isSevereError
                        ? $"فوّتَّ أخذ {PieceNameAr(captured.Role)} المعلّق على {candidateBest.To.Algebraic} عبر {FormatMoveShort(before, candidateBest)}."
                        : $"تستغل وجود {PieceNameAr(captured.Role)} بدون حماية كافية على {candidateBest.To.Algebraic}.");
                    notesEn.Add(isSevereError
                        ? $"Missed winning the undefended {PieceNameEn(captured.Role)} on {candidateBest.To.Algebraic} with {FormatMoveShort(before, candidateBest)}."
                        : $"Captures the vulnerable {PieceNameEn(captured.Role)} on {candidateBest.To.Algebraic} cleanly.");
                }
            }

            if (afterBest.IsCheck)
            {
                tags.Add("forcing_check");
                if (notesAr.Count == 0)
                {
                    notesAr.Add("نقلة إلزامية مع كش لملك الخصم تنتزع المبادرة.");
                    notesEn.Add("Forcing check that seizes the initiative and restricts the opponent's replies.");
                }
            }
        }

        // 5) Opponent refutation arrow if available in EvalAfter PV
        IReadOnlyList<string> refutationPv = move.EvalAfter.PrincipalVariation;
        if (isSevereError && refutationPv.Count > 0 && ChessMove.TryParseUci(refutationPv[0], out ChessMove refMove))
        {
            arrows.Add(new CoachBoardArrow(refMove.From, refMove.To, IsWarning: true));
        }

        // 6) Positional / phase fallback
        if (notesAr.Count == 0)
        {
            int plyMoveNumber = before.FullMoveNumber;
            int totalMaterial = CountNonKingMaterial(before);

            if (isSevereError)
            {
                string bestLabel = bestMove is { } b ? FormatMoveShort(before, b) : "النقلة البديلة";
                notesAr.Add($"تمنح الخصم أفضليّة تُقدّر بنحو {Math.Round(move.CentipawnLoss / 100.0, 1):0.0} بيدق؛ الأفضل كان {bestLabel} لتأمين القطع والضغط على الوسط.");
                notesEn.Add($"Drops roughly {Math.Round(move.CentipawnLoss / 100.0, 1):0.0} pawns of advantage; {bestLabel} kept your pieces safer and more active.");
            }
            else if (plyMoveNumber <= 12)
            {
                tags.Add("development");
                bool castled = before.PieceAt(playedMove.From)?.Role == PieceRole.King &&
                               Math.Abs(playedMove.To.File - playedMove.From.File) == 2;
                if (castled)
                {
                    tags.Add("king_safety");
                    notesAr.Add("تبييت ممتاز يُؤمّن الملك ويربط الرخين قبل اشتعال وسط الدور.");
                    notesEn.Add("Timely castling secures your King and activates the Rook cleanly.");
                }
                else
                {
                    notesAr.Add("نقلة منتجة تحسّن انتشار القطع والسيطرة على المربعات المركزية.");
                    notesEn.Add("Healthy developing move improving piece activity and central presence.");
                }
            }
            else if (totalMaterial <= 2400)
            {
                tags.Add("endgame_technique");
                notesAr.Add("في النهايات تنشيط الملك ودفع البيادق الحرة هما مفتاح الحسم.");
                notesEn.Add("In the endgame, activating the King and pushing passed pawns decide the outcome.");
            }
            else
            {
                tags.Add("positional_control");
                notesAr.Add("تحافظ على التماسك التكتيكي وتنسّق قطعك على المربعات الحيوية.");
                notesEn.Add("Maintains solid piece coordination and controls key squares.");
            }
        }

        (string headAr, string headEn) = BuildHeadline(move.Classification, tags);
        return new MoveCoachExplanation(
            HeadlineAr: headAr,
            HeadlineEn: headEn,
            SummaryAr: string.Join(" ", notesAr),
            SummaryEn: string.Join(" ", notesEn),
            ConceptTags: tags.Distinct(StringComparer.Ordinal).ToArray(),
            RecommendedUci: bestMove?.Uci ?? playedMove.Uci,
            Arrows: arrows,
            Highlights: highlights);
    }

    private static (string Ar, string En) BuildHeadline(MoveClassification c, IReadOnlyList<string> tags) => c switch
    {
        MoveClassification.Brilliant => ("نقلة بارعة تستغل تكتيكاً عميقاً!", "Brilliant Tactical Strike!"),
        MoveClassification.Book => ("من كتاب الافتتاحيات النظري", "Opening Theory Book Move"),
        MoveClassification.Best => ("أفضل نقلة في الوضعية", "Best Engine Choice"),
        MoveClassification.Good => ("نقلة جيدة ومتوازنة", "Good Solid Continuation"),
        MoveClassification.Inaccuracy => ("عدم دقة بسيط — هناك خيار أنشط", "Inaccuracy — Stronger Plan Exists"),
        MoveClassification.Mistake when tags.Contains("fork") => ("خطأ: فوّتَّ شوكة أو هجوماً مزدوجاً", "Mistake: Missed Tactical Fork"),
        MoveClassification.Mistake => ("خطأ يُفقدك زمام المبادرة", "Mistake — Loses Initiative"),
        MoveClassification.Blunder when tags.Contains("hanging_piece") => ("خطأ فادح: قطعة معلّقة بدون حماية!", "Blunder: Left a Piece Hanging!"),
        MoveClassification.Blunder when tags.Contains("missed_mate") => ("خطأ فادح: فوات كش مات إجباري!", "Blunder: Missed Forced Checkmate!"),
        MoveClassification.Blunder => ("خطأ فادح يكلفك الدور!", "Critical Blunder!"),
        _ => ("تحليل المدرب", "Coach Insight")
    };

    private static (Square sq, Piece piece)? FindHighestHangingPiece(ChessPosition pos, Side owner)
    {
        Side attacker = owner.Opposite();
        (Square sq, Piece piece)? best = null;
        int bestValue = 0;

        for (int i = 0; i < 64; i++)
        {
            Square sq = Square.FromIndex(i);
            Piece? piece = pos.PieceAt(sq);
            if (piece is not { } p || p.Side != owner || p.Role == PieceRole.King)
                continue;

            int value = PieceValue(p.Role);
            if (value < 300 || value <= bestValue)
                continue;

            int attackers = CountAttackers(pos, sq, attacker);
            if (attackers == 0)
                continue;

            int defenders = CountAttackers(pos, sq, owner);
            if (defenders == 0 || HasCheaperAttacker(pos, sq, attacker, value))
            {
                best = (sq, p);
                bestValue = value;
            }
        }

        return best;
    }

    private static List<(Square Sq, Piece Piece)> DetectForkTargets(ChessPosition afterMove, Square pieceSquare, Side moverSide)
    {
        List<(Square Sq, Piece Piece)> targets = [];
        Piece? moved = afterMove.PieceAt(pieceSquare);
        if (moved is not { } p || p.Side != moverSide)
            return targets;

        Side enemy = moverSide.Opposite();
        for (int i = 0; i < 64; i++)
        {
            Square sq = Square.FromIndex(i);
            Piece? target = afterMove.PieceAt(sq);
            if (target is not { } tp || tp.Side != enemy)
                continue;

            int targetVal = PieceValue(tp.Role);
            if (targetVal < 300 && tp.Role != PieceRole.King)
                continue;

            if (DoesSquareAttack(afterMove, pieceSquare, p.Role, moverSide, sq))
            {
                bool guardedByPawn = IsGuardedByPawn(afterMove, sq, enemy);
                if (!guardedByPawn || targetVal > PieceValue(p.Role) || tp.Role == PieceRole.King)
                    targets.Add((sq, tp));
            }
        }

        return targets;
    }

    private static bool IsGuardedByPawn(ChessPosition pos, Square target, Side defenderSide)
    {
        int dir = defenderSide == Side.White ? 1 : -1;
        int pawnRank = target.Rank - dir;
        if (pawnRank is < 0 or > 7)
            return false;

        foreach (int df in new[] { -1, 1 })
        {
            int pf = target.File + df;
            if (pf is < 0 or > 7)
                continue;
            Piece? p = pos.PieceAt(pf, pawnRank);
            if (p is { } piece && piece.Side == defenderSide && piece.Role == PieceRole.Pawn)
                return true;
        }
        return false;
    }

    private static bool HasCheaperAttacker(ChessPosition pos, Square target, Side attackerSide, int targetValue)
    {
        for (int i = 0; i < 64; i++)
        {
            Square sq = Square.FromIndex(i);
            Piece? p = pos.PieceAt(sq);
            if (p is not { } piece || piece.Side != attackerSide)
                continue;

            if (PieceValue(piece.Role) < targetValue && DoesSquareAttack(pos, sq, piece.Role, attackerSide, target))
                return true;
        }
        return false;
    }

    private static int CountAttackers(ChessPosition pos, Square target, Side attackerSide)
    {
        int count = 0;
        for (int i = 0; i < 64; i++)
        {
            Square sq = Square.FromIndex(i);
            Piece? p = pos.PieceAt(sq);
            if (p is { } piece && piece.Side == attackerSide && DoesSquareAttack(pos, sq, piece.Role, attackerSide, target))
                count++;
        }
        return count;
    }

    private static bool DoesSquareAttack(ChessPosition pos, Square from, PieceRole role, Side side, Square target)
    {
        if (from == target)
            return false;

        int df = target.File - from.File;
        int dr = target.Rank - from.Rank;
        int adf = Math.Abs(df);
        int adr = Math.Abs(dr);

        switch (role)
        {
            case PieceRole.Pawn:
                int step = side == Side.White ? 1 : -1;
                return dr == step && adf == 1;
            case PieceRole.Knight:
                return (adf == 1 && adr == 2) || (adf == 2 && adr == 1);
            case PieceRole.King:
                return adf <= 1 && adr <= 1;
            case PieceRole.Bishop:
                return adf == adr && IsRayClear(pos, from, target);
            case PieceRole.Rook:
                return (df == 0 || dr == 0) && IsRayClear(pos, from, target);
            case PieceRole.Queen:
                return (df == 0 || dr == 0 || adf == adr) && IsRayClear(pos, from, target);
            default:
                return false;
        }
    }

    private static bool IsRayClear(ChessPosition pos, Square from, Square to)
    {
        int stepF = Math.Sign(to.File - from.File);
        int stepR = Math.Sign(to.Rank - from.Rank);
        int f = from.File + stepF;
        int r = from.Rank + stepR;
        while (f != to.File || r != to.Rank)
        {
            if (pos.PieceAt(f, r) is not null)
                return false;
            f += stepF;
            r += stepR;
        }
        return true;
    }

    private static int CountNonKingMaterial(ChessPosition pos)
    {
        int total = 0;
        for (int i = 0; i < 64; i++)
        {
            Piece? p = pos.PieceAt(Square.FromIndex(i));
            if (p is { } piece && piece.Role != PieceRole.King)
                total += PieceValue(piece.Role);
        }
        return total;
    }

    private static string FormatMoveShort(ChessPosition pos, ChessMove? move)
        => move is { } m && pos.IsLegal(m) ? pos.ToSan(m) : move?.Uci ?? "?";

    private static int PieceValue(PieceRole role) => role switch
    {
        PieceRole.Pawn => 100,
        PieceRole.Knight => 320,
        PieceRole.Bishop => 330,
        PieceRole.Rook => 500,
        PieceRole.Queen => 900,
        PieceRole.King => 10000,
        _ => 0
    };

    private static string PieceNameAr(PieceRole role) => role switch
    {
        PieceRole.Pawn => "البيدق",
        PieceRole.Knight => "الحصان",
        PieceRole.Bishop => "الفيل",
        PieceRole.Rook => "الرخ",
        PieceRole.Queen => "الوزير",
        PieceRole.King => "الملك",
        _ => "القطعة"
    };

    private static string PieceNameEn(PieceRole role) => role switch
    {
        PieceRole.Pawn => "Pawn",
        PieceRole.Knight => "Knight",
        PieceRole.Bishop => "Bishop",
        PieceRole.Rook => "Rook",
        PieceRole.Queen => "Queen",
        PieceRole.King => "King",
        _ => "Piece"
    };
}
