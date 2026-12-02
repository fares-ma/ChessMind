using System.Numerics;
using System.Runtime.CompilerServices;
using ChessMind.Core.Chess;

namespace ChessMind.Core.Engine;

/// <summary>
/// Zero-allocation 64-bit Bitboard chess representation with Make/Unmake, incremental Zobrist hashing,
/// precomputed attack tables, directional ray bitboards, and Tapered PeSTO + Mop-Up evaluation.
/// Square layout matches ChessTypes: sq = rank * 8 + file (a1 = 0 .. h8 = 63).
/// </summary>
public sealed class BitboardBoard
{
    public const int Empty = 255;

    // Piece indices: 0..5 White (P,N,B,R,Q,K), 6..11 Black (p,n,b,r,q,k)
    public const int WP = 0, WN = 1, WB = 2, WR = 3, WQ = 4, WK = 5;
    public const int BP = 6, BN = 7, BB = 8, BR = 9, BQ = 10, BK = 11;

    public const int CastleWK = 1, CastleWQ = 2, CastleBK = 4, CastleBQ = 8;

    public const int FlagNormal = 0;
    public const int FlagDoublePush = 1;
    public const int FlagEnPassant = 2;
    public const int FlagCastle = 3;

    public struct UndoState
    {
        public ulong HashKey;
        public int Castling;
        public int EpSquare;
        public int HalfMoveClock;
        public byte CapturedPiece;
        public byte CapturedSquare;
    }

    // State arrays (all preallocated per BitboardBoard instance -> 0 GC pressure during search)
    public readonly ulong[] Pieces = new ulong[12];
    public readonly ulong[] Occ = new ulong[3]; // 0 = White, 1 = Black, 2 = Both
    public readonly byte[] Mailbox = new byte[64];
    public int Side; // 0 = White, 1 = Black
    public int Castling;
    public int EpSquare = -1;
    public int HalfMoveClock;
    public int FullMoveNumber = 1;
    public ulong HashKey;

    // ==================== Static Precomputed Attack & Evaluation Tables ====================
    private static readonly ulong[] KnightAttacks = new ulong[64];
    private static readonly ulong[] KingAttacks = new ulong[64];
    private static readonly ulong[,] PawnAttacks = new ulong[2, 64];
    private static readonly ulong[,] RayAttacks = new ulong[8, 64]; // N, S, E, W, NE, NW, SE, SW
    private static readonly ulong[,] PassedPawnMask = new ulong[2, 64];
    private static readonly ulong[] FileMask = new ulong[8];
    private static readonly ulong[] AdjacentFileMask = new ulong[8];
    private static readonly int[] CastleUpdateMask = new int[64];

    private static readonly ulong[,] PieceKeys = new ulong[12, 64];
    private static readonly ulong[] CastleKeys = new ulong[16];
    private static readonly ulong[] EpFileKeys = new ulong[8];
    private static readonly ulong SideKey;

    private static readonly int[] BasePieceValues = [100, 320, 330, 500, 900, 0];
    private static readonly int[] PhaseWeights = [0, 1, 1, 2, 4, 0];

    private static readonly int[] PawnMg =
    [
         0,   0,   0,   0,   0,   0,   0,   0,
         5,  10,  10, -20, -20,  10,  10,   5,
         5,  -5, -10,   0,   0, -10,  -5,   5,
         0,   0,   0,  22,  22,   0,   0,   0,
         5,   5,  10,  26,  26,  10,   5,   5,
        12,  14,  18,  28,  28,  18,  14,  12,
        50,  50,  50,  55,  55,  50,  50,  50,
         0,   0,   0,   0,   0,   0,   0,   0,
    ];

    private static readonly int[] PawnEg =
    [
         0,   0,   0,   0,   0,   0,   0,   0,
        10,  10,  10,  10,  10,  10,  10,  10,
        15,  15,  15,  15,  15,  15,  15,  15,
        25,  25,  25,  25,  25,  25,  25,  25,
        40,  40,  40,  40,  40,  40,  40,  40,
        65,  65,  65,  65,  65,  65,  65,  65,
        95,  95,  95,  95,  95,  95,  95,  95,
         0,   0,   0,   0,   0,   0,   0,   0,
    ];

    private static readonly int[] KnightPst =
    [
        -50, -40, -30, -30, -30, -30, -40, -50,
        -40, -20,   0,   5,   5,   0, -20, -40,
        -30,   5,  12,  16,  16,  12,   5, -30,
        -30,   2,  16,  22,  22,  16,   2, -30,
        -30,   5,  16,  22,  22,  16,   5, -30,
        -30,   5,  12,  16,  16,  12,   5, -30,
        -40, -20,   0,   0,   0,   0, -20, -40,
        -50, -40, -30, -30, -30, -30, -40, -50,
    ];

    private static readonly int[] BishopPst =
    [
        -20, -10, -10, -10, -10, -10, -10, -20,
        -10,   6,   0,   0,   0,   0,   6, -10,
        -10,  10,  10,  10,  10,  10,  10, -10,
        -10,   0,  12,  12,  12,  12,   0, -10,
        -10,   6,   6,  12,  12,   6,   6, -10,
        -10,   0,   6,  10,  10,   6,   0, -10,
        -10,   0,   0,   0,   0,   0,   0, -10,
        -20, -10, -10, -10, -10, -10, -10, -20,
    ];

    private static readonly int[] RookPst =
    [
         0,   0,   2,   8,   8,   2,   0,   0,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
         8,  14,  14,  14,  14,  14,  14,   8,
         0,   0,   0,   0,   0,   0,   0,   0,
    ];

    private static readonly int[] QueenPst =
    [
        -20, -10, -10,  -5,  -5, -10, -10, -20,
        -10,   0,   5,   0,   0,   0,   0, -10,
        -10,   5,   5,   5,   5,   5,   0, -10,
          0,   0,   5,   5,   5,   5,   0,  -5,
         -5,   0,   5,   5,   5,   5,   0,  -5,
        -10,   0,   5,   5,   5,   5,   0, -10,
        -10,   0,   0,   0,   0,   0,   0, -10,
        -20, -10, -10,  -5,  -5, -10, -10, -20,
    ];

    private static readonly int[] KingMgPst =
    [
         20,  30,  10,   0,   0,  10,  30,  20,
         20,  20,   0,   0,   0,   0,  20,  20,
        -10, -20, -20, -20, -20, -20, -20, -10,
        -20, -30, -30, -40, -40, -30, -30, -20,
        -30, -40, -40, -50, -50, -40, -40, -30,
        -30, -40, -40, -50, -50, -40, -40, -30,
        -30, -40, -40, -50, -50, -40, -40, -30,
        -30, -40, -40, -50, -50, -40, -40, -30,
    ];

    private static readonly int[] KingEgPst =
    [
        -50, -30, -30, -30, -30, -30, -30, -50,
        -30, -15,   0,   0,   0,   0, -15, -30,
        -30,   0,  15,  22,  22,  15,   0, -30,
        -30,   0,  22,  32,  32,  22,   0, -30,
        -30,   0,  22,  32,  32,  22,   0, -30,
        -30,   0,  15,  22,  22,  15,   0, -30,
        -30, -15,   0,   0,   0,   0, -15, -30,
        -50, -30, -30, -30, -30, -30, -30, -50,
    ];

    // Flattened lookup: [piece0..5, 0=MG / 1=EG, tableIdx]
    private static readonly int[] EvalMgTables = new int[12 * 64];
    private static readonly int[] EvalEgTables = new int[12 * 64];

    static BitboardBoard()
    {
        InitTables();
        SideKey = InitZobrist();
    }

    private static void InitTables()
    {
        (int df, int dr)[] kOff = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)];
        (int df, int dr)[] kingOff = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)];
        // 0:N, 1:S, 2:E, 3:W, 4:NE, 5:NW, 6:SE, 7:SW
        (int df, int dr)[] rayDirs = [(0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, 1), (1, -1), (-1, -1)];

        for (int f = 0; f < 8; f++)
        {
            ulong fm = 0;
            for (int r = 0; r < 8; r++) fm |= 1UL << ((r * 8) + f);
            FileMask[f] = fm;
        }
        for (int f = 0; f < 8; f++)
        {
            ulong adj = 0;
            if (f > 0) adj |= FileMask[f - 1];
            if (f < 7) adj |= FileMask[f + 1];
            AdjacentFileMask[f] = adj;
        }

        for (int sq = 0; sq < 64; sq++)
        {
            CastleUpdateMask[sq] = 15;
            int f = sq & 7;
            int r = sq >> 3;

            ulong na = 0;
            foreach (var (df, dr) in kOff)
            {
                int nf = f + df, nr = r + dr;
                if (nf is >= 0 and < 8 && nr is >= 0 and < 8) na |= 1UL << ((nr * 8) + nf);
            }
            KnightAttacks[sq] = na;

            ulong ka = 0;
            foreach (var (df, dr) in kingOff)
            {
                int nf = f + df, nr = r + dr;
                if (nf is >= 0 and < 8 && nr is >= 0 and < 8) ka |= 1UL << ((nr * 8) + nf);
            }
            KingAttacks[sq] = ka;

            ulong wpa = 0;
            if (r + 1 < 8)
            {
                if (f - 1 >= 0) wpa |= 1UL << (((r + 1) * 8) + (f - 1));
                if (f + 1 < 8) wpa |= 1UL << (((r + 1) * 8) + (f + 1));
            }
            PawnAttacks[0, sq] = wpa;

            ulong bpa = 0;
            if (r - 1 >= 0)
            {
                if (f - 1 >= 0) bpa |= 1UL << (((r - 1) * 8) + (f - 1));
                if (f + 1 < 8) bpa |= 1UL << (((r - 1) * 8) + (f + 1));
            }
            PawnAttacks[1, sq] = bpa;

            for (int d = 0; d < 8; d++)
            {
                var (df, dr) = rayDirs[d];
                ulong mask = 0;
                int cf = f + df, cr = r + dr;
                while (cf is >= 0 and < 8 && cr is >= 0 and < 8)
                {
                    mask |= 1UL << ((cr * 8) + cf);
                    cf += df;
                    cr += dr;
                }
                RayAttacks[d, sq] = mask;
            }

            // Passed pawn masks (adjacent & same file strictly ahead)
            ulong wPass = 0;
            for (int pr = r + 1; pr < 8; pr++)
            {
                for (int pf = Math.Max(0, f - 1); pf <= Math.Min(7, f + 1); pf++)
                    wPass |= 1UL << ((pr * 8) + pf);
            }
            PassedPawnMask[0, sq] = wPass;

            ulong bPass = 0;
            for (int pr = r - 1; pr >= 0; pr--)
            {
                for (int pf = Math.Max(0, f - 1); pf <= Math.Min(7, f + 1); pf++)
                    bPass |= 1UL << ((pr * 8) + pf);
            }
            PassedPawnMask[1, sq] = bPass;

            // Precompute combined Piece+PST values per piece index & square
            int mirrorSq = ((7 - r) * 8) + f;
            for (int role = 0; role < 6; role++)
            {
                (int mgW, int egW) = role switch
                {
                    0 => (PawnMg[sq], PawnEg[sq]),
                    1 => (KnightPst[sq], KnightPst[sq]),
                    2 => (BishopPst[sq], BishopPst[sq]),
                    3 => (RookPst[sq], RookPst[sq]),
                    4 => (QueenPst[sq], QueenPst[sq]),
                    _ => (KingMgPst[sq], KingEgPst[sq]),
                };
                (int mgB, int egB) = role switch
                {
                    0 => (PawnMg[mirrorSq], PawnEg[mirrorSq]),
                    1 => (KnightPst[mirrorSq], KnightPst[mirrorSq]),
                    2 => (BishopPst[mirrorSq], BishopPst[mirrorSq]),
                    3 => (RookPst[mirrorSq], RookPst[mirrorSq]),
                    4 => (QueenPst[mirrorSq], QueenPst[mirrorSq]),
                    _ => (KingMgPst[mirrorSq], KingEgPst[mirrorSq]),
                };

                EvalMgTables[(role * 64) + sq] = BasePieceValues[role] + mgW;
                EvalEgTables[(role * 64) + sq] = BasePieceValues[role] + egW;
                EvalMgTables[((role + 6) * 64) + sq] = BasePieceValues[role] + mgB;
                EvalEgTables[((role + 6) * 64) + sq] = BasePieceValues[role] + egB;
            }
        }

        CastleUpdateMask[0] &= ~CastleWQ;
        CastleUpdateMask[7] &= ~CastleWK;
        CastleUpdateMask[4] &= ~(CastleWK | CastleWQ);
        CastleUpdateMask[56] &= ~CastleBQ;
        CastleUpdateMask[63] &= ~CastleBK;
        CastleUpdateMask[60] &= ~(CastleBK | CastleBQ);
    }

    private static ulong InitZobrist()
    {
        ulong s = 0x9E3779B97F4A7C15UL;
        ulong Next()
        {
            s += 0x9E3779B97F4A7C15UL;
            ulong z = s;
            z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL;
            z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL;
            return z ^ (z >> 31);
        }

        for (int p = 0; p < 12; p++)
            for (int sq = 0; sq < 64; sq++)
                PieceKeys[p, sq] = Next();

        for (int c = 0; c < 16; c++) CastleKeys[c] = Next();
        for (int f = 0; f < 8; f++) EpFileKeys[f] = Next();
        return Next();
    }

    // ==================== Move Packing Helpers ====================
    // Bits: 0..5 From | 6..11 To | 12..14 PromoRole(0=None,1=N,2=B,3=R,4=Q) | 15..16 Flags(0=Norm,1=DoublePush,2=EP,3=Castle)
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static uint PackMove(int from, int to, int promoCode = 0, int flags = 0)
        => (uint)(from | (to << 6) | (promoCode << 12) | (flags << 15));

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static int MoveFrom(uint m) => (int)(m & 63u);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static int MoveTo(uint m) => (int)((m >> 6) & 63u);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static int MovePromo(uint m) => (int)((m >> 12) & 7u);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static int MoveFlags(uint m) => (int)((m >> 15) & 3u);

    public static string MoveToUci(uint m)
    {
        int from = MoveFrom(m), to = MoveTo(m), promo = MovePromo(m);
        char f1 = (char)('a' + (from & 7)), r1 = (char)('1' + (from >> 3));
        char f2 = (char)('a' + (to & 7)), r2 = (char)('1' + (to >> 3));
        if (promo == 0) return string.Create(4, (f1, r1, f2, r2), static (s, c) => { s[0] = c.f1; s[1] = c.r1; s[2] = c.f2; s[3] = c.r2; });
        char pc = promo switch { 1 => 'n', 2 => 'b', 3 => 'r', _ => 'q' };
        return string.Create(5, (f1, r1, f2, r2, pc), static (s, c) => { s[0] = c.f1; s[1] = c.r1; s[2] = c.f2; s[3] = c.r2; s[4] = c.pc; });
    }

    public static int PromoRoleToCode(PieceRole? role) => role switch
    {
        PieceRole.Knight => 1,
        PieceRole.Bishop => 2,
        PieceRole.Rook => 3,
        PieceRole.Queen => 4,
        _ => 0,
    };

    // ==================== FEN Loader ====================
    public static BitboardBoard FromFen(string fen)
    {
        if (string.IsNullOrWhiteSpace(fen))
            throw new FormatException("FEN cannot be empty.");

        var b = new BitboardBoard();
        Array.Fill(b.Mailbox, (byte)Empty);

        string[] parts = fen.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 4)
            throw new FormatException($"Invalid FEN '{fen}'.");

        string[] ranks = parts[0].Split('/');
        if (ranks.Length != 8)
            throw new FormatException($"Invalid FEN ranks '{fen}'.");

        ulong h = 0;
        for (int rIdx = 0; rIdx < 8; rIdx++)
        {
            int rank = 7 - rIdx;
            int file = 0;
            foreach (char c in ranks[rIdx])
            {
                if (c is >= '1' and <= '8')
                {
                    file += c - '0';
                }
                else
                {
                    int piece = c switch
                    {
                        'P' => WP, 'N' => WN, 'B' => WB, 'R' => WR, 'Q' => WQ, 'K' => WK,
                        'p' => BP, 'n' => BN, 'b' => BB, 'r' => BR, 'q' => BQ, 'k' => BK,
                        _ => throw new FormatException($"Invalid FEN piece '{c}'."),
                    };
                    int sq = (rank * 8) + file;
                    ulong bit = 1UL << sq;
                    b.Pieces[piece] |= bit;
                    b.Occ[piece >= 6 ? 1 : 0] |= bit;
                    b.Occ[2] |= bit;
                    b.Mailbox[sq] = (byte)piece;
                    h ^= PieceKeys[piece, sq];
                    file++;
                }
            }
        }

        b.Side = parts[1] == "b" ? 1 : 0;
        if (b.Side == 1) h ^= SideKey;

        int castling = 0;
        if (parts[2].Contains('K')) castling |= CastleWK;
        if (parts[2].Contains('Q')) castling |= CastleWQ;
        if (parts[2].Contains('k')) castling |= CastleBK;
        if (parts[2].Contains('q')) castling |= CastleBQ;
        b.Castling = castling;
        h ^= CastleKeys[castling];

        if (parts[3] != "-" && Square.TryParse(parts[3], out Square epSq))
        {
            b.EpSquare = epSq.Index;
            h ^= EpFileKeys[b.EpSquare & 7];
        }

        if (parts.Length > 4 && int.TryParse(parts[4], out int hmc)) b.HalfMoveClock = hmc;
        if (parts.Length > 5 && int.TryParse(parts[5], out int fmn)) b.FullMoveNumber = fmn;
        b.HashKey = h;
        return b;
    }

    // ==================== Sliding Attack Helpers ====================
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong PositiveRay(int dir, int sq, ulong occ)
    {
        ulong atk = RayAttacks[dir, sq];
        ulong blockers = atk & occ;
        if (blockers != 0)
        {
            int blkSq = BitOperations.TrailingZeroCount(blockers);
            atk ^= RayAttacks[dir, blkSq];
        }
        return atk;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong NegativeRay(int dir, int sq, ulong occ)
    {
        ulong atk = RayAttacks[dir, sq];
        ulong blockers = atk & occ;
        if (blockers != 0)
        {
            int blkSq = 63 - BitOperations.LeadingZeroCount(blockers);
            atk ^= RayAttacks[dir, blkSq];
        }
        return atk;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static ulong RookAttacks(int sq, ulong occ)
        => PositiveRay(0, sq, occ) | NegativeRay(1, sq, occ) | PositiveRay(2, sq, occ) | NegativeRay(3, sq, occ);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static ulong BishopAttacks(int sq, ulong occ)
        => PositiveRay(4, sq, occ) | PositiveRay(5, sq, occ) | NegativeRay(6, sq, occ) | NegativeRay(7, sq, occ);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static ulong QueenAttacks(int sq, ulong occ)
        => RookAttacks(sq, occ) | BishopAttacks(sq, occ);

    // ==================== Attack Detection ====================
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public bool IsSquareAttacked(int sq, int attackerSide)
    {
        int offset = attackerSide * 6;
        // Pawn attacks: enemy pawns attacking `sq` lie on PawnAttacks[defenderSide, sq]
        if ((PawnAttacks[attackerSide ^ 1, sq] & Pieces[offset + WP]) != 0) return true;
        if ((KnightAttacks[sq] & Pieces[offset + WN]) != 0) return true;
        if ((KingAttacks[sq] & Pieces[offset + WK]) != 0) return true;

        ulong occ = Occ[2];
        ulong bq = Pieces[offset + WB] | Pieces[offset + WQ];
        if (bq != 0 && (BishopAttacks(sq, occ) & bq) != 0) return true;

        ulong rq = Pieces[offset + WR] | Pieces[offset + WQ];
        if (rq != 0 && (RookAttacks(sq, occ) & rq) != 0) return true;

        return false;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public bool IsInCheck(int side)
    {
        ulong kBb = Pieces[(side * 6) + WK];
        if (kBb == 0) return false;
        int kSq = BitOperations.TrailingZeroCount(kBb);
        return IsSquareAttacked(kSq, side ^ 1);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public bool HasNonPawnMaterial(int side)
    {
        int off = side * 6;
        return (Pieces[off + WN] | Pieces[off + WB] | Pieces[off + WR] | Pieces[off + WQ]) != 0;
    }

    // ==================== Move Generation (Zero Allocation) ====================
    public int GeneratePseudoLegalMoves(Span<uint> buffer, bool capturesOnly = false)
    {
        int count = 0;
        int us = Side;
        int them = us ^ 1;
        ulong usOcc = Occ[us];
        ulong themOcc = Occ[them];
        ulong allOcc = Occ[2];
        ulong targetMask = capturesOnly ? themOcc : ~usOcc;
        int pieceOffset = us * 6;

        // 1. Pawns
        ulong pawns = Pieces[pieceOffset + WP];
        while (pawns != 0)
        {
            int from = BitOperations.TrailingZeroCount(pawns);
            pawns &= pawns - 1;
            int rank = from >> 3;

            if (us == 0)
            {
                // Push & double push
                int one = from + 8;
                if (!capturesOnly && Mailbox[one] == Empty)
                {
                    if (rank == 6)
                    {
                        buffer[count++] = PackMove(from, one, 4);
                        buffer[count++] = PackMove(from, one, 3);
                        buffer[count++] = PackMove(from, one, 2);
                        buffer[count++] = PackMove(from, one, 1);
                    }
                    else
                    {
                        buffer[count++] = PackMove(from, one);
                        if (rank == 1)
                        {
                            int two = from + 16;
                            if (Mailbox[two] == Empty)
                                buffer[count++] = PackMove(from, two, 0, FlagDoublePush);
                        }
                    }
                }
                else if (capturesOnly && rank == 6 && Mailbox[one] == Empty)
                {
                    buffer[count++] = PackMove(from, one, 4); // Quiet promotion matters in QS
                }

                // Captures (including EP)
                ulong capMask = PawnAttacks[0, from] & themOcc;
                while (capMask != 0)
                {
                    int to = BitOperations.TrailingZeroCount(capMask);
                    capMask &= capMask - 1;
                    if (rank == 6)
                    {
                        buffer[count++] = PackMove(from, to, 4);
                        buffer[count++] = PackMove(from, to, 3);
                        buffer[count++] = PackMove(from, to, 2);
                        buffer[count++] = PackMove(from, to, 1);
                    }
                    else
                    {
                        buffer[count++] = PackMove(from, to);
                    }
                }

                if (EpSquare >= 0 && ((PawnAttacks[0, from] & (1UL << EpSquare)) != 0))
                    buffer[count++] = PackMove(from, EpSquare, 0, FlagEnPassant);
            }
            else
            {
                int one = from - 8;
                if (!capturesOnly && Mailbox[one] == Empty)
                {
                    if (rank == 1)
                    {
                        buffer[count++] = PackMove(from, one, 4);
                        buffer[count++] = PackMove(from, one, 3);
                        buffer[count++] = PackMove(from, one, 2);
                        buffer[count++] = PackMove(from, one, 1);
                    }
                    else
                    {
                        buffer[count++] = PackMove(from, one);
                        if (rank == 6)
                        {
                            int two = from - 16;
                            if (Mailbox[two] == Empty)
                                buffer[count++] = PackMove(from, two, 0, FlagDoublePush);
                        }
                    }
                }
                else if (capturesOnly && rank == 1 && Mailbox[one] == Empty)
                {
                    buffer[count++] = PackMove(from, one, 4);
                }

                ulong capMask = PawnAttacks[1, from] & themOcc;
                while (capMask != 0)
                {
                    int to = BitOperations.TrailingZeroCount(capMask);
                    capMask &= capMask - 1;
                    if (rank == 1)
                    {
                        buffer[count++] = PackMove(from, to, 4);
                        buffer[count++] = PackMove(from, to, 3);
                        buffer[count++] = PackMove(from, to, 2);
                        buffer[count++] = PackMove(from, to, 1);
                    }
                    else
                    {
                        buffer[count++] = PackMove(from, to);
                    }
                }

                if (EpSquare >= 0 && ((PawnAttacks[1, from] & (1UL << EpSquare)) != 0))
                    buffer[count++] = PackMove(from, EpSquare, 0, FlagEnPassant);
            }
        }

        // 2. Knights
        ulong knights = Pieces[pieceOffset + WN];
        while (knights != 0)
        {
            int from = BitOperations.TrailingZeroCount(knights);
            knights &= knights - 1;
            ulong atk = KnightAttacks[from] & targetMask;
            while (atk != 0)
            {
                int to = BitOperations.TrailingZeroCount(atk);
                atk &= atk - 1;
                buffer[count++] = PackMove(from, to);
            }
        }

        // 3. Bishops
        ulong bishops = Pieces[pieceOffset + WB];
        while (bishops != 0)
        {
            int from = BitOperations.TrailingZeroCount(bishops);
            bishops &= bishops - 1;
            ulong atk = BishopAttacks(from, allOcc) & targetMask;
            while (atk != 0)
            {
                int to = BitOperations.TrailingZeroCount(atk);
                atk &= atk - 1;
                buffer[count++] = PackMove(from, to);
            }
        }

        // 4. Rooks
        ulong rooks = Pieces[pieceOffset + WR];
        while (rooks != 0)
        {
            int from = BitOperations.TrailingZeroCount(rooks);
            rooks &= rooks - 1;
            ulong atk = RookAttacks(from, allOcc) & targetMask;
            while (atk != 0)
            {
                int to = BitOperations.TrailingZeroCount(atk);
                atk &= atk - 1;
                buffer[count++] = PackMove(from, to);
            }
        }

        // 5. Queens
        ulong queens = Pieces[pieceOffset + WQ];
        while (queens != 0)
        {
            int from = BitOperations.TrailingZeroCount(queens);
            queens &= queens - 1;
            ulong atk = QueenAttacks(from, allOcc) & targetMask;
            while (atk != 0)
            {
                int to = BitOperations.TrailingZeroCount(atk);
                atk &= atk - 1;
                buffer[count++] = PackMove(from, to);
            }
        }

        // 6. King + Castling
        ulong kingBb = Pieces[pieceOffset + WK];
        if (kingBb != 0)
        {
            int from = BitOperations.TrailingZeroCount(kingBb);
            ulong atk = KingAttacks[from] & targetMask;
            while (atk != 0)
            {
                int to = BitOperations.TrailingZeroCount(atk);
                atk &= atk - 1;
                buffer[count++] = PackMove(from, to);
            }

            if (!capturesOnly)
            {
                if (us == 0)
                {
                    if ((Castling & CastleWK) != 0 &&
                        Mailbox[5] == Empty && Mailbox[6] == Empty && Mailbox[7] == WR &&
                        !IsSquareAttacked(4, 1) && !IsSquareAttacked(5, 1) && !IsSquareAttacked(6, 1))
                    {
                        buffer[count++] = PackMove(4, 6, 0, FlagCastle);
                    }
                    if ((Castling & CastleWQ) != 0 &&
                        Mailbox[3] == Empty && Mailbox[2] == Empty && Mailbox[1] == Empty && Mailbox[0] == WR &&
                        !IsSquareAttacked(4, 1) && !IsSquareAttacked(3, 1) && !IsSquareAttacked(2, 1))
                    {
                        buffer[count++] = PackMove(4, 2, 0, FlagCastle);
                    }
                }
                else
                {
                    if ((Castling & CastleBK) != 0 &&
                        Mailbox[61] == Empty && Mailbox[62] == Empty && Mailbox[63] == BR &&
                        !IsSquareAttacked(60, 0) && !IsSquareAttacked(61, 0) && !IsSquareAttacked(62, 0))
                    {
                        buffer[count++] = PackMove(60, 62, 0, FlagCastle);
                    }
                    if ((Castling & CastleBQ) != 0 &&
                        Mailbox[59] == Empty && Mailbox[58] == Empty && Mailbox[57] == Empty && Mailbox[56] == BR &&
                        !IsSquareAttacked(60, 0) && !IsSquareAttacked(59, 0) && !IsSquareAttacked(58, 0))
                    {
                        buffer[count++] = PackMove(60, 58, 0, FlagCastle);
                    }
                }
            }
        }

        return count;
    }

    // ==================== Make / Unmake ====================
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public void MakeMove(uint move, out UndoState undo)
    {
        undo.HashKey = HashKey;
        undo.Castling = Castling;
        undo.EpSquare = EpSquare;
        undo.HalfMoveClock = HalfMoveClock;
        undo.CapturedPiece = Empty;
        undo.CapturedSquare = 0;

        int from = MoveFrom(move);
        int to = MoveTo(move);
        int promo = MovePromo(move);
        int flags = MoveFlags(move);
        int us = Side;
        int them = us ^ 1;
        byte movedPiece = Mailbox[from];

        ulong h = HashKey;
        if (EpSquare >= 0) h ^= EpFileKeys[EpSquare & 7];
        EpSquare = -1;
        HalfMoveClock++;

        // Handle capture (normal or en-passant)
        if (flags == FlagEnPassant)
        {
            int capSq = us == 0 ? to - 8 : to + 8;
            byte capPiece = Mailbox[capSq];
            undo.CapturedPiece = capPiece;
            undo.CapturedSquare = (byte)capSq;
            RemovePiece(capPiece, capSq, them);
            h ^= PieceKeys[capPiece, capSq];
            HalfMoveClock = 0;
        }
        else if (Mailbox[to] != Empty)
        {
            byte capPiece = Mailbox[to];
            undo.CapturedPiece = capPiece;
            undo.CapturedSquare = (byte)to;
            RemovePiece(capPiece, to, them);
            h ^= PieceKeys[capPiece, to];
            HalfMoveClock = 0;
        }

        if (movedPiece == WP || movedPiece == BP)
            HalfMoveClock = 0;

        // Move piece from -> to
        RemovePiece(movedPiece, from, us);
        h ^= PieceKeys[movedPiece, from];

        byte destPiece = promo != 0 ? (byte)((us * 6) + promo) : movedPiece;
        AddPiece(destPiece, to, us);
        h ^= PieceKeys[destPiece, to];

        // Double pawn push sets EP square if enemy pawn could capture or canonically always (needed for Zobrist consistency, EP square always set)
        if (flags == FlagDoublePush)
        {
            EpSquare = us == 0 ? from + 8 : from - 8;
            h ^= EpFileKeys[EpSquare & 7];
        }
        else if (flags == FlagCastle)
        {
            (int rFrom, int rTo) = to switch
            {
                6 => (7, 5),
                2 => (0, 3),
                62 => (63, 61),
                _ => (56, 59),
            };
            byte rookPiece = (byte)((us * 6) + WR);
            RemovePiece(rookPiece, rFrom, us);
            h ^= PieceKeys[rookPiece, rFrom];
            AddPiece(rookPiece, rTo, us);
            h ^= PieceKeys[rookPiece, rTo];
        }

        // Update castling rights
        h ^= CastleKeys[Castling];
        Castling &= CastleUpdateMask[from] & CastleUpdateMask[to];
        h ^= CastleKeys[Castling];

        Side = them;
        h ^= SideKey;
        HashKey = h;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public void UnmakeMove(uint move, in UndoState undo)
    {
        int them = Side; // side that just got turn
        int us = them ^ 1; // side that played `move`
        Side = us;
        HashKey = undo.HashKey;
        Castling = undo.Castling;
        EpSquare = undo.EpSquare;
        HalfMoveClock = undo.HalfMoveClock;

        int from = MoveFrom(move);
        int to = MoveTo(move);
        int promo = MovePromo(move);
        int flags = MoveFlags(move);

        byte destPiece = Mailbox[to];
        byte origPiece = promo != 0 ? (byte)(us * 6) : destPiece;

        RemovePiece(destPiece, to, us);
        AddPiece(origPiece, from, us);

        if (flags == FlagCastle)
        {
            (int rFrom, int rTo) = to switch
            {
                6 => (7, 5),
                2 => (0, 3),
                62 => (63, 61),
                _ => (56, 59),
            };
            byte rookPiece = (byte)((us * 6) + WR);
            RemovePiece(rookPiece, rTo, us);
            AddPiece(rookPiece, rFrom, us);
        }

        if (undo.CapturedPiece != Empty)
        {
            AddPiece(undo.CapturedPiece, undo.CapturedSquare, them);
        }
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public void MakeNullMove(out int prevEp, out ulong prevHash)
    {
        prevEp = EpSquare;
        prevHash = HashKey;
        if (EpSquare >= 0)
        {
            HashKey ^= EpFileKeys[EpSquare & 7];
            EpSquare = -1;
        }
        Side ^= 1;
        HashKey ^= SideKey;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public void UnmakeNullMove(int prevEp, ulong prevHash)
    {
        Side ^= 1;
        EpSquare = prevEp;
        HashKey = prevHash;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private void AddPiece(byte piece, int sq, int side)
    {
        ulong bit = 1UL << sq;
        Pieces[piece] |= bit;
        Occ[side] |= bit;
        Occ[2] |= bit;
        Mailbox[sq] = piece;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private void RemovePiece(byte piece, int sq, int side)
    {
        ulong mask = ~(1UL << sq);
        Pieces[piece] &= mask;
        Occ[side] &= mask;
        Occ[2] &= mask;
        Mailbox[sq] = Empty;
    }

    // ==================== Exact Legal Detection & Perft ====================
    public bool IsInsufficientMaterial()
    {
        if ((Pieces[WP] | Pieces[BP] | Pieces[WR] | Pieces[BR] | Pieces[WQ] | Pieces[BQ]) != 0)
            return false;

        int minorTotal = BitOperations.PopCount(Pieces[WN] | Pieces[WB] | Pieces[BN] | Pieces[BB]);
        return minorTotal <= 1;
    }

    public bool HasAnyLegalMove()
    {
        Span<uint> buf = stackalloc uint[256];
        int count = GeneratePseudoLegalMoves(buf);
        int us = Side;
        for (int i = 0; i < count; i++)
        {
            MakeMove(buf[i], out UndoState undo);
            bool ok = !IsInCheck(us);
            UnmakeMove(buf[i], in undo);
            if (ok) return true;
        }
        return false;
    }

    public ulong Perft(int depth)
    {
        if (depth <= 0) return 1UL;

        Span<uint> buf = stackalloc uint[256];
        int count = GeneratePseudoLegalMoves(buf);
        ulong nodes = 0;
        int us = Side;

        for (int i = 0; i < count; i++)
        {
            MakeMove(buf[i], out UndoState undo);
            if (!IsInCheck(us))
            {
                nodes += depth == 1 ? 1UL : Perft(depth - 1);
            }
            UnmakeMove(buf[i], in undo);
        }
        return nodes;
    }

    // ==================== Fast Tapered PeSTO + Bitboard Evaluation ====================
    public int EvaluateRelative()
    {
        int wMg = 0, wEg = 0, bMg = 0, bEg = 0, phase = 0;
        int wMat = 0, bMat = 0;

        for (int role = 0; role < 6; role++)
        {
            ulong wBb = Pieces[role];
            int pWeight = PhaseWeights[role];
            int baseVal = BasePieceValues[role];
            int wOffset = role * 64;
            while (wBb != 0)
            {
                int sq = BitOperations.TrailingZeroCount(wBb);
                wBb &= wBb - 1;
                wMg += EvalMgTables[wOffset + sq];
                wEg += EvalEgTables[wOffset + sq];
                phase += pWeight;
                wMat += baseVal;
            }

            ulong bBb = Pieces[role + 6];
            int bOffset = (role + 6) * 64;
            while (bBb != 0)
            {
                int sq = BitOperations.TrailingZeroCount(bBb);
                bBb &= bBb - 1;
                bMg += EvalMgTables[bOffset + sq];
                bEg += EvalEgTables[bOffset + sq];
                phase += pWeight;
                bMat += baseVal;
            }
        }

        // Bishop pair bonus
        if (BitOperations.PopCount(Pieces[WB]) >= 2) { wMg += 28; wEg += 36; }
        if (BitOperations.PopCount(Pieces[BB]) >= 2) { bMg += 28; bEg += 36; }

        // Passed, doubled & isolated pawn terms + open/7th-rank rook bonuses
        ulong wpAll = Pieces[WP];
        ulong bpAll = Pieces[BP];
        ulong wp = wpAll;
        while (wp != 0)
        {
            int sq = BitOperations.TrailingZeroCount(wp);
            wp &= wp - 1;
            int file = sq & 7;
            if ((PassedPawnMask[0, sq] & bpAll) == 0)
            {
                int bonus = (sq >> 3) * 8;
                wMg += bonus / 2;
                wEg += bonus + 12;
            }
            if (BitOperations.PopCount(wpAll & FileMask[file]) > 1)
            {
                wMg -= 7;
                wEg -= 10;
            }
            if ((wpAll & AdjacentFileMask[file]) == 0)
            {
                wMg -= 12;
                wEg -= 16;
            }
        }

        ulong bp = bpAll;
        while (bp != 0)
        {
            int sq = BitOperations.TrailingZeroCount(bp);
            bp &= bp - 1;
            int file = sq & 7;
            if ((PassedPawnMask[1, sq] & wpAll) == 0)
            {
                int bonus = (7 - (sq >> 3)) * 8;
                bMg += bonus / 2;
                bEg += bonus + 12;
            }
            if (BitOperations.PopCount(bpAll & FileMask[file]) > 1)
            {
                bMg -= 7;
                bEg -= 10;
            }
            if ((bpAll & AdjacentFileMask[file]) == 0)
            {
                bMg -= 12;
                bEg -= 16;
            }
        }

        ulong wr = Pieces[WR];
        while (wr != 0)
        {
            int sq = BitOperations.TrailingZeroCount(wr);
            wr &= wr - 1;
            int f = sq & 7;
            int r = sq >> 3;
            bool noWhitePawn = (wpAll & FileMask[f]) == 0;
            bool noBlackPawn = (bpAll & FileMask[f]) == 0;
            if (noWhitePawn && noBlackPawn) { wMg += 22; wEg += 14; }
            else if (noWhitePawn) { wMg += 11; wEg += 7; }
            if (r == 6) { wMg += 24; wEg += 28; }
        }

        ulong br = Pieces[BR];
        while (br != 0)
        {
            int sq = BitOperations.TrailingZeroCount(br);
            br &= br - 1;
            int f = sq & 7;
            int r = sq >> 3;
            bool noBlackPawn = (bpAll & FileMask[f]) == 0;
            bool noWhitePawn = (wpAll & FileMask[f]) == 0;
            if (noBlackPawn && noWhitePawn) { bMg += 22; bEg += 14; }
            else if (noBlackPawn) { bMg += 11; bEg += 7; }
            if (r == 1) { bMg += 24; bEg += 28; }
        }

        int wKingSq = Pieces[WK] != 0 ? BitOperations.TrailingZeroCount(Pieces[WK]) : 4;
        int bKingSq = Pieces[BK] != 0 ? BitOperations.TrailingZeroCount(Pieces[BK]) : 60;
        int wkFile = wKingSq & 7;
        int bkFile = bKingSq & 7;
        if ((wKingSq >> 3) == 0 && (wkFile <= 2 || wkFile >= 5))
        {
            ulong shield = (FileMask[wkFile] | AdjacentFileMask[wkFile]) & 0x0000_0000_00FF_FF00UL;
            wMg += BitOperations.PopCount(wpAll & shield) * 11;
        }
        if ((bKingSq >> 3) == 7 && (bkFile <= 2 || bkFile >= 5))
        {
            ulong shield = (FileMask[bkFile] | AdjacentFileMask[bkFile]) & 0x00FF_FF00_0000_0000UL;
            bMg += BitOperations.PopCount(bpAll & shield) * 11;
        }

        int mgWeight = Math.Clamp(phase, 0, 24);
        int egWeight = 24 - mgWeight;

        int wScore = ((wMg * mgWeight) + (wEg * egWeight)) / 24;
        int bScore = ((bMg * mgWeight) + (bEg * egWeight)) / 24;

        // Mop-up endgame bonus when enemy has no non-king pieces left
        int wNonKing = BitOperations.PopCount(Occ[0] ^ Pieces[WK]);
        int bNonKing = BitOperations.PopCount(Occ[1] ^ Pieces[BK]);

        if (bNonKing == 0 && wMat >= 450) wScore += MopUpBonus(wKingSq, bKingSq);
        else if (wNonKing == 0 && bMat >= 450) bScore += MopUpBonus(bKingSq, wKingSq);

        int diff = wScore - bScore;
        return Side == 0 ? diff : -diff;
    }

    private static int MopUpBonus(int winKing, int loseKing)
    {
        int lf = loseKing & 7, lr = loseKing >> 3;
        int wf = winKing & 7, wr = winKing >> 3;
        int cmd = Math.Max(3 - lf, lf - 4) + Math.Max(3 - lr, lr - 4);
        int kingDist = Math.Abs(wf - lf) + Math.Abs(wr - lr);
        return (cmd * 12) + ((14 - kingDist) * 5);
    }
}
