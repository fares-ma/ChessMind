using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.RegularExpressions;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;

namespace ChessMind.Core.Services;

public sealed record ImportedOnlineGame(
    string Source,
    string White,
    string Black,
    string Result,
    string TimeClass,
    string DateLabel,
    string Pgn,
    int? WhiteRating = null,
    int? BlackRating = null,
    string? Eco = null,
    string? OpeningName = null,
    int MoveCount = 0);

public sealed record OnlinePlayerProfile(
    string Platform,
    string Username,
    string? DisplayName,
    string? Title,
    string? CountryCode,
    int? RapidRating,
    int? BlitzRating,
    int? BulletRating,
    int? BestRating,
    int TotalWins,
    int TotalDraws,
    int TotalLosses,
    string SyncedAtIso);

public sealed record OpeningStatSummary(
    string Name,
    string Eco,
    Side PlayerSide,
    int Games,
    int Wins,
    int Draws,
    int Losses,
    double WinRate,
    string? RecommendedCourseId = null,
    double EloImpactScore = 0.0);

public sealed record RivalRecord(
    string OpponentName,
    int Games,
    int Wins,
    int Draws,
    int Losses,
    int? AvgOpponentElo);

public sealed record BestWinRecord(
    string OpponentName,
    int OpponentRating,
    string OpeningName,
    string DateLabel,
    string TimeClass,
    string Pgn);

public sealed record GameHighlightItem(
    string Kind,
    string TitleAr,
    string TitleEn,
    string SubtitleAr,
    string SubtitleEn,
    string Pgn);

public sealed record OnlineAnalyticsResult(
    IReadOnlyList<OpeningStatSummary> OpeningStats,
    IReadOnlyList<GameHighlightItem> Highlights,
    int RecentWins,
    int RecentDraws,
    int RecentLosses,
    int? BestWinOpponentElo,
    string? BestWinOpponentName,
    int LongestWinStreak = 0,
    IReadOnlyList<RivalRecord>? Rivals = null,
    OpeningStatSummary? StrongestOpening = null,
    OpeningStatSummary? WeakestOpening = null,
    int ExpectedEloGain90Days = 0,
    IReadOnlyList<BestWinRecord>? BestWins = null);

public sealed partial class OnlineGameImporter
{
    private readonly HttpClient _httpClient;

    public OnlineGameImporter(HttpClient? httpClient = null)
    {
        _httpClient = httpClient ?? new HttpClient
        {
            Timeout = TimeSpan.FromSeconds(12),
        };
        if (_httpClient.DefaultRequestHeaders.UserAgent.Count == 0)
        {
            _httpClient.DefaultRequestHeaders.UserAgent.ParseAdd("LotusChessMind/1.0");
        }
    }

    [GeneratedRegex(@"\[Result\s+""([^""]*)""\]", RegexOptions.IgnoreCase)]
    private static partial Regex PgnResultRegex();

    [GeneratedRegex(@"\[ECO\s+""([^""]*)""\]", RegexOptions.IgnoreCase)]
    private static partial Regex PgnEcoRegex();

    [GeneratedRegex(@"\[Opening\s+""([^""]*)""\]", RegexOptions.IgnoreCase)]
    private static partial Regex PgnOpeningRegex();

    [GeneratedRegex(@"\[ECOUrl\s+""([^""]*)""\]", RegexOptions.IgnoreCase)]
    private static partial Regex PgnEcoUrlRegex();

    [GeneratedRegex(@"\d+\.")]
    private static partial Regex MoveNumberRegex();

    public async Task<OnlinePlayerProfile?> FetchChessComProfileAsync(
        string username,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(username))
            return null;

        string escapedUser = Uri.EscapeDataString(username.Trim().ToLowerInvariant());
        string profileUrl = $"https://api.chess.com/pub/player/{escapedUser}";
        using var profileResp = await _httpClient.GetAsync(profileUrl, ct);
        if (profileResp.StatusCode == HttpStatusCode.NotFound)
            return null;
        profileResp.EnsureSuccessStatusCode();

        await using var profileStream = await profileResp.Content.ReadAsStreamAsync(ct);
        using var profileDoc = await JsonDocument.ParseAsync(profileStream, cancellationToken: ct);
        var pRoot = profileDoc.RootElement;

        string canonicalUser = pRoot.TryGetProperty("username", out var uProp) && uProp.ValueKind == JsonValueKind.String
            ? uProp.GetString() ?? username.Trim()
            : username.Trim();
        string? displayName = pRoot.TryGetProperty("name", out var nProp) && nProp.ValueKind == JsonValueKind.String
            ? nProp.GetString()
            : null;
        string? title = pRoot.TryGetProperty("title", out var tProp) && tProp.ValueKind == JsonValueKind.String
            ? tProp.GetString()
            : null;

        string? countryCode = null;
        if (pRoot.TryGetProperty("country", out var cProp) && cProp.ValueKind == JsonValueKind.String)
        {
            string? cUrl = cProp.GetString();
            if (!string.IsNullOrWhiteSpace(cUrl))
            {
                int slash = cUrl.LastIndexOf('/');
                if (slash >= 0 && slash < cUrl.Length - 1)
                    countryCode = cUrl[(slash + 1)..].ToUpperInvariant();
            }
        }

        int? rapid = null, blitz = null, bullet = null;
        int wins = 0, draws = 0, losses = 0;

        try
        {
            string statsUrl = $"https://api.chess.com/pub/player/{escapedUser}/stats";
            using var statsResp = await _httpClient.GetAsync(statsUrl, ct);
            if (statsResp.IsSuccessStatusCode)
            {
                await using var statsStream = await statsResp.Content.ReadAsStreamAsync(ct);
                using var statsDoc = await JsonDocument.ParseAsync(statsStream, cancellationToken: ct);
                var sRoot = statsDoc.RootElement;

                ExtractChessComMode(sRoot, "chess_rapid", ref rapid, ref wins, ref draws, ref losses);
                ExtractChessComMode(sRoot, "chess_blitz", ref blitz, ref wins, ref draws, ref losses);
                ExtractChessComMode(sRoot, "chess_bullet", ref bullet, ref wins, ref draws, ref losses);
            }
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch
        {
            // Profile base info still valid if stats sub-call is rate-limited
        }

        int? best = MaxRating(rapid, blitz, bullet);
        return new OnlinePlayerProfile(
            Platform: "Chess.com",
            Username: canonicalUser,
            DisplayName: displayName,
            Title: title,
            CountryCode: countryCode,
            RapidRating: rapid,
            BlitzRating: blitz,
            BulletRating: bullet,
            BestRating: best,
            TotalWins: wins,
            TotalDraws: draws,
            TotalLosses: losses,
            SyncedAtIso: DateTime.UtcNow.ToString("O"));
    }

    public async Task<OnlinePlayerProfile?> FetchLichessProfileAsync(
        string username,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(username))
            return null;

        string escapedUser = Uri.EscapeDataString(username.Trim());
        string url = $"https://lichess.org/api/user/{escapedUser}";
        using var resp = await _httpClient.GetAsync(url, ct);
        if (resp.StatusCode == HttpStatusCode.NotFound)
            return null;
        resp.EnsureSuccessStatusCode();

        await using var stream = await resp.Content.ReadAsStreamAsync(ct);
        using var doc = await JsonDocument.ParseAsync(stream, cancellationToken: ct);
        var root = doc.RootElement;

        string canonicalUser = root.TryGetProperty("username", out var uProp) && uProp.ValueKind == JsonValueKind.String
            ? uProp.GetString() ?? username.Trim()
            : username.Trim();
        string? title = root.TryGetProperty("title", out var tProp) && tProp.ValueKind == JsonValueKind.String
            ? tProp.GetString()
            : null;
        string? country = GetNestedString(root, "profile", "flag")
            ?? GetNestedString(root, "profile", "country");

        int? rapid = GetNestedInt(root, "perfs", "rapid", "rating");
        int? blitz = GetNestedInt(root, "perfs", "blitz", "rating");
        int? bullet = GetNestedInt(root, "perfs", "bullet", "rating");

        int wins = 0, draws = 0, losses = 0;
        if (root.TryGetProperty("count", out var countObj) && countObj.ValueKind == JsonValueKind.Object)
        {
            wins = GetInt(countObj, "win") ?? 0;
            draws = GetInt(countObj, "draw") ?? 0;
            losses = GetInt(countObj, "loss") ?? 0;
        }

        int? best = MaxRating(rapid, blitz, bullet);
        return new OnlinePlayerProfile(
            Platform: "Lichess",
            Username: canonicalUser,
            DisplayName: canonicalUser,
            Title: title,
            CountryCode: country,
            RapidRating: rapid,
            BlitzRating: blitz,
            BulletRating: bullet,
            BestRating: best,
            TotalWins: wins,
            TotalDraws: draws,
            TotalLosses: losses,
            SyncedAtIso: DateTime.UtcNow.ToString("O"));
    }

    public async Task<IReadOnlyList<ImportedOnlineGame>> FetchChessComGamesAsync(
        string username,
        int max = 15,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(username) || max <= 0)
            return Array.Empty<ImportedOnlineGame>();

        string escapedUser = Uri.EscapeDataString(username.Trim().ToLowerInvariant());
        string archivesUrl = $"https://api.chess.com/pub/player/{escapedUser}/games/archives";

        using var archivesResp = await _httpClient.GetAsync(archivesUrl, ct);
        archivesResp.EnsureSuccessStatusCode();

        await using var archivesStream = await archivesResp.Content.ReadAsStreamAsync(ct);
        using var archivesDoc = await JsonDocument.ParseAsync(archivesStream, cancellationToken: ct);

        if (!archivesDoc.RootElement.TryGetProperty("archives", out var archivesArray) ||
            archivesArray.ValueKind != JsonValueKind.Array ||
            archivesArray.GetArrayLength() == 0)
        {
            return Array.Empty<ImportedOnlineGame>();
        }

        var results = new List<ImportedOnlineGame>(max);
        for (int aIdx = archivesArray.GetArrayLength() - 1; aIdx >= 0 && results.Count < max; aIdx--)
        {
            string? archiveUrl = archivesArray[aIdx].GetString();
            if (string.IsNullOrWhiteSpace(archiveUrl))
                continue;

            using var gamesResp = await _httpClient.GetAsync(archiveUrl, ct);
            if (!gamesResp.IsSuccessStatusCode) continue;

            await using var gamesStream = await gamesResp.Content.ReadAsStreamAsync(ct);
            using var gamesDoc = await JsonDocument.ParseAsync(gamesStream, cancellationToken: ct);

            if (!gamesDoc.RootElement.TryGetProperty("games", out var gamesArray) ||
                gamesArray.ValueKind != JsonValueKind.Array)
            {
                continue;
            }

            for (int i = gamesArray.GetArrayLength() - 1; i >= 0 && results.Count < max; i--)
            {
                var game = gamesArray[i];
                if (!game.TryGetProperty("pgn", out var pgnProp) || pgnProp.ValueKind != JsonValueKind.String)
                    continue;

                string? pgn = pgnProp.GetString();
                if (string.IsNullOrWhiteSpace(pgn))
                    continue;

                string white = GetNestedString(game, "white", "username") ?? "White";
                string black = GetNestedString(game, "black", "username") ?? "Black";
                int? whiteRating = GetNestedInt(game, "white", "rating");
                int? blackRating = GetNestedInt(game, "black", "rating");
                string? whiteResult = GetNestedString(game, "white", "result");
                string? blackResult = GetNestedString(game, "black", "result");
                string result = ResolveChessComResult(whiteResult, blackResult, pgn);
                string timeClass = game.TryGetProperty("time_class", out var tcProp) && tcProp.ValueKind == JsonValueKind.String
                    ? tcProp.GetString() ?? "rapid"
                    : "rapid";

                string dateLabel = game.TryGetProperty("end_time", out var endProp) && endProp.TryGetInt64(out long unixSec)
                    ? DateTimeOffset.FromUnixTimeSeconds(unixSec).UtcDateTime.ToString("yyyy-MM-dd")
                    : string.Empty;

                string? eco = ExtractRegexGroup(PgnEcoRegex(), pgn);
                string? openingName = ExtractOpeningNameFromPgn(pgn);
                int moveCount = EstimateFullMoves(pgn);

                results.Add(new ImportedOnlineGame(
                    Source: "Chess.com",
                    White: white,
                    Black: black,
                    Result: result,
                    TimeClass: timeClass,
                    DateLabel: dateLabel,
                    Pgn: pgn,
                    WhiteRating: whiteRating,
                    BlackRating: blackRating,
                    Eco: eco,
                    OpeningName: openingName,
                    MoveCount: moveCount));
            }
        }

        return results;
    }

    public async Task<IReadOnlyList<ImportedOnlineGame>> FetchLichessGamesAsync(
        string username,
        int max = 15,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(username) || max <= 0)
            return Array.Empty<ImportedOnlineGame>();

        string escapedUser = Uri.EscapeDataString(username.Trim());
        string url = $"https://lichess.org/api/games/user/{escapedUser}?max={max}&pgnInJson=true&opening=true";

        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/x-ndjson"));

        using var resp = await _httpClient.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        resp.EnsureSuccessStatusCode();

        await using var stream = await resp.Content.ReadAsStreamAsync(ct);
        using var reader = new StreamReader(stream);

        var results = new List<ImportedOnlineGame>(max);
        while (results.Count < max)
        {
            ct.ThrowIfCancellationRequested();
            string? line = await reader.ReadLineAsync(ct);
            if (line is null) break;
            if (string.IsNullOrWhiteSpace(line)) continue;

            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;

            if (!root.TryGetProperty("pgn", out var pgnProp) || pgnProp.ValueKind != JsonValueKind.String)
                continue;

            string? pgn = pgnProp.GetString();
            if (string.IsNullOrWhiteSpace(pgn))
                continue;

            string white = ExtractLichessPlayerName(root, "white", "White");
            string black = ExtractLichessPlayerName(root, "black", "Black");
            int? whiteRating = GetNestedInt(root, "players", "white", "rating");
            int? blackRating = GetNestedInt(root, "players", "black", "rating");

            string? eco = GetNestedString(root, "opening", "eco") ?? ExtractRegexGroup(PgnEcoRegex(), pgn);
            string? openingName = GetNestedString(root, "opening", "name") ?? ExtractOpeningNameFromPgn(pgn);

            string? winner = root.TryGetProperty("winner", out var winProp) && winProp.ValueKind == JsonValueKind.String
                ? winProp.GetString()
                : null;
            string? status = root.TryGetProperty("status", out var statusProp) && statusProp.ValueKind == JsonValueKind.String
                ? statusProp.GetString()
                : null;

            string result = ResolveLichessResult(winner, status, pgn);
            string timeClass = root.TryGetProperty("speed", out var speedProp) && speedProp.ValueKind == JsonValueKind.String
                ? speedProp.GetString() ?? "classical"
                : "classical";

            string dateLabel = root.TryGetProperty("createdAt", out var createdProp) && createdProp.TryGetInt64(out long unixMs)
                ? DateTimeOffset.FromUnixTimeMilliseconds(unixMs).UtcDateTime.ToString("yyyy-MM-dd")
                : string.Empty;

            int moveCount = EstimateFullMoves(pgn);

            results.Add(new ImportedOnlineGame(
                Source: "Lichess",
                White: white,
                Black: black,
                Result: result,
                TimeClass: timeClass,
                DateLabel: dateLabel,
                Pgn: pgn,
                WhiteRating: whiteRating,
                BlackRating: blackRating,
                Eco: eco,
                OpeningName: openingName,
                MoveCount: moveCount));
        }

        return results;
    }

    private static void ExtractChessComMode(
        JsonElement statsRoot,
        string modeKey,
        ref int? rating,
        ref int wins,
        ref int draws,
        ref int losses)
    {
        if (!statsRoot.TryGetProperty(modeKey, out var modeObj) || modeObj.ValueKind != JsonValueKind.Object)
            return;

        if (modeObj.TryGetProperty("last", out var lastObj) && lastObj.ValueKind == JsonValueKind.Object)
        {
            rating = GetInt(lastObj, "rating");
        }
        if (modeObj.TryGetProperty("record", out var recObj) && recObj.ValueKind == JsonValueKind.Object)
        {
            wins += GetInt(recObj, "win") ?? 0;
            draws += GetInt(recObj, "draw") ?? 0;
            losses += GetInt(recObj, "loss") ?? 0;
        }
    }

    private static int? MaxRating(params int?[] values)
    {
        int? best = null;
        foreach (int? v in values)
        {
            if (v is { } x && (best is null || x > best.Value))
                best = x;
        }
        return best;
    }

    private static string? GetNestedString(JsonElement parent, string childName, string propName)
    {
        if (parent.TryGetProperty(childName, out var child) &&
            child.ValueKind == JsonValueKind.Object &&
            child.TryGetProperty(propName, out var prop) &&
            prop.ValueKind == JsonValueKind.String)
        {
            return prop.GetString();
        }
        return null;
    }

    private static int? GetNestedInt(JsonElement parent, string childName, string propName)
    {
        if (parent.TryGetProperty(childName, out var child) &&
            child.ValueKind == JsonValueKind.Object)
        {
            return GetInt(child, propName);
        }
        return null;
    }

    private static int? GetNestedInt(JsonElement root, string c1, string c2, string propName)
    {
        if (root.TryGetProperty(c1, out var o1) &&
            o1.ValueKind == JsonValueKind.Object &&
            o1.TryGetProperty(c2, out var o2) &&
            o2.ValueKind == JsonValueKind.Object)
        {
            return GetInt(o2, propName);
        }
        return null;
    }

    private static int? GetInt(JsonElement obj, string propName)
    {
        if (obj.TryGetProperty(propName, out var prop) && prop.TryGetInt32(out int val))
            return val;
        return null;
    }

    private static string ExtractLichessPlayerName(JsonElement root, string sideKey, string fallback)
    {
        if (!root.TryGetProperty("players", out var players) || players.ValueKind != JsonValueKind.Object)
            return fallback;
        if (!players.TryGetProperty(sideKey, out var sideObj) || sideObj.ValueKind != JsonValueKind.Object)
            return fallback;

        if (sideObj.TryGetProperty("user", out var userObj) &&
            userObj.ValueKind == JsonValueKind.Object &&
            userObj.TryGetProperty("name", out var nameProp) &&
            nameProp.ValueKind == JsonValueKind.String)
        {
            return nameProp.GetString() ?? fallback;
        }

        if (sideObj.TryGetProperty("aiLevel", out var aiProp) && aiProp.TryGetInt32(out int level))
            return $"Stockfish Lvl {level}";

        return fallback;
    }

    private static string ResolveChessComResult(string? whiteResult, string? blackResult, string pgn)
    {
        if (string.Equals(whiteResult, "win", StringComparison.OrdinalIgnoreCase))
            return "1-0";
        if (string.Equals(blackResult, "win", StringComparison.OrdinalIgnoreCase))
            return "0-1";

        if (whiteResult is "agreed" or "stalemate" or "repetition" or "insufficient" or "50move" or "timevsinsufficient")
            return "1/2-1/2";

        return ExtractPgnResult(pgn) ?? "*";
    }

    private static string ResolveLichessResult(string? winner, string? status, string pgn)
    {
        if (string.Equals(winner, "white", StringComparison.OrdinalIgnoreCase))
            return "1-0";
        if (string.Equals(winner, "black", StringComparison.OrdinalIgnoreCase))
            return "0-1";

        if (status is "draw" or "stalemate" or "insufficientMaterial" or "fiftyMoves" or "repetition")
            return "1/2-1/2";

        if (status is "aborted" or "started" or "created" or "noStart")
            return "*";

        return ExtractPgnResult(pgn) ?? "1/2-1/2";
    }

    private static string? ExtractPgnResult(string pgn) => ExtractRegexGroup(PgnResultRegex(), pgn);

    private static string? ExtractRegexGroup(Regex regex, string input)
    {
        var match = regex.Match(input);
        return match.Success && !string.IsNullOrWhiteSpace(match.Groups[1].Value)
            ? match.Groups[1].Value.Trim()
            : null;
    }

    private static string? ExtractOpeningNameFromPgn(string pgn)
    {
        string? explicitName = ExtractRegexGroup(PgnOpeningRegex(), pgn);
        if (!string.IsNullOrWhiteSpace(explicitName))
            return explicitName;

        string? url = ExtractRegexGroup(PgnEcoUrlRegex(), pgn);
        if (string.IsNullOrWhiteSpace(url))
            return null;

        int lastSlash = url.LastIndexOf('/');
        if (lastSlash < 0 || lastSlash >= url.Length - 1)
            return null;

        string slug = url[(lastSlash + 1)..];
        return slug.Replace('-', ' ').Trim();
    }

    private static int EstimateFullMoves(string pgn)
    {
        var matches = MoveNumberRegex().Matches(pgn);
        if (matches.Count == 0) return 0;
        string last = matches[^1].Value.TrimEnd('.');
        return int.TryParse(last, out int n) ? n : matches.Count;
    }
}

public static class OnlineAnalyticsService
{
    public static OnlineAnalyticsResult AnalyzeGames(
        string username,
        IReadOnlyList<ImportedOnlineGame> games,
        int? lookbackDays = null)
    {
        if (lookbackDays is > 0 && games.Count > 0)
        {
            DateOnly cutoff = DateOnly.FromDateTime(DateTime.UtcNow).AddDays(-lookbackDays.Value);
            games = games.Where(g =>
                DateOnly.TryParseExact(g.DateLabel, "yyyy-MM-dd", out DateOnly d) && d >= cutoff).ToList();
        }

        if (games.Count == 0)
        {
            return new OnlineAnalyticsResult(
                OpeningStats: Array.Empty<OpeningStatSummary>(),
                Highlights: Array.Empty<GameHighlightItem>(),
                RecentWins: 0,
                RecentDraws: 0,
                RecentLosses: 0,
                BestWinOpponentElo: null,
                BestWinOpponentName: null,
                BestWins: Array.Empty<BestWinRecord>());
        }

        string normalizedUser = (username ?? string.Empty).Trim();
        int totalWins = 0, totalDraws = 0, totalLosses = 0;

        var buckets = new Dictionary<(string Key, Side Side), (string Name, string Eco, int W, int D, int L)>();
        var rivalBuckets = new Dictionary<string, (string Name, int W, int D, int L, long EloSum, int EloCount, int FirstSeenIdx)>(StringComparer.OrdinalIgnoreCase);
        var winRecords = new List<BestWinRecord>();

        ImportedOnlineGame? bestWinGame = null;
        int bestWinOppElo = -1;
        string? bestWinOppName = null;

        ImportedOnlineGame? fastestWinGame = null;
        int fastestWinMoves = int.MaxValue;

        int currentWinStreak = 0;
        int longestWinStreak = 0;

        for (int gIdx = 0; gIdx < games.Count; gIdx++)
        {
            var game = games[gIdx];
            bool userIsWhite = !string.IsNullOrEmpty(normalizedUser)
                ? string.Equals(game.White, normalizedUser, StringComparison.OrdinalIgnoreCase)
                : true;
            Side playerSide = userIsWhite ? Side.White : Side.Black;

            bool isWin = (userIsWhite && game.Result == "1-0") || (!userIsWhite && game.Result == "0-1");
            bool isDraw = game.Result == "1/2-1/2";
            bool isLoss = !isWin && !isDraw && (game.Result is "1-0" or "0-1");

            if (isWin)
            {
                totalWins++;
                currentWinStreak++;
                if (currentWinStreak > longestWinStreak) longestWinStreak = currentWinStreak;
            }
            else if (isDraw)
            {
                totalDraws++;
                currentWinStreak = 0;
            }
            else if (isLoss)
            {
                totalLosses++;
                currentWinStreak = 0;
            }

            string openingLabel = NormalizeOpeningFamily(game.OpeningName, game.Eco);
            string eco = string.IsNullOrWhiteSpace(game.Eco) ? "A00" : game.Eco;
            var key = (openingLabel.ToLowerInvariant(), playerSide);

            if (!buckets.TryGetValue(key, out var b))
                b = (openingLabel, eco, 0, 0, 0);

            if (isWin) b.W++;
            else if (isDraw) b.D++;
            else b.L++;

            buckets[key] = b;

            string oppName = userIsWhite ? game.Black : game.White;
            int? oppElo = userIsWhite ? game.BlackRating : game.WhiteRating;
            if (!string.IsNullOrWhiteSpace(oppName))
            {
                if (!rivalBuckets.TryGetValue(oppName, out var rb))
                    rb = (oppName, 0, 0, 0, 0, 0, gIdx);
                if (isWin) rb.W++;
                else if (isDraw) rb.D++;
                else if (isLoss) rb.L++;
                if (oppElo is > 100)
                {
                    rb.EloSum += oppElo.Value;
                    rb.EloCount++;
                }
                rivalBuckets[oppName] = rb;
            }

            if (isWin)
            {
                if (oppElo is { } elo && elo > 0)
                {
                    winRecords.Add(new BestWinRecord(
                        OpponentName: oppName,
                        OpponentRating: elo,
                        OpeningName: openingLabel,
                        DateLabel: game.DateLabel,
                        TimeClass: game.TimeClass,
                        Pgn: game.Pgn));
                }

                if (oppElo is { } elo2 && elo2 > bestWinOppElo)
                {
                    bestWinOppElo = elo2;
                    bestWinOppName = oppName;
                    bestWinGame = game;
                }

                int moveCount = game.MoveCount > 0 ? game.MoveCount : EstimatePliesFallback(game.Pgn);
                if (moveCount > 0 && moveCount < fastestWinMoves)
                {
                    fastestWinMoves = moveCount;
                    fastestWinGame = game;
                }
            }
        }

        int totalScoredGames = totalWins + totalDraws + totalLosses;
        double avgWinPct = totalScoredGames > 0 ? (totalWins * 100.0) / totalScoredGames : 50.0;

        var openingStats = buckets
            .Select(kv =>
            {
                var b = kv.Value;
                Side side = kv.Key.Side;
                int total = b.W + b.D + b.L;
                double winRate = total > 0 ? (b.W * 100.0) / total : 0.0;
                double eloImpact = total > 0 ? Math.Round((winRate - avgWinPct) * Math.Sqrt(total) * 0.45, 1) : 0.0;
                string? recCourseId = MatchCourseId(b.Name, b.Eco, side);
                return new OpeningStatSummary(
                    Name: b.Name,
                    Eco: b.Eco,
                    PlayerSide: side,
                    Games: total,
                    Wins: b.W,
                    Draws: b.D,
                    Losses: b.L,
                    WinRate: Math.Round(winRate, 1),
                    RecommendedCourseId: recCourseId,
                    EloImpactScore: eloImpact);
            })
            .OrderByDescending(o => o.Games)
            .ThenByDescending(o => o.WinRate)
            .Take(12)
            .ToList();

        var minTwoGames = openingStats.Where(o => o.Games >= 2).ToList();
        var impactPool = minTwoGames.Count > 0 ? minTwoGames : openingStats;
        OpeningStatSummary? strongestOpening = impactPool
            .OrderByDescending(o => o.EloImpactScore)
            .ThenByDescending(o => o.WinRate)
            .FirstOrDefault();
        OpeningStatSummary? weakestOpening = impactPool
            .OrderBy(o => o.EloImpactScore)
            .ThenBy(o => o.WinRate)
            .FirstOrDefault();
        if (strongestOpening is not null && weakestOpening is not null && ReferenceEquals(strongestOpening, weakestOpening) && impactPool.Count == 1)
        {
            if (weakestOpening.WinRate >= 50.0) weakestOpening = null;
        }

        var frequentRivals = rivalBuckets.Values
            .Where(r => r.W + r.D + r.L >= 2)
            .OrderByDescending(r => r.W + r.D + r.L)
            .ThenBy(r => r.FirstSeenIdx)
            .Take(6)
            .ToList();
        var selectedRivals = (frequentRivals.Count > 0
            ? frequentRivals
            : rivalBuckets.Values.OrderBy(r => r.FirstSeenIdx).Take(4))
            .Select(r => new RivalRecord(
                OpponentName: r.Name,
                Games: r.W + r.D + r.L,
                Wins: r.W,
                Draws: r.D,
                Losses: r.L,
                AvgOpponentElo: r.EloCount > 0 ? (int)Math.Round((double)r.EloSum / r.EloCount) : null))
            .ToList();

        int expectedGain90Days = weakestOpening is not null && weakestOpening.WinRate < 50.0
            ? Math.Clamp((int)Math.Round(55 + ((50.0 - weakestOpening.WinRate) * 2.4)), 55, 175)
            : 45;

        var highlights = new List<GameHighlightItem>(3);
        if (bestWinGame is not null && bestWinOppName is not null)
        {
            highlights.Add(new GameHighlightItem(
                Kind: "best_win",
                TitleAr: $"أفضل انتصار ({bestWinOppElo})",
                TitleEn: $"Best Win ({bestWinOppElo})",
                SubtitleAr: $"فزت ضد {bestWinOppName} ({bestWinGame.DateLabel})",
                SubtitleEn: $"Beat {bestWinOppName} ({bestWinGame.DateLabel})",
                Pgn: bestWinGame.Pgn));
        }

        if (fastestWinGame is not null && fastestWinMoves < 40)
        {
            string opp = string.Equals(fastestWinGame.White, normalizedUser, StringComparison.OrdinalIgnoreCase)
                ? fastestWinGame.Black
                : fastestWinGame.White;
            highlights.Add(new GameHighlightItem(
                Kind: "sprinter",
                TitleAr: $"فوز خاطف في {fastestWinMoves} نقلة",
                TitleEn: $"Sprinter Win in {fastestWinMoves} Moves",
                SubtitleAr: $"أمام {opp}",
                SubtitleEn: $"Against {opp}",
                Pgn: fastestWinGame.Pgn));
        }

        var topOpening = openingStats.FirstOrDefault(o => o.Games >= 2) ?? openingStats.FirstOrDefault();
        if (topOpening is not null)
        {
            var sampleOpeningGame = games.FirstOrDefault(g =>
                string.Equals(NormalizeOpeningFamily(g.OpeningName, g.Eco), topOpening.Name, StringComparison.OrdinalIgnoreCase))
                ?? games[0];
            highlights.Add(new GameHighlightItem(
                Kind: "opening",
                TitleAr: $"افتتاحك الأكثر لعباً: {topOpening.Name}",
                TitleEn: $"Top Opening: {topOpening.Name}",
                SubtitleAr: $"{topOpening.Games} مباريات • نسبة الفوز {topOpening.WinRate:F0}%",
                SubtitleEn: $"{topOpening.Games} games • {topOpening.WinRate:F0}% win rate",
                Pgn: sampleOpeningGame.Pgn));
        }

        var bestWins = winRecords
            .OrderByDescending(w => w.OpponentRating)
            .Take(3)
            .ToList();

        return new OnlineAnalyticsResult(
            OpeningStats: openingStats,
            Highlights: highlights,
            RecentWins: totalWins,
            RecentDraws: totalDraws,
            RecentLosses: totalLosses,
            BestWinOpponentElo: bestWinOppElo > 0 ? bestWinOppElo : null,
            BestWinOpponentName: bestWinOppName,
            LongestWinStreak: longestWinStreak,
            Rivals: selectedRivals,
            StrongestOpening: strongestOpening,
            WeakestOpening: weakestOpening,
            ExpectedEloGain90Days: expectedGain90Days,
            BestWins: bestWins);
    }

    private static string NormalizeOpeningFamily(string? rawName, string? eco)
    {
        if (!string.IsNullOrWhiteSpace(rawName))
        {
            int colon = rawName.IndexOf(':');
            string main = colon > 0 ? rawName[..colon] : rawName;
            main = main.Trim();
            if (main.Length > 0) return main;
        }
        return string.IsNullOrWhiteSpace(eco) ? "Standard Chess" : $"ECO {eco}";
    }

    private static int EstimatePliesFallback(string pgn)
    {
        var parsed = PgnParser.Parse(pgn);
        return parsed is null ? 0 : (parsed.Plies.Count + 1) / 2;
    }

    private static string? MatchCourseId(string openingName, string eco, Side playerSide)
    {
        string lower = openingName.ToLowerInvariant();
        foreach (var course in OpeningsData.All)
        {
            if (course.PlayerSide != playerSide) continue;
            if (course.NameEn.ToLowerInvariant().Contains(lower) ||
                lower.Contains(course.NameEn.Split('(')[0].Trim().ToLowerInvariant()) ||
                (!string.IsNullOrEmpty(eco) && eco.StartsWith(course.Eco[..2], StringComparison.OrdinalIgnoreCase)))
            {
                return course.Id;
            }
        }
        return null;
    }
}
