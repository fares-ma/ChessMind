using ChessMind.Core.Chess;

namespace ChessMind.Core.Engine;

internal static class ZobristHash
{
    private static readonly ulong[,] PieceKeys = new ulong[12, 64];
    private static readonly ulong SideKey;
    private static readonly ulong[] CastleKeys = new ulong[16];
    private static readonly ulong[] EpFileKeys = new ulong[8];

    static ZobristHash()
    {
        ulong seed = 0x9E3779B97F4A7C15UL;
        for (int p = 0; p < 12; p++)
        {
            for (int sq = 0; sq < 64; sq++)
            {
                PieceKeys[p, sq] = NextU64(ref seed);
            }
        }
        SideKey = NextU64(ref seed);
        for (int c = 0; c < 16; c++) CastleKeys[c] = NextU64(ref seed);
        for (int f = 0; f < 8; f++) EpFileKeys[f] = NextU64(ref seed);
    }

    private static ulong NextU64(ref ulong state)
    {
        state += 0x9E3779B97F4A7C15UL;
        ulong z = state;
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL;
        return z ^ (z >> 31);
    }

    public static ulong Compute(ChessPosition pos)
    {
        ulong hash = 0;
        for (int i = 0; i < 64; i++)
        {
            var sq = Square.FromIndex(i);
            var p = pos.PieceAt(sq);
            if (p is not null)
            {
                int pieceIdx = ((int)p.Value.Role - 1) + (p.Value.Side == Side.Black ? 6 : 0);
                hash ^= PieceKeys[pieceIdx, i];
            }
        }
        if (pos.SideToMove == Side.Black)
            hash ^= SideKey;
        hash ^= CastleKeys[(int)pos.CastleRights & 0xF];
        if (pos.EnPassantSquare is { } ep)
            hash ^= EpFileKeys[ep.File];
        return hash;
    }
}
