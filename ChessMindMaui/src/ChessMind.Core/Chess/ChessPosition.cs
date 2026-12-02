using System.Collections.Immutable;
using System.Text;

namespace ChessMind.Core.Chess;

public sealed class ChessPosition
{
    public const string InitialFen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

    private static readonly (int df, int dr)[] KnightOffsets =
    [
        (-2, -1), (-2, 1), (-1, -2), (-1, 2),
        (1, -2), (1, 2), (2, -1), (2, 1)
    ];

    private static readonly (int df, int dr)[] KingOffsets =
    [
        (-1, -1), (-1, 0), (-1, 1), (0, -1),
        (0, 1), (1, -1), (1, 0), (1, 1)
    ];

    private static readonly (int df, int dr)[] BishopDirs = [(-1, -1), (-1, 1), (1, -1), (1, 1)];
    private static readonly (int df, int dr)[] RookDirs = [(-1, 0), (1, 0), (0, -1), (0, 1)];
    private static readonly PieceRole[] PromoRoles =
        [PieceRole.Queen, PieceRole.Rook, PieceRole.Bishop, PieceRole.Knight];

    private readonly Piece?[] _board;
    private readonly ImmutableDictionary<string, int> _repetitionCounts;
    private IReadOnlyList<ChessMove>? _cachedLegalMoves;

    private ChessPosition(
        Piece?[] board,
        Side sideToMove,
        CastleRights castleRights,
        Square? enPassantSquare,
        int halfMoveClock,
        int fullMoveNumber,
        ImmutableDictionary<string, int> repetitionCounts)
    {
        _board = board;
        SideToMove = sideToMove;
        CastleRights = castleRights;
        EnPassantSquare = enPassantSquare;
        HalfMoveClock = halfMoveClock;
        FullMoveNumber = fullMoveNumber;
        _repetitionCounts = repetitionCounts;
    }

    public Side SideToMove { get; }
    public CastleRights CastleRights { get; }
    public Square? EnPassantSquare { get; }
    public int HalfMoveClock { get; }
    public int FullMoveNumber { get; }

    public Piece? PieceAt(Square sq) => sq.IsValid ? _board[sq.Index] : null;
    public Piece? PieceAt(int file, int rank) =>
        (file is >= 0 and < 8 && rank is >= 0 and < 8) ? _board[(rank * 8) + file] : null;

    public static ChessPosition Initial() => FromFen(InitialFen);

    public static ChessPosition FromFen(string fen)
    {
        if (string.IsNullOrWhiteSpace(fen))
            throw new FormatException("FEN cannot be empty.");

        string[] parts = fen.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 4)
            throw new FormatException($"Invalid FEN '{fen}'.");

        var board = new Piece?[64];
        string[] ranks = parts[0].Split('/');
        if (ranks.Length != 8)
            throw new FormatException($"Invalid FEN board ranks in '{fen}'.");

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
                else if (Piece.TryFromFenChar(c, out var piece))
                {
                    if (file >= 8)
                        throw new FormatException($"Too many files on rank {rank + 1} in FEN '{fen}'.");
                    board[(rank * 8) + file] = piece;
                    file++;
                }
                else
                {
                    throw new FormatException($"Invalid FEN character '{c}' in '{fen}'.");
                }
            }
            if (file != 8)
                throw new FormatException($"Incomplete rank {rank + 1} in FEN '{fen}'.");
        }

        Side turn = parts[1] switch
        {
            "w" => Side.White,
            "b" => Side.Black,
            _ => throw new FormatException($"Invalid active side '{parts[1]}' in FEN.")
        };

        CastleRights rights = CastleRights.None;
        if (parts[2] != "-")
        {
            foreach (char c in parts[2])
            {
                rights |= c switch
                {
                    'K' => CastleRights.WhiteKingSide,
                    'Q' => CastleRights.WhiteQueenSide,
                    'k' => CastleRights.BlackKingSide,
                    'q' => CastleRights.BlackQueenSide,
                    _ => throw new FormatException($"Invalid castling flag '{c}' in FEN.")
                };
            }
        }

        Square? ep = null;
        if (parts[3] != "-")
        {
            if (!Square.TryParse(parts[3], out var epSq))
                throw new FormatException($"Invalid en passant square '{parts[3]}' in FEN.");
            ep = epSq;
        }

        int halfMove = parts.Length > 4 && int.TryParse(parts[4], out var hm) ? Math.Max(0, hm) : 0;
        int fullMove = parts.Length > 5 && int.TryParse(parts[5], out var fm) ? Math.Max(1, fm) : 1;

        var key = BuildRepetitionKey(board, turn, rights, ep);
        var reps = ImmutableDictionary<string, int>.Empty.Add(key, 1);

        return new ChessPosition(board, turn, rights, ep, halfMove, fullMove, reps);
    }

    public string ToFen()
    {
        var sb = new StringBuilder(64);
        for (int rank = 7; rank >= 0; rank--)
        {
            int empty = 0;
            for (int file = 0; file < 8; file++)
            {
                var p = _board[(rank * 8) + file];
                if (p is null)
                {
                    empty++;
                }
                else
                {
                    if (empty > 0)
                    {
                        sb.Append(empty);
                        empty = 0;
                    }
                    sb.Append(p.Value.FenChar);
                }
            }
            if (empty > 0) sb.Append(empty);
            if (rank > 0) sb.Append('/');
        }

        sb.Append(SideToMove == Side.White ? " w " : " b ");
        sb.Append(FormatCastleRights(CastleRights));
        sb.Append(' ');
        sb.Append(EnPassantSquare?.Algebraic ?? "-");
        sb.Append(' ');
        sb.Append(HalfMoveClock);
        sb.Append(' ');
        sb.Append(FullMoveNumber);
        return sb.ToString();
    }

    private static string FormatCastleRights(CastleRights rights)
    {
        if (rights == CastleRights.None) return "-";
        var sb = new StringBuilder(4);
        if (rights.HasFlag(CastleRights.WhiteKingSide)) sb.Append('K');
        if (rights.HasFlag(CastleRights.WhiteQueenSide)) sb.Append('Q');
        if (rights.HasFlag(CastleRights.BlackKingSide)) sb.Append('k');
        if (rights.HasFlag(CastleRights.BlackQueenSide)) sb.Append('q');
        return sb.ToString();
    }

    private static string BuildRepetitionKey(Piece?[] board, Side turn, CastleRights rights, Square? ep)
    {
        var sb = new StringBuilder(72);
        for (int i = 0; i < 64; i++)
        {
            sb.Append(board[i]?.FenChar ?? '.');
        }
        sb.Append(turn == Side.White ? 'w' : 'b');
        sb.Append((int)rights);
        sb.Append(ep?.Algebraic ?? "-");
        return sb.ToString();
    }

    public Square? KingSquare(Side side)
    {
        for (int i = 0; i < 64; i++)
        {
            var p = _board[i];
            if (p is { Role: PieceRole.King } && p.Value.Side == side)
                return Square.FromIndex(i);
        }
        return null;
    }

    public bool IsInCheck(Side side)
    {
        var kingSq = KingSquare(side);
        return kingSq is not null && IsSquareAttacked(kingSq.Value, side.Opposite());
    }

    public bool IsCheck => IsInCheck(SideToMove);

    public bool IsSquareAttacked(Square target, Side attackerSide) =>
        IsSquareAttackedOnBoard(_board, target, attackerSide);

    private static bool IsSquareAttackedOnBoard(Piece?[] board, Square target, Side attackerSide)
    {
        int tf = target.File;
        int tr = target.Rank;

        // Pawn attacks: attacker pawn sits one rank behind target relative to its push dir.
        int pawnSourceRank = attackerSide == Side.White ? tr - 1 : tr + 1;
        if (pawnSourceRank is >= 0 and < 8)
        {
            foreach (int df in (ReadOnlySpan<int>)[-1, 1])
            {
                int pf = tf + df;
                if (pf is >= 0 and < 8)
                {
                    var p = board[(pawnSourceRank * 8) + pf];
                    if (p is { Role: PieceRole.Pawn } && p.Value.Side == attackerSide)
                        return true;
                }
            }
        }

        // Knight attacks
        foreach (var (df, dr) in KnightOffsets)
        {
            int nf = tf + df, nr = tr + dr;
            if (nf is >= 0 and < 8 && nr is >= 0 and < 8)
            {
                var p = board[(nr * 8) + nf];
                if (p is { Role: PieceRole.Knight } && p.Value.Side == attackerSide)
                    return true;
            }
        }

        // King attacks
        foreach (var (df, dr) in KingOffsets)
        {
            int kf = tf + df, kr = tr + dr;
            if (kf is >= 0 and < 8 && kr is >= 0 and < 8)
            {
                var p = board[(kr * 8) + kf];
                if (p is { Role: PieceRole.King } && p.Value.Side == attackerSide)
                    return true;
            }
        }

        // Diagonal rays (Bishop / Queen)
        foreach (var (df, dr) in BishopDirs)
        {
            int f = tf + df, r = tr + dr;
            while (f is >= 0 and < 8 && r is >= 0 and < 8)
            {
                var p = board[(r * 8) + f];
                if (p is not null)
                {
                    if (p.Value.Side == attackerSide &&
                        p.Value.Role is PieceRole.Bishop or PieceRole.Queen)
                        return true;
                    break;
                }
                f += df;
                r += dr;
            }
        }

        // Orthogonal rays (Rook / Queen)
        foreach (var (df, dr) in RookDirs)
        {
            int f = tf + df, r = tr + dr;
            while (f is >= 0 and < 8 && r is >= 0 and < 8)
            {
                var p = board[(r * 8) + f];
                if (p is not null)
                {
                    if (p.Value.Side == attackerSide &&
                        p.Value.Role is PieceRole.Rook or PieceRole.Queen)
                        return true;
                    break;
                }
                f += df;
                r += dr;
            }
        }

        return false;
    }

    public IReadOnlyList<ChessMove> GetLegalMoves()
    {
        if (_cachedLegalMoves is not null)
            return _cachedLegalMoves;

        var moves = new List<ChessMove>(48);
        var side = SideToMove;
        var enemy = side.Opposite();

        for (int i = 0; i < 64; i++)
        {
            var p = _board[i];
            if (p is null || p.Value.Side != side) continue;
            var from = Square.FromIndex(i);
            GeneratePseudoMovesForPiece(from, p.Value, moves, enemy);
        }

        // Filter out moves that leave own king in check
        var legal = new List<ChessMove>(moves.Count);
        foreach (var m in moves)
        {
            if (LeavesKingSafe(m, side))
                legal.Add(m);
        }

        _cachedLegalMoves = legal;
        return legal;
    }

    public IReadOnlyList<ChessMove> GetLegalMovesFrom(Square from)
    {
        var all = GetLegalMoves();
        var list = new List<ChessMove>();
        for (int i = 0; i < all.Count; i++)
        {
            if (all[i].From == from) list.Add(all[i]);
        }
        return list;
    }

    /// <summary>
    /// Supports Lotus tutorial positions that may omit one or both kings (e.g., lone rook drills).
    /// Returns standard legal moves when the active side has a king, otherwise piece movement geometry.
    /// </summary>
    public IReadOnlyList<ChessMove> GetTutorialMoves()
    {
        if (KingSquare(SideToMove) is not null)
            return GetLegalMoves();

        var moves = new List<ChessMove>(32);
        var side = SideToMove;
        var enemy = side.Opposite();
        for (int i = 0; i < 64; i++)
        {
            var p = _board[i];
            if (p is null || p.Value.Side != side) continue;
            GeneratePseudoMovesForPiece(Square.FromIndex(i), p.Value, moves, enemy);
        }
        return moves;
    }

    public IReadOnlyList<ChessMove> GetTutorialMovesFrom(Square from)
    {
        var all = GetTutorialMoves();
        var list = new List<ChessMove>();
        for (int i = 0; i < all.Count; i++)
        {
            if (all[i].From == from) list.Add(all[i]);
        }
        return list;
    }

    public bool IsTutorialMoveLegal(ChessMove move)
    {
        var all = GetTutorialMoves();
        for (int i = 0; i < all.Count; i++)
        {
            if (all[i] == move) return true;
        }
        return false;
    }

    public ChessPosition PlayTutorialMove(ChessMove move, bool keepSideIfOpponentHasNoPieces = false)
    {
        var next = PlayUnchecked(move);
        if (!keepSideIfOpponentHasNoPieces)
            return next;

        bool opponentHasPieces = false;
        for (int i = 0; i < 64; i++)
        {
            if (next._board[i] is { } p && p.Side == next.SideToMove)
            {
                opponentHasPieces = true;
                break;
            }
        }
        if (opponentHasPieces)
            return next;

        return new ChessPosition(
            next._board,
            SideToMove,
            next.CastleRights,
            null,
            next.HalfMoveClock,
            next.FullMoveNumber,
            next._repetitionCounts);
    }

    private void GeneratePseudoMovesForPiece(Square from, Piece piece, List<ChessMove> moves, Side enemy)
    {
        int ff = from.File;
        int fr = from.Rank;

        switch (piece.Role)
        {
            case PieceRole.Pawn:
            {
                int dir = piece.Side == Side.White ? 1 : -1;
                int startRank = piece.Side == Side.White ? 1 : 6;
                int promoRank = piece.Side == Side.White ? 7 : 0;

                int oneRank = fr + dir;
                if (oneRank is >= 0 and < 8 && _board[(oneRank * 8) + ff] is null)
                {
                    var dest = new Square(ff, oneRank);
                    if (oneRank == promoRank)
                    {
                        foreach (var pr in PromoRoles) moves.Add(new ChessMove(from, dest, pr));
                    }
                    else
                    {
                        moves.Add(new ChessMove(from, dest));
                        if (fr == startRank)
                        {
                            int twoRank = fr + (2 * dir);
                            if (_board[(twoRank * 8) + ff] is null)
                                moves.Add(new ChessMove(from, new Square(ff, twoRank)));
                        }
                    }
                }

                foreach (int df in (ReadOnlySpan<int>)[-1, 1])
                {
                    int cf = ff + df;
                    int cr = fr + dir;
                    if (cf is < 0 or >= 8 || cr is < 0 or >= 8) continue;

                    var targetSq = new Square(cf, cr);
                    var targetPiece = _board[(cr * 8) + cf];
                    if (targetPiece is not null && targetPiece.Value.Side == enemy)
                    {
                        if (cr == promoRank)
                        {
                            foreach (var pr in PromoRoles) moves.Add(new ChessMove(from, targetSq, pr));
                        }
                        else
                        {
                            moves.Add(new ChessMove(from, targetSq));
                        }
                    }
                    else if (EnPassantSquare is { } ep && ep == targetSq)
                    {
                        var capturedPawnSq = new Square(cf, fr);
                        var adj = PieceAt(capturedPawnSq);
                        if (adj is { Role: PieceRole.Pawn } && adj.Value.Side == enemy)
                            moves.Add(new ChessMove(from, ep));
                    }
                }
                break;
            }
            case PieceRole.Knight:
            {
                foreach (var (df, dr) in KnightOffsets)
                {
                    int nf = ff + df, nr = fr + dr;
                    if (nf is < 0 or >= 8 || nr is < 0 or >= 8) continue;
                    var destPiece = _board[(nr * 8) + nf];
                    if (destPiece is null || destPiece.Value.Side == enemy)
                        moves.Add(new ChessMove(from, new Square(nf, nr)));
                }
                break;
            }
            case PieceRole.Bishop:
                AddRayMoves(from, BishopDirs, enemy, moves);
                break;
            case PieceRole.Rook:
                AddRayMoves(from, RookDirs, enemy, moves);
                break;
            case PieceRole.Queen:
                AddRayMoves(from, BishopDirs, enemy, moves);
                AddRayMoves(from, RookDirs, enemy, moves);
                break;
            case PieceRole.King:
            {
                foreach (var (df, dr) in KingOffsets)
                {
                    int kf = ff + df, kr = fr + dr;
                    if (kf is < 0 or >= 8 || kr is < 0 or >= 8) continue;
                    var destPiece = _board[(kr * 8) + kf];
                    if (destPiece is null || destPiece.Value.Side == enemy)
                        moves.Add(new ChessMove(from, new Square(kf, kr)));
                }

                // Castling
                int homeRank = piece.Side == Side.White ? 0 : 7;
                if (fr == homeRank && ff == 4 && !IsSquareAttacked(from, enemy))
                {
                    var ksFlag = piece.Side == Side.White
                        ? CastleRights.WhiteKingSide
                        : CastleRights.BlackKingSide;
                    if (CastleRights.HasFlag(ksFlag))
                    {
                        var fSq = new Square(5, homeRank);
                        var gSq = new Square(6, homeRank);
                        var hSq = new Square(7, homeRank);
                        var rook = PieceAt(hSq);
                        if (rook is { Role: PieceRole.Rook } && rook.Value.Side == piece.Side &&
                            PieceAt(fSq) is null && PieceAt(gSq) is null &&
                            !IsSquareAttacked(fSq, enemy) && !IsSquareAttacked(gSq, enemy))
                        {
                            moves.Add(new ChessMove(from, gSq));
                        }
                    }

                    var qsFlag = piece.Side == Side.White
                        ? CastleRights.WhiteQueenSide
                        : CastleRights.BlackQueenSide;
                    if (CastleRights.HasFlag(qsFlag))
                    {
                        var dSq = new Square(3, homeRank);
                        var cSq = new Square(2, homeRank);
                        var bSq = new Square(1, homeRank);
                        var aSq = new Square(0, homeRank);
                        var rook = PieceAt(aSq);
                        if (rook is { Role: PieceRole.Rook } && rook.Value.Side == piece.Side &&
                            PieceAt(dSq) is null && PieceAt(cSq) is null && PieceAt(bSq) is null &&
                            !IsSquareAttacked(dSq, enemy) && !IsSquareAttacked(cSq, enemy))
                        {
                            moves.Add(new ChessMove(from, cSq));
                        }
                    }
                }
                break;
            }
        }
    }

    private void AddRayMoves(
        Square from,
        (int df, int dr)[] dirs,
        Side enemy,
        List<ChessMove> moves)
    {
        foreach (var (df, dr) in dirs)
        {
            int f = from.File + df, r = from.Rank + dr;
            while (f is >= 0 and < 8 && r is >= 0 and < 8)
            {
                var p = _board[(r * 8) + f];
                if (p is null)
                {
                    moves.Add(new ChessMove(from, new Square(f, r)));
                }
                else
                {
                    if (p.Value.Side == enemy)
                        moves.Add(new ChessMove(from, new Square(f, r)));
                    break;
                }
                f += df;
                r += dr;
            }
        }
    }

    private bool LeavesKingSafe(ChessMove move, Side side)
    {
        var temp = (Piece?[])_board.Clone();
        var moving = temp[move.From.Index]!.Value;

        // En passant capture removal
        if (moving.Role == PieceRole.Pawn &&
            EnPassantSquare is { } ep &&
            move.To == ep &&
            temp[move.To.Index] is null)
        {
            int capIdx = (move.From.Rank * 8) + move.To.File;
            temp[capIdx] = null;
        }

        // Castling rook shift (note: castling squares already verified unattacked,
        // but moving rook keeps board state coherent)
        if (moving.Role == PieceRole.King && Math.Abs(move.To.File - move.From.File) == 2)
        {
            int rank = move.From.Rank;
            if (move.To.File == 6)
            {
                temp[(rank * 8) + 5] = temp[(rank * 8) + 7];
                temp[(rank * 8) + 7] = null;
            }
            else if (move.To.File == 2)
            {
                temp[(rank * 8) + 3] = temp[rank * 8];
                temp[rank * 8] = null;
            }
        }

        temp[move.From.Index] = null;
        temp[move.To.Index] = move.Promotion is { } promo
            ? new Piece(side, promo)
            : moving;

        Square? kingSq = null;
        for (int i = 0; i < 64; i++)
        {
            if (temp[i] is { Role: PieceRole.King } k && k.Side == side)
            {
                kingSq = Square.FromIndex(i);
                break;
            }
        }

        return kingSq is not null && !IsSquareAttackedOnBoard(temp, kingSq.Value, side.Opposite());
    }

    public bool IsLegal(ChessMove move)
    {
        var legal = GetLegalMoves();
        for (int i = 0; i < legal.Count; i++)
        {
            if (legal[i] == move) return true;
        }
        return false;
    }

    public ChessMove NormalizeMove(ChessMove move)
    {
        var piece = PieceAt(move.From);
        if (piece is { Role: PieceRole.Pawn } &&
            (move.To.Rank == 7 || move.To.Rank == 0) &&
            move.Promotion is null)
        {
            return move with { Promotion = PieceRole.Queen };
        }
        return move;
    }

    public ChessPosition Play(ChessMove move)
    {
        if (!IsLegal(move))
            throw new InvalidOperationException($"Illegal move {move.Uci} in position {ToFen()}.");
        return PlayUnchecked(move);
    }

    public ChessPosition PlayUnchecked(ChessMove move)
    {
        var nextBoard = (Piece?[])_board.Clone();
        var moving = nextBoard[move.From.Index]!.Value;
        var captured = nextBoard[move.To.Index];
        bool isEpCapture = moving.Role == PieceRole.Pawn &&
                           EnPassantSquare is { } ep &&
                           move.To == ep &&
                           captured is null;

        if (isEpCapture)
        {
            nextBoard[(move.From.Rank * 8) + move.To.File] = null;
        }

        // Castling rook move
        if (moving.Role == PieceRole.King && Math.Abs(move.To.File - move.From.File) == 2)
        {
            int rank = move.From.Rank;
            if (move.To.File == 6)
            {
                nextBoard[(rank * 8) + 5] = nextBoard[(rank * 8) + 7];
                nextBoard[(rank * 8) + 7] = null;
            }
            else if (move.To.File == 2)
            {
                nextBoard[(rank * 8) + 3] = nextBoard[rank * 8];
                nextBoard[rank * 8] = null;
            }
        }

        nextBoard[move.From.Index] = null;
        nextBoard[move.To.Index] = move.Promotion is { } promo
            ? new Piece(moving.Side, promo)
            : moving;

        // Update castling rights
        var nextRights = CastleRights;
        if (moving.Role == PieceRole.King)
        {
            nextRights &= moving.Side == Side.White
                ? ~(CastleRights.WhiteKingSide | CastleRights.WhiteQueenSide)
                : ~(CastleRights.BlackKingSide | CastleRights.BlackQueenSide);
        }
        else if (moving.Role == PieceRole.Rook)
        {
            nextRights = ClearRookRight(nextRights, move.From);
        }
        if (captured is { Role: PieceRole.Rook })
        {
            nextRights = ClearRookRight(nextRights, move.To);
        }

        // En passant square
        Square? nextEp = null;
        if (moving.Role == PieceRole.Pawn && Math.Abs(move.To.Rank - move.From.Rank) == 2)
        {
            int epRank = (move.From.Rank + move.To.Rank) / 2;
            nextEp = new Square(move.From.File, epRank);
        }

        int nextHalfMove = (moving.Role == PieceRole.Pawn || captured is not null || isEpCapture)
            ? 0
            : HalfMoveClock + 1;
        int nextFullMove = SideToMove == Side.Black ? FullMoveNumber + 1 : FullMoveNumber;
        Side nextTurn = SideToMove.Opposite();

        var key = BuildRepetitionKey(nextBoard, nextTurn, nextRights, nextEp);
        var nextReps = (moving.Role == PieceRole.Pawn || captured is not null || isEpCapture)
            ? ImmutableDictionary<string, int>.Empty.Add(key, 1)
            : _repetitionCounts.SetItem(key, _repetitionCounts.GetValueOrDefault(key, 0) + 1);

        return new ChessPosition(
            nextBoard,
            nextTurn,
            nextRights,
            nextEp,
            nextHalfMove,
            nextFullMove,
            nextReps);
    }

    private static CastleRights ClearRookRight(CastleRights rights, Square sq)
    {
        if (sq == new Square(0, 0)) return rights & ~CastleRights.WhiteQueenSide;
        if (sq == new Square(7, 0)) return rights & ~CastleRights.WhiteKingSide;
        if (sq == new Square(0, 7)) return rights & ~CastleRights.BlackQueenSide;
        if (sq == new Square(7, 7)) return rights & ~CastleRights.BlackKingSide;
        return rights;
    }

    public ChessPosition PlayUci(string uci)
    {
        var move = ChessMove.ParseUci(uci);
        return Play(move);
    }

    public bool IsCheckmate => GetLegalMoves().Count == 0 && IsInCheck(SideToMove);
    public bool IsStalemate => GetLegalMoves().Count == 0 && !IsInCheck(SideToMove);
    public bool IsFiftyMoveRule => HalfMoveClock >= 100 && !IsCheckmate;
    public bool IsThreefoldRepetition
    {
        get
        {
            var key = BuildRepetitionKey(_board, SideToMove, CastleRights, EnPassantSquare);
            return _repetitionCounts.GetValueOrDefault(key, 0) >= 3;
        }
    }

    public bool IsInsufficientMaterial
    {
        get
        {
            var whiteMinor = new List<Square>();
            var blackMinor = new List<Square>();
            int whiteKnights = 0, whiteBishops = 0;
            int blackKnights = 0, blackBishops = 0;

            for (int i = 0; i < 64; i++)
            {
                var p = _board[i];
                if (p is null || p.Value.Role == PieceRole.King) continue;
                var role = p.Value.Role;
                if (role is PieceRole.Pawn or PieceRole.Rook or PieceRole.Queen)
                    return false;

                var sq = Square.FromIndex(i);
                if (p.Value.Side == Side.White)
                {
                    if (role == PieceRole.Knight) whiteKnights++;
                    else { whiteBishops++; whiteMinor.Add(sq); }
                }
                else
                {
                    if (role == PieceRole.Knight) blackKnights++;
                    else { blackBishops++; blackMinor.Add(sq); }
                }
            }

            int totalWhite = whiteKnights + whiteBishops;
            int totalBlack = blackKnights + blackBishops;

            if (totalWhite == 0 && totalBlack == 0) return true;
            if ((totalWhite == 1 && totalBlack == 0) || (totalWhite == 0 && totalBlack == 1)) return true;
            if (whiteKnights == 0 && blackKnights == 0 && whiteBishops == 1 && blackBishops == 1)
                return whiteMinor[0].IsLight == blackMinor[0].IsLight;

            return false;
        }
    }

    public GameOutcome? Outcome
    {
        get
        {
            if (GetLegalMoves().Count == 0)
            {
                return IsInCheck(SideToMove)
                    ? new GameOutcome(GameStatus.Checkmate, SideToMove.Opposite())
                    : new GameOutcome(GameStatus.Stalemate, null);
            }
            if (IsInsufficientMaterial)
                return new GameOutcome(GameStatus.InsufficientMaterial, null);
            if (IsFiftyMoveRule)
                return new GameOutcome(GameStatus.FiftyMoveRule, null);
            if (IsThreefoldRepetition)
                return new GameOutcome(GameStatus.ThreefoldRepetition, null);
            return null;
        }
    }

    public bool IsGameOver => Outcome is not null;

    public string ToSan(ChessMove move)
    {
        var moving = PieceAt(move.From)
            ?? throw new InvalidOperationException("No piece on source square.");

        var nextPos = PlayUnchecked(move);
        string suffix = nextPos.IsCheckmate ? "#" : (nextPos.IsCheck ? "+" : "");

        if (moving.Role == PieceRole.King && Math.Abs(move.To.File - move.From.File) == 2)
        {
            return (move.To.File == 6 ? "O-O" : "O-O-O") + suffix;
        }

        bool isEp = moving.Role == PieceRole.Pawn &&
                    EnPassantSquare is { } ep &&
                    move.To == ep &&
                    PieceAt(move.To) is null;
        bool isCapture = PieceAt(move.To) is not null || isEp;

        var sb = new StringBuilder(8);
        if (moving.Role == PieceRole.Pawn)
        {
            if (isCapture)
            {
                sb.Append((char)('a' + move.From.File));
                sb.Append('x');
            }
            sb.Append(move.To.Algebraic);
            if (move.Promotion is { } pr)
            {
                sb.Append('=');
                sb.Append(RoleSanChar(pr));
            }
        }
        else
        {
            sb.Append(RoleSanChar(moving.Role));

            // Disambiguation among legal moves of same piece role & destination
            bool sameFile = false, sameRank = false, anyAmbiguous = false;
            var legal = GetLegalMoves();
            for (int i = 0; i < legal.Count; i++)
            {
                var other = legal[i];
                if (other.From == move.From || other.To != move.To) continue;
                var otherPiece = PieceAt(other.From);
                if (otherPiece is null || otherPiece.Value != moving) continue;
                anyAmbiguous = true;
                if (other.From.File == move.From.File) sameFile = true;
                if (other.From.Rank == move.From.Rank) sameRank = true;
            }
            if (anyAmbiguous)
            {
                if (!sameFile)
                {
                    sb.Append((char)('a' + move.From.File));
                }
                else if (!sameRank)
                {
                    sb.Append((char)('1' + move.From.Rank));
                }
                else
                {
                    sb.Append(move.From.Algebraic);
                }
            }

            if (isCapture) sb.Append('x');
            sb.Append(move.To.Algebraic);
        }

        sb.Append(suffix);
        return sb.ToString();
    }

    public ChessMove? ParseSan(string rawSan)
    {
        if (string.IsNullOrWhiteSpace(rawSan)) return null;
        string s = rawSan.Trim().TrimEnd('+', '#', '!', '?');
        if (s.Length == 0) return null;

        // Castling
        if (s is "O-O" or "0-0")
        {
            int rank = SideToMove == Side.White ? 0 : 7;
            var m = new ChessMove(new Square(4, rank), new Square(6, rank));
            return IsLegal(m) ? m : null;
        }
        if (s is "O-O-O" or "0-0-0")
        {
            int rank = SideToMove == Side.White ? 0 : 7;
            var m = new ChessMove(new Square(4, rank), new Square(2, rank));
            return IsLegal(m) ? m : null;
        }

        // Promotion
        PieceRole? promo = null;
        int eqIdx = s.IndexOf('=');
        if (eqIdx >= 0 && eqIdx + 1 < s.Length)
        {
            promo = ParseRoleChar(s[eqIdx + 1]);
            s = s[..eqIdx];
        }
        else if (s.Length >= 3 && s[^1] is 'Q' or 'R' or 'B' or 'N' or 'q' or 'r' or 'b' or 'n' && char.IsDigit(s[^2]))
        {
            promo = ParseRoleChar(s[^1]);
            s = s[..^1];
        }

        if (s.Length < 2) return null;

        PieceRole expectedRole = PieceRole.Pawn;
        if (s[0] is 'K' or 'Q' or 'R' or 'B' or 'N')
        {
            expectedRole = ParseRoleChar(s[0]) ?? PieceRole.Pawn;
            s = s[1..];
        }

        // Strip capture markers
        s = s.Replace("x", "");
        if (s.Length < 2) return null;

        string destStr = s[^2..];
        if (!Square.TryParse(destStr, out var dest)) return null;
        string disambig = s[..^2];

        int? reqFile = null;
        int? reqRank = null;
        foreach (char c in disambig)
        {
            if (c is >= 'a' and <= 'h') reqFile = c - 'a';
            else if (c is >= '1' and <= '8') reqRank = c - '1';
        }

        var legal = GetLegalMoves();
        for (int i = 0; i < legal.Count; i++)
        {
            var m = legal[i];
            if (m.To != dest) continue;
            var p = PieceAt(m.From);
            if (p is null || p.Value.Role != expectedRole) continue;
            if (reqFile is not null && m.From.File != reqFile.Value) continue;
            if (reqRank is not null && m.From.Rank != reqRank.Value) continue;
            if (promo is not null)
            {
                if (m.Promotion != promo) continue;
            }
            else if (m.Promotion is not null && expectedRole == PieceRole.Pawn)
            {
                continue;
            }
            return m;
        }
        return null;
    }

    private static char RoleSanChar(PieceRole role) => role switch
    {
        PieceRole.King => 'K',
        PieceRole.Queen => 'Q',
        PieceRole.Rook => 'R',
        PieceRole.Bishop => 'B',
        PieceRole.Knight => 'N',
        _ => 'P'
    };

    private static PieceRole? ParseRoleChar(char c) => char.ToUpperInvariant(c) switch
    {
        'K' => PieceRole.King,
        'Q' => PieceRole.Queen,
        'R' => PieceRole.Rook,
        'B' => PieceRole.Bishop,
        'N' => PieceRole.Knight,
        _ => null
    };
}
