using System.Collections.Concurrent;
using System.Diagnostics;
using System.Runtime.CompilerServices;
using ChessMind.Core.Chess;

namespace ChessMind.Core.Engine;

/// <summary>
/// High-performance 64-bit Bitboard C# Chess Engine:
/// Zero-allocation Make/Unmake search, PVS, Iterative Deepening, Null-Move Pruning,
/// Late Move Reductions, 65K Transposition Table, Killer + History Heuristics,
/// Quiescence MVV-LVA, Tapered PeSTO + Bitboard Evaluation, and Integrated Opening Book.
/// </summary>
public sealed class ChessAiEngine
{
    private const int Infinity = 100_000;
    private const int MateScore = 30_000;
    private const int MateThreshold = 25_000;
    private const int TtSize = 1 << 18; // 262,144 entries
    private const int TtMask = TtSize - 1;
    private const int MaxPly = 64;

    private IUciEngineBackend? _uciBackend;

    private static readonly int[] RoleValues = [100, 320, 330, 500, 900, 10000];

    private enum BoundType : byte
    {
        Exact = 0,
        Lower = 1,
        Upper = 2,
    }

    private struct TtEntry
    {
        public ulong Key;
        public int Score;
        public int Depth;
        public BoundType Bound;
        public byte Gen;
        public uint BestMove;
    }

    private sealed class SearchContext
    {
        private static readonly ConcurrentBag<TtEntry[]> TtPool = [];
        private static int _genCounter;

        public readonly TtEntry[] Tt;
        public readonly uint[,] Killers = new uint[MaxPly, 2];
        public readonly uint[,] CounterMoves = new uint[64, 64];
        public readonly int[,] History = new int[64, 64];
        public readonly ulong[] PathHashes = new ulong[256];
        public readonly Stopwatch Timer = new();
        public readonly byte SearchGen;
        public int TimeBudgetMs;
        public CancellationToken Token;
        public long Nodes;
        public bool Aborted;

        public SearchContext()
        {
            int next = (Interlocked.Increment(ref _genCounter) % 254) + 1;
            SearchGen = (byte)next;
            if (TtPool.TryTake(out var pooled))
            {
                if (SearchGen == 1) Array.Clear(pooled);
                Tt = pooled;
            }
            else
            {
                Tt = new TtEntry[TtSize];
            }
        }

        public void ReturnPool()
        {
            if (TtPool.Count < 4)
            {
                TtPool.Add(Tt);
            }
        }

        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public void CheckTimeout()
        {
            if (Aborted) return;
            if ((Nodes & 2047) == 0)
            {
                if (Token.IsCancellationRequested || (TimeBudgetMs > 0 && Timer.ElapsedMilliseconds >= TimeBudgetMs))
                    Aborted = true;
            }
        }
    }

    public bool IsExternalUciActive => _uciBackend is { IsReady: true };
    public string EngineDisplayName => _uciBackend is { IsReady: true } u
        ? u.EngineName
        : "Fares Bitboard C# Engine v4";
    public long LastSearchNodes { get; private set; }
    public long LastSearchElapsedMs { get; private set; }

    public void AttachExternalUciBackend(IUciEngineBackend? backend) => _uciBackend = backend;
    public void DetachExternalUciBackend() => _uciBackend = null;

    public async Task<EngineEvaluation> EvaluateAsync(
        string fen,
        int maxDepth = 6,
        int timeBudgetMs = 450,
        CancellationToken ct = default)
    {
        if (_uciBackend is { IsReady: true } uci)
        {
            try
            {
                EngineEvaluation? ext = await uci.EvaluateAsync(fen, maxDepth, timeBudgetMs, ct);
                if (ext is not null && !string.IsNullOrWhiteSpace(ext.BestMoveUci))
                    return ext;
            }
            catch when (!ct.IsCancellationRequested) { }
        }

        return await Task.Run(() => SearchBest(fen, maxDepth, timeBudgetMs, jitterCp: 0, ct), ct);
    }

    public async Task<IReadOnlyList<CandidateMoveLine>> GetTopMovesAsync(
        string fen,
        int maxLines = 3,
        int maxDepth = 5,
        int timeBudgetMs = 450,
        CancellationToken ct = default)
    {
        if (_uciBackend is { IsReady: true } uci)
        {
            try
            {
                IReadOnlyList<CandidateMoveLine>? ext = await uci.GetTopMovesAsync(fen, maxLines, maxDepth, timeBudgetMs, ct);
                if (ext is { Count: > 0 })
                    return ext;
            }
            catch when (!ct.IsCancellationRequested) { }
        }

        return await Task.Run(() => SearchTopMoves(fen, maxLines, maxDepth, timeBudgetMs, ct), ct);
    }

    public async Task<string?> ChooseBotMoveAsync(
        string fen,
        BotLevel bot,
        CancellationToken ct = default)
    {
        if (bot.Elo >= 1000)
        {
            var pos = ChessPosition.FromFen(fen);
            string? bookMove = OpeningBook.Probe(pos);
            if (!string.IsNullOrWhiteSpace(bookMove))
                return bookMove;
        }

        if (_uciBackend is { IsReady: true } uci && bot.JitterCp == 0)
        {
            try
            {
                int skill = Math.Clamp((bot.Elo - 600) / 100, 0, 20);
                string? extMove = await uci.ChooseBestMoveAsync(fen, skill, bot.MaxDepth, bot.MoveTimeMs, ct);
                if (!string.IsNullOrWhiteSpace(extMove))
                    return extMove;
            }
            catch when (!ct.IsCancellationRequested) { }
        }

        var eval = await Task.Run(
            () => SearchBest(fen, bot.MaxDepth, bot.MoveTimeMs, bot.JitterCp, ct),
            ct);
        return eval.BestMoveUci;
    }

    private EngineEvaluation SearchBest(
        string fen,
        int maxDepth,
        int timeBudgetMs,
        int jitterCp,
        CancellationToken ct)
    {
        var board = BitboardBoard.FromFen(fen);
        if (board.IsInsufficientMaterial() || board.HalfMoveClock >= 100)
        {
            LastSearchNodes = 1;
            LastSearchElapsedMs = 0;
            return new EngineEvaluation(Centipawns: 0, Depth: 0);
        }

        Span<uint> rootBuf = stackalloc uint[256];
        int pseudoCount = board.GeneratePseudoLegalMoves(rootBuf);
        Span<uint> legalMoves = stackalloc uint[256];
        int legalCount = 0;
        int us = board.Side;

        for (int i = 0; i < pseudoCount; i++)
        {
            board.MakeMove(rootBuf[i], out BitboardBoard.UndoState u);
            bool ok = !board.IsInCheck(us);
            board.UnmakeMove(rootBuf[i], in u);
            if (ok) legalMoves[legalCount++] = rootBuf[i];
        }

        if (legalCount == 0)
        {
            LastSearchNodes = 1;
            LastSearchElapsedMs = 0;
            if (board.IsInCheck(us))
                return new EngineEvaluation(MateIn: us == 0 ? -1 : 1, Depth: 0);
            return new EngineEvaluation(Centipawns: 0, Depth: 0);
        }

        int cappedDepth = Math.Clamp(maxDepth, 1, 10);
        var ctx = new SearchContext
        {
            TimeBudgetMs = timeBudgetMs,
            Token = ct,
        };
        ctx.PathHashes[0] = board.HashKey;
        ctx.Timer.Start();

        try
        {
            uint bestMove = legalMoves[0];
            int bestSideScore = 0;
            int completedDepth = 0;

            for (int depth = 1; depth <= cappedDepth; depth++)
            {
                ctx.Aborted = false;
                uint move;
                int score;
                if (depth >= 4 && jitterCp == 0 && Math.Abs(bestSideScore) < MateThreshold)
                {
                    int delta = 35;
                    int aspAlpha = Math.Max(-Infinity, bestSideScore - delta);
                    int aspBeta = Math.Min(Infinity, bestSideScore + delta);
                    while (true)
                    {
                        (move, score) = SearchRoot(board, legalMoves[..legalCount], depth, ctx, bestMove, jitterCp: 0, aspAlpha, aspBeta);
                        if (ctx.Aborted) break;
                        if (score <= aspAlpha && aspAlpha > -Infinity)
                        {
                            delta = delta >= 220 ? Infinity : delta * 2;
                            aspAlpha = delta >= Infinity ? -Infinity : Math.Max(-Infinity, score - delta);
                        }
                        else if (score >= aspBeta && aspBeta < Infinity)
                        {
                            delta = delta >= 220 ? Infinity : delta * 2;
                            aspBeta = delta >= Infinity ? Infinity : Math.Min(Infinity, score + delta);
                        }
                        else
                        {
                            break;
                        }
                    }
                }
                else
                {
                    (move, score) = SearchRoot(board, legalMoves[..legalCount], depth, ctx, bestMove, jitterCp: depth == cappedDepth ? jitterCp : 0, -Infinity, Infinity);
                }

                if (ctx.Aborted && depth > 1)
                    break;

                bestMove = move;
                bestSideScore = score;
                completedDepth = depth;

                if (Math.Abs(bestSideScore) > MateThreshold)
                    break;
            }

            ctx.Timer.Stop();
            LastSearchNodes = ctx.Nodes;
            LastSearchElapsedMs = Math.Max(1, ctx.Timer.ElapsedMilliseconds);

            int whiteCp = board.Side == 0 ? bestSideScore : -bestSideScore;
            (int? cp, int? mateIn) = ToWhitePerspectiveScore(whiteCp);

            IReadOnlyList<string> pv = ExtractPv(board, bestMove, ctx, 6);
            return new EngineEvaluation(
                Centipawns: cp,
                MateIn: mateIn,
                BestMoveUci: BitboardBoard.MoveToUci(bestMove),
                Pv: pv,
                Depth: completedDepth);
        }
        finally
        {
            ctx.ReturnPool();
        }
    }

    private IReadOnlyList<CandidateMoveLine> SearchTopMoves(
        string fen,
        int maxLines,
        int maxDepth,
        int timeBudgetMs,
        CancellationToken ct)
    {
        var board = BitboardBoard.FromFen(fen);
        if (board.IsInsufficientMaterial() || board.HalfMoveClock >= 100)
        {
            LastSearchNodes = 1;
            LastSearchElapsedMs = 0;
            return Array.Empty<CandidateMoveLine>();
        }

        Span<uint> rootBuf = stackalloc uint[256];
        int pseudoCount = board.GeneratePseudoLegalMoves(rootBuf);
        Span<uint> legalMoves = stackalloc uint[256];
        int legalCount = 0;
        int us = board.Side;

        for (int i = 0; i < pseudoCount; i++)
        {
            board.MakeMove(rootBuf[i], out BitboardBoard.UndoState u);
            bool ok = !board.IsInCheck(us);
            board.UnmakeMove(rootBuf[i], in u);
            if (ok) legalMoves[legalCount++] = rootBuf[i];
        }

        if (legalCount == 0)
        {
            LastSearchNodes = 1;
            LastSearchElapsedMs = 0;
            return Array.Empty<CandidateMoveLine>();
        }

        int lineTarget = Math.Clamp(maxLines, 1, Math.Min(5, legalCount));
        int cappedDepth = Math.Clamp(maxDepth, 1, 10);
        var ctx = new SearchContext
        {
            TimeBudgetMs = Math.Max(150, timeBudgetMs),
            Token = ct,
        };
        ctx.PathHashes[0] = board.HashKey;
        ctx.Timer.Start();

        ChessPosition pos = ChessPosition.FromFen(fen);
        var results = new List<CandidateMoveLine>(lineTarget);

        try
        {
            Span<uint> remaining = stackalloc uint[legalCount];
            legalMoves[..legalCount].CopyTo(remaining);
            int remCount = legalCount;

            for (int lineIdx = 0; lineIdx < lineTarget && remCount > 0; lineIdx++)
            {
                if (lineIdx > 0 && (ctx.Timer.ElapsedMilliseconds >= ctx.TimeBudgetMs || ct.IsCancellationRequested))
                    break;

                uint bestMove = remaining[0];
                int bestSideScore = 0;

                for (int depth = 1; depth <= cappedDepth; depth++)
                {
                    ctx.Aborted = false;
                    var (move, score) = SearchRoot(board, remaining[..remCount], depth, ctx, bestMove, jitterCp: 0, -Infinity, Infinity);
                    if (ctx.Aborted && depth > 1)
                        break;

                    bestMove = move;
                    bestSideScore = score;
                    if (Math.Abs(bestSideScore) > MateThreshold)
                        break;
                }

                string uci = BitboardBoard.MoveToUci(bestMove);
                string san = uci;
                try
                {
                    san = pos.ToSan(ChessMove.ParseUci(uci));
                }
                catch
                {
                    // Fallback to UCI if SAN formatting fails unexpectedly.
                }

                int whiteCp = board.Side == 0 ? bestSideScore : -bestSideScore;
                (int? cp, int? mateIn) = ToWhitePerspectiveScore(whiteCp);
                IReadOnlyList<string> pv = ExtractPv(board, bestMove, ctx, 5);
                results.Add(new CandidateMoveLine(uci, san, cp, mateIn, pv));

                // Remove bestMove from remaining candidates without allocating.
                for (int k = 0; k < remCount; k++)
                {
                    if (remaining[k] == bestMove)
                    {
                        for (int j = k; j < remCount - 1; j++)
                            remaining[j] = remaining[j + 1];
                        remCount--;
                        break;
                    }
                }
            }

            ctx.Timer.Stop();
            LastSearchNodes = ctx.Nodes;
            LastSearchElapsedMs = Math.Max(1, ctx.Timer.ElapsedMilliseconds);
            return results;
        }
        finally
        {
            ctx.ReturnPool();
        }
    }

    private static (int? Cp, int? MateIn) ToWhitePerspectiveScore(int whiteCp)
    {
        if (Math.Abs(whiteCp) > MateThreshold)
        {
            int plies = Math.Clamp(MateScore - Math.Abs(whiteCp), 1, 99);
            int fullMoves = (plies + 1) / 2;
            return (null, whiteCp > 0 ? fullMoves : -fullMoves);
        }

        return (whiteCp, null);
    }

    private static (uint Move, int Score) SearchRoot(
        BitboardBoard board,
        ReadOnlySpan<uint> legalMoves,
        int depth,
        SearchContext ctx,
        uint prevBest,
        int jitterCp,
        int initAlpha,
        int initBeta)
    {
        Span<uint> moves = stackalloc uint[legalMoves.Length];
        Span<int> scores = stackalloc int[legalMoves.Length];
        legalMoves.CopyTo(moves);
        ScoreMoves(board, moves, scores, ply: 0, ctx, prevBest, prevMove: 0);
        SortMoves(moves, scores);

        uint bestMove = moves[0];
        int alpha = initAlpha;
        int beta = initBeta;
        int bestPureScore = -Infinity;
        int bestNoisyScore = -Infinity;
        var rng = jitterCp > 0 ? Random.Shared : null;

        for (int i = 0; i < moves.Length; i++)
        {
            uint m = moves[i];
            board.MakeMove(m, out BitboardBoard.UndoState u);
            ctx.PathHashes[1] = board.HashKey;

            int score;
            if (i == 0 || jitterCp > 0)
            {
                score = -Negamax(board, depth - 1, -beta, -alpha, ply: 1, ctx, allowNull: true, prevMove: m);
            }
            else
            {
                // PVS zero-window probe
                score = -Negamax(board, depth - 1, -(alpha + 1), -alpha, ply: 1, ctx, allowNull: true, prevMove: m);
                if (!ctx.Aborted && score > alpha && score < beta)
                {
                    score = -Negamax(board, depth - 1, -beta, -alpha, ply: 1, ctx, allowNull: true, prevMove: m);
                }
            }

            board.UnmakeMove(m, in u);
            if (ctx.Aborted) break;

            if (score > bestPureScore)
            {
                bestPureScore = score;
                if (jitterCp == 0) bestMove = m;
            }
            if (score > alpha) alpha = score;

            if (jitterCp > 0 && rng is not null)
            {
                int noisy = score + rng.Next(-jitterCp, jitterCp + 1);
                if (noisy > bestNoisyScore)
                {
                    bestNoisyScore = noisy;
                    bestMove = m;
                }
            }

            if (jitterCp == 0 && alpha >= beta)
                return (m, score);
        }

        return (bestMove, bestPureScore == -Infinity ? alpha : bestPureScore);
    }

    private static int Negamax(BitboardBoard board, int depth, int alpha, int beta, int ply, SearchContext ctx, bool allowNull, uint prevMove)
    {
        ctx.Nodes++;
        ctx.CheckTimeout();
        if (ctx.Aborted) return 0;

        if (ply >= MaxPly - 1)
            return board.EvaluateRelative();

        if (board.HalfMoveClock >= 100 || board.IsInsufficientMaterial())
            return 0;

        // Check repetition in search path
        int backLimit = Math.Max(0, ply - board.HalfMoveClock);
        ulong key = board.HashKey;
        for (int i = ply - 2; i >= backLimit; i -= 2)
        {
            if (ctx.PathHashes[i] == key) return 0;
        }

        bool inCheck = board.IsInCheck(board.Side);
        if (inCheck && depth < 6 && ply < 16)
        {
            depth++; // Safe single check extension for sharp tactics
        }

        if (depth <= 0)
        {
            return Quiescence(board, alpha, beta, qDepth: 0, ctx);
        }

        ref var ttEntry = ref ctx.Tt[(int)(key & TtMask)];
        uint ttMove = 0;
        bool isPvNode = beta - alpha > 1;
        if (ttEntry.Key == key)
        {
            ttMove = ttEntry.BestMove;
            if (!isPvNode && ttEntry.Depth >= depth)
            {
                int ttScore = DecodeTtScore(ttEntry.Score, ply);
                if (ttEntry.Bound == BoundType.Exact) return ttScore;
                if (ttEntry.Bound == BoundType.Lower && ttScore >= beta) return ttScore;
                if (ttEntry.Bound == BoundType.Upper && ttScore <= alpha) return ttScore;
            }
        }

        int staticEval = (!isPvNode && !inCheck && depth <= 3) ? board.EvaluateRelative() : 0;

        // Reverse Futility Pruning (static null move)
        if (allowNull && !isPvNode && !inCheck && depth <= 3 && Math.Abs(beta) < MateThreshold)
        {
            int rfp = staticEval - (110 * depth);
            if (rfp >= beta)
                return rfp;
        }

        // Null-Move Pruning (never when in check, in PV node, or pawn-only endgame)
        if (allowNull && !isPvNode && !inCheck && depth >= 3 && board.HasNonPawnMaterial(board.Side))
        {
            board.MakeNullMove(out int prevEp, out ulong prevHash);
            ctx.PathHashes[ply + 1] = board.HashKey;
            int r = depth >= 6 ? 3 : 2;
            int nullScore = -Negamax(board, depth - 1 - r, -beta, -(beta - 1), ply + 1, ctx, allowNull: false, prevMove: 0);
            board.UnmakeNullMove(prevEp, prevHash);
            if (ctx.Aborted) return 0;
            if (nullScore >= beta && Math.Abs(nullScore) < MateThreshold)
                return beta;
        }

        Span<uint> moveBuf = stackalloc uint[256];
        int pseudoCount = board.GeneratePseudoLegalMoves(moveBuf);
        Span<uint> moves = moveBuf[..pseudoCount];
        Span<int> moveScores = stackalloc int[pseudoCount];
        ScoreMoves(board, moves, moveScores, ply, ctx, ttMove, prevMove);
        SortMoves(moves, moveScores);

        int origAlpha = alpha;
        int bestScore = -Infinity;
        uint bestMove = 0;
        int legalPlayed = 0;
        int us = board.Side;

        for (int i = 0; i < pseudoCount; i++)
        {
            uint m = moves[i];
            int to = BitboardBoard.MoveTo(m);
            bool isCaptureOrPromo = board.Mailbox[to] != BitboardBoard.Empty ||
                                    BitboardBoard.MovePromo(m) != 0 ||
                                    BitboardBoard.MoveFlags(m) == BitboardBoard.FlagEnPassant;

            board.MakeMove(m, out BitboardBoard.UndoState u);
            if (board.IsInCheck(us))
            {
                board.UnmakeMove(m, in u);
                continue;
            }

            ctx.PathHashes[ply + 1] = board.HashKey;
            legalPlayed++;
            bool givesCheck = board.IsInCheck(board.Side);

            // Futility Pruning for late quiet moves at frontier depths
            if (depth <= 2 && !isPvNode && !inCheck && !givesCheck && !isCaptureOrPromo &&
                legalPlayed >= 4 && bestScore > -MateThreshold && Math.Abs(alpha) < MateThreshold &&
                staticEval + (135 * depth) <= alpha)
            {
                board.UnmakeMove(m, in u);
                continue;
            }

            int score;
            if (legalPlayed == 1)
            {
                score = -Negamax(board, depth - 1, -beta, -alpha, ply + 1, ctx, allowNull: true, prevMove: m);
            }
            else
            {
                int reduction = 0;
                if (depth >= 3 && legalPlayed >= 4 && !inCheck && !givesCheck && !isCaptureOrPromo)
                {
                    reduction = (depth >= 5 && legalPlayed >= 10) ? 2 : 1;
                }

                // Reduced zero-window PVS probe
                score = -Negamax(board, depth - 1 - reduction, -(alpha + 1), -alpha, ply + 1, ctx, allowNull: true, prevMove: m);

                // Re-search at full depth zero-window if reduced move raised alpha
                if (!ctx.Aborted && reduction > 0 && score > alpha)
                {
                    score = -Negamax(board, depth - 1, -(alpha + 1), -alpha, ply + 1, ctx, allowNull: true, prevMove: m);
                }

                // Re-search at full window if PVS failed high inside PV
                if (!ctx.Aborted && score > alpha && score < beta)
                {
                    score = -Negamax(board, depth - 1, -beta, -alpha, ply + 1, ctx, allowNull: true, prevMove: m);
                }
            }

            board.UnmakeMove(m, in u);
            if (ctx.Aborted) return 0;

            if (score > bestScore)
            {
                bestScore = score;
                bestMove = m;
            }

            if (score > alpha) alpha = score;
            if (alpha >= beta)
            {
                if (!isCaptureOrPromo)
                {
                    if (ctx.Killers[ply, 0] != m)
                    {
                        ctx.Killers[ply, 1] = ctx.Killers[ply, 0];
                        ctx.Killers[ply, 0] = m;
                    }

                    if (prevMove != 0)
                        ctx.CounterMoves[BitboardBoard.MoveFrom(prevMove), BitboardBoard.MoveTo(prevMove)] = m;

                    int from = BitboardBoard.MoveFrom(m);
                    int bonus = Math.Min(depth * depth * 16, 4096);
                    int updated = ctx.History[from, to] + bonus;
                    ctx.History[from, to] = Math.Min(updated, 150_000);
                }
                break;
            }
        }

        if (legalPlayed == 0)
        {
            return inCheck ? (-MateScore + ply) : 0;
        }

        var bound = bestScore <= origAlpha
            ? BoundType.Upper
            : (bestScore >= beta ? BoundType.Lower : BoundType.Exact);

        if (ttEntry.Key != key || ttEntry.Gen != ctx.SearchGen || depth >= ttEntry.Depth)
        {
            ttEntry = new TtEntry
            {
                Key = key,
                Score = EncodeTtScore(bestScore, ply),
                Depth = depth,
                Bound = bound,
                Gen = ctx.SearchGen,
                BestMove = bestMove,
            };
        }

        return bestScore;
    }

    private static int Quiescence(BitboardBoard board, int alpha, int beta, int qDepth, SearchContext ctx)
    {
        ctx.Nodes++;
        ctx.CheckTimeout();
        if (ctx.Aborted) return 0;

        int standPat = board.EvaluateRelative();
        if (standPat >= beta) return standPat;
        int best = standPat;
        if (best > alpha) alpha = best;
        if (qDepth >= 8) return best;

        bool qInCheck = board.IsInCheck(board.Side);
        Span<uint> capBuf = stackalloc uint[128];
        int capCount = board.GeneratePseudoLegalMoves(capBuf, capturesOnly: true);
        if (capCount == 0) return best;

        Span<uint> caps = capBuf[..capCount];
        Span<int> capScores = stackalloc int[capCount];
        for (int i = 0; i < capCount; i++)
        {
            uint m = caps[i];
            int from = BitboardBoard.MoveFrom(m);
            int to = BitboardBoard.MoveTo(m);
            byte victim = board.Mailbox[to];
            byte attacker = board.Mailbox[from];
            int s = victim != BitboardBoard.Empty
                ? (RoleValues[victim % 6] * 16) - RoleValues[attacker % 6]
                : (BitboardBoard.MoveFlags(m) == BitboardBoard.FlagEnPassant ? 1500 : 0);
            int promo = BitboardBoard.MovePromo(m);
            if (promo != 0) s += RoleValues[promo];
            capScores[i] = s;
        }
        SortMoves(caps, capScores);

        int us = board.Side;
        for (int i = 0; i < capCount; i++)
        {
            uint m = caps[i];
            int to = BitboardBoard.MoveTo(m);
            byte victim = board.Mailbox[to];
            int promo = BitboardBoard.MovePromo(m);
            if (!qInCheck && promo == 0 && victim != BitboardBoard.Empty &&
                standPat + RoleValues[victim % 6] + 200 < alpha)
            {
                continue;
            }

            board.MakeMove(m, out BitboardBoard.UndoState u);
            if (board.IsInCheck(us))
            {
                board.UnmakeMove(m, in u);
                continue;
            }

            int score = -Quiescence(board, -beta, -alpha, qDepth + 1, ctx);
            board.UnmakeMove(m, in u);
            if (ctx.Aborted) return 0;

            if (score > best) best = score;
            if (score > alpha) alpha = score;
            if (alpha >= beta) break;
        }

        return best;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void ScoreMoves(
        BitboardBoard board,
        ReadOnlySpan<uint> moves,
        Span<int> scores,
        int ply,
        SearchContext ctx,
        uint preferred,
        uint prevMove)
    {
        uint k0 = ply < MaxPly ? ctx.Killers[ply, 0] : 0u;
        uint k1 = ply < MaxPly ? ctx.Killers[ply, 1] : 0u;
        uint cm = prevMove != 0 ? ctx.CounterMoves[BitboardBoard.MoveFrom(prevMove), BitboardBoard.MoveTo(prevMove)] : 0u;

        for (int i = 0; i < moves.Length; i++)
        {
            uint m = moves[i];
            if (preferred != 0 && m == preferred)
            {
                scores[i] = 10_000_000;
                continue;
            }

            int from = BitboardBoard.MoveFrom(m);
            int to = BitboardBoard.MoveTo(m);
            byte victim = board.Mailbox[to];
            int s = 0;

            if (victim != BitboardBoard.Empty)
            {
                byte attacker = board.Mailbox[from];
                s = 1_000_000 + (RoleValues[victim % 6] * 16) - RoleValues[attacker % 6];
            }
            else if (BitboardBoard.MoveFlags(m) == BitboardBoard.FlagEnPassant)
            {
                s = 1_001_500;
            }
            else if (m == k0)
            {
                s = 500_000;
            }
            else if (m == k1)
            {
                s = 400_000;
            }
            else if (cm != 0 && m == cm)
            {
                s = 350_000;
            }
            else
            {
                s = ctx.History[from, to];
            }

            int promo = BitboardBoard.MovePromo(m);
            if (promo != 0) s += 800_000 + RoleValues[promo];
            scores[i] = s;
        }
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void SortMoves(Span<uint> moves, Span<int> scores)
    {
        for (int i = 1; i < moves.Length; i++)
        {
            uint m = moves[i];
            int s = scores[i];
            int j = i - 1;
            while (j >= 0 && scores[j] < s)
            {
                moves[j + 1] = moves[j];
                scores[j + 1] = scores[j];
                j--;
            }
            moves[j + 1] = m;
            scores[j + 1] = s;
        }
    }

    private static IReadOnlyList<string> ExtractPv(BitboardBoard root, uint firstMove, SearchContext ctx, int maxLen)
    {
        var pv = new List<string>(maxLen) { BitboardBoard.MoveToUci(firstMove) };
        var undos = new BitboardBoard.UndoState[maxLen];
        var moves = new uint[maxLen];
        int applied = 0;

        root.MakeMove(firstMove, out undos[applied]);
        moves[applied] = firstMove;
        applied++;

        var seen = new HashSet<ulong> { undos[0].HashKey };
        Span<uint> legalBuf = stackalloc uint[256];

        for (int i = 1; i < maxLen; i++)
        {
            ulong key = root.HashKey;
            if (!seen.Add(key)) break;
            ref var entry = ref ctx.Tt[(int)(key & TtMask)];
            if (entry.Key != key || entry.BestMove == 0) break;

            int n = root.GeneratePseudoLegalMoves(legalBuf);
            bool foundLegal = false;
            int us = root.Side;
            for (int k = 0; k < n; k++)
            {
                if (legalBuf[k] == entry.BestMove)
                {
                    root.MakeMove(entry.BestMove, out var testUndo);
                    foundLegal = !root.IsInCheck(us);
                    root.UnmakeMove(entry.BestMove, in testUndo);
                    break;
                }
            }
            if (!foundLegal) break;

            pv.Add(BitboardBoard.MoveToUci(entry.BestMove));
            root.MakeMove(entry.BestMove, out undos[applied]);
            moves[applied] = entry.BestMove;
            applied++;
        }

        for (int i = applied - 1; i >= 0; i--)
            root.UnmakeMove(moves[i], in undos[i]);

        return pv;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int EncodeTtScore(int score, int ply)
    {
        if (score > MateThreshold) return score + ply;
        if (score < -MateThreshold) return score - ply;
        return score;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int DecodeTtScore(int score, int ply)
    {
        if (score > MateThreshold) return score - ply;
        if (score < -MateThreshold) return score + ply;
        return score;
    }
}
