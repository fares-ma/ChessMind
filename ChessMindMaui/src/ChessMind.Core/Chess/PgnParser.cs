using System.Text;
using System.Text.RegularExpressions;

namespace ChessMind.Core.Chess;

public sealed record PgnPly(
    ChessMove Move,
    string San,
    string Uci,
    string FenBefore,
    string FenAfter,
    Side Mover);

public sealed record ParsedPgnGame(
    string White,
    string Black,
    string Result,
    string Event,
    string InitialFen,
    IReadOnlyList<PgnPly> Plies);

public static partial class PgnParser
{
    [GeneratedRegex(@"\[([A-Za-z0-9_]+)\s+""([^""]*)""\]")]
    private static partial Regex HeaderRegex();

    public static ParsedPgnGame? Parse(string? rawPgn)
    {
        if (string.IsNullOrWhiteSpace(rawPgn)) return null;

        var headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var bodyLines = new List<string>();

        using (var reader = new StringReader(rawPgn))
        {
            string? line;
            while ((line = reader.ReadLine()) is not null)
            {
                string trimmed = line.Trim();
                if (trimmed.StartsWith('['))
                {
                    var match = HeaderRegex().Match(trimmed);
                    if (match.Success)
                    {
                        headers[match.Groups[1].Value] = match.Groups[2].Value;
                        continue;
                    }
                }
                bodyLines.Add(line);
            }
        }

        string initialFen = headers.TryGetValue("FEN", out var customFen) && !string.IsNullOrWhiteSpace(customFen)
            ? customFen
            : ChessPosition.InitialFen;

        ChessPosition pos;
        try
        {
            pos = ChessPosition.FromFen(initialFen);
        }
        catch
        {
            return null;
        }

        string body = StripCommentsAndVariations(string.Join(' ', bodyLines));
        string[] tokens = body.Split([' ', '\t', '\r', '\n'], StringSplitOptions.RemoveEmptyEntries);

        var plies = new List<PgnPly>();
        foreach (string rawToken in tokens)
        {
            string tok = rawToken.Trim();
            if (tok.Length == 0) continue;

            // Skip move numbers like "1.", "1...", "12."
            if (IsMoveNumberToken(tok)) continue;
            // Skip NAGs like "$1"
            if (tok.StartsWith('$')) continue;
            // Stop or skip result markers
            if (tok is "1-0" or "0-1" or "1/2-1/2" or "*") break;

            // Handle stuck move number prefix like "1.e4" or "12...Nf6"
            int dotIdx = tok.LastIndexOf('.');
            if (dotIdx >= 0 && dotIdx + 1 < tok.Length)
            {
                tok = tok[(dotIdx + 1)..];
            }
            if (tok.Length == 0) continue;

            var move = pos.ParseSan(tok);
            if (move is null) break;

            string fenBefore = pos.ToFen();
            Side mover = pos.SideToMove;
            string san = pos.ToSan(move.Value);
            var nextPos = pos.PlayUnchecked(move.Value);

            plies.Add(new PgnPly(
                move.Value,
                san,
                move.Value.Uci,
                fenBefore,
                nextPos.ToFen(),
                mover));
            pos = nextPos;
        }

        if (plies.Count == 0) return null;

        return new ParsedPgnGame(
            White: headers.GetValueOrDefault("White", "White"),
            Black: headers.GetValueOrDefault("Black", "Black"),
            Result: headers.GetValueOrDefault("Result", "*"),
            Event: headers.GetValueOrDefault("Event", "Chess Game"),
            InitialFen: initialFen,
            Plies: plies);
    }

    public static string BuildPgn(
        string eventName,
        string siteName,
        string whiteName,
        string blackName,
        string result,
        IReadOnlyList<string> sanMoves,
        string? initialFen = null)
    {
        var sb = new StringBuilder();
        sb.AppendLine($"[Event \"{EscapeHeader(eventName)}\"]");
        sb.AppendLine($"[Site \"{EscapeHeader(siteName)}\"]");
        sb.AppendLine($"[White \"{EscapeHeader(whiteName)}\"]");
        sb.AppendLine($"[Black \"{EscapeHeader(blackName)}\"]");
        sb.AppendLine($"[Result \"{result}\"]");
        if (!string.IsNullOrWhiteSpace(initialFen) && initialFen != ChessPosition.InitialFen)
        {
            sb.AppendLine($"[SetUp \"1\"]");
            sb.AppendLine($"[FEN \"{initialFen}\"]");
        }
        sb.AppendLine();

        for (int i = 0; i < sanMoves.Count; i++)
        {
            if (i % 2 == 0)
            {
                sb.Append((i / 2) + 1).Append(". ");
            }
            sb.Append(sanMoves[i]).Append(' ');
        }
        sb.Append(result);
        return sb.ToString().Trim();
    }

    private static string EscapeHeader(string value) => value.Replace("\"", "'");

    private static bool IsMoveNumberToken(string tok)
    {
        if (!char.IsDigit(tok[0])) return false;
        foreach (char c in tok)
        {
            if (!char.IsDigit(c) && c != '.') return false;
        }
        return tok.Contains('.');
    }

    private static string StripCommentsAndVariations(string input)
    {
        var sb = new StringBuilder(input.Length);
        int braceDepth = 0;
        int parenDepth = 0;
        bool inLineComment = false;

        for (int i = 0; i < input.Length; i++)
        {
            char c = input[i];
            if (inLineComment)
            {
                if (c is '\n' or '\r')
                {
                    inLineComment = false;
                    sb.Append(' ');
                }
                continue;
            }
            if (braceDepth > 0)
            {
                if (c == '}') braceDepth--;
                continue;
            }
            if (parenDepth > 0)
            {
                if (c == '(') parenDepth++;
                else if (c == ')') parenDepth--;
                continue;
            }
            if (c == ';')
            {
                inLineComment = true;
                continue;
            }
            if (c == '{')
            {
                braceDepth++;
                sb.Append(' ');
                continue;
            }
            if (c == '(')
            {
                parenDepth++;
                sb.Append(' ');
                continue;
            }
            sb.Append(c);
        }
        return sb.ToString();
    }
}
