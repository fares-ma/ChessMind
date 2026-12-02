using System.Collections.Concurrent;
using System.Text.Json;

namespace ChessMind.Core.Services;

public sealed record CloudEvalResult(
    int? Centipawns,
    int? MateIn,
    int Depth,
    string? BestMoveUci,
    IReadOnlyList<string> Pv);

public sealed record OpeningMasterMove(
    string Uci,
    string San,
    long WhiteWins,
    long Draws,
    long BlackWins)
{
    public long TotalGames => WhiteWins + Draws + BlackWins;

    public int WhitePct => TotalGames == 0 ? 0 : (int)Math.Round(100.0 * WhiteWins / TotalGames);
    public int DrawPct => TotalGames == 0 ? 0 : (int)Math.Round(100.0 * Draws / TotalGames);
    public int BlackPct => TotalGames == 0 ? 0 : (int)Math.Round(100.0 * BlackWins / TotalGames);
}

public sealed record OpeningExplorerResult(
    long WhiteWins,
    long Draws,
    long BlackWins,
    string? OpeningName,
    IReadOnlyList<OpeningMasterMove> TopMoves)
{
    public long TotalGames => WhiteWins + Draws + BlackWins;
}

public sealed record TablebaseMove(
    string Uci,
    string San,
    string Category,
    int? Dtz,
    int? Dtm);

public sealed record TablebaseResult(
    string Category,
    int? Dtz,
    int? Dtm,
    IReadOnlyList<TablebaseMove> Moves);

public sealed record DailyLichessPuzzle(
    string Id,
    int Rating,
    string Fen,
    string LastMoveUci,
    IReadOnlyList<string> SolutionUcis,
    IReadOnlyList<string> Themes);

/// <summary>
/// Free, unauthenticated public Lichess APIs (no API keys required, AOT-safe JsonDocument parsing,
/// short timeout, thread-safe in-memory cache, and graceful null fallback offline).
/// </summary>
public sealed class LichessCloudService
{
    private readonly HttpClient _http;
    private readonly ConcurrentDictionary<string, CloudEvalResult> _evalCache = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<string, OpeningExplorerResult> _explorerCache = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<string, TablebaseResult> _tablebaseCache = new(StringComparer.Ordinal);
    private DailyLichessPuzzle? _dailyPuzzleCache;
    private DateOnly _dailyPuzzleDate;

    public LichessCloudService(HttpClient? httpClient = null)
    {
        _http = httpClient ?? new HttpClient
        {
            Timeout = TimeSpan.FromSeconds(4.5)
        };
        if (!_http.DefaultRequestHeaders.UserAgent.Any())
            _http.DefaultRequestHeaders.UserAgent.ParseAdd("FaresChess/2.0 (Educational Chess Trainer)");
    }

    public async Task<CloudEvalResult?> GetCloudEvalAsync(string fen, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(fen))
            return null;

        if (_evalCache.TryGetValue(fen, out CloudEvalResult? cached))
            return cached;

        try
        {
            string url = $"https://lichess.org/api/cloud-eval?fen={Uri.EscapeDataString(fen)}&multiPv=1";
            using HttpResponseMessage response = await _http.GetAsync(url, ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return null;

            string json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            using JsonDocument doc = JsonDocument.Parse(json);
            JsonElement root = doc.RootElement;

            int depth = root.TryGetProperty("depth", out JsonElement dEl) && dEl.TryGetInt32(out int d) ? d : 0;
            if (!root.TryGetProperty("pvs", out JsonElement pvsEl) || pvsEl.ValueKind != JsonValueKind.Array || pvsEl.GetArrayLength() == 0)
                return null;

            JsonElement pv0 = pvsEl[0];
            int? cp = pv0.TryGetProperty("cp", out JsonElement cpEl) && cpEl.TryGetInt32(out int cpVal) ? cpVal : null;
            int? mate = pv0.TryGetProperty("mate", out JsonElement mateEl) && mateEl.TryGetInt32(out int mVal) ? mVal : null;
            string movesStr = pv0.TryGetProperty("moves", out JsonElement movesEl) ? movesEl.GetString() ?? string.Empty : string.Empty;
            string[] pvMoves = movesStr.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

            CloudEvalResult result = new(
                Centipawns: cp,
                MateIn: mate,
                Depth: depth,
                BestMoveUci: pvMoves.Length > 0 ? pvMoves[0] : null,
                Pv: pvMoves);

            _evalCache[fen] = result;
            return result;
        }
        catch
        {
            return null;
        }
    }

    public Task<OpeningExplorerResult?> GetOpeningExplorerAsync(string fen, int targetElo = 1200, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(fen))
            return Task.FromResult<OpeningExplorerResult?>(null);

        string ratingBucket = SelectLichessRatingBucket(targetElo);
        string cacheKey = $"{ratingBucket}|{fen}";
        string url =
            $"https://explorer.lichess.ovh/lichess?variant=standard&speeds=blitz,rapid,classical&ratings={ratingBucket}&topGames=0&recentGames=0&moves=6&fen={Uri.EscapeDataString(fen)}";
        return FetchOpeningExplorerAsync(cacheKey, url, ct);
    }

    public Task<OpeningExplorerResult?> GetMastersExplorerAsync(string fen, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(fen))
            return Task.FromResult<OpeningExplorerResult?>(null);

        string cacheKey = $"masters|{fen}";
        string url =
            $"https://explorer.lichess.ovh/masters?topGames=0&recentGames=0&moves=6&fen={Uri.EscapeDataString(fen)}";
        return FetchOpeningExplorerAsync(cacheKey, url, ct);
    }

    private async Task<OpeningExplorerResult?> FetchOpeningExplorerAsync(string cacheKey, string url, CancellationToken ct)
    {
        if (_explorerCache.TryGetValue(cacheKey, out OpeningExplorerResult? cached))
            return cached;

        try
        {
            using HttpResponseMessage response = await _http.GetAsync(url, ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return null;

            string json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            OpeningExplorerResult result = ParseOpeningExplorerJson(json);
            _explorerCache[cacheKey] = result;
            return result;
        }
        catch
        {
            return null;
        }
    }

    internal static OpeningExplorerResult ParseOpeningExplorerJson(string json)
    {
        using JsonDocument doc = JsonDocument.Parse(json);
        JsonElement root = doc.RootElement;

        long white = root.TryGetProperty("white", out JsonElement wEl) && wEl.TryGetInt64(out long wVal) ? wVal : 0;
        long draws = root.TryGetProperty("draws", out JsonElement dEl) && dEl.TryGetInt64(out long dVal) ? dVal : 0;
        long black = root.TryGetProperty("black", out JsonElement bEl) && bEl.TryGetInt64(out long bVal) ? bVal : 0;

        string? openingName = null;
        if (root.TryGetProperty("opening", out JsonElement opEl) && opEl.ValueKind == JsonValueKind.Object &&
            opEl.TryGetProperty("name", out JsonElement nameEl))
        {
            openingName = nameEl.GetString();
        }

        List<OpeningMasterMove> moves = [];
        if (root.TryGetProperty("moves", out JsonElement movesEl) && movesEl.ValueKind == JsonValueKind.Array)
        {
            foreach (JsonElement m in movesEl.EnumerateArray())
            {
                string uci = m.TryGetProperty("uci", out JsonElement uEl) ? uEl.GetString() ?? string.Empty : string.Empty;
                string san = m.TryGetProperty("san", out JsonElement sEl) ? sEl.GetString() ?? uci : uci;
                if (string.IsNullOrWhiteSpace(uci))
                    continue;

                long mw = m.TryGetProperty("white", out JsonElement mwEl) && mwEl.TryGetInt64(out long mwv) ? mwv : 0;
                long md = m.TryGetProperty("draws", out JsonElement mdEl) && mdEl.TryGetInt64(out long mdv) ? mdv : 0;
                long mb = m.TryGetProperty("black", out JsonElement mbEl) && mbEl.TryGetInt64(out long mbv) ? mbv : 0;
                moves.Add(new OpeningMasterMove(uci, san, mw, md, mb));
            }
        }

        return new OpeningExplorerResult(white, draws, black, openingName, moves);
    }

    public static int CountFenPieces(string fen)
    {
        if (string.IsNullOrWhiteSpace(fen)) return 32;
        int count = 0;
        foreach (char c in fen)
        {
            if (c == ' ') break;
            if (char.IsLetter(c)) count++;
        }
        return count;
    }

    public async Task<TablebaseResult?> GetTablebaseAsync(string fen, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(fen) || CountFenPieces(fen) > 7)
            return null;

        if (_tablebaseCache.TryGetValue(fen, out TablebaseResult? cached))
            return cached;

        try
        {
            string url = $"https://tablebase.lichess.ovh/standard?fen={Uri.EscapeDataString(fen)}";
            using HttpResponseMessage response = await _http.GetAsync(url, ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return null;

            string json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            using JsonDocument doc = JsonDocument.Parse(json);
            JsonElement root = doc.RootElement;

            string category = root.TryGetProperty("category", out JsonElement catEl) ? catEl.GetString() ?? "unknown" : "unknown";
            int? dtz = root.TryGetProperty("dtz", out JsonElement dtzEl) && dtzEl.TryGetInt32(out int dtzv) ? dtzv : null;
            int? dtm = root.TryGetProperty("dtm", out JsonElement dtmEl) && dtmEl.TryGetInt32(out int dtmv) ? dtmv : null;

            List<TablebaseMove> moves = [];
            if (root.TryGetProperty("moves", out JsonElement movesEl) && movesEl.ValueKind == JsonValueKind.Array)
            {
                foreach (JsonElement m in movesEl.EnumerateArray())
                {
                    string uci = m.TryGetProperty("uci", out JsonElement uEl) ? uEl.GetString() ?? string.Empty : string.Empty;
                    if (string.IsNullOrWhiteSpace(uci)) continue;
                    string san = m.TryGetProperty("san", out JsonElement sEl) ? sEl.GetString() ?? uci : uci;
                    string mCat = m.TryGetProperty("category", out JsonElement mcEl) ? mcEl.GetString() ?? "unknown" : "unknown";
                    int? mDtz = m.TryGetProperty("dtz", out JsonElement mdEl) && mdEl.TryGetInt32(out int mdv) ? mdv : null;
                    int? mDtm = m.TryGetProperty("dtm", out JsonElement mtEl) && mtEl.TryGetInt32(out int mtv) ? mtv : null;
                    moves.Add(new TablebaseMove(uci, san, mCat, mDtz, mDtm));
                }
            }

            var result = new TablebaseResult(category, dtz, dtm, moves);
            _tablebaseCache[fen] = result;
            return result;
        }
        catch
        {
            return null;
        }
    }

    public async Task<DailyLichessPuzzle?> GetDailyPuzzleAsync(CancellationToken ct = default)
    {
        DateOnly today = DateOnly.FromDateTime(DateTime.UtcNow);
        if (_dailyPuzzleCache is not null && _dailyPuzzleDate == today)
            return _dailyPuzzleCache;

        try
        {
            using HttpResponseMessage response = await _http.GetAsync("https://lichess.org/api/puzzle/daily", ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return null;

            string json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            using JsonDocument doc = JsonDocument.Parse(json);
            if (!doc.RootElement.TryGetProperty("puzzle", out JsonElement pEl) || pEl.ValueKind != JsonValueKind.Object)
                return null;

            string id = pEl.TryGetProperty("id", out JsonElement idEl) ? idEl.GetString() ?? "daily" : "daily";
            int rating = pEl.TryGetProperty("rating", out JsonElement rEl) && rEl.TryGetInt32(out int rv) ? rv : 1500;
            string fen = pEl.TryGetProperty("fen", out JsonElement fEl) ? fEl.GetString() ?? string.Empty : string.Empty;
            string lastMove = pEl.TryGetProperty("lastMove", out JsonElement lmEl) ? lmEl.GetString() ?? string.Empty : string.Empty;

            if (string.IsNullOrWhiteSpace(fen))
                return null;

            List<string> solution = [];
            if (pEl.TryGetProperty("solution", out JsonElement solEl) && solEl.ValueKind == JsonValueKind.Array)
            {
                foreach (JsonElement s in solEl.EnumerateArray())
                {
                    string? uci = s.GetString();
                    if (!string.IsNullOrWhiteSpace(uci)) solution.Add(uci);
                }
            }
            if (solution.Count == 0) return null;

            List<string> themes = [];
            if (pEl.TryGetProperty("themes", out JsonElement thEl) && thEl.ValueKind == JsonValueKind.Array)
            {
                foreach (JsonElement t in thEl.EnumerateArray())
                {
                    string? th = t.GetString();
                    if (!string.IsNullOrWhiteSpace(th)) themes.Add(th);
                }
            }

            var puzzle = new DailyLichessPuzzle(id, rating, fen, lastMove, solution, themes);
            _dailyPuzzleCache = puzzle;
            _dailyPuzzleDate = today;
            return puzzle;
        }
        catch
        {
            return null;
        }
    }

    public static string SelectLichessRatingBucket(int elo) => elo switch
    {
        < 900 => "400,1000",
        < 1150 => "1000,1200",
        < 1350 => "1200,1400",
        < 1550 => "1400,1600",
        < 1750 => "1600,1800",
        < 1950 => "1800,2000",
        < 2150 => "2000,2200",
        _ => "2200,2500"
    };
}
