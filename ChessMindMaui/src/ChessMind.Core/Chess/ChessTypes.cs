namespace ChessMind.Core.Chess;

public enum Side
{
    White = 0,
    Black = 1,
}

public static class SideExtensions
{
    public static Side Opposite(this Side side) =>
        side == Side.White ? Side.Black : Side.White;
}

public enum PieceRole
{
    Pawn = 1,
    Knight = 2,
    Bishop = 3,
    Rook = 4,
    Queen = 5,
    King = 6,
}

public readonly record struct Piece(Side Side, PieceRole Role)
{
    public char FenChar
    {
        get
        {
            char c = Role switch
            {
                PieceRole.Pawn => 'p',
                PieceRole.Knight => 'n',
                PieceRole.Bishop => 'b',
                PieceRole.Rook => 'r',
                PieceRole.Queen => 'q',
                PieceRole.King => 'k',
                _ => '?'
            };
            return Side == Side.White ? char.ToUpperInvariant(c) : c;
        }
    }

    public static bool TryFromFenChar(char c, out Piece piece)
    {
        Side side = char.IsUpper(c) ? Side.White : Side.Black;
        PieceRole? role = char.ToLowerInvariant(c) switch
        {
            'p' => PieceRole.Pawn,
            'n' => PieceRole.Knight,
            'b' => PieceRole.Bishop,
            'r' => PieceRole.Rook,
            'q' => PieceRole.Queen,
            'k' => PieceRole.King,
            _ => null
        };
        if (role is null)
        {
            piece = default;
            return false;
        }
        piece = new Piece(side, role.Value);
        return true;
    }
}

public readonly record struct Square(int File, int Rank)
{
    public int Index => (Rank * 8) + File;
    public bool IsValid => File is >= 0 and < 8 && Rank is >= 0 and < 8;
    public bool IsLight => ((File + Rank) & 1) == 1;

    public static Square FromIndex(int index) => new(index & 7, index >> 3);

    public string Algebraic => $"{(char)('a' + File)}{(char)('1' + Rank)}";

    public static bool TryParse(string? text, out Square square)
    {
        if (string.IsNullOrWhiteSpace(text) || text.Length < 2)
        {
            square = default;
            return false;
        }
        int f = char.ToLowerInvariant(text[0]) - 'a';
        int r = text[1] - '1';
        if (f is >= 0 and < 8 && r is >= 0 and < 8)
        {
            square = new Square(f, r);
            return true;
        }
        square = default;
        return false;
    }

    public static Square Parse(string text) =>
        TryParse(text, out var sq)
            ? sq
            : throw new FormatException($"Invalid square '{text}'.");

    public override string ToString() => Algebraic;
}

[Flags]
public enum CastleRights
{
    None = 0,
    WhiteKingSide = 1,
    WhiteQueenSide = 2,
    BlackKingSide = 4,
    BlackQueenSide = 8,
    All = WhiteKingSide | WhiteQueenSide | BlackKingSide | BlackQueenSide,
}

public readonly record struct ChessMove(Square From, Square To, PieceRole? Promotion = null)
{
    public string Uci
    {
        get
        {
            string baseUci = From.Algebraic + To.Algebraic;
            return Promotion switch
            {
                PieceRole.Queen => baseUci + "q",
                PieceRole.Rook => baseUci + "r",
                PieceRole.Bishop => baseUci + "b",
                PieceRole.Knight => baseUci + "n",
                _ => baseUci
            };
        }
    }

    public static bool TryParseUci(string? uci, out ChessMove move)
    {
        if (string.IsNullOrWhiteSpace(uci))
        {
            move = default;
            return false;
        }
        string trimmed = uci.Trim();
        if (trimmed.Length is < 4 or > 5)
        {
            move = default;
            return false;
        }
        if (!Square.TryParse(trimmed[..2], out var from) ||
            !Square.TryParse(trimmed[2..4], out var to))
        {
            move = default;
            return false;
        }
        PieceRole? promo = null;
        if (trimmed.Length == 5)
        {
            promo = char.ToLowerInvariant(trimmed[4]) switch
            {
                'q' => PieceRole.Queen,
                'r' => PieceRole.Rook,
                'b' => PieceRole.Bishop,
                'n' => PieceRole.Knight,
                _ => null
            };
            if (promo is null)
            {
                move = default;
                return false;
            }
        }
        move = new ChessMove(from, to, promo);
        return true;
    }

    public static ChessMove ParseUci(string uci) =>
        TryParseUci(uci, out var m)
            ? m
            : throw new FormatException($"Invalid UCI move '{uci}'.");

    public override string ToString() => Uci;
}

public enum GameStatus
{
    InProgress,
    Checkmate,
    Stalemate,
    InsufficientMaterial,
    FiftyMoveRule,
    ThreefoldRepetition,
}

public sealed record GameOutcome(GameStatus Status, Side? Winner);
