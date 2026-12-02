using System.Text.Json;

namespace ChessMind.Core.Services;

public sealed record ChessTournamentInfo(
    string Id,
    string Name,
    string City,
    string Country,
    string Date,
    string Category,
    bool FideRated);

/// <summary>
/// Free unauthenticated TourneyRadar client (discovered from public-apis/public-apis)
/// retrieving upcoming worldwide &amp; local OTB FIDE-rated chess tournaments with safe offline fallback.
/// </summary>
public sealed class TourneyRadarService
{
    private readonly HttpClient _http;
    private IReadOnlyList<ChessTournamentInfo>? _cachedList;

    public TourneyRadarService(HttpClient? httpClient = null)
    {
        _http = httpClient ?? new HttpClient { Timeout = TimeSpan.FromSeconds(6) };
        if (!_http.DefaultRequestHeaders.UserAgent.Any())
            _http.DefaultRequestHeaders.UserAgent.ParseAdd("FaresChess/4.0 (Educational Chess Trainer)");
    }

    public async Task<IReadOnlyList<ChessTournamentInfo>> GetUpcomingTournamentsAsync(
        string? query = null,
        int limit = 20,
        CancellationToken ct = default)
    {
        bool hasQuery = !string.IsNullOrWhiteSpace(query);
        if (!hasQuery && _cachedList is { Count: > 0 })
            return _cachedList;

        try
        {
            string url = hasQuery
                ? $"https://tourneyradar-api.vercel.app/v1/search?q={Uri.EscapeDataString(query!.Trim())}&limit={limit}"
                : $"https://tourneyradar-api.vercel.app/v1/tournaments?limit={limit}";

            using HttpResponseMessage response = await _http.GetAsync(url, ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return Array.Empty<ChessTournamentInfo>();

            string json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            using JsonDocument doc = JsonDocument.Parse(json);
            if (!doc.RootElement.TryGetProperty("data", out JsonElement dataEl) ||
                dataEl.ValueKind != JsonValueKind.Array)
            {
                return Array.Empty<ChessTournamentInfo>();
            }

            List<ChessTournamentInfo> list = [];
            foreach (JsonElement item in dataEl.EnumerateArray())
            {
                string id = item.TryGetProperty("id", out JsonElement idEl) ? idEl.GetString() ?? Guid.NewGuid().ToString("N") : Guid.NewGuid().ToString("N");
                string name = item.TryGetProperty("name", out JsonElement nEl) ? nEl.GetString() ?? string.Empty : string.Empty;
                if (string.IsNullOrWhiteSpace(name))
                    continue;

                string city = item.TryGetProperty("city", out JsonElement cEl) ? cEl.GetString() ?? string.Empty : string.Empty;
                string country = item.TryGetProperty("country", out JsonElement coEl) ? coEl.GetString() ?? string.Empty : string.Empty;
                string date = item.TryGetProperty("date", out JsonElement dEl) ? dEl.GetString() ?? string.Empty : string.Empty;
                string category = item.TryGetProperty("category", out JsonElement catEl) ? catEl.GetString() ?? "Classical" : "Classical";
                bool fideRated = item.TryGetProperty("fide_rated", out JsonElement fEl) && fEl.ValueKind == JsonValueKind.True;

                list.Add(new ChessTournamentInfo(id, name, city, country, date, category, fideRated));
            }

            if (!hasQuery && list.Count > 0)
                _cachedList = list;

            return list;
        }
        catch
        {
            return Array.Empty<ChessTournamentInfo>();
        }
    }
}
