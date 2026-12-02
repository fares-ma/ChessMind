using System.Globalization;
using System.IO.Compression;
using System.Reflection;

namespace ChessMind.Core.Data;

public sealed record OpeningMoveStat(
    string Uci,
    string San,
    int WhiteWins,
    int Draws,
    int BlackWins,
    int AvgElo)
{
    public int TotalGames => WhiteWins + Draws + BlackWins;
    public double WhitePct => TotalGames <= 0 ? 0.0 : (100.0 * WhiteWins) / TotalGames;
    public double DrawPct => TotalGames <= 0 ? 0.0 : (100.0 * Draws) / TotalGames;
    public double BlackPct => TotalGames <= 0 ? 0.0 : (100.0 * BlackWins) / TotalGames;
}

public sealed record OpeningPositionStats(
    string PositionKey,
    IReadOnlyList<OpeningMoveStat> Moves)
{
    public int WhiteWins => Moves.Sum(m => m.WhiteWins);
    public int Draws => Moves.Sum(m => m.Draws);
    public int BlackWins => Moves.Sum(m => m.BlackWins);
    public int TotalGames => WhiteWins + Draws + BlackWins;
}

/// <summary>
/// Offline W/D/L opening explorer database (~7,206 move records from CC0 human/club games).
/// </summary>
public sealed class OpeningStatsDatabase
{
    private static readonly Lazy<OpeningStatsDatabase> LazyInstance = new(Build, LazyThreadSafetyMode.ExecutionAndPublication);
    public static OpeningStatsDatabase Instance => LazyInstance.Value;

    private readonly Dictionary<string, OpeningPositionStats> _byPrefix;
    public int PositionCount => _byPrefix.Count;
    public int TotalMoveEntries { get; }

    private OpeningStatsDatabase(Dictionary<string, OpeningPositionStats> byPrefix, int totalEntries)
    {
        _byPrefix = byPrefix;
        TotalMoveEntries = totalEntries;
    }

    public OpeningPositionStats? StatsForPrefix(IReadOnlyList<string> uciMoves)
    {
        string key = uciMoves.Count == 0
            ? string.Empty
            : string.Join(" ", uciMoves.Where(m => !string.IsNullOrWhiteSpace(m)).Select(m => m.Trim().ToLowerInvariant()));
        return _byPrefix.TryGetValue(key, out OpeningPositionStats? stats) ? stats : null;
    }

    private static OpeningStatsDatabase Build()
    {
        Dictionary<string, List<OpeningMoveStat>> grouped = new(StringComparer.Ordinal);
        int count = 0;

        Assembly asm = typeof(OpeningStatsDatabase).Assembly;
        string? resName = asm.GetManifestResourceNames()
            .FirstOrDefault(n => n.EndsWith("opening_stats_cc0.tsv.gz", StringComparison.OrdinalIgnoreCase));

        if (resName is not null)
        {
            using Stream? stream = asm.GetManifestResourceStream(resName);
            if (stream is not null)
            {
                using var gz = new GZipStream(stream, CompressionMode.Decompress);
                using var reader = new StreamReader(gz);
                while (reader.ReadLine() is { } rawLine)
                {
                    if (string.IsNullOrEmpty(rawLine)) continue;
                    // Important: do NOT trim rawLine because startpos prefix rows begin with '\t'.
                    string[] parts = rawLine.Split('\t');
                    if (parts.Length < 7) continue;

                    string prefixKey = parts[0].Trim().ToLowerInvariant();
                    string uci = parts[1].Trim().ToLowerInvariant();
                    string san = parts[2].Trim();
                    if (uci.Length == 0 || san.Length == 0) continue;

                    if (!int.TryParse(parts[3].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out int w)) continue;
                    if (!int.TryParse(parts[4].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out int d)) continue;
                    if (!int.TryParse(parts[5].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out int b)) continue;
                    if (!int.TryParse(parts[6].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out int elo)) continue;

                    if (!grouped.TryGetValue(prefixKey, out List<OpeningMoveStat>? list))
                    {
                        list = [];
                        grouped[prefixKey] = list;
                    }
                    list.Add(new OpeningMoveStat(uci, san, w, d, b, elo));
                    count++;
                }
            }
        }

        Dictionary<string, OpeningPositionStats> frozen = new(grouped.Count, StringComparer.Ordinal);
        foreach ((string key, List<OpeningMoveStat> list) in grouped)
        {
            list.Sort((a, b) => b.TotalGames.CompareTo(a.TotalGames));
            frozen[key] = new OpeningPositionStats(key, list);
        }

        return new OpeningStatsDatabase(frozen, count);
    }
}
