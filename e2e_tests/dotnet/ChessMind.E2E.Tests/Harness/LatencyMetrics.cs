using System.Collections.Concurrent;
using System.Globalization;
using System.Text;

namespace ChessMind.E2E.Tests.Harness;

public sealed record LatencySample(string Endpoint, int StatusCode, double ElapsedMs, bool Success);

public sealed class LatencyMetrics
{
    private readonly ConcurrentBag<LatencySample> _samples = new();

    public void Record(string endpoint, int statusCode, double elapsedMs, bool success) =>
        _samples.Add(new LatencySample(endpoint, statusCode, elapsedMs, success));

    public IReadOnlyList<LatencySample> Samples => _samples.ToArray();

    public int TotalCount => _samples.Count;

    public double ErrorRate
    {
        get
        {
            var all = _samples.ToArray();
            if (all.Length == 0) return 0.0;
            int failures = all.Count(s => !s.Success);
            return (double)failures / all.Length;
        }
    }

    public double Percentile(double percentile, string? endpoint = null)
    {
        if (percentile is < 0 or > 100)
            throw new ArgumentOutOfRangeException(nameof(percentile));

        var values = _samples
            .Where(s => endpoint is null || string.Equals(s.Endpoint, endpoint, StringComparison.OrdinalIgnoreCase))
            .Select(s => s.ElapsedMs)
            .OrderBy(v => v)
            .ToArray();

        if (values.Length == 0) return 0.0;
        if (values.Length == 1) return values[0];

        double rank = (percentile / 100.0) * (values.Length - 1);
        int lo = (int)Math.Floor(rank);
        int hi = (int)Math.Ceiling(rank);
        double frac = rank - lo;
        return values[lo] + (frac * (values[hi] - values[lo]));
    }

    public double P50(string? endpoint = null) => Percentile(50, endpoint);
    public double P95(string? endpoint = null) => Percentile(95, endpoint);
    public double P99(string? endpoint = null) => Percentile(99, endpoint);

    public string ToMarkdownReport(string title = "ChessMind E2E Latency Benchmark")
    {
        var sb = new StringBuilder();
        sb.AppendLine($"# {title}");
        sb.AppendLine();
        sb.AppendLine($"- Total Samples: {TotalCount}");
        sb.AppendLine(string.Create(CultureInfo.InvariantCulture, $"- Error Rate: {ErrorRate * 100.0:F2}%"));
        sb.AppendLine();
        sb.AppendLine("| Endpoint | Count | Errors | P50 (ms) | P95 (ms) | P99 (ms) |");
        sb.AppendLine("|---|---:|---:|---:|---:|---:|");

        foreach (var group in _samples.GroupBy(s => s.Endpoint).OrderBy(g => g.Key, StringComparer.Ordinal))
        {
            int count = group.Count();
            int errs = group.Count(s => !s.Success);
            double p50 = Percentile(50, group.Key);
            double p95 = Percentile(95, group.Key);
            double p99 = Percentile(99, group.Key);
            sb.AppendLine(string.Create(
                CultureInfo.InvariantCulture,
                $"| `{group.Key}` | {count} | {errs} | {p50:F1} | {p95:F1} | {p99:F1} |"));
        }

        return sb.ToString();
    }
}
