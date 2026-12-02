using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;
using ChessMind.Core.Chess;
using ChessMind.Core.Engine;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace ChessMind.E2E.Tests.Harness;

public sealed class MockChessMindServer : IAsyncDisposable
{
    private readonly WebApplication _app;
    private readonly Dictionary<string, string> _keyToUser;
    private readonly SemaphoreSlim _engineSemaphore;
    private readonly ConcurrentDictionary<string, UserSyncRecord> _userStates = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<string, SyzygyResultRecord> _syzygyCache = new(StringComparer.Ordinal);
    private readonly List<SeedPuzzle> _puzzles;
    private readonly List<SeedOpening> _openings;
    private readonly ChessAiEngine _engine = new();

    private int _activeAnalyses;
    private int _peakObservedActiveAnalyses;
    private int _waitingQueue;

    public int MaxConcurrentAnalyses { get; }
    public int EngineDelayMs { get; set; }
    public int QueueLimit { get; set; } = 32;
    public int ActiveAnalyses => Volatile.Read(ref _activeAnalyses);
    public int PeakObservedActiveAnalyses => Volatile.Read(ref _peakObservedActiveAnalyses);
    public Uri BaseUri { get; private set; } = new("http://127.0.0.1/");

    private MockChessMindServer(
        WebApplication app,
        Dictionary<string, string> keyToUser,
        int maxConcurrentAnalyses)
    {
        _app = app;
        _keyToUser = keyToUser;
        MaxConcurrentAnalyses = maxConcurrentAnalyses;
        _engineSemaphore = new SemaphoreSlim(maxConcurrentAnalyses, maxConcurrentAnalyses);
        _puzzles = BuildSeedPuzzles();
        _openings = BuildSeedOpenings();
    }

    public static async Task<MockChessMindServer> StartAsync(
        IReadOnlyDictionary<string, string>? userKeys = null,
        int maxConcurrentAnalyses = 2)
    {
        var keyToUser = new Dictionary<string, string>(StringComparer.Ordinal);
        if (userKeys is not null && userKeys.Count > 0)
        {
            foreach (var kv in userKeys)
            {
                keyToUser[kv.Value] = kv.Key;
            }
        }
        else
        {
            keyToUser["test-key-u1-predeploy"] = "u1";
            keyToUser["test-key-u2-predeploy"] = "u2";
            keyToUser["test-key-u3-predeploy"] = "u3";
        }

        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");

        var app = builder.Build();
        var server = new MockChessMindServer(app, keyToUser, maxConcurrentAnalyses);
        server.ConfigureRoutes(app);

        await app.StartAsync();
        var addresses = app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>();
        string? bound = addresses?.Addresses.FirstOrDefault();
        if (string.IsNullOrWhiteSpace(bound))
        {
            throw new InvalidOperationException("MockChessMindServer failed to bind to 127.0.0.1:0.");
        }
        server.BaseUri = new Uri(bound.EndsWith('/') ? bound : bound + "/");
        return server;
    }

    public HttpClient CreateClient(string? key = "test-key-u1-predeploy", string headerName = "X-ChessMind-Key")
    {
        var client = new HttpClient
        {
            BaseAddress = BaseUri,
            Timeout = TimeSpan.FromSeconds(30)
        };
        if (key is not null)
        {
            client.DefaultRequestHeaders.TryAddWithoutValidation(headerName, key);
        }
        return client;
    }

    private void ConfigureRoutes(WebApplication app)
    {
        app.Use(async (ctx, next) =>
        {
            string reqId = ctx.Request.Headers.TryGetValue("X-Request-Id", out var rid) && !string.IsNullOrWhiteSpace(rid.ToString())
                ? rid.ToString()
                : Guid.NewGuid().ToString("N");
            ctx.Items["RequestId"] = reqId;
            ctx.Response.Headers["X-Request-Id"] = reqId;

            string path = ctx.Request.Path.Value ?? "/";
            string method = ctx.Request.Method;

            // Known routes and allowed methods check first for clean 404/405 JSON errors
            if (path == "/v1/health")
            {
                if (!HttpMethods.IsGet(method))
                {
                    await WriteErrorAsync(ctx, StatusCodes.Status405MethodNotAllowed, "VALIDATION_ERROR", $"Method {method} not allowed for /v1/health.");
                    return;
                }
                await next();
                return;
            }

            bool knownRoute = path is "/v1/engine/analyze" or "/v1/engine/game" or "/v1/engine/playout" or "/v1/engine/bot"
                or "/v1/puzzles/query" or "/v1/puzzles/daily" or "/v1/openings/search" or "/v1/syzygy/probe" or "/v1/sync";

            if (!knownRoute)
            {
                await WriteErrorAsync(ctx, StatusCodes.Status404NotFound, "NOT_FOUND", $"Route '{path}' not found.");
                return;
            }

            // Auth check for all protected routes
            if (!ctx.Request.Headers.TryGetValue("X-ChessMind-Key", out var keyValues) ||
                string.IsNullOrWhiteSpace(keyValues.ToString()))
            {
                await WriteErrorAsync(ctx, StatusCodes.Status401Unauthorized, "AUTH_MISSING", "Missing X-ChessMind-Key header.");
                return;
            }

            string rawKey = keyValues.ToString();
            if (!_keyToUser.TryGetValue(rawKey, out string? userId))
            {
                await WriteErrorAsync(ctx, StatusCodes.Status403Forbidden, "AUTH_INVALID", "Invalid X-ChessMind-Key.");
                return;
            }

            ctx.Items["UserId"] = userId;
            await next();
        });

        app.MapGet("/v1/health", (HttpContext ctx) =>
        {
            return Results.Json(new
            {
                status = "ok",
                version = "1.0.0-mock",
                stockfish_ready = true,
                stockfish_version = "Stockfish 17 NNUE (Mock)",
                puzzles_count = 155240,
                openings_count = 260000,
                syzygy_cached_count = _syzygyCache.Count,
                active_analyses = Volatile.Read(ref _activeAnalyses),
                max_concurrent_analyses = MaxConcurrentAnalyses,
                server_time_utc = DateTimeOffset.UtcNow.ToString("O")
            });
        });

        app.MapPost("/v1/engine/analyze", HandleEngineAnalyzeAsync);
        app.MapPost("/v1/engine/game", HandleEngineGameAsync);
        app.MapPost("/v1/engine/playout", HandleEnginePlayoutAsync);
        app.MapPost("/v1/engine/bot", HandleEngineBotAsync);
        app.MapGet("/v1/puzzles/query", HandlePuzzlesQuery);
        app.MapGet("/v1/puzzles/daily", HandleDailyPuzzle);
        app.MapGet("/v1/openings/search", HandleOpeningsSearch);
        app.MapGet("/v1/syzygy/probe", HandleSyzygyProbe);
        app.MapGet("/v1/sync", HandleSyncGet);
        app.MapPost("/v1/sync", HandleSyncPostAsync);
    }

    private async Task HandleEngineAnalyzeAsync(HttpContext ctx)
    {
        JsonNode? body = await ReadJsonBodyAsync(ctx);
        if (body is null) return;

        string? fen = body["fen"]?.GetValue<string>();
        if (!TryValidateStrictFen(fen, out var pos, out string fenErr))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", fenErr);
            return;
        }

        int depth = body["depth"]?.GetValue<int?>() ?? 12;
        int movetimeMs = body["movetime_ms"]?.GetValue<int?>() ?? 1200;
        int multipv = body["multipv"]?.GetValue<int?>() ?? 1;

        if (depth < 1 || depth > 18 || movetimeMs < 50 || movetimeMs > 5000 || multipv < 1 || multipv > 5)
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "depth/movetime_ms/multipv out of OpenAPI bounds.");
            return;
        }

        await RunWithEngineSemaphoreAsync(ctx, async () =>
        {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            var legalMoves = pos.GetLegalMoves();
            if (legalMoves.Count == 0)
            {
                sw.Stop();
                int? evalCp = pos.IsCheckmate ? null : 0;
                int? mateIn = pos.IsCheckmate ? 0 : null;
                await ctx.Response.WriteAsJsonAsync(new
                {
                    fen = pos.ToFen(),
                    depth = 1,
                    eval_cp = evalCp,
                    mate_in = mateIn,
                    best_move_uci = (string?)null,
                    pv = Array.Empty<string>(),
                    lines = Array.Empty<object>(),
                    cached = false,
                    elapsed_ms = (int)sw.ElapsedMilliseconds
                });
                return;
            }

            int searchDepth = Math.Clamp(depth, 1, 3);
            int budget = Math.Min(movetimeMs, 150);
            var eval = await _engine.EvaluateAsync(pos.ToFen(), searchDepth, budget);
            var topLines = await _engine.GetTopMovesAsync(pos.ToFen(), multipv, searchDepth, budget);

            string? bestUci = eval.BestMoveUci;
            if (string.IsNullOrWhiteSpace(bestUci) || !ChessMove.TryParseUci(bestUci, out var parsedBest) || !pos.IsLegal(parsedBest))
            {
                bestUci = legalMoves[0].Uci;
            }

            var pv = (eval.PrincipalVariation.Count > 0 ? eval.PrincipalVariation : new[] { bestUci }).ToArray();
            var lines = new List<object>();
            int rank = 1;
            foreach (var line in topLines.Take(multipv))
            {
                lines.Add(new
                {
                    rank = rank++,
                    eval_cp = line.MateIn.HasValue ? (int?)null : (line.Centipawns ?? eval.Centipawns ?? 0),
                    mate_in = line.MateIn,
                    pv = (line.Pv.Count > 0 ? line.Pv : new[] { line.Uci }).ToArray(),
                    depth = searchDepth
                });
            }
            while (lines.Count < Math.Min(multipv, legalMoves.Count))
            {
                var fallbackMove = legalMoves[lines.Count];
                lines.Add(new
                {
                    rank = lines.Count + 1,
                    eval_cp = eval.Centipawns ?? 0,
                    mate_in = (int?)null,
                    pv = new[] { fallbackMove.Uci },
                    depth = searchDepth
                });
            }

            sw.Stop();
            await ctx.Response.WriteAsJsonAsync(new
            {
                fen = pos.ToFen(),
                depth = searchDepth,
                eval_cp = eval.MateIn.HasValue ? (int?)null : (eval.Centipawns ?? 0),
                mate_in = eval.MateIn,
                best_move_uci = bestUci,
                pv,
                lines,
                cached = false,
                elapsed_ms = (int)sw.ElapsedMilliseconds
            });
        });
    }

    private async Task HandleEngineGameAsync(HttpContext ctx)
    {
        JsonNode? body = await ReadJsonBodyAsync(ctx);
        if (body is null) return;

        var movesNode = body["moves_uci"] as JsonArray;
        string? pgn = body["pgn"]?.GetValue<string?>();
        string? initialFen = body["initial_fen"]?.GetValue<string?>();

        if ((movesNode is null && string.IsNullOrWhiteSpace(pgn)) ||
            (movesNode is not null && !string.IsNullOrWhiteSpace(pgn)))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "Provide exactly one of moves_uci or pgn.");
            return;
        }

        string whiteName = "White";
        string blackName = "Black";
        string result = "*";
        string startFen = ChessPosition.InitialFen;
        var parsedPlies = new List<(ChessMove Move, string San, string Uci, string FenBefore, string FenAfter, Side Mover)>();

        if (!string.IsNullOrWhiteSpace(initialFen))
        {
            if (!TryValidateStrictFen(initialFen, out _, out string fenErr))
            {
                await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", fenErr);
                return;
            }
            startFen = initialFen!;
        }

        if (movesNode is not null)
        {
            if (movesNode.Count == 0 || movesNode.Count > 300)
            {
                await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "moves_uci must contain 1..300 moves.");
                return;
            }
            var pos = ChessPosition.FromFen(startFen);
            foreach (var item in movesNode)
            {
                string? uci = item?.GetValue<string?>();
                if (!ChessMove.TryParseUci(uci, out var move) || !pos.IsLegal(move))
                {
                    await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_PGN", $"Illegal UCI move '{uci}'.");
                    return;
                }
                string fenBefore = pos.ToFen();
                string san = pos.ToSan(move);
                Side mover = pos.SideToMove;
                var nextPos = pos.Play(move);
                parsedPlies.Add((move, san, move.Uci, fenBefore, nextPos.ToFen(), mover));
                pos = nextPos;
            }
        }
        else
        {
            var parsed = PgnParser.Parse(pgn);
            if (parsed is null || parsed.Plies.Count == 0)
            {
                await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_PGN", "Could not parse valid chess PGN.");
                return;
            }
            // Verify full token stream matched parsed plies (reject truncated invalid SAN like "1. e4 Qxe8#")
            int moveTokenCount = CountPgnMoveTokens(pgn!);
            if (moveTokenCount != parsed.Plies.Count)
            {
                await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_PGN", "PGN contains illegal or unparseable moves.");
                return;
            }
            whiteName = parsed.White;
            blackName = parsed.Black;
            result = parsed.Result is "1-0" or "0-1" or "1/2-1/2" or "*" ? parsed.Result : "*";
            startFen = parsed.InitialFen;
            foreach (var p in parsed.Plies)
            {
                parsedPlies.Add((p.Move, p.San, p.Uci, p.FenBefore, p.FenAfter, p.Mover));
            }
        }

        await RunWithEngineSemaphoreAsync(ctx, async () =>
        {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            var pliesOut = new List<object>();
            int plyNum = 1;
            int prevCp = 20;
            foreach (var p in parsedPlies)
            {
                int afterCp = p.Mover == Side.White ? prevCp + 5 : prevCp - 5;
                pliesOut.Add(new
                {
                    ply = plyNum++,
                    san = p.San,
                    uci = p.Uci,
                    fen_before = p.FenBefore,
                    fen_after = p.FenAfter,
                    mover_side = p.Mover == Side.White ? "w" : "b",
                    eval_before_cp = prevCp,
                    mate_before = (int?)null,
                    eval_after_cp = afterCp,
                    mate_after = (int?)null,
                    best_move_uci = p.Uci,
                    centipawn_loss = 0,
                    classification = "best",
                    sampled = true
                });
                prevCp = afterCp;
            }

            sw.Stop();
            await ctx.Response.WriteAsJsonAsync(new
            {
                white_name = whiteName,
                black_name = blackName,
                result,
                initial_fen = startFen,
                initial_eval = new
                {
                    eval_cp = 20,
                    mate_in = (int?)null,
                    best_move_uci = parsedPlies[0].Uci,
                    depth = 2
                },
                plies = pliesOut,
                accuracy_white = 95.5,
                accuracy_black = 94.0,
                white_opening_accuracy = (double?)null,
                white_middlegame_accuracy = (double?)null,
                white_endgame_accuracy = (double?)null,
                black_opening_accuracy = (double?)null,
                black_middlegame_accuracy = (double?)null,
                black_endgame_accuracy = (double?)null,
                first_theory_deviation = (object?)null,
                elapsed_ms = (int)sw.ElapsedMilliseconds
            });
        });
    }

    private async Task HandleEnginePlayoutAsync(HttpContext ctx)
    {
        JsonNode? body = await ReadJsonBodyAsync(ctx);
        if (body is null) return;

        string? fen = body["fen"]?.GetValue<string?>();
        if (!TryValidateStrictFen(fen, out var pos, out string fenErr))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", fenErr);
            return;
        }

        bool explain = body["explain"]?.GetValue<bool?>() ?? false;
        int skill = body["skill_level"]?.GetValue<int?>() ?? 20;
        int movetimeMs = body["movetime_ms"]?.GetValue<int?>() ?? 400;
        if (skill < 0 || skill > 20 || movetimeMs < 50 || movetimeMs > 3000)
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "skill_level or movetime_ms out of bounds.");
            return;
        }

        var legalMoves = pos.GetLegalMoves();
        if (legalMoves.Count == 0)
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", "Position has no legal moves.");
            return;
        }

        await RunWithEngineSemaphoreAsync(ctx, async () =>
        {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            var eval = await _engine.EvaluateAsync(pos.ToFen(), 2, Math.Min(movetimeMs, 150));
            ChessMove chosen = legalMoves[0];
            if (!string.IsNullOrWhiteSpace(eval.BestMoveUci) && ChessMove.TryParseUci(eval.BestMoveUci, out var m) && pos.IsLegal(m))
            {
                chosen = m;
            }
            string san = pos.ToSan(chosen);
            var pv = (eval.PrincipalVariation.Count > 0 ? eval.PrincipalVariation : new[] { chosen.Uci }).ToArray();
            sw.Stop();
            await ctx.Response.WriteAsJsonAsync(new
            {
                move_uci = chosen.Uci,
                move_san = san,
                eval_cp = eval.MateIn.HasValue ? (int?)null : (eval.Centipawns ?? 0),
                mate_in = eval.MateIn,
                pv,
                explanation_key = explain ? "positional_control" : (string?)null,
                explanation_params = explain ? new
                {
                    best_san = san,
                    best_uci = chosen.Uci,
                    target_square = chosen.To.Algebraic,
                    piece_role = (string?)null,
                    cp_loss = (int?)null,
                    mate_in = eval.MateIn
                } : null,
                elapsed_ms = (int)sw.ElapsedMilliseconds
            });
        });
    }

    private async Task HandleEngineBotAsync(HttpContext ctx)
    {
        JsonNode? body = await ReadJsonBodyAsync(ctx);
        if (body is null) return;

        string? fen = body["fen"]?.GetValue<string?>();
        if (!TryValidateStrictFen(fen, out var pos, out string fenErr))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", fenErr);
            return;
        }

        int? elo = body["elo"]?.GetValue<int?>();
        int movetimeMs = body["movetime_ms"]?.GetValue<int?>() ?? 300;
        if (elo is null || elo < 400 || elo > 2850 || movetimeMs < 50 || movetimeMs > 3000)
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "elo must be 400..2850 and movetime_ms 50..3000.");
            return;
        }

        var legalMoves = pos.GetLegalMoves();
        if (legalMoves.Count == 0)
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", "Position has no legal moves.");
            return;
        }

        await RunWithEngineSemaphoreAsync(ctx, async () =>
        {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            var eval = await _engine.EvaluateAsync(pos.ToFen(), 2, Math.Min(movetimeMs, 120));
            ChessMove chosen = legalMoves[0];
            if (!string.IsNullOrWhiteSpace(eval.BestMoveUci) && ChessMove.TryParseUci(eval.BestMoveUci, out var m) && pos.IsLegal(m))
            {
                chosen = m;
            }
            string san = pos.ToSan(chosen);
            sw.Stop();
            await ctx.Response.WriteAsJsonAsync(new
            {
                move_uci = chosen.Uci,
                move_san = san,
                eval_cp = eval.MateIn.HasValue ? (int?)null : (eval.Centipawns ?? 0),
                mate_in = eval.MateIn,
                applied_elo = elo.Value,
                elapsed_ms = (int)sw.ElapsedMilliseconds
            });
        });
    }

    private IResult HandlePuzzlesQuery(HttpContext ctx)
    {
        var q = ctx.Request.Query;
        string? theme = q["theme"].FirstOrDefault()?.Trim();
        string? search = q["q"].FirstOrDefault()?.Trim();
        int minElo = int.TryParse(q["min_elo"].FirstOrDefault(), out var mi) ? mi : 200;
        int maxElo = int.TryParse(q["max_elo"].FirstOrDefault(), out var ma) ? ma : 3200;
        int limit = int.TryParse(q["limit"].FirstOrDefault(), out var li) ? li : 20;
        int offset = int.TryParse(q["offset"].FirstOrDefault(), out var of) ? of : 0;

        if (minElo > maxElo)
        {
            return JsonError(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "min_elo must be <= max_elo.");
        }
        if (offset < 0)
        {
            return JsonError(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "offset must be >= 0.");
        }

        limit = Math.Clamp(limit, 1, 100);

        IEnumerable<SeedPuzzle> filtered = _puzzles;
        if (!string.IsNullOrWhiteSpace(theme))
        {
            var requestedThemes = theme.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            filtered = filtered.Where(p => p.Themes.Any(pt => requestedThemes.Any(rt => string.Equals(pt, rt, StringComparison.OrdinalIgnoreCase))));
        }

        filtered = filtered.Where(p => p.Rating >= minElo && p.Rating <= maxElo);

        if (!string.IsNullOrWhiteSpace(search))
        {
            // Sanitize FTS5 operators/punctuation safely
            string sanitized = new string(search.Where(c => char.IsLetterOrDigit(c) || c == '_' || c == ' ').ToArray()).Trim();
            if (!string.IsNullOrEmpty(sanitized))
            {
                filtered = filtered.Where(p =>
                    p.Id.Contains(sanitized, StringComparison.OrdinalIgnoreCase) ||
                    p.Themes.Any(t => t.Contains(sanitized, StringComparison.OrdinalIgnoreCase)));
            }
            else
            {
                filtered = Enumerable.Empty<SeedPuzzle>();
            }
        }

        var matched = filtered.ToList();
        bool isUnfiltered = string.IsNullOrWhiteSpace(theme) && string.IsNullOrWhiteSpace(search) && minElo <= 200 && maxElo >= 3200;
        int total = isUnfiltered ? 155240 : matched.Count;

        var items = matched.Skip(offset).Take(limit).Select(p => new
        {
            id = p.Id,
            fen = p.Fen,
            rating = p.Rating,
            moves_uci = p.MovesUci,
            themes = p.Themes,
            source = p.Source
        }).ToArray();

        return Results.Json(new
        {
            total,
            limit,
            offset,
            items
        });
    }

    private IResult HandleDailyPuzzle()
    {
        var today = DateTime.UtcNow.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        int idx = Math.Abs(today.GetHashCode(StringComparison.Ordinal)) % _puzzles.Count;
        var p = _puzzles[idx];
        return Results.Json(new
        {
            date_utc = today,
            puzzle = new
            {
                id = p.Id,
                fen = p.Fen,
                rating = p.Rating,
                moves_uci = p.MovesUci,
                themes = p.Themes,
                source = p.Source
            },
            source = "local_fallback"
        });
    }

    private IResult HandleOpeningsSearch(HttpContext ctx)
    {
        var q = ctx.Request.Query;
        string? search = q["q"].FirstOrDefault()?.Trim();
        string? fen = q["fen"].FirstOrDefault()?.Trim();
        string eloBand = q["elo_band"].FirstOrDefault()?.Trim() ?? "all";
        int limit = int.TryParse(q["limit"].FirstOrDefault(), out var li) ? li : 25;
        int offset = int.TryParse(q["offset"].FirstOrDefault(), out var of) ? of : 0;

        string[] validBands = ["all", "under1400", "1400_1900", "1900_plus"];
        if (!validBands.Contains(eloBand, StringComparer.Ordinal))
        {
            return JsonError(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", $"Invalid elo_band '{eloBand}'.");
        }

        if (!string.IsNullOrWhiteSpace(fen))
        {
            try
            {
                _ = ChessPosition.FromFen(fen);
            }
            catch
            {
                return JsonError(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", $"Invalid fen '{fen}'.");
            }
        }

        limit = Math.Clamp(limit, 1, 100);
        IEnumerable<SeedOpening> query = _openings.Where(o => string.Equals(o.EloBand, eloBand, StringComparison.Ordinal));

        if (!string.IsNullOrWhiteSpace(search))
        {
            query = query.Where(o =>
                o.Eco.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                o.NameEn.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                o.NameAr.Contains(search, StringComparison.OrdinalIgnoreCase));
        }

        if (!string.IsNullOrWhiteSpace(fen))
        {
            string normalizedPrefix = string.Join(' ', fen.Split(' ', StringSplitOptions.RemoveEmptyEntries).Take(4));
            query = query.Where(o => o.Fen.StartsWith(normalizedPrefix, StringComparison.Ordinal));
        }

        var matched = query.ToList();
        var items = matched.Skip(offset).Take(limit).Select(o => new
        {
            fen = o.Fen,
            eco = o.Eco,
            name_en = o.NameEn,
            name_ar = o.NameAr,
            elo_band = o.EloBand,
            white_wins = o.WhiteWins,
            draws = o.Draws,
            black_wins = o.BlackWins,
            total_games = o.TotalGames,
            avg_elo = o.AvgElo,
            moves_uci = o.MovesUci,
            top_moves = o.TopMoves.Select(tm => new
            {
                uci = tm.Uci,
                san = tm.San,
                white_wins = tm.WhiteWins,
                draws = tm.Draws,
                black_wins = tm.BlackWins,
                total_games = tm.TotalGames,
                avg_elo = tm.AvgElo
            }).ToArray()
        }).ToArray();

        return Results.Json(new
        {
            total = matched.Count,
            limit,
            offset,
            items
        });
    }

    private IResult HandleSyzygyProbe(HttpContext ctx)
    {
        string? fen = ctx.Request.Query["fen"].FirstOrDefault()?.Trim();
        if (!TryValidateStrictFen(fen, out var pos, out string fenErr))
        {
            return JsonError(ctx, StatusCodes.Status422UnprocessableEntity, "INVALID_FEN", fenErr);
        }

        int pieceCount = 0;
        for (int r = 0; r < 8; r++)
        {
            for (int f = 0; f < 8; f++)
            {
                if (pos.PieceAt(f, r) is not null) pieceCount++;
            }
        }
        if (pieceCount > 7)
        {
            return JsonError(ctx, StatusCodes.Status422UnprocessableEntity, "TOO_MANY_PIECES", $"Syzygy supports <= 7 pieces (got {pieceCount}).");
        }

        string normalizedFen = pos.ToFen();
        bool wasCached = _syzygyCache.TryGetValue(normalizedFen, out var cachedEntry);
        if (!wasCached || cachedEntry is null)
        {
            var legal = pos.GetLegalMoves();
            string? bestUci = legal.Count > 0 ? legal[0].Uci : null;
            string category = pieceCount <= 2 ? "draw" : "win";
            var moves = legal.Take(3).Select(m => new SyzygyMoveRecord(
                m.Uci,
                pos.ToSan(m),
                category,
                category == "draw" ? 0 : 12,
                category == "draw" ? null : 18)).ToArray();

            cachedEntry = new SyzygyResultRecord(normalizedFen, category, category == "draw" ? 0 : 12, category == "draw" ? null : 18, bestUci, moves);
            _syzygyCache[normalizedFen] = cachedEntry;
        }

        return Results.Json(new
        {
            fen = cachedEntry.Fen,
            category = cachedEntry.Category,
            dtz = cachedEntry.Dtz,
            dtm = cachedEntry.Dtm,
            best_move_uci = cachedEntry.BestMoveUci,
            moves = cachedEntry.Moves.Select(m => new
            {
                uci = m.Uci,
                san = m.San,
                category = m.Category,
                dtz = m.Dtz,
                dtm = m.Dtm
            }).ToArray(),
            cached = wasCached
        });
    }

    private IResult HandleSyncGet(HttpContext ctx)
    {
        string userId = (string)ctx.Items["UserId"]!;
        var record = _userStates.GetOrAdd(userId, _ => new UserSyncRecord());
        lock (record.Gate)
        {
            return Results.Json(new
            {
                schema_version = 1,
                initialized = record.Initialized,
                server_updated_at = record.ServerUpdatedAt?.ToString("O"),
                state = record.State.DeepClone()
            });
        }
    }

    private async Task HandleSyncPostAsync(HttpContext ctx)
    {
        JsonNode? body = await ReadJsonBodyAsync(ctx);
        if (body is null) return;

        string? clientApp = body["client_app"]?.GetValue<string?>();
        string? deviceId = body["device_id"]?.GetValue<string?>();
        string? platform = body["platform"]?.GetValue<string?>();
        string? clientUpdatedAtRaw = body["client_updated_at"]?.GetValue<string?>();
        var stateNode = body["state"] as JsonObject;

        if (clientApp is not ("maui" or "flutter"))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "client_app must be 'maui' or 'flutter'.");
            return;
        }
        if (string.IsNullOrWhiteSpace(deviceId))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "device_id is required.");
            return;
        }
        if (platform is not ("android" or "ios" or "windows" or "macos" or "linux"))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "Invalid platform.");
            return;
        }
        if (string.IsNullOrWhiteSpace(clientUpdatedAtRaw) ||
            !DateTimeOffset.TryParse(clientUpdatedAtRaw, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out _))
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "client_updated_at must be valid ISO-8601 date-time.");
            return;
        }
        if (stateNode is null)
        {
            await WriteErrorAsync(ctx, StatusCodes.Status422UnprocessableEntity, "VALIDATION_ERROR", "state object is required.");
            return;
        }

        string userId = (string)ctx.Items["UserId"]!;
        var record = _userStates.GetOrAdd(userId, _ => new UserSyncRecord());
        JsonObject mergedSnapshot;
        List<object> resolutions;
        string serverUpdatedAtStr;

        lock (record.Gate)
        {
            resolutions = MergeSyncState(record.State, stateNode);
            record.Initialized = true;
            record.ServerUpdatedAt = DateTimeOffset.UtcNow;
            serverUpdatedAtStr = record.ServerUpdatedAt.Value.ToString("O");
            mergedSnapshot = (JsonObject)record.State.DeepClone();
        }

        await ctx.Response.WriteAsJsonAsync(new
        {
            schema_version = 1,
            server_updated_at = serverUpdatedAtStr,
            state = mergedSnapshot,
            conflict_resolutions = resolutions
        });
    }

    private static List<object> MergeSyncState(JsonObject server, JsonObject client)
    {
        var conflicts = new List<object>();

        // 1. Monotonic XP
        if (client.TryGetPropertyValue("xp", out var cxpNode) && cxpNode is not null)
        {
            int sXp = server["xp"]?.GetValue<int>() ?? 0;
            int cXp = cxpNode.GetValue<int>();
            if (cXp > sXp)
            {
                server["xp"] = cXp;
            }
            else if (cXp < sXp)
            {
                conflicts.Add(new { field = "xp", winner = "server", reason = "monotonic_max", server_value = sXp, client_value = cXp });
            }
        }

        // 2. Streak + last_trained_date
        string? sDate = server["last_trained_date"]?.GetValue<string?>();
        string? cDate = client["last_trained_date"]?.GetValue<string?>();
        int sStreak = server["streak_score"]?.GetValue<int>() ?? 0;
        int cStreak = client.TryGetPropertyValue("streak_score", out var csNode) && csNode is not null ? csNode.GetValue<int>() : sStreak;

        if (!string.IsNullOrWhiteSpace(cDate) && (string.IsNullOrWhiteSpace(sDate) || string.CompareOrdinal(cDate, sDate) > 0))
        {
            server["last_trained_date"] = cDate;
            server["streak_score"] = Math.Max(sStreak, cStreak);
        }
        else if (client.ContainsKey("streak_score"))
        {
            server["streak_score"] = Math.Max(sStreak, cStreak);
        }

        // 3. Set unions: solved_puzzles, trained_dates, repertoire_ids
        MergeStringArrayUnion(server, client, "solved_puzzles", conflicts);
        MergeStringArrayUnion(server, client, "trained_dates", conflicts);
        MergeStringArrayUnion(server, client, "repertoire_ids", conflicts);

        // 4. Dictionary LWW merges: learned_lines, mistake_cards, endgame_progress, custom_repertoire_moves
        MergeDictByUpdatedAt(server, client, "learned_lines", "updated_at", conflicts);
        MergeDictByUpdatedAt(server, client, "mistake_cards", "updated_at", conflicts);
        MergeDictByUpdatedAt(server, client, "endgame_progress", "updated_at", conflicts);
        MergeDictByUpdatedAt(server, client, "custom_repertoire_moves", "saved_at", conflicts);

        // 5. Simple string map line_notes & int map daily_activity
        if (client["line_notes"] is JsonObject cNotes && server["line_notes"] is JsonObject sNotes)
        {
            foreach (var kv in cNotes)
            {
                if (kv.Value is not null) sNotes[kv.Key] = kv.Value.DeepClone();
            }
        }
        if (client["daily_activity"] is JsonObject cAct && server["daily_activity"] is JsonObject sAct)
        {
            foreach (var kv in cAct)
            {
                if (kv.Value is null) continue;
                int cv = kv.Value.GetValue<int>();
                int sv = sAct[kv.Key]?.GetValue<int>() ?? 0;
                sAct[kv.Key] = Math.Max(sv, cv);
            }
        }

        // 6. Course progress union + max step
        if (client["course_progress"] is JsonObject cCp && server["course_progress"] is JsonObject sCp)
        {
            MergeStringArrayUnion(sCp, cCp, "completed_lessons", conflicts);
            MergeStringArrayUnion(sCp, cCp, "completed_checkpoints", conflicts);
            MergeStringArrayUnion(sCp, cCp, "completed_foundations", conflicts);
            MergeStringArrayUnion(sCp, cCp, "completed_cups", conflicts);
            if (cCp["lesson_steps"] is JsonObject cSteps)
            {
                var sSteps = sCp["lesson_steps"] as JsonObject ?? new JsonObject();
                sCp["lesson_steps"] = sSteps;
                foreach (var kv in cSteps)
                {
                    if (kv.Value is null) continue;
                    int cv = kv.Value.GetValue<int>();
                    int sv = sSteps[kv.Key]?.GetValue<int>() ?? 0;
                    sSteps[kv.Key] = Math.Max(sv, cv);
                }
            }
            if (cCp["updated_at"] is not null) sCp["updated_at"] = cCp["updated_at"]!.DeepClone();
        }

        // 7. Nested LWW objects: profile_stats, settings, rank_progress, player_card_rarity, training_plan, placement_result, daily_checklist
        foreach (string objKey in new[] { "profile_stats", "settings", "rank_progress", "player_card_rarity", "training_plan", "placement_result", "daily_checklist" })
        {
            if (client[objKey] is JsonObject cObj && cObj.Count > 0)
            {
                if (server[objKey] is not JsonObject sObj || sObj.Count == 0)
                {
                    server[objKey] = cObj.DeepClone();
                }
                else
                {
                    foreach (var kv in cObj)
                    {
                        if (kv.Value is not null) sObj[kv.Key] = kv.Value.DeepClone();
                    }
                }
            }
        }

        return conflicts;
    }

    private static void MergeStringArrayUnion(JsonObject server, JsonObject client, string prop, List<object> conflicts)
    {
        if (client[prop] is not JsonArray cArr) return;
        var sArr = server[prop] as JsonArray ?? new JsonArray();
        server[prop] = sArr;

        var existing = new HashSet<string>(sArr.Select(x => x?.GetValue<string>() ?? "").Where(s => s.Length > 0), StringComparer.Ordinal);
        bool added = false;
        foreach (var item in cArr)
        {
            string? val = item?.GetValue<string?>();
            if (!string.IsNullOrEmpty(val) && existing.Add(val))
            {
                sArr.Add(val);
                added = true;
            }
        }
        if (added && sArr.Count > cArr.Count)
        {
            conflicts.Add(new { field = prop, winner = "merged", reason = "set_union", server_value = sArr.Count, client_value = cArr.Count });
        }
    }

    private static void MergeDictByUpdatedAt(JsonObject server, JsonObject client, string prop, string tsField, List<object> conflicts)
    {
        if (client[prop] is not JsonObject cDict) return;
        var sDict = server[prop] as JsonObject ?? new JsonObject();
        server[prop] = sDict;

        foreach (var kv in cDict)
        {
            if (kv.Value is not JsonObject cItem) continue;
            if (sDict[kv.Key] is not JsonObject sItem)
            {
                sDict[kv.Key] = cItem.DeepClone();
                continue;
            }

            DateTimeOffset sTs = ParseTimestampOrMin(sItem[tsField]?.GetValue<string?>());
            DateTimeOffset cTs = ParseTimestampOrMin(cItem[tsField]?.GetValue<string?>());

            if (cTs > sTs)
            {
                sDict[kv.Key] = cItem.DeepClone();
                conflicts.Add(new { field = $"{prop}.{kv.Key}", winner = "client", reason = "lww_newer_timestamp", server_value = sTs.ToString("O"), client_value = cTs.ToString("O") });
            }
            else if (cTs < sTs)
            {
                conflicts.Add(new { field = $"{prop}.{kv.Key}", winner = "server", reason = "lww_newer_timestamp", server_value = sTs.ToString("O"), client_value = cTs.ToString("O") });
            }
            else
            {
                int sRank = ScoreCardOrLine(sItem);
                int cRank = ScoreCardOrLine(cItem);
                if (cRank > sRank)
                {
                    sDict[kv.Key] = cItem.DeepClone();
                }
            }
        }
    }

    private static int ScoreCardOrLine(JsonObject item)
    {
        if (item["mastery_points"] is not null) return item["mastery_points"]!.GetValue<int>();
        string? bucket = item["bucket"]?.GetValue<string?>();
        int rep = item["repetitions"]?.GetValue<int>() ?? 0;
        int bucketScore = bucket switch { "mastered" => 20, "unsure" => 10, _ => 0 };
        return bucketScore + rep;
    }

    private static DateTimeOffset ParseTimestampOrMin(string? ts) =>
        DateTimeOffset.TryParse(ts, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var dto)
            ? dto
            : DateTimeOffset.MinValue;

    private async Task RunWithEngineSemaphoreAsync(HttpContext ctx, Func<Task> action)
    {
        int waiting = Interlocked.Increment(ref _waitingQueue);
        if (QueueLimit > 0 && waiting > QueueLimit)
        {
            Interlocked.Decrement(ref _waitingQueue);
            ctx.Response.Headers["Retry-After"] = "1";
            await WriteErrorAsync(ctx, StatusCodes.Status503ServiceUnavailable, "ENGINE_BUSY", "Engine queue full.", retryAfterMs: 250);
            return;
        }

        await _engineSemaphore.WaitAsync(ctx.RequestAborted);
        Interlocked.Decrement(ref _waitingQueue);
        int active = Interlocked.Increment(ref _activeAnalyses);
        UpdatePeak(active);
        try
        {
            if (EngineDelayMs > 0)
            {
                await Task.Delay(EngineDelayMs, ctx.RequestAborted);
            }
            await action();
        }
        finally
        {
            Interlocked.Decrement(ref _activeAnalyses);
            _engineSemaphore.Release();
        }
    }

    private void UpdatePeak(int candidate)
    {
        int current = Volatile.Read(ref _peakObservedActiveAnalyses);
        while (candidate > current)
        {
            int prev = Interlocked.CompareExchange(ref _peakObservedActiveAnalyses, candidate, current);
            if (prev == current) break;
            current = prev;
        }
    }

    private static bool TryValidateStrictFen(string? fen, out ChessPosition position, out string error)
    {
        position = null!;
        if (string.IsNullOrWhiteSpace(fen))
        {
            error = "FEN cannot be empty.";
            return false;
        }
        string[] fields = fen.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (fields.Length != 6)
        {
            error = $"FEN must have 6 space-separated fields (got {fields.Length}).";
            return false;
        }
        try
        {
            position = ChessPosition.FromFen(fen);
        }
        catch (Exception ex)
        {
            error = ex.Message;
            return false;
        }

        if (position.KingSquare(Side.White) is null || position.KingSquare(Side.Black) is null)
        {
            error = "FEN must include both a White king and a Black king.";
            return false;
        }

        error = "";
        return true;
    }

    private static int CountPgnMoveTokens(string pgn)
    {
        int count = 0;
        foreach (string rawLine in pgn.Split('\n'))
        {
            string line = rawLine.Trim();
            if (line.StartsWith('[')) continue;
            foreach (string rawTok in line.Split([' ', '\t', '\r'], StringSplitOptions.RemoveEmptyEntries))
            {
                string tok = rawTok.Trim();
                if (tok is "1-0" or "0-1" or "1/2-1/2" or "*") break;
                if (tok.StartsWith('$') || tok.EndsWith('.')) continue;
                int dotIdx = tok.LastIndexOf('.');
                if (dotIdx >= 0 && dotIdx + 1 < tok.Length) tok = tok[(dotIdx + 1)..];
                if (tok.Length > 0) count++;
            }
        }
        return count;
    }

    private static async Task<JsonNode?> ReadJsonBodyAsync(HttpContext ctx)
    {
        try
        {
            return await JsonNode.ParseAsync(ctx.Request.Body, cancellationToken: ctx.RequestAborted);
        }
        catch
        {
            await WriteErrorAsync(ctx, StatusCodes.Status400BadRequest, "VALIDATION_ERROR", "Malformed JSON request body.");
            return null;
        }
    }

    private static IResult JsonError(HttpContext ctx, int statusCode, string code, string message, int? retryAfterMs = null)
    {
        string reqId = ctx.Items.TryGetValue("RequestId", out var r) && r is string s ? s : Guid.NewGuid().ToString("N");
        return Results.Json(new
        {
            error = new
            {
                code,
                message,
                details = (object?)null,
                request_id = reqId,
                retry_after_ms = retryAfterMs
            }
        }, statusCode: statusCode);
    }

    private static async Task WriteErrorAsync(HttpContext ctx, int statusCode, string code, string message, int? retryAfterMs = null)
    {
        ctx.Response.StatusCode = statusCode;
        ctx.Response.ContentType = "application/json";
        string reqId = ctx.Items.TryGetValue("RequestId", out var r) && r is string s ? s : Guid.NewGuid().ToString("N");
        await ctx.Response.WriteAsJsonAsync(new
        {
            error = new
            {
                code,
                message,
                details = (object?)null,
                request_id = reqId,
                retry_after_ms = retryAfterMs
            }
        });
    }

    public static JsonObject CreateDefaultSyncState() => new()
    {
        ["xp"] = 0,
        ["streak_score"] = 0,
        ["last_trained_date"] = null,
        ["trained_dates"] = new JsonArray(),
        ["daily_activity"] = new JsonObject(),
        ["daily_checklist"] = new JsonObject
        {
            ["date"] = DateTime.UtcNow.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            ["opening_done"] = false,
            ["puzzle_done"] = false,
            ["play_done"] = false
        },
        ["learned_lines"] = new JsonObject(),
        ["repertoire_ids"] = new JsonArray(),
        ["custom_lines"] = new JsonArray(),
        ["custom_repertoire_moves"] = new JsonObject(),
        ["line_notes"] = new JsonObject(),
        ["mistake_cards"] = new JsonObject(),
        ["course_progress"] = new JsonObject
        {
            ["completed_lessons"] = new JsonArray(),
            ["completed_checkpoints"] = new JsonArray(),
            ["completed_foundations"] = new JsonArray(),
            ["completed_cups"] = new JsonArray(),
            ["lesson_steps"] = new JsonObject(),
            ["updated_at"] = DateTimeOffset.UtcNow.ToString("O")
        },
        ["endgame_progress"] = new JsonObject(),
        ["solved_puzzles"] = new JsonArray(),
        ["profile_stats"] = new JsonObject
        {
            ["puzzle_elo"] = 800,
            ["puzzle_elo_updated_at"] = null,
            ["puzzle_streak"] = 0,
            ["best_streak"] = 0,
            ["puzzle_rush_best"] = 0,
            ["best_vision_score"] = 0,
            ["games_reviewed_count"] = 0,
            ["flash_reviews_completed"] = 0,
            ["opening_xp"] = 0,
            ["theme_stats"] = new JsonObject(),
            ["online_profile"] = null,
            ["saved_games"] = new JsonArray()
        },
        ["settings"] = new JsonObject
        {
            ["updated_at"] = DateTimeOffset.UtcNow.ToString("O"),
            ["locale"] = "ar",
            ["theme_preference"] = "dark",
            ["board_theme"] = "walnut_ivory",
            ["piece_style"] = "classic_staunton",
            ["text_size"] = "normal",
            ["sound_enabled"] = true,
            ["haptics_enabled"] = true,
            ["show_coordinates"] = true,
            ["show_eval_bar"] = true,
            ["puzzle_retry_after_mistake"] = true,
            ["voice_coach_enabled"] = false,
            ["voice_auto_read"] = false,
            ["reduce_motion"] = false,
            ["blindfold_training"] = false,
            ["adaptive_puzzles"] = true,
            ["cloud_eval_enabled"] = true,
            ["daily_reminder_enabled"] = false,
            ["daily_reminder_hour"] = 20,
            ["has_completed_onboarding"] = false,
            ["preferred_focus"] = "openings",
            ["active_online_platform"] = "",
            ["lichess_username"] = "",
            ["chesscom_username"] = "",
            ["ai_provider"] = "none",
            ["ai_model"] = "",
            ["ai_custom_endpoint"] = ""
        },
        ["rank_progress"] = new JsonObject
        {
            ["current_rank"] = "beginner",
            ["rank_index"] = 0,
            ["passed_rank_tests"] = 0,
            ["completed_cups"] = new JsonArray(),
            ["updated_at"] = DateTimeOffset.UtcNow.ToString("O")
        },
        ["player_card_rarity"] = new JsonObject
        {
            ["tier_key"] = "base",
            ["tier_index"] = 0,
            ["updated_at"] = DateTimeOffset.UtcNow.ToString("O")
        },
        ["training_plan"] = new JsonObject
        {
            ["preferred_focus"] = "openings",
            ["effective_elo"] = 800,
            ["skill_tier"] = "beginner",
            ["focus_domain"] = "opening",
            ["daily_puzzle_goal"] = 5,
            ["target_daily_minutes"] = 15,
            ["target_daily_lessons"] = 1,
            ["projected_elo_90d"] = 950,
            ["updated_at"] = DateTimeOffset.UtcNow.ToString("O")
        },
        ["placement_result"] = new JsonObject
        {
            ["completed"] = false,
            ["score"] = null,
            ["max_score"] = 5,
            ["estimated_elo"] = null,
            ["starting_section"] = null,
            ["completed_at"] = null
        }
    };

    private static List<SeedPuzzle> BuildSeedPuzzles()
    {
        return
        [
            new("puz_fork_1050", "r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4", 1050, ["g1f3", "g7g6", "h5h4"], ["fork", "opening"], "lotus"),
            new("puz_fork_1180", "r2qkb1r/ppp2ppp/2np1n2/4p3/2B1P1b1/3P1N2/PPP2PPP/RNBQ1RK1 b kq - 1 5", 1180, ["c6d4", "f3d4", "g4d1"], ["fork", "pin"], "lotus"),
            new("puz_fork_1320", "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3", 1320, ["f1b5", "a7a6", "b5a4"], ["fork", "middlegame"], "lichess"),
            new("puz_mate_950", "6k1/5ppp/8/8/8/8/5PPP/R5K1 b - - 0 1", 950, ["g8h8", "a1a8"], ["mateIn1", "backRankMate"], "lotus"),
            new("puz_pin_1550", "r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQK2R b KQkq - 0 5", 1550, ["d7d6", "c1g5", "h7h6"], ["pin", "middlegame"], "lichess"),
            new("puz_end_1850", "8/5pk1/6p1/7p/5P2/6P1/5K2/8 w - - 0 40", 1850, ["f2f3", "g7f6", "f3e4"], ["endgame", "pawnEndgame"], "lotus")
        ];
    }

    private static List<SeedOpening> BuildSeedOpenings()
    {
        var list = new List<SeedOpening>();
        string[] bands = ["all", "under1400", "1400_1900", "1900_plus"];
        foreach (string band in bands)
        {
            list.Add(new SeedOpening(
                "rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq c6 0 2",
                "B20",
                "Sicilian Defense",
                "الدفاع الصقلي (صقلية)",
                band,
                1200, 900, 1100, 3200, 1650,
                ["e2e4", "c7c5"],
                [
                    new SeedTopMove("g1f3", "Nf3", 900, 650, 800, 2350, 1680),
                    new SeedTopMove("b1c3", "Nc3", 200, 150, 180, 530, 1590)
                ]));
            list.Add(new SeedOpening(
                "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
                "C60",
                "Ruy Lopez",
                "افتتاح روي لوبيز",
                band,
                1100, 850, 750, 2700, 1710,
                ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5"],
                [
                    new SeedTopMove("a7a6", "a6", 700, 600, 500, 1800, 1730)
                ]));
        }
        return list;
    }

    public async ValueTask DisposeAsync()
    {
        await _app.DisposeAsync();
        _engineSemaphore.Dispose();
    }

    private sealed class UserSyncRecord
    {
        public object Gate { get; } = new();
        public bool Initialized { get; set; }
        public DateTimeOffset? ServerUpdatedAt { get; set; }
        public JsonObject State { get; } = CreateDefaultSyncState();
    }

    private sealed record SyzygyMoveRecord(string Uci, string San, string Category, int? Dtz, int? Dtm);
    private sealed record SyzygyResultRecord(string Fen, string Category, int? Dtz, int? Dtm, string? BestMoveUci, SyzygyMoveRecord[] Moves);
    private sealed record SeedPuzzle(string Id, string Fen, int Rating, string[] MovesUci, string[] Themes, string Source);
    private sealed record SeedTopMove(string Uci, string San, int WhiteWins, int Draws, int BlackWins, int TotalGames, int AvgElo);
    private sealed record SeedOpening(string Fen, string Eco, string NameEn, string NameAr, string EloBand, int WhiteWins, int Draws, int BlackWins, int TotalGames, int AvgElo, string[] MovesUci, SeedTopMove[] TopMoves);
}
