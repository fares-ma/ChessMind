using System.Text;
using ChessMind.Core.Chess;

namespace ChessMind.Core.Services;

public sealed record MaterialSummary(
    int WhiteScore,
    int BlackScore,
    int DiffForWhite,
    IReadOnlyList<PieceRole> CapturedByWhite,
    IReadOnlyList<PieceRole> CapturedByBlack,
    string WhiteCapturedGlyphs,
    string BlackCapturedGlyphs);

/// <summary>
/// Computes captured-piece sets and material advantage (+N) from any ChessPosition
/// relative to standard starting armies (mirrors Lotus Chess material row/sum widgets).
/// </summary>
public static class MaterialBalanceHelper
{
    private static readonly (PieceRole Role, int Value, string Glyph)[] PieceSpecs =
    [
        (PieceRole.Queen, 9, "♛"),
        (PieceRole.Rook, 5, "♜"),
        (PieceRole.Bishop, 3, "♝"),
        (PieceRole.Knight, 3, "♞"),
        (PieceRole.Pawn, 1, "♟"),
    ];

    public static MaterialSummary Compute(ChessPosition pos)
    {
        ArgumentNullException.ThrowIfNull(pos);

        int[] wCounts = new int[7];
        int[] bCounts = new int[7];

        for (int idx = 0; idx < 64; idx++)
        {
            if (pos.PieceAt(Square.FromIndex(idx)) is not { } pc)
                continue;

            if (pc.Side == Side.White) wCounts[(int)pc.Role]++;
            else bCounts[(int)pc.Role]++;
        }

        int whiteScore = SumMaterial(wCounts);
        int blackScore = SumMaterial(bCounts);

        List<PieceRole> capturedByWhite = ComputeCaptured(bCounts);
        List<PieceRole> capturedByBlack = ComputeCaptured(wCounts);

        return new MaterialSummary(
            WhiteScore: whiteScore,
            BlackScore: blackScore,
            DiffForWhite: whiteScore - blackScore,
            CapturedByWhite: capturedByWhite,
            CapturedByBlack: capturedByBlack,
            WhiteCapturedGlyphs: FormatGlyphs(capturedByWhite),
            BlackCapturedGlyphs: FormatGlyphs(capturedByBlack));
    }

    private static int SumMaterial(int[] counts)
    {
        int total = 0;
        foreach ((PieceRole role, int val, _) in PieceSpecs)
            total += counts[(int)role] * val;
        return total;
    }

    private static List<PieceRole> ComputeCaptured(int[] survivingEnemyCounts)
    {
        int[] starting = [0, 8, 2, 2, 2, 1, 1];
        List<PieceRole> captured = [];
        foreach ((PieceRole role, _, _) in PieceSpecs)
        {
            int missing = Math.Max(0, starting[(int)role] - survivingEnemyCounts[(int)role]);
            for (int i = 0; i < missing; i++)
                captured.Add(role);
        }
        return captured;
    }

    private static string FormatGlyphs(IReadOnlyList<PieceRole> roles)
    {
        if (roles.Count == 0) return string.Empty;
        var sb = new StringBuilder(roles.Count);
        foreach (PieceRole r in roles)
        {
            foreach ((PieceRole specRole, _, string glyph) in PieceSpecs)
            {
                if (specRole == r)
                {
                    sb.Append(glyph);
                    break;
                }
            }
        }
        return sb.ToString();
    }
}
