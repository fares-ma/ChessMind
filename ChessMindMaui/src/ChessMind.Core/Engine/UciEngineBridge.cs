using System.Diagnostics;
using System.Globalization;
using System.Text;
using ChessMind.Core.Chess;

namespace ChessMind.Core.Engine;

public sealed record UciInfoLine(
    int Depth,
    int MultiPv,
    int? ScoreCp,
    int? ScoreMate,
    long Nodes,
    IReadOnlyList<string> Pv);

public interface IUciEngineBackend
{
    bool IsReady { get; }
    string EngineName { get; }
    Task<EngineEvaluation?> EvaluateAsync(string fen, int maxDepth, int timeBudgetMs, CancellationToken ct = default);
    Task<IReadOnlyList<CandidateMoveLine>?> GetTopMovesAsync(string fen, int maxLines, int maxDepth, int timeBudgetMs, CancellationToken ct = default);
    Task<string?> ChooseBestMoveAsync(string fen, int skillLevel, int maxDepth, int timeBudgetMs, CancellationToken ct = default);
}

public static class UciProtocolParser
{
    public static int ToWhitePerspective(int score, bool sideToMoveIsWhite) =>
        sideToMoveIsWhite ? score : -score;

    public static string? ParseBestMove(string line)
    {
        if (string.IsNullOrWhiteSpace(line)) return null;
        string[] tokens = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        for (int i = 0; i < tokens.Length - 1; i++)
        {
            if (tokens[i] == "bestmove")
            {
                string mv = tokens[i + 1].Trim();
                return string.IsNullOrEmpty(mv) || mv == "(none)" || mv == "0000" ? null : mv;
            }
        }
        return null;
    }

    public static UciInfoLine? ParseInfoLine(string line)
    {
        if (string.IsNullOrWhiteSpace(line)) return null;
        string[] tokens = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (tokens.Length < 4 || tokens[0] != "info") return null;

        int depth = 0;
        int multiPv = 1;
        int? scoreCp = null;
        int? scoreMate = null;
        long nodes = 0;
        List<string> pv = [];

        for (int i = 1; i < tokens.Length; i++)
        {
            string tok = tokens[i];
            if (tok == "depth" && i + 1 < tokens.Length && int.TryParse(tokens[i + 1], NumberStyles.Integer, CultureInfo.InvariantCulture, out int d))
            {
                depth = d;
                i++;
            }
            else if (tok == "multipv" && i + 1 < tokens.Length && int.TryParse(tokens[i + 1], NumberStyles.Integer, CultureInfo.InvariantCulture, out int mpv))
            {
                multiPv = Math.Max(1, mpv);
                i++;
            }
            else if (tok == "nodes" && i + 1 < tokens.Length && long.TryParse(tokens[i + 1], NumberStyles.Integer, CultureInfo.InvariantCulture, out long n))
            {
                nodes = n;
                i++;
            }
            else if (tok == "score" && i + 2 < tokens.Length)
            {
                string kind = tokens[i + 1];
                if (kind == "cp" && int.TryParse(tokens[i + 2], NumberStyles.Integer, CultureInfo.InvariantCulture, out int cp))
                {
                    scoreCp = cp;
                    scoreMate = null;
                }
                else if (kind == "mate" && int.TryParse(tokens[i + 2], NumberStyles.Integer, CultureInfo.InvariantCulture, out int mate))
                {
                    scoreMate = mate;
                    scoreCp = null;
                }
                i += 2;
            }
            else if (tok == "pv")
            {
                for (int j = i + 1; j < tokens.Length; j++)
                    pv.Add(tokens[j]);
                break;
            }
        }

        if (scoreCp is null && scoreMate is null && pv.Count == 0)
            return null;

        return new UciInfoLine(depth, multiPv, scoreCp, scoreMate, nodes, pv);
    }
}

/// <summary>
/// Process-backed UCI backend supporting user-supplied native binaries (e.g., Stockfish 16/17).
/// Gracefully handles handshake, MultiPV queries, Skill Level throttling, and timeouts.
/// </summary>
public sealed class UciProcessEngine : IUciEngineBackend, IAsyncDisposable
{
    private readonly string _executablePath;
    private readonly int _threads;
    private readonly int _hashMb;
    private readonly SemaphoreSlim _gate = new(1, 1);

    private Process? _process;
    private StreamWriter? _stdin;
    private StreamReader? _stdout;
    private int _currentMultiPv = 1;
    private int _currentSkill = 20;
    private bool _disposed;

    public bool IsReady { get; private set; }
    public string EngineName { get; private set; } = "External UCI Engine";

    public UciProcessEngine(string executablePath, int threads = 2, int hashMb = 32)
    {
        _executablePath = executablePath;
        _threads = Math.Clamp(threads, 1, 8);
        _hashMb = Math.Clamp(hashMb, 8, 256);
    }

    public static async Task<(bool Ok, string Message)> VerifyHandshakeAsync(
        string executablePath,
        int threads = 2,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(executablePath) || !File.Exists(executablePath))
            return (false, "Binary file does not exist.");

        await using var probe = new UciProcessEngine(executablePath, threads);
        bool ok = await probe.StartAndHandshakeAsync(ct);
        return ok
            ? (true, probe.EngineName)
            : (false, "UCI handshake timed out or failed.");
    }

    public async Task<bool> StartAndHandshakeAsync(CancellationToken ct = default)
    {
        if (_disposed) return false;
        await _gate.WaitAsync(ct);
        try
        {
            if (IsReady && _process is { HasExited: false }) return true;
            KillProcessLocked();

            var psi = new ProcessStartInfo
            {
                FileName = _executablePath,
                UseShellExecute = false,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardInputEncoding = Encoding.ASCII,
                StandardOutputEncoding = Encoding.UTF8,
            };

            _process = Process.Start(psi);
            if (_process is null) return false;

            _stdin = _process.StandardInput;
            _stdout = _process.StandardOutput;

            await SendLockedAsync("uci");
            using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeoutCts.CancelAfter(TimeSpan.FromSeconds(4));

            bool uciOk = false;
            while (!timeoutCts.IsCancellationRequested)
            {
                string? line = await ReadLineWithCancellationAsync(_stdout, timeoutCts.Token);
                if (line is null) break;
                if (line.StartsWith("id name ", StringComparison.Ordinal))
                    EngineName = line["id name ".Length..].Trim();
                if (line.Trim() == "uciok")
                {
                    uciOk = true;
                    break;
                }
            }
            if (!uciOk)
            {
                KillProcessLocked();
                return false;
            }

            await SendLockedAsync($"setoption name Threads value {_threads}");
            await SendLockedAsync($"setoption name Hash value {_hashMb}");
            await SendLockedAsync("isready");

            while (!timeoutCts.IsCancellationRequested)
            {
                string? line = await ReadLineWithCancellationAsync(_stdout, timeoutCts.Token);
                if (line is null) break;
                if (line.Trim() == "readyok")
                {
                    IsReady = true;
                    return true;
                }
            }

            KillProcessLocked();
            return false;
        }
        catch
        {
            KillProcessLocked();
            return false;
        }
        finally
        {
            _gate.Release();
        }
    }

    public async Task<EngineEvaluation?> EvaluateAsync(string fen, int maxDepth, int timeBudgetMs, CancellationToken ct = default)
    {
        if (!IsReady && !await StartAndHandshakeAsync(ct)) return null;
        IReadOnlyList<CandidateMoveLine>? lines = await QueryMultiPvAsync(fen, maxLines: 1, skillLevel: 20, maxDepth, timeBudgetMs, ct);
        if (lines is null || lines.Count == 0) return null;
        CandidateMoveLine best = lines[0];
        return new EngineEvaluation(
            Centipawns: best.Centipawns,
            MateIn: best.MateIn,
            BestMoveUci: best.Uci,
            Pv: best.Pv,
            Depth: maxDepth);
    }

    public async Task<IReadOnlyList<CandidateMoveLine>?> GetTopMovesAsync(string fen, int maxLines, int maxDepth, int timeBudgetMs, CancellationToken ct = default)
    {
        if (!IsReady && !await StartAndHandshakeAsync(ct)) return null;
        return await QueryMultiPvAsync(fen, Math.Clamp(maxLines, 1, 5), skillLevel: 20, maxDepth, timeBudgetMs, ct);
    }

    public async Task<string?> ChooseBestMoveAsync(string fen, int skillLevel, int maxDepth, int timeBudgetMs, CancellationToken ct = default)
    {
        if (!IsReady && !await StartAndHandshakeAsync(ct)) return null;
        IReadOnlyList<CandidateMoveLine>? lines = await QueryMultiPvAsync(fen, maxLines: 1, Math.Clamp(skillLevel, 0, 20), maxDepth, timeBudgetMs, ct);
        return lines is { Count: > 0 } ? lines[0].Uci : null;
    }

    private async Task<IReadOnlyList<CandidateMoveLine>?> QueryMultiPvAsync(
        string fen,
        int maxLines,
        int skillLevel,
        int maxDepth,
        int timeBudgetMs,
        CancellationToken ct)
    {
        if (_disposed) return null;
        ChessPosition pos = ChessPosition.FromFen(fen);
        bool sideIsWhite = pos.SideToMove == Side.White;

        await _gate.WaitAsync(ct);
        try
        {
            if (_process is null || _process.HasExited || _stdin is null || _stdout is null)
            {
                IsReady = false;
                return null;
            }

            if (_currentMultiPv != maxLines)
            {
                _currentMultiPv = maxLines;
                await SendLockedAsync($"setoption name MultiPV value {maxLines}");
            }
            if (_currentSkill != skillLevel)
            {
                _currentSkill = skillLevel;
                await SendLockedAsync($"setoption name Skill Level value {skillLevel}");
            }

            await SendLockedAsync($"position fen {fen}");
            string goCmd = maxDepth > 0 && timeBudgetMs > 0
                ? $"go depth {Math.Clamp(maxDepth, 1, 24)} movetime {Math.Clamp(timeBudgetMs, 50, 15_000)}"
                : $"go movetime {Math.Clamp(timeBudgetMs, 80, 15_000)}";
            await SendLockedAsync(goCmd);

            Dictionary<int, UciInfoLine> bestPerPv = [];
            string? bestMove = null;
            using var waitCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            waitCts.CancelAfter(Math.Clamp(timeBudgetMs, 200, 15_000) + 1500);

            while (!waitCts.IsCancellationRequested)
            {
                string? line = await ReadLineWithCancellationAsync(_stdout, waitCts.Token);
                if (line is null) break;

                UciInfoLine? info = UciProtocolParser.ParseInfoLine(line);
                if (info is not null && info.Pv.Count > 0)
                {
                    if (!bestPerPv.TryGetValue(info.MultiPv, out UciInfoLine? prev) || info.Depth >= prev.Depth)
                        bestPerPv[info.MultiPv] = info;
                }

                string? bm = UciProtocolParser.ParseBestMove(line);
                if (bm is not null)
                {
                    bestMove = bm;
                    break;
                }
            }

            if (bestPerPv.Count == 0 && string.IsNullOrWhiteSpace(bestMove))
                return null;

            if (bestPerPv.Count == 0 && !string.IsNullOrWhiteSpace(bestMove))
            {
                string san = ChessMove.TryParseUci(bestMove, out ChessMove mv) && pos.IsLegal(mv) ? pos.ToSan(mv) : bestMove;
                return [new CandidateMoveLine(bestMove, san, 0, null, [bestMove])];
            }

            List<CandidateMoveLine> results = [];
            foreach (int k in bestPerPv.Keys.OrderBy(x => x).Take(maxLines))
            {
                UciInfoLine item = bestPerPv[k];
                string leadUci = item.Pv[0];
                string san = ChessMove.TryParseUci(leadUci, out ChessMove mv) && pos.IsLegal(mv) ? pos.ToSan(mv) : leadUci;
                int? wCp = item.ScoreCp is { } cp ? UciProtocolParser.ToWhitePerspective(cp, sideIsWhite) : null;
                int? wMate = item.ScoreMate is { } m ? UciProtocolParser.ToWhitePerspective(m, sideIsWhite) : null;
                results.Add(new CandidateMoveLine(leadUci, san, wCp, wMate, item.Pv));
            }
            return results;
        }
        catch
        {
            return null;
        }
        finally
        {
            _gate.Release();
        }
    }

    private async Task SendLockedAsync(string command)
    {
        if (_stdin is null) return;
        await _stdin.WriteLineAsync(command);
        await _stdin.FlushAsync();
    }

    private static async Task<string?> ReadLineWithCancellationAsync(StreamReader reader, CancellationToken ct) =>
        await reader.ReadLineAsync(ct);

    private void KillProcessLocked()
    {
        IsReady = false;
        try { _stdin?.Dispose(); } catch { }
        try { _stdout?.Dispose(); } catch { }
        try
        {
            if (_process is { HasExited: false })
                _process.Kill(entireProcessTree: true);
        }
        catch { }
        try { _process?.Dispose(); } catch { }
        _stdin = null;
        _stdout = null;
        _process = null;
    }

    public async ValueTask DisposeAsync()
    {
        if (_disposed) return;
        _disposed = true;
        await _gate.WaitAsync();
        try
        {
            if (_stdin is not null)
            {
                try { await _stdin.WriteLineAsync("quit"); await _stdin.FlushAsync(); } catch { }
            }
            KillProcessLocked();
        }
        finally
        {
            _gate.Release();
            _gate.Dispose();
        }
    }
}
