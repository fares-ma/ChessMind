namespace ChessMind.Core.Services;

public sealed record ParsedOnlineAccount(string Platform, string Username, bool WasUrlOrPrefix);

/// <summary>
/// Parses Chess.com / Lichess profile URLs, @handles, prefixed identifiers, or raw usernames.
/// Examples supported:
/// - https://www.chess.com/member/hikaru
/// - chess.com/stats/live/rapid/hikaru
/// - https://lichess.org/@/DrNykterstein/all
/// - lichess:magnus
/// - hikaru
/// </summary>
public static class OnlineAccountParser
{
    public static ParsedOnlineAccount? Parse(string? rawInput, string defaultPlatform = "chesscom")
    {
        if (string.IsNullOrWhiteSpace(rawInput))
            return null;

        string trimmed = rawInput.Trim();
        string fallbackPlatform = NormalizePlatform(defaultPlatform);

        // Explicit scheme or domain anywhere in the string.
        if (trimmed.Contains("chess.com", StringComparison.OrdinalIgnoreCase))
        {
            string? user = ExtractChessComUsername(trimmed);
            return string.IsNullOrWhiteSpace(user) ? null : new ParsedOnlineAccount("chesscom", user, true);
        }

        if (trimmed.Contains("lichess.org", StringComparison.OrdinalIgnoreCase))
        {
            string? user = ExtractLichessUsername(trimmed);
            return string.IsNullOrWhiteSpace(user) ? null : new ParsedOnlineAccount("lichess", user, true);
        }

        // Prefixes: chesscom:user / cc:user / lichess:user / lc:user
        int colonIdx = trimmed.IndexOf(':');
        if (colonIdx > 0 && !trimmed.Contains('/'))
        {
            string prefix = trimmed[..colonIdx].Trim().ToLowerInvariant();
            string rest = CleanUsernameToken(trimmed[(colonIdx + 1)..]);
            if (string.IsNullOrWhiteSpace(rest))
                return null;

            if (prefix is "chesscom" or "chess.com" or "cc")
                return new ParsedOnlineAccount("chesscom", rest, true);
            if (prefix is "lichess" or "lichess.org" or "lc")
                return new ParsedOnlineAccount("lichess", rest, true);
        }

        // Plain username or @username
        string plain = CleanUsernameToken(trimmed);
        return string.IsNullOrWhiteSpace(plain) ? null : new ParsedOnlineAccount(fallbackPlatform, plain, false);
    }

    private static string NormalizePlatform(string? platform)
        => string.Equals(platform?.Trim(), "lichess", StringComparison.OrdinalIgnoreCase)
            ? "lichess"
            : "chesscom";

    private static string? ExtractChessComUsername(string raw)
    {
        if (!TryBuildUri(raw, out Uri? uri) || uri is null)
            return null;

        string[] segments = uri.AbsolutePath
            .Split('/', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

        if (segments.Length == 0)
            return null;

        // Look for /member/<user>, /members/<user>, /players/<user>, /live/<user>, /games/archive/<user>, /stats/.../<user>
        for (int i = 0; i < segments.Length - 1; i++)
        {
            string seg = segments[i].ToLowerInvariant();
            if (seg is "member" or "members" or "players" or "profile" or "u")
                return CleanUsernameToken(segments[i + 1]);
        }

        // /stats/live/rapid/<user> or trailing username
        string last = CleanUsernameToken(segments[^1]);
        return IsReservedSegment(last) ? null : last;
    }

    private static string? ExtractLichessUsername(string raw)
    {
        if (!TryBuildUri(raw, out Uri? uri) || uri is null)
            return null;

        string[] segments = uri.AbsolutePath
            .Split('/', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

        if (segments.Length == 0)
            return null;

        // /@/<username>/...
        for (int i = 0; i < segments.Length - 1; i++)
        {
            if (segments[i] == "@" || segments[i].Equals("player", StringComparison.OrdinalIgnoreCase))
                return CleanUsernameToken(segments[i + 1]);
        }

        // /@username
        if (segments[0].StartsWith('@'))
            return CleanUsernameToken(segments[0]);

        string candidate = CleanUsernameToken(segments[^1]);
        return IsReservedSegment(candidate) ? null : candidate;
    }

    private static bool TryBuildUri(string raw, out Uri? uri)
    {
        string normalized = raw.Contains("://", StringComparison.Ordinal)
            ? raw
            : $"https://{raw.TrimStart('/')}";

        return Uri.TryCreate(normalized, UriKind.Absolute, out uri);
    }

    private static string CleanUsernameToken(string token)
    {
        string cleaned = token.Trim().TrimStart('@').TrimEnd('/');
        int qIdx = cleaned.IndexOfAny(['?', '#', '&', ' ']);
        if (qIdx >= 0)
            cleaned = cleaned[..qIdx];

        return cleaned.Trim();
    }

    private static bool IsReservedSegment(string token)
        => string.IsNullOrWhiteSpace(token)
        || token.Equals("member", StringComparison.OrdinalIgnoreCase)
        || token.Equals("stats", StringComparison.OrdinalIgnoreCase)
        || token.Equals("games", StringComparison.OrdinalIgnoreCase)
        || token.Equals("play", StringComparison.OrdinalIgnoreCase);
}
