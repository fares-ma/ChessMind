using System.IO.Compression;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using ChessMind.Core.Chess;

namespace ChessMind.E2E.Tests.Harness;

public static partial class ContractValidator
{
    [GeneratedRegex(@"[\u0600-\u06FF]")]
    private static partial Regex ArabicRegex();

    [GeneratedRegex(@"(?:mem_limit|memory)\s*:\s*(\d+)\s*([mMgG])")]
    private static partial Regex ComposeMemoryRegex();

    public static bool ContainsArabic(string? text) =>
        !string.IsNullOrEmpty(text) && ArabicRegex().IsMatch(text);

    public static ChessPosition ValidateStrictFen(string fen)
    {
        if (string.IsNullOrWhiteSpace(fen))
            throw new FormatException("FEN cannot be empty.");

        string[] fields = fen.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (fields.Length != 6)
            throw new FormatException($"Expected 6 FEN fields, got {fields.Length} in '{fen}'.");

        var pos = ChessPosition.FromFen(fen);
        if (pos.KingSquare(Side.White) is null || pos.KingSquare(Side.Black) is null)
            throw new FormatException($"FEN '{fen}' is missing a White or Black king.");

        return pos;
    }

    public static ChessMove AssertMoveLegal(string fen, string uci)
    {
        var pos = ValidateStrictFen(fen);
        if (!ChessMove.TryParseUci(uci, out var move))
            throw new InvalidOperationException($"Invalid UCI syntax '{uci}'.");
        if (!pos.IsLegal(move))
            throw new InvalidOperationException($"Move '{uci}' is illegal in FEN '{fen}'.");
        return move;
    }

    public static void AssertMoveSequenceLegal(string initialFen, IEnumerable<string> uciMoves)
    {
        var pos = ChessPosition.FromFen(initialFen);
        foreach (string uci in uciMoves)
        {
            if (!ChessMove.TryParseUci(uci, out var move))
                throw new InvalidOperationException($"Invalid UCI syntax '{uci}'.");
            if (!pos.IsLegal(move))
                throw new InvalidOperationException($"Illegal move '{uci}' at FEN '{pos.ToFen()}'.");
            pos = pos.Play(move);
        }
    }

    public static void AssertPgnLegal(string pgn, int? expectedPlies = null)
    {
        var parsed = PgnParser.Parse(pgn)
            ?? throw new InvalidOperationException("Failed to parse PGN.");
        if (expectedPlies.HasValue && parsed.Plies.Count != expectedPlies.Value)
            throw new InvalidOperationException($"Expected {expectedPlies.Value} plies, got {parsed.Plies.Count}.");

        var pos = ChessPosition.FromFen(parsed.InitialFen);
        foreach (var ply in parsed.Plies)
        {
            if (!pos.IsLegal(ply.Move))
                throw new InvalidOperationException($"Illegal PGN ply '{ply.Uci}' at '{pos.ToFen()}'.");
            pos = pos.Play(ply.Move);
        }
    }

    public static void AssertHealthPayload(JsonElement root, int minPuzzles = 150000, int minOpenings = 250000)
    {
        string status = root.GetProperty("status").GetString() ?? "";
        Assert.True(status is "ok" or "degraded", $"Unexpected health status '{status}'.");
        Assert.True(root.GetProperty("stockfish_ready").GetBoolean(), "stockfish_ready must be true.");
        Assert.True(root.GetProperty("puzzles_count").GetInt32() >= minPuzzles, "puzzles_count below threshold.");
        Assert.True(root.GetProperty("openings_count").GetInt32() >= minOpenings, "openings_count below threshold.");
        Assert.True(root.GetProperty("max_concurrent_analyses").GetInt32() >= 1, "max_concurrent_analyses must be >= 1.");
        Assert.True(root.GetProperty("active_analyses").GetInt32() >= 0, "active_analyses must be >= 0.");
    }

    public static void AssertAnalyzeResponse(JsonElement root, string fen, int? expectedMultiPv = null, bool allowTerminal = false)
    {
        var pos = ValidateStrictFen(fen);
        var bestProp = root.GetProperty("best_move_uci");
        var pvArr = root.GetProperty("pv");
        var linesArr = root.GetProperty("lines");

        if (pos.GetLegalMoves().Count == 0 && allowTerminal)
        {
            Assert.True(bestProp.ValueKind == JsonValueKind.Null || string.IsNullOrEmpty(bestProp.GetString()),
                "Terminal position must return null or empty best_move_uci.");
            return;
        }

        string? bestUci = bestProp.GetString();
        Assert.False(string.IsNullOrWhiteSpace(bestUci), "best_move_uci must be non-empty on non-terminal position.");
        AssertMoveLegal(fen, bestUci!);

        bool hasEval = root.TryGetProperty("eval_cp", out var evalProp) && evalProp.ValueKind == JsonValueKind.Number;
        bool hasMate = root.TryGetProperty("mate_in", out var mateProp) && mateProp.ValueKind == JsonValueKind.Number;
        Assert.True(hasEval || hasMate, "Either eval_cp or mate_in must be numeric.");
        Assert.True(pvArr.GetArrayLength() >= 1, "pv must be non-empty.");
        if (expectedMultiPv.HasValue)
        {
            Assert.Equal(expectedMultiPv.Value, linesArr.GetArrayLength());
        }
    }

    public static void AssertGameResponse(JsonElement root, int expectedPlies)
    {
        var plies = root.GetProperty("plies");
        Assert.Equal(expectedPlies, plies.GetArrayLength());
        double accW = root.GetProperty("accuracy_white").GetDouble();
        double accB = root.GetProperty("accuracy_black").GetDouble();
        Assert.InRange(accW, 0.0, 100.0);
        Assert.InRange(accB, 0.0, 100.0);
        foreach (var ply in plies.EnumerateArray())
        {
            Assert.False(string.IsNullOrWhiteSpace(ply.GetProperty("uci").GetString()));
            Assert.False(string.IsNullOrWhiteSpace(ply.GetProperty("classification").GetString()));
        }
    }

    public static void AssertPuzzleItem(JsonElement item)
    {
        string id = item.GetProperty("id").GetString() ?? "";
        string fen = item.GetProperty("fen").GetString() ?? "";
        int rating = item.GetProperty("rating").GetInt32();
        var moves = item.GetProperty("moves_uci").EnumerateArray().Select(e => e.GetString() ?? "").ToArray();
        var themes = item.GetProperty("themes");

        Assert.False(string.IsNullOrWhiteSpace(id));
        Assert.InRange(rating, 200, 3200);
        Assert.True(moves.Length >= 2, $"Puzzle '{id}' must have setup + solution moves.");
        Assert.True(themes.GetArrayLength() >= 1, $"Puzzle '{id}' must have themes.");
        ValidateStrictFen(fen);
        AssertMoveSequenceLegal(fen, moves);
    }

    public static void AssertOpeningItem(JsonElement item)
    {
        string eco = item.GetProperty("eco").GetString() ?? "";
        string nameEn = item.GetProperty("name_en").GetString() ?? "";
        string nameAr = item.GetProperty("name_ar").GetString() ?? "";
        int w = item.GetProperty("white_wins").GetInt32();
        int d = item.GetProperty("draws").GetInt32();
        int b = item.GetProperty("black_wins").GetInt32();
        int total = item.GetProperty("total_games").GetInt32();
        var topMoves = item.GetProperty("top_moves");

        Assert.False(string.IsNullOrWhiteSpace(eco));
        Assert.False(string.IsNullOrWhiteSpace(nameEn));
        Assert.True(ContainsArabic(nameAr), $"Opening '{nameEn}' missing Arabic translation.");
        Assert.Equal(total, w + d + b);
        Assert.True(total > 0);
        Assert.True(topMoves.GetArrayLength() >= 1);
    }

    public static void AssertSyzygyResponse(JsonElement root, bool? expectCached = null)
    {
        string category = root.GetProperty("category").GetString() ?? "";
        Assert.False(string.IsNullOrWhiteSpace(category));
        Assert.True(root.TryGetProperty("dtz", out _));
        Assert.True(root.TryGetProperty("moves", out var moves));
        Assert.True(moves.GetArrayLength() >= 1);
        if (expectCached.HasValue)
        {
            Assert.Equal(expectCached.Value, root.GetProperty("cached").GetBoolean());
        }
    }

    public static void AssertSyncResponse(JsonElement root)
    {
        Assert.True(root.TryGetProperty("state", out var state) && state.ValueKind == JsonValueKind.Object);
        Assert.True(state.TryGetProperty("xp", out _));
        Assert.True(state.TryGetProperty("streak_score", out _));
        Assert.True(state.TryGetProperty("solved_puzzles", out _));
        Assert.True(state.TryGetProperty("learned_lines", out _));
        Assert.True(state.TryGetProperty("mistake_cards", out _));
        Assert.True(state.TryGetProperty("course_progress", out _));
        Assert.True(state.TryGetProperty("endgame_progress", out _));
        Assert.True(state.TryGetProperty("profile_stats", out _));
        Assert.True(state.TryGetProperty("settings", out _));
    }

    public static void AssertOpenApiSchemaFile(string openApiJsonPath)
    {
        Assert.True(File.Exists(openApiJsonPath), $"Missing OpenAPI file '{openApiJsonPath}'.");
        using var doc = JsonDocument.Parse(File.ReadAllText(openApiJsonPath, Encoding.UTF8));
        var paths = doc.RootElement.GetProperty("paths");
        string[] requiredPaths =
        [
            "/v1/health",
            "/v1/engine/analyze",
            "/v1/engine/game",
            "/v1/engine/playout",
            "/v1/engine/bot",
            "/v1/puzzles/query",
            "/v1/puzzles/daily",
            "/v1/openings/search",
            "/v1/syzygy/probe",
            "/v1/sync"
        ];
        foreach (string p in requiredPaths)
        {
            Assert.True(paths.TryGetProperty(p, out _), $"openapi.json missing path '{p}'.");
        }
    }

    public static IReadOnlyList<string> ValidateDockerComposeIsolation(string composeYaml)
    {
        var errors = new List<string>();
        if (string.IsNullOrWhiteSpace(composeYaml))
        {
            errors.Add("docker-compose.yml is empty.");
            return errors;
        }
        if (Regex.IsMatch(composeYaml, @"(?m)^\s*network_mode\s*:\s*host\b"))
            errors.Add("network_mode: host is forbidden.");
        if (Regex.IsMatch(composeYaml, @"(?m)^\s*privileged\s*:\s*true\b"))
            errors.Add("privileged: true is forbidden.");
        if (composeYaml.Contains("0.0.0.0:8090", StringComparison.Ordinal))
            errors.Add("Port 8090 must not bind to 0.0.0.0.");
        if (!composeYaml.Contains("127.0.0.1:8090", StringComparison.Ordinal))
            errors.Add("Missing 127.0.0.1:8090 loopback port binding.");
        if (!composeYaml.Contains("chessmind_default", StringComparison.Ordinal))
            errors.Add("Missing isolated chessmind_default network.");
        if (Regex.IsMatch(composeYaml, @"(frappe_docker|vaultwarden|ohda)", RegexOptions.IgnoreCase))
            errors.Add("Compose file must not reference foreign containers or volumes.");

        var memMatch = ComposeMemoryRegex().Match(composeYaml);
        if (!memMatch.Success)
        {
            errors.Add("Missing container mem_limit / memory specification.");
        }
        else
        {
            int val = int.Parse(memMatch.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture);
            string unit = memMatch.Groups[2].Value.ToLowerInvariant();
            int mb = unit == "g" ? val * 1024 : val;
            if (mb > 1536)
                errors.Add($"Memory limit {mb}m exceeds 1536m cap.");
        }

        return errors;
    }

    public static string ReadAutoDecompress(byte[] rawBytes)
    {
        if (rawBytes.Length >= 2 && rawBytes[0] == 0x1F && rawBytes[1] == 0x8B)
        {
            using var ms = new MemoryStream(rawBytes);
            using var gz = new GZipStream(ms, CompressionMode.Decompress);
            using var sr = new StreamReader(gz, Encoding.UTF8);
            return sr.ReadToEnd();
        }
        return Encoding.UTF8.GetString(rawBytes);
    }

    public static string? LookupArabicWithTrim(IReadOnlyDictionary<string, string> dict, string key)
    {
        if (dict.TryGetValue(key, out string? exact) && !string.IsNullOrWhiteSpace(exact))
            return exact;
        string trimmed = key.Trim();
        if (dict.TryGetValue(trimmed, out string? trimmedHit) && !string.IsNullOrWhiteSpace(trimmedHit))
            return trimmedHit;
        foreach (var kv in dict)
        {
            if (string.Equals(kv.Key.Trim(), trimmed, StringComparison.Ordinal) && !string.IsNullOrWhiteSpace(kv.Value))
                return kv.Value;
        }
        return null;
    }

    public static PuzzleIngestionReport ValidatePuzzleCsvIngestion(IEnumerable<string> csvLines)
    {
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var accepted = new List<(string Fen, int Rating, string[] Moves)>();
        int duplicates = 0;
        int rejected = 0;

        foreach (string rawLine in csvLines)
        {
            if (string.IsNullOrWhiteSpace(rawLine)) continue;
            string[] cols = rawLine.Split(',');
            if (cols.Length < 3)
            {
                rejected++;
                continue;
            }
            string fen = cols[0].Trim();
            if (!int.TryParse(cols[1].Trim(), out int rating) || rating < 200 || rating > 3500)
            {
                rejected++;
                continue;
            }
            string[] moves = cols[2].Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
            if (moves.Length < 1 || string.IsNullOrWhiteSpace(fen))
            {
                rejected++;
                continue;
            }
            // Validate FEN ranks + UCI syntax
            try
            {
                string fullFen = fen.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length >= 4
                    ? fen
                    : $"{fen} - - 0 1";
                var pos = ChessPosition.FromFen(fullFen);
                if (pos.KingSquare(Side.White) is null || pos.KingSquare(Side.Black) is null)
                {
                    rejected++;
                    continue;
                }
                foreach (string uci in moves)
                {
                    if (!ChessMove.TryParseUci(uci, out var mv) || !pos.IsLegal(mv))
                    {
                        throw new InvalidOperationException("Illegal puzzle move");
                    }
                    pos = pos.Play(mv);
                }
            }
            catch
            {
                rejected++;
                continue;
            }

            string dedupKey = $"{fen}|{string.Join(' ', moves)}";
            if (!seen.Add(dedupKey))
            {
                duplicates++;
                continue;
            }
            accepted.Add((fen, rating, moves));
        }

        return new PuzzleIngestionReport(accepted.Count, duplicates, rejected);
    }
}

public sealed record PuzzleIngestionReport(int AcceptedCount, int DuplicateCount, int RejectedCount);
