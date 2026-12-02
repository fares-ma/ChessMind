using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public sealed record ChessMindApiError(
    int HttpStatus,
    string Code,
    string Message,
    int? RetryAfterMs = null,
    string? RequestId = null,
    bool IsHtmlOrNetwork = false);

public sealed record ChessMindApiResult<T>(
    bool Success,
    T? Data,
    ChessMindApiError? Error = null)
{
    public static ChessMindApiResult<T> Ok(T data) => new(true, data, null);
    public static ChessMindApiResult<T> Fail(ChessMindApiError error) => new(false, default, error);
}

public sealed record ApiHealthStatus(
    string Status,
    string Version,
    bool StockfishReady,
    string StockfishVersion,
    int PuzzlesCount,
    int OpeningsCount,
    int SyzygyCachedCount,
    int ActiveAnalyses,
    int MaxConcurrentAnalyses,
    string ServerTimeUtc);

public sealed record ApiAnalyzeLine(
    int Rank,
    int? EvalCp,
    int? MateIn,
    IReadOnlyList<string> Pv,
    int Depth);

public sealed record ApiAnalyzeResponse(
    string Fen,
    int Depth,
    int? EvalCp,
    int? MateIn,
    string? BestMoveUci,
    IReadOnlyList<string> Pv,
    IReadOnlyList<ApiAnalyzeLine> Lines,
    bool Cached,
    int ElapsedMs);

public sealed record ApiPlayoutResponse(
    string MoveUci,
    string MoveSan,
    int? EvalCp,
    int? MateIn,
    IReadOnlyList<string> Pv,
    int ElapsedMs,
    string? ExplanationKey,
    IReadOnlyDictionary<string, string>? ExplanationParams);

public sealed record ApiBotResponse(
    string MoveUci,
    string MoveSan,
    int? EvalCp,
    int? MateIn,
    int AppliedElo,
    int ElapsedMs);

public sealed record ApiAnalyzedPly(
    int Ply,
    string San,
    string Uci,
    string FenBefore,
    string FenAfter,
    Side MoverSide,
    int? EvalBeforeCp,
    int? MateBefore,
    int? EvalAfterCp,
    int? MateAfter,
    string? BestMoveUci,
    int CentipawnLoss,
    MoveClassification Classification,
    bool Sampled);

public sealed record ApiGameAnalysisResponse(
    string WhiteName,
    string BlackName,
    string Result,
    string InitialFen,
    int? InitialEvalCp,
    int? InitialMateIn,
    string? InitialBestMoveUci,
    int InitialDepth,
    IReadOnlyList<ApiAnalyzedPly> Plies,
    double AccuracyWhite,
    double AccuracyBlack,
    int ElapsedMs);

public sealed record ApiPuzzleItem(
    string Id,
    string Fen,
    int Rating,
    IReadOnlyList<string> MovesUci,
    IReadOnlyList<string> Themes,
    string Source);

public sealed record ApiPuzzleQueryResponse(
    int Total,
    int Limit,
    int Offset,
    IReadOnlyList<ApiPuzzleItem> Items);

public sealed record ApiDailyPuzzleResponse(
    string DateUtc,
    ApiPuzzleItem Puzzle,
    string Source);

public sealed record ApiOpeningTopMove(
    string Uci,
    string San,
    long WhiteWins,
    long Draws,
    long BlackWins,
    long TotalGames,
    int AvgElo);

public sealed record ApiOpeningItem(
    string Fen,
    string Eco,
    string NameEn,
    string NameAr,
    string EloBand,
    long WhiteWins,
    long Draws,
    long BlackWins,
    long TotalGames,
    int AvgElo,
    IReadOnlyList<string> MovesUci,
    IReadOnlyList<ApiOpeningTopMove> TopMoves);

public sealed record ApiOpeningSearchResponse(
    int Total,
    int Limit,
    int Offset,
    IReadOnlyList<ApiOpeningItem> Items);

public sealed record ApiSyzygyProbeResponse(
    string Fen,
    string Category,
    int? Dtz,
    int? Dtm,
    string? BestMoveUci,
    IReadOnlyList<TablebaseMove> Moves,
    bool Cached);

public sealed record SyncDailyChecklist(
    string Date,
    bool OpeningDone,
    bool PuzzleDone,
    bool PlayDone);

public sealed record SyncLearnedLine(
    int MasteryPoints,
    int Streak,
    long NextDueUtc,
    int MistakeCount,
    int Bucket,
    bool Mastered,
    int Repetitions,
    int IntervalDays,
    double EaseFactor,
    int TotalReviews,
    int CorrectReviews,
    string? Note,
    string? LotusUpdatedAt,
    string? Sm2UpdatedAt,
    string UpdatedAt,
    bool Deleted = false,
    string LineId = "");

public sealed record SyncCustomLine(
    string Id,
    string Eco,
    string NameAr,
    string NameEn,
    string PlayerSide,
    string Category,
    IReadOnlyList<string> MovesUci,
    IReadOnlyList<string> MovesSan,
    string IdeaAr,
    string IdeaEn,
    string KeyTrapAr,
    string KeyTrapEn,
    int Difficulty,
    bool IsCustom,
    string UpdatedAt,
    bool Deleted = false);

public sealed record SyncCustomMoveChoice(
    string FenKey,
    string ChosenUci,
    string ChosenSan,
    string OriginalUci,
    string CourseId,
    string SavedAt,
    bool Deleted = false);

public sealed record SyncLineNoteEntry(
    string Text,
    string UpdatedAt,
    bool Deleted = false);

public sealed record SyncMistakeCard(
    string Id,
    string SourceTitle,
    string Fen,
    string BestMoveUci,
    string PlayedUci,
    string PlayedSan,
    string BestSan,
    string ExplanationAr,
    string ExplanationEn,
    int CentipawnLoss,
    string Bucket,
    int Repetitions,
    string AddedAt,
    string UpdatedAt,
    bool Deleted = false);

public sealed record SyncCourseProgress(
    IReadOnlyList<string> CompletedLessons,
    IReadOnlyList<string> CompletedCheckpoints,
    IReadOnlyList<string> CompletedFoundations,
    IReadOnlyList<string> CompletedCups,
    IReadOnlyDictionary<string, int> LessonSteps,
    string UpdatedAt);

public sealed record SyncEndgameProgressItem(
    bool Mastered,
    int Attempts,
    string UpdatedAt);

public sealed record SyncThemeStat(int Attempts, int Solved);

public sealed record SyncSavedGame(
    string Id,
    string Title,
    string White,
    string Black,
    string Result,
    string Pgn,
    string PlayedAt,
    string Mode,
    int MoveCount,
    string UpdatedAt,
    bool Deleted = false);

public sealed record SyncOnlineProfile(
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
    string SyncedAt);

public sealed record SyncProfileStats(
    int PuzzleElo,
    string? PuzzleEloUpdatedAt,
    int PuzzleStreak,
    int BestStreak,
    int PuzzleRushBest,
    int BestVisionScore,
    int GamesReviewedCount,
    int FlashReviewsCompleted,
    int OpeningXp,
    IReadOnlyDictionary<string, SyncThemeStat> ThemeStats,
    SyncOnlineProfile? OnlineProfile,
    IReadOnlyList<SyncSavedGame> SavedGames);

public sealed record SyncUserSettings(
    string UpdatedAt,
    string Locale,
    string ThemePreference,
    string BoardTheme,
    string PieceStyle,
    string TextSize,
    string PreferredFocus,
    string ActiveOnlinePlatform,
    string LichessUsername,
    string ChesscomUsername,
    string AiProvider,
    string AiModel,
    string AiCustomEndpoint,
    bool SoundEnabled,
    bool HapticsEnabled,
    bool ShowCoordinates,
    bool ShowEvalBar,
    bool PuzzleRetryAfterMistake,
    bool VoiceCoachEnabled,
    bool VoiceAutoRead,
    bool ReduceMotion,
    bool BlindfoldTraining,
    bool AdaptivePuzzles,
    bool CloudEvalEnabled,
    bool DailyReminderEnabled,
    int DailyReminderHour,
    bool HasCompletedOnboarding);

public sealed record SyncRankProgress(
    string CurrentRank,
    int RankIndex,
    int PassedRankTests,
    IReadOnlyList<string> CompletedCups,
    string UpdatedAt);

public sealed record SyncPlayerCardRarity(
    string TierKey,
    int TierIndex,
    string UpdatedAt);

public sealed record SyncTrainingPlan(
    string PreferredFocus,
    int EffectiveElo,
    string SkillTier,
    string FocusDomain,
    int DailyPuzzleGoal,
    int TargetDailyMinutes,
    int TargetDailyLessons,
    int ProjectedElo90d,
    string UpdatedAt);

public sealed record SyncPlacementResult(
    bool Completed,
    int? Score,
    int MaxScore,
    int? EstimatedElo,
    string StartingSection,
    string? CompletedAt);

public sealed record SyncStatePayload(
    int Xp,
    int StreakScore,
    string? LastTrainedDate,
    IReadOnlyList<string> TrainedDates,
    IReadOnlyDictionary<string, int> DailyActivity,
    SyncDailyChecklist DailyChecklist,
    IReadOnlyDictionary<string, SyncLearnedLine> LearnedLines,
    IReadOnlyList<string> RepertoireIds,
    IReadOnlyList<SyncCustomLine> CustomLines,
    IReadOnlyDictionary<string, SyncCustomMoveChoice> CustomRepertoireMoves,
    IReadOnlyDictionary<string, SyncLineNoteEntry> LineNotes,
    IReadOnlyDictionary<string, SyncMistakeCard> MistakeCards,
    SyncCourseProgress CourseProgress,
    IReadOnlyDictionary<string, SyncEndgameProgressItem> EndgameProgress,
    IReadOnlyList<string> SolvedPuzzles,
    SyncProfileStats ProfileStats,
    SyncUserSettings Settings,
    SyncRankProgress RankProgress,
    SyncPlayerCardRarity PlayerCardRarity,
    SyncTrainingPlan TrainingPlan,
    SyncPlacementResult PlacementResult);

public sealed record SyncConflictResolution(
    string Field,
    string Winner,
    string Reason);

public sealed record SyncResponse(
    int SchemaVersion,
    bool Initialized,
    string? ServerUpdatedAt,
    SyncStatePayload State,
    IReadOnlyList<SyncConflictResolution> ConflictResolutions);

/// <summary>
/// AOT-safe unified backend client for the ChessMind v1 FastAPI + Stockfish 17 + SQLite/FTS5 server.
/// Uses Utf8JsonWriter &amp; JsonDocument exclusively (zero reflection) with offline-first fallbacks.
/// </summary>
public sealed class ChessMindApiClient
{
    public const string DefaultBaseUrl = "https://chess.digitbox.tech";
    public const string AuthHeaderName = "X-ChessMind-Key";

    private readonly HttpClient _http;
    internal Func<int, CancellationToken, Task>? DelayAsyncOverride { get; set; }
    private readonly ConcurrentDictionary<string, ApiAnalyzeResponse> _analyzeCache = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<string, ApiSyzygyProbeResponse> _syzygyCache = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<string, ApiPuzzleQueryResponse> _puzzleCache = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<string, ApiOpeningSearchResponse> _openingCache = new(StringComparer.Ordinal);

    private string _baseUrl = DefaultBaseUrl;
    private string _apiKey = string.Empty;

    public ChessMindApiClient(HttpClient? httpClient = null)
    {
        _http = httpClient ?? new HttpClient();
        if (_http.Timeout == Timeout.InfiniteTimeSpan || _http.Timeout > TimeSpan.FromSeconds(45))
            _http.Timeout = TimeSpan.FromSeconds(45);
        if (!_http.DefaultRequestHeaders.UserAgent.Any())
            _http.DefaultRequestHeaders.UserAgent.ParseAdd("FaresChess-MAUI/10.0");
    }

    public string BaseUrl => _baseUrl;
    public bool HasApiKey => !string.IsNullOrWhiteSpace(_apiKey);
    public bool IsConfigured => !string.IsNullOrWhiteSpace(_baseUrl) && !string.IsNullOrWhiteSpace(_apiKey);
    public bool LastServerReachable { get; private set; }

    public void Configure(string? baseUrl, string? apiKey)
    {
        string cleanUrl = string.IsNullOrWhiteSpace(baseUrl) ? DefaultBaseUrl : baseUrl.Trim().TrimEnd('/');
        if (!cleanUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
            !cleanUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            cleanUrl = "https://" + cleanUrl;
        }
        _baseUrl = cleanUrl;
        _apiKey = (apiKey ?? string.Empty).Trim();
    }

    public static string NormalizeMistakeKey(string fen, string bestMoveUci)
    {
        string[] parts = (fen ?? string.Empty).Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        string fourField = parts.Length >= 4
            ? $"{parts[0]} {parts[1]} {parts[2]} {parts[3]}"
            : (fen ?? string.Empty).Trim();
        return $"{fourField}|{(bestMoveUci ?? string.Empty).Trim().ToLowerInvariant()}";
    }

    public static string ToCanonicalSnakeTheme(string theme)
    {
        if (string.IsNullOrWhiteSpace(theme)) return string.Empty;
        string t = theme.Trim();
        if (t is "mateIn1" or "mate_in_1") return "mate_in1";
        if (t is "mateIn2" or "mate_in_2") return "mate_in2";
        if (t is "mateIn3" or "mate_in_3") return "mate_in3";
        var sb = new StringBuilder(t.Length + 4);
        for (int i = 0; i < t.Length; i++)
        {
            char c = t[i];
            if (char.IsUpper(c))
            {
                if (i > 0 && char.IsLetterOrDigit(t[i - 1]) && !char.IsUpper(t[i - 1]))
                    sb.Append('_');
                sb.Append(char.ToLowerInvariant(c));
            }
            else
            {
                sb.Append(char.ToLowerInvariant(c));
            }
        }
        return sb.ToString();
    }

    // ==================== 1. GET /v1/health ====================
    public async Task<ChessMindApiResult<ApiHealthStatus>> GetHealthAsync(CancellationToken ct = default)
    {
        var res = await SendAsync(HttpMethod.Get, "/v1/health", null, requireAuth: false, timeoutMs: 3000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success)
        {
            LastServerReachable = false;
            return ChessMindApiResult<ApiHealthStatus>.Fail(res.Error!);
        }

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var status = new ApiHealthStatus(
                Status: GetStr(r, "status", "ok"),
                Version: GetStr(r, "version", "1.0.0"),
                StockfishReady: GetBool(r, "stockfish_ready", false),
                StockfishVersion: GetStr(r, "stockfish_version", "Stockfish"),
                PuzzlesCount: GetInt(r, "puzzles_count", 0),
                OpeningsCount: GetInt(r, "openings_count", 0),
                SyzygyCachedCount: GetInt(r, "syzygy_cached_count", 0),
                ActiveAnalyses: GetInt(r, "active_analyses", 0),
                MaxConcurrentAnalyses: GetInt(r, "max_concurrent_analyses", 2),
                ServerTimeUtc: GetStr(r, "server_time_utc", string.Empty));
            LastServerReachable = true;
            return ChessMindApiResult<ApiHealthStatus>.Ok(status);
        }
        catch (Exception ex)
        {
            LastServerReachable = false;
            return ChessMindApiResult<ApiHealthStatus>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 2. POST /v1/engine/analyze ====================
    public async Task<ChessMindApiResult<ApiAnalyzeResponse>> AnalyzePositionAsync(
        string fen,
        int depth = 12,
        int movetimeMs = 1200,
        int multipv = 1,
        CancellationToken ct = default)
    {
        string cacheKey = $"{fen}|{depth}|{multipv}";
        if (_analyzeCache.TryGetValue(cacheKey, out var cached))
            return ChessMindApiResult<ApiAnalyzeResponse>.Ok(cached);

        string body = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WriteString("fen", fen);
            w.WriteNumber("depth", Math.Clamp(depth, 1, 18));
            w.WriteNumber("movetime_ms", Math.Clamp(movetimeMs, 50, 5000));
            w.WriteNumber("multipv", Math.Clamp(multipv, 1, 5));
            w.WriteEndObject();
        });

        var res = await SendAsync(HttpMethod.Post, "/v1/engine/analyze", body, requireAuth: true, timeoutMs: 12000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiAnalyzeResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var lines = new List<ApiAnalyzeLine>();
            if (r.TryGetProperty("lines", out var linesEl) && linesEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var l in linesEl.EnumerateArray())
                {
                    lines.Add(new ApiAnalyzeLine(
                        Rank: GetInt(l, "rank", lines.Count + 1),
                        EvalCp: GetNullableInt(l, "eval_cp"),
                        MateIn: GetNullableInt(l, "mate_in"),
                        Pv: GetStringArray(l, "pv"),
                        Depth: GetInt(l, "depth", depth)));
                }
            }

            var parsed = new ApiAnalyzeResponse(
                Fen: GetStr(r, "fen", fen),
                Depth: GetInt(r, "depth", depth),
                EvalCp: GetNullableInt(r, "eval_cp"),
                MateIn: GetNullableInt(r, "mate_in"),
                BestMoveUci: GetNullableStr(r, "best_move_uci"),
                Pv: GetStringArray(r, "pv"),
                Lines: lines,
                Cached: GetBool(r, "cached", false),
                ElapsedMs: GetInt(r, "elapsed_ms", 0));

            _analyzeCache[cacheKey] = parsed;
            return ChessMindApiResult<ApiAnalyzeResponse>.Ok(parsed);
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiAnalyzeResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 3. POST /v1/engine/game ====================
    public async Task<ChessMindApiResult<ApiGameAnalysisResponse>> AnalyzeGameAsync(
        string? pgn = null,
        IReadOnlyList<string>? movesUci = null,
        string? initialFen = null,
        int depth = 10,
        int movetimeMs = 120,
        int sampleRate = 1,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(pgn) == (movesUci is null || movesUci.Count == 0))
            return ChessMindApiResult<ApiGameAnalysisResponse>.Fail(new ChessMindApiError(422, "VALIDATION_ERROR", "Provide either pgn or moves_uci."));

        string body = WriteJson(w =>
        {
            w.WriteStartObject();
            if (!string.IsNullOrWhiteSpace(pgn))
                w.WriteString("pgn", pgn);
            else if (movesUci is not null)
            {
                w.WriteStartArray("moves_uci");
                foreach (string m in movesUci) w.WriteStringValue(m);
                w.WriteEndArray();
            }
            if (!string.IsNullOrWhiteSpace(initialFen))
                w.WriteString("initial_fen", initialFen);
            w.WriteNumber("depth", Math.Clamp(depth, 1, 14));
            w.WriteNumber("movetime_ms", Math.Clamp(movetimeMs, 50, 500));
            w.WriteNumber("sample_rate", Math.Clamp(sampleRate, 1, 5));
            w.WriteEndObject();
        });

        var res = await SendAsync(HttpMethod.Post, "/v1/engine/game", body, requireAuth: true, timeoutMs: 40000, maxRetries: 0, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiGameAnalysisResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var plies = new List<ApiAnalyzedPly>();
            if (r.TryGetProperty("plies", out var pliesEl) && pliesEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var p in pliesEl.EnumerateArray())
                {
                    plies.Add(new ApiAnalyzedPly(
                        Ply: GetInt(p, "ply", plies.Count + 1),
                        San: GetStr(p, "san", string.Empty),
                        Uci: GetStr(p, "uci", string.Empty),
                        FenBefore: GetStr(p, "fen_before", string.Empty),
                        FenAfter: GetStr(p, "fen_after", string.Empty),
                        MoverSide: GetStr(p, "mover_side", "w") == "b" ? Side.Black : Side.White,
                        EvalBeforeCp: GetNullableInt(p, "eval_before_cp"),
                        MateBefore: GetNullableInt(p, "mate_before"),
                        EvalAfterCp: GetNullableInt(p, "eval_after_cp"),
                        MateAfter: GetNullableInt(p, "mate_after"),
                        BestMoveUci: GetNullableStr(p, "best_move_uci"),
                        CentipawnLoss: GetInt(p, "centipawn_loss", 0),
                        Classification: ParseClassification(GetStr(p, "classification", "good")),
                        Sampled: GetBool(p, "sampled", true)));
                }
            }

            r.TryGetProperty("initial_eval", out var initEl);
            var parsed = new ApiGameAnalysisResponse(
                WhiteName: GetStr(r, "white_name", "White"),
                BlackName: GetStr(r, "black_name", "Black"),
                Result: GetStr(r, "result", "*"),
                InitialFen: GetStr(r, "initial_fen", ChessPosition.InitialFen),
                InitialEvalCp: initEl.ValueKind == JsonValueKind.Object ? GetNullableInt(initEl, "eval_cp") : null,
                InitialMateIn: initEl.ValueKind == JsonValueKind.Object ? GetNullableInt(initEl, "mate_in") : null,
                InitialBestMoveUci: initEl.ValueKind == JsonValueKind.Object ? GetNullableStr(initEl, "best_move_uci") : null,
                InitialDepth: initEl.ValueKind == JsonValueKind.Object ? GetInt(initEl, "depth", depth) : depth,
                Plies: plies,
                AccuracyWhite: GetDouble(r, "accuracy_white", 0.0),
                AccuracyBlack: GetDouble(r, "accuracy_black", 0.0),
                ElapsedMs: GetInt(r, "elapsed_ms", 0));

            return ChessMindApiResult<ApiGameAnalysisResponse>.Ok(parsed);
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiGameAnalysisResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 4. POST /v1/engine/playout ====================
    public async Task<ChessMindApiResult<ApiPlayoutResponse>> GetPlayoutMoveAsync(
        string fen,
        int skillLevel = 20,
        int movetimeMs = 400,
        bool explain = true,
        string mode = "free",
        CancellationToken ct = default)
    {
        string body = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WriteString("fen", fen);
            w.WriteNumber("skill_level", Math.Clamp(skillLevel, 0, 20));
            w.WriteNumber("movetime_ms", Math.Clamp(movetimeMs, 50, 3000));
            w.WriteBoolean("explain", explain);
            w.WriteString("mode", mode);
            w.WriteEndObject();
        });

        var res = await SendAsync(HttpMethod.Post, "/v1/engine/playout", body, requireAuth: true, timeoutMs: 12000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiPlayoutResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            Dictionary<string, string>? expParams = null;
            if (r.TryGetProperty("explanation_params", out var epEl) && epEl.ValueKind == JsonValueKind.Object)
            {
                expParams = new Dictionary<string, string>(StringComparer.Ordinal);
                foreach (var prop in epEl.EnumerateObject())
                {
                    if (prop.Value.ValueKind != JsonValueKind.Null)
                        expParams[prop.Name] = prop.Value.ToString();
                }
            }

            return ChessMindApiResult<ApiPlayoutResponse>.Ok(new ApiPlayoutResponse(
                MoveUci: GetStr(r, "move_uci", string.Empty),
                MoveSan: GetStr(r, "move_san", string.Empty),
                EvalCp: GetNullableInt(r, "eval_cp"),
                MateIn: GetNullableInt(r, "mate_in"),
                Pv: GetStringArray(r, "pv"),
                ElapsedMs: GetInt(r, "elapsed_ms", 0),
                ExplanationKey: GetNullableStr(r, "explanation_key"),
                ExplanationParams: expParams));
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiPlayoutResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 5. POST /v1/engine/bot ====================
    public async Task<ChessMindApiResult<ApiBotResponse>> ChooseBotMoveAsync(
        string fen,
        int elo,
        int? movetimeMs = null,
        CancellationToken ct = default)
    {
        string body = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WriteString("fen", fen);
            w.WriteNumber("elo", Math.Clamp(elo, 400, 2850));
            if (movetimeMs is { } mt)
                w.WriteNumber("movetime_ms", Math.Clamp(mt, 50, 3000));
            w.WriteEndObject();
        });

        var res = await SendAsync(HttpMethod.Post, "/v1/engine/bot", body, requireAuth: true, timeoutMs: 12000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiBotResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            return ChessMindApiResult<ApiBotResponse>.Ok(new ApiBotResponse(
                MoveUci: GetStr(r, "move_uci", string.Empty),
                MoveSan: GetStr(r, "move_san", string.Empty),
                EvalCp: GetNullableInt(r, "eval_cp"),
                MateIn: GetNullableInt(r, "mate_in"),
                AppliedElo: GetInt(r, "applied_elo", elo),
                ElapsedMs: GetInt(r, "elapsed_ms", 0)));
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiBotResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 6. GET /v1/puzzles/query ====================
    public async Task<ChessMindApiResult<ApiPuzzleQueryResponse>> QueryPuzzlesAsync(
        string? theme = null,
        int minElo = 200,
        int maxElo = 3200,
        string? q = null,
        int limit = 20,
        int offset = 0,
        int? seed = null,
        CancellationToken ct = default)
    {
        int clampedMin = Math.Clamp(minElo, 200, 3200);
        int clampedMax = Math.Clamp(Math.Max(clampedMin, maxElo), 200, 3200);
        int clampedLimit = Math.Clamp(limit, 1, 100);
        int clampedOffset = Math.Clamp(offset, 0, 250000);

        var qs = new StringBuilder($"/v1/puzzles/query?min_elo={clampedMin}&max_elo={clampedMax}&limit={clampedLimit}&offset={clampedOffset}");
        if (!string.IsNullOrWhiteSpace(theme) && !string.Equals(theme, "all", StringComparison.OrdinalIgnoreCase))
            qs.Append($"&theme={Uri.EscapeDataString(theme.Trim())}");
        if (!string.IsNullOrWhiteSpace(q))
            qs.Append($"&q={Uri.EscapeDataString(q.Trim())}");
        if (seed is { } sVal)
            qs.Append($"&seed={sVal}");

        string pathAndQuery = qs.ToString();
        if (_puzzleCache.TryGetValue(pathAndQuery, out var cached))
            return ChessMindApiResult<ApiPuzzleQueryResponse>.Ok(cached);

        var res = await SendAsync(HttpMethod.Get, pathAndQuery, null, requireAuth: true, timeoutMs: 6000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiPuzzleQueryResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var items = new List<ApiPuzzleItem>();
            if (r.TryGetProperty("items", out var itemsEl) && itemsEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var it in itemsEl.EnumerateArray())
                {
                    items.Add(ParsePuzzleItem(it));
                }
            }
            var parsed = new ApiPuzzleQueryResponse(
                Total: GetInt(r, "total", items.Count),
                Limit: GetInt(r, "limit", clampedLimit),
                Offset: GetInt(r, "offset", clampedOffset),
                Items: items);
            _puzzleCache[pathAndQuery] = parsed;
            return ChessMindApiResult<ApiPuzzleQueryResponse>.Ok(parsed);
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiPuzzleQueryResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 7. GET /v1/puzzles/daily ====================
    public async Task<ChessMindApiResult<ApiDailyPuzzleResponse>> GetDailyPuzzleAsync(CancellationToken ct = default)
    {
        var res = await SendAsync(HttpMethod.Get, "/v1/puzzles/daily", null, requireAuth: true, timeoutMs: 6000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiDailyPuzzleResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var puzzleEl = r.GetProperty("puzzle");
            return ChessMindApiResult<ApiDailyPuzzleResponse>.Ok(new ApiDailyPuzzleResponse(
                DateUtc: GetStr(r, "date_utc", string.Empty),
                Puzzle: ParsePuzzleItem(puzzleEl),
                Source: GetStr(r, "source", "lichess")));
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiDailyPuzzleResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 8. GET /v1/openings/search ====================
    public async Task<ChessMindApiResult<ApiOpeningSearchResponse>> SearchOpeningsAsync(
        string? q = null,
        string? fen = null,
        string? movesUci = null,
        string eloBand = "all",
        int limit = 25,
        int offset = 0,
        CancellationToken ct = default)
    {
        int clampedLimit = Math.Clamp(limit, 1, 100);
        int clampedOffset = Math.Clamp(offset, 0, 1000000);
        var qs = new StringBuilder($"/v1/openings/search?elo_band={Uri.EscapeDataString(eloBand)}&limit={clampedLimit}&offset={clampedOffset}");
        if (!string.IsNullOrWhiteSpace(q))
            qs.Append($"&q={Uri.EscapeDataString(q.Trim())}");
        if (!string.IsNullOrWhiteSpace(fen))
            qs.Append($"&fen={Uri.EscapeDataString(fen.Trim())}");
        if (!string.IsNullOrWhiteSpace(movesUci))
            qs.Append($"&moves_uci={Uri.EscapeDataString(movesUci.Trim())}");

        string pathAndQuery = qs.ToString();
        if (_openingCache.TryGetValue(pathAndQuery, out var cached))
            return ChessMindApiResult<ApiOpeningSearchResponse>.Ok(cached);

        var res = await SendAsync(HttpMethod.Get, pathAndQuery, null, requireAuth: true, timeoutMs: 6000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiOpeningSearchResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var items = new List<ApiOpeningItem>();
            if (r.TryGetProperty("items", out var itemsEl) && itemsEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var it in itemsEl.EnumerateArray())
                {
                    var topMoves = new List<ApiOpeningTopMove>();
                    if (it.TryGetProperty("top_moves", out var tmEl) && tmEl.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var tm in tmEl.EnumerateArray())
                        {
                            topMoves.Add(new ApiOpeningTopMove(
                                Uci: GetStr(tm, "uci", string.Empty),
                                San: GetStr(tm, "san", string.Empty),
                                WhiteWins: GetLong(tm, "white_wins", 0),
                                Draws: GetLong(tm, "draws", 0),
                                BlackWins: GetLong(tm, "black_wins", 0),
                                TotalGames: GetLong(tm, "total_games", 0),
                                AvgElo: GetInt(tm, "avg_elo", 1500)));
                        }
                    }

                    items.Add(new ApiOpeningItem(
                        Fen: GetStr(it, "fen", string.Empty),
                        Eco: GetStr(it, "eco", string.Empty),
                        NameEn: GetStr(it, "name_en", string.Empty),
                        NameAr: GetStr(it, "name_ar", string.Empty),
                        EloBand: GetStr(it, "elo_band", "all"),
                        WhiteWins: GetLong(it, "white_wins", 0),
                        Draws: GetLong(it, "draws", 0),
                        BlackWins: GetLong(it, "black_wins", 0),
                        TotalGames: GetLong(it, "total_games", 0),
                        AvgElo: GetInt(it, "avg_elo", 1500),
                        MovesUci: GetStringArray(it, "moves_uci"),
                        TopMoves: topMoves));
                }
            }

            var parsed = new ApiOpeningSearchResponse(
                Total: GetInt(r, "total", items.Count),
                Limit: GetInt(r, "limit", clampedLimit),
                Offset: GetInt(r, "offset", clampedOffset),
                Items: items);
            _openingCache[pathAndQuery] = parsed;
            return ChessMindApiResult<ApiOpeningSearchResponse>.Ok(parsed);
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiOpeningSearchResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 9. GET /v1/syzygy/probe ====================
    public async Task<ChessMindApiResult<ApiSyzygyProbeResponse>> ProbeSyzygyAsync(string fen, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(fen) || LichessCloudService.CountFenPieces(fen) > 7)
            return ChessMindApiResult<ApiSyzygyProbeResponse>.Fail(new ChessMindApiError(422, "TOO_MANY_PIECES", "Syzygy requires <= 7 pieces."));

        if (_syzygyCache.TryGetValue(fen, out var cached))
            return ChessMindApiResult<ApiSyzygyProbeResponse>.Ok(cached);

        string path = $"/v1/syzygy/probe?fen={Uri.EscapeDataString(fen)}";
        var res = await SendAsync(HttpMethod.Get, path, null, requireAuth: true, timeoutMs: 7000, maxRetries: 1, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<ApiSyzygyProbeResponse>.Fail(res.Error!);

        try
        {
            using var doc = JsonDocument.Parse(res.Data!);
            var r = doc.RootElement;
            var moves = new List<TablebaseMove>();
            if (r.TryGetProperty("moves", out var movesEl) && movesEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var m in movesEl.EnumerateArray())
                {
                    moves.Add(new TablebaseMove(
                        Uci: GetStr(m, "uci", string.Empty),
                        San: GetStr(m, "san", string.Empty),
                        Category: GetStr(m, "category", "unknown"),
                        Dtz: GetNullableInt(m, "dtz"),
                        Dtm: GetNullableInt(m, "dtm")));
                }
            }
            var parsed = new ApiSyzygyProbeResponse(
                Fen: GetStr(r, "fen", fen),
                Category: GetStr(r, "category", "unknown"),
                Dtz: GetNullableInt(r, "dtz"),
                Dtm: GetNullableInt(r, "dtm"),
                BestMoveUci: GetNullableStr(r, "best_move_uci"),
                Moves: moves,
                Cached: GetBool(r, "cached", false));
            _syzygyCache[fen] = parsed;
            return ChessMindApiResult<ApiSyzygyProbeResponse>.Ok(parsed);
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<ApiSyzygyProbeResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    // ==================== 10 & 11. GET & POST /v1/sync ====================
    public async Task<ChessMindApiResult<SyncResponse>> GetSyncAsync(CancellationToken ct = default)
    {
        var res = await SendAsync(HttpMethod.Get, "/v1/sync", null, requireAuth: true, timeoutMs: 10000, maxRetries: 3, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<SyncResponse>.Fail(res.Error!);
        return ParseSyncResponse(res.Data!);
    }

    public async Task<ChessMindApiResult<SyncResponse>> PushSyncAsync(
        string deviceId,
        string platform,
        SyncStatePayload state,
        CancellationToken ct = default)
    {
        string normalizedPlatform = platform.ToLowerInvariant() switch
        {
            "android" or "ios" or "windows" or "macos" or "linux" => platform.ToLowerInvariant(),
            _ => "windows"
        };

        string body = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WriteNumber("schema_version", 1);
            w.WriteString("client_app", "maui");
            w.WriteString("device_id", string.IsNullOrWhiteSpace(deviceId) ? "maui-device" : deviceId);
            w.WriteString("platform", normalizedPlatform);
            w.WriteString("client_updated_at", DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture));
            w.WritePropertyName("state");
            WriteSyncState(w, state);
            w.WriteEndObject();
        });

        var res = await SendAsync(HttpMethod.Post, "/v1/sync", body, requireAuth: true, timeoutMs: 10000, maxRetries: 3, ct).ConfigureAwait(false);
        if (!res.Success) return ChessMindApiResult<SyncResponse>.Fail(res.Error!);
        return ParseSyncResponse(res.Data!);
    }

    public async Task<GameReviewReport> AnalyzeGameWithFallbackAsync(
        string pgn,
        ChessAiEngine localEngine,
        int serverDepth = 10,
        int serverMovetimeMs = 120,
        int sampleRate = 1,
        int localDepth = 3,
        int localTimePerMoveMs = 90,
        IProgress<(int Done, int Total)>? progress = null,
        IReadOnlyDictionary<string, string>? customRepertoireMoves = null,
        CancellationToken ct = default)
    {
        if (IsConfigured && !string.IsNullOrWhiteSpace(pgn))
        {
            var remote = await AnalyzeGameAsync(
                pgn: pgn,
                depth: serverDepth,
                movetimeMs: serverMovetimeMs,
                sampleRate: sampleRate,
                ct: ct).ConfigureAwait(false);
            if (remote.Success && remote.Data is { Plies.Count: > 0 } data)
            {
                var moves = new List<AnalyzedMove>(data.Plies.Count);
                foreach (var pl in data.Plies)
                {
                    if (!ChessMove.TryParseUci(pl.Uci, out ChessMove mv))
                        continue;
                    moves.Add(new AnalyzedMove(
                        Ply: pl.Ply,
                        San: pl.San,
                        Uci: pl.Uci,
                        Move: mv,
                        FenBefore: pl.FenBefore,
                        FenAfter: pl.FenAfter,
                        MoverSide: pl.MoverSide,
                        EvalBefore: new EngineEvaluation(pl.EvalBeforeCp, pl.MateBefore, pl.BestMoveUci),
                        EvalAfter: new EngineEvaluation(pl.EvalAfterCp, pl.MateAfter),
                        BestMoveUci: pl.BestMoveUci,
                        CentipawnLoss: pl.CentipawnLoss,
                        Classification: pl.Classification));
                }

                if (moves.Count > 0)
                {
                    progress?.Report((moves.Count + 1, moves.Count + 1));
                    return new GameReviewReport(
                        WhiteName: data.WhiteName,
                        BlackName: data.BlackName,
                        Result: data.Result,
                        InitialFen: data.InitialFen,
                        InitialEval: new EngineEvaluation(
                            data.InitialEvalCp,
                            data.InitialMateIn,
                            data.InitialBestMoveUci,
                            Depth: data.InitialDepth),
                        Moves: moves,
                        WhiteAccuracy: data.AccuracyWhite,
                        BlackAccuracy: data.AccuracyBlack);
                }
            }
        }

        return await GameReviewService.AnalyzePgnAsync(
            pgn,
            localEngine,
            depth: localDepth,
            timePerMoveMs: localTimePerMoveMs,
            progress: progress,
            ct: ct,
            customRepertoireMoves: customRepertoireMoves).ConfigureAwait(false);
    }

    public async Task<(string? MoveUci, EngineEvaluation? Eval, string? ExplanationKey)> GetPlayoutMoveWithFallbackAsync(
        string fen,
        BotLevel fallbackBot,
        ChessAiEngine localEngine,
        string mode = "free",
        bool explain = true,
        CancellationToken ct = default)
    {
        if (IsConfigured)
        {
            int skill = Math.Clamp((int)Math.Round((fallbackBot.Elo - 400) / 110.0), 0, 20);
            var remote = await GetPlayoutMoveAsync(
                fen,
                skillLevel: skill,
                movetimeMs: 450,
                explain: explain,
                mode: mode,
                ct: ct).ConfigureAwait(false);
            if (remote.Success && remote.Data is { } d && !string.IsNullOrWhiteSpace(d.MoveUci))
            {
                var eval = new EngineEvaluation(d.EvalCp, d.MateIn, d.MoveUci, d.Pv);
                return (d.MoveUci, eval, d.ExplanationKey);
            }
        }

        string? localUci = await localEngine.ChooseBotMoveAsync(fen, fallbackBot, ct).ConfigureAwait(false);
        return (localUci, null, null);
    }

    // ==================== Offline-First Fallback Wrappers ====================
    public async Task<EngineEvaluation> AnalyzePositionWithFallbackAsync(
        string fen,
        ChessAiEngine localEngine,
        int serverDepth = 12,
        int localDepth = 4,
        int movetimeMs = 900,
        CancellationToken ct = default)
    {
        if (IsConfigured)
        {
            var remote = await AnalyzePositionAsync(fen, depth: serverDepth, movetimeMs: movetimeMs, multipv: 1, ct).ConfigureAwait(false);
            if (remote.Success && remote.Data is { } d)
            {
                return new EngineEvaluation(
                    Centipawns: d.EvalCp,
                    MateIn: d.MateIn,
                    BestMoveUci: d.BestMoveUci,
                    Pv: d.Pv,
                    Depth: d.Depth);
            }
        }
        return await localEngine.EvaluateAsync(fen, maxDepth: localDepth, timeBudgetMs: Math.Min(movetimeMs, 450), ct).ConfigureAwait(false);
    }

    public async Task<string?> ChooseBotMoveWithFallbackAsync(
        string fen,
        int targetElo,
        BotLevel fallbackBot,
        ChessAiEngine localEngine,
        CancellationToken ct = default)
    {
        if (IsConfigured)
        {
            var remote = await ChooseBotMoveAsync(fen, Math.Clamp(targetElo, 400, 2850), ct: ct).ConfigureAwait(false);
            if (remote.Success && !string.IsNullOrWhiteSpace(remote.Data?.MoveUci))
                return remote.Data!.MoveUci;
        }
        return await localEngine.ChooseBotMoveAsync(fen, fallbackBot, ct).ConfigureAwait(false);
    }

    public async Task<TablebaseResult?> ProbeSyzygyWithFallbackAsync(
        string fen,
        LichessCloudService? cloudFallback,
        CancellationToken ct = default)
    {
        if (LichessCloudService.CountFenPieces(fen) > 7)
            return null;

        if (IsConfigured)
        {
            var remote = await ProbeSyzygyAsync(fen, ct).ConfigureAwait(false);
            if (remote.Success && remote.Data is { } d)
                return new TablebaseResult(d.Category, d.Dtz, d.Dtm, d.Moves);
        }

        return cloudFallback is not null
            ? await cloudFallback.GetTablebaseAsync(fen, ct).ConfigureAwait(false)
            : null;
    }

    public async Task<IReadOnlyList<ChessPuzzle>> QueryPuzzlesWithFallbackAsync(
        string? theme = null,
        int minElo = 200,
        int maxElo = 3200,
        int limit = 25,
        CancellationToken ct = default)
    {
        if (IsConfigured)
        {
            var remote = await QueryPuzzlesAsync(theme: theme, minElo: minElo, maxElo: maxElo, limit: limit, ct: ct).ConfigureAwait(false);
            if (remote.Success && remote.Data is { Items.Count: > 0 } data)
            {
                return data.Items.Select(p => new ChessPuzzle(
                    Id: p.Id,
                    Fen: p.Fen,
                    MovesUci: p.MovesUci,
                    Theme: p.Themes.FirstOrDefault() ?? (theme ?? "tactics"),
                    Rating: p.Rating,
                    TitleAr: $"لغز تكتيكي ({p.Rating})",
                    TitleEn: $"Tactical Puzzle ({p.Rating})",
                    HintAr: $"النمط: {string.Join("، ", p.Themes.Take(3))}",
                    HintEn: $"Themes: {string.Join(", ", p.Themes.Take(3))}")).ToList();
            }
        }
        return PuzzlesDatabase.Instance.Query(theme, minElo, maxElo).Take(limit).ToList();
    }

    public async Task<DailyLichessPuzzle?> GetDailyPuzzleWithFallbackAsync(
        LichessCloudService? cloudFallback,
        CancellationToken ct = default)
    {
        if (IsConfigured)
        {
            var remote = await GetDailyPuzzleAsync(ct).ConfigureAwait(false);
            if (remote.Success && remote.Data?.Puzzle is { MovesUci.Count: >= 2 } p)
            {
                return new DailyLichessPuzzle(
                    Id: p.Id,
                    Rating: p.Rating,
                    Fen: p.Fen,
                    LastMoveUci: p.MovesUci[0],
                    SolutionUcis: p.MovesUci.Skip(1).ToList(),
                    Themes: p.Themes);
            }
        }

        if (cloudFallback is not null)
        {
            var lichessDaily = await cloudFallback.GetDailyPuzzleAsync(ct).ConfigureAwait(false);
            if (lichessDaily is not null) return lichessDaily;
        }

        var local = PuzzlesDatabase.Instance.AllPuzzles.FirstOrDefault();
        return local is null || local.MovesUci.Count < 2
            ? null
            : new DailyLichessPuzzle(
                Id: local.Id,
                Rating: local.Rating,
                Fen: local.Fen,
                LastMoveUci: local.MovesUci[0],
                SolutionUcis: local.MovesUci.Skip(1).ToList(),
                Themes: [local.Theme]);
    }

    public async Task<IReadOnlyList<ApiOpeningItem>> SearchOpeningsWithFallbackAsync(
        string? query,
        string eloBand = "all",
        int limit = 25,
        CancellationToken ct = default)
    {
        if (IsConfigured)
        {
            var remote = await SearchOpeningsAsync(q: query, eloBand: eloBand, limit: limit, ct: ct).ConfigureAwait(false);
            if (remote.Success && remote.Data is { Items.Count: > 0 } data)
                return data.Items;
        }

        return EcoDatabase.Instance.Search(query ?? string.Empty).Take(limit).Select(e => new ApiOpeningItem(
            Fen: ChessPosition.InitialFen,
            Eco: e.Eco,
            NameEn: e.NameEn,
            NameAr: e.NameAr,
            EloBand: "all",
            WhiteWins: 0,
            Draws: 0,
            BlackWins: 0,
            TotalGames: 0,
            AvgElo: 1500,
            MovesUci: e.MovesUci,
            TopMoves: Array.Empty<ApiOpeningTopMove>())).ToList();
    }

    // ==================== HTTP Transport & Error Handling ====================
    private async Task<ChessMindApiResult<string>> SendAsync(
        HttpMethod method,
        string pathAndQuery,
        string? jsonBody,
        bool requireAuth,
        int timeoutMs,
        int maxRetries,
        CancellationToken ct)
    {
        if (requireAuth && string.IsNullOrWhiteSpace(_apiKey))
            return ChessMindApiResult<string>.Fail(new ChessMindApiError(401, "AUTH_MISSING", "Server API key is not configured."));

        string url = $"{_baseUrl}{pathAndQuery}";
        ChessMindApiError? lastError = null;

        for (int attempt = 0; attempt <= maxRetries; attempt++)
        {
            using var req = new HttpRequestMessage(method, url);
            req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
            req.Headers.TryAddWithoutValidation("X-Request-Id", $"req_{Guid.NewGuid():N}");
            if (requireAuth && !string.IsNullOrWhiteSpace(_apiKey))
                req.Headers.TryAddWithoutValidation(AuthHeaderName, _apiKey);
            if (jsonBody is not null)
                req.Content = new StringContent(jsonBody, Encoding.UTF8, "application/json");

            using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeoutCts.CancelAfter(timeoutMs);

            try
            {
                using HttpResponseMessage resp = await _http.SendAsync(req, timeoutCts.Token).ConfigureAwait(false);
                string raw = await resp.Content.ReadAsStringAsync(timeoutCts.Token).ConfigureAwait(false);
                int status = (int)resp.StatusCode;

                if (resp.IsSuccessStatusCode)
                {
                    string media = resp.Content.Headers.ContentType?.MediaType ?? "application/json";
                    if (media.Contains("html", StringComparison.OrdinalIgnoreCase) || raw.TrimStart().StartsWith('<'))
                    {
                        lastError = new ChessMindApiError(status, "UPSTREAM_HTML", "Unexpected HTML response from gateway.", IsHtmlOrNetwork: true);
                        break;
                    }
                    return ChessMindApiResult<string>.Ok(raw);
                }

                lastError = ParseErrorEnvelope(status, resp, raw);
                bool retryable = status is 429 or 502 or 503 or 504;
                if (!retryable || attempt >= maxRetries || ct.IsCancellationRequested)
                    break;

                bool isSync = pathAndQuery.StartsWith("/v1/sync", StringComparison.Ordinal);
                if (!isSync && lastError.RetryAfterMs is > 3000)
                    break;

                int delayMs = ComputeRetryDelayMs(pathAndQuery, attempt, lastError.RetryAfterMs, Random.Shared.Next(0, 250));
                await DelayAsync(delayMs, ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                return ChessMindApiResult<string>.Fail(new ChessMindApiError(499, "CANCELLED", "Request cancelled.", IsHtmlOrNetwork: true));
            }
            catch (OperationCanceledException)
            {
                lastError = new ChessMindApiError(504, "TIMEOUT", "Request timed out.", IsHtmlOrNetwork: true);
                if (attempt >= maxRetries) break;
                int delayMs = ComputeRetryDelayMs(pathAndQuery, attempt, null, Random.Shared.Next(0, 250));
                try { await DelayAsync(delayMs, ct).ConfigureAwait(false); } catch { break; }
            }
            catch (Exception ex)
            {
                lastError = new ChessMindApiError(0, "NETWORK_ERROR", ex.Message, IsHtmlOrNetwork: true);
                if (attempt >= maxRetries) break;
                int delayMs = ComputeRetryDelayMs(pathAndQuery, attempt, null, Random.Shared.Next(0, 250));
                try { await DelayAsync(delayMs, ct).ConfigureAwait(false); } catch { break; }
            }
        }

        return ChessMindApiResult<string>.Fail(lastError ?? new ChessMindApiError(500, "UNKNOWN", "Unknown server error."));
    }

    internal static int ComputeRetryDelayMs(string pathAndQuery, int attempt, int? retryAfterMs, int jitterMs)
    {
        int clampedJitter = Math.Clamp(jitterMs, 0, 250);
        if (pathAndQuery.StartsWith("/v1/sync", StringComparison.Ordinal))
        {
            // Contract §2.2: exponential backoff 1s -> 3s -> 9s (+ jitter)
            int baseDelay = attempt switch
            {
                <= 0 => 1000,
                1 => 3000,
                _ => 9000,
            };
            int floor = retryAfterMs is { } ra && ra > 0 ? Math.Min(ra, 15000) : baseDelay;
            return Math.Max(baseDelay, floor) + clampedJitter;
        }

        if (retryAfterMs is { } nonSyncRa && nonSyncRa > 0)
            return Math.Min(nonSyncRa, 3000);

        return 500 + clampedJitter;
    }

    private Task DelayAsync(int delayMs, CancellationToken ct) =>
        DelayAsyncOverride is not null ? DelayAsyncOverride(delayMs, ct) : Task.Delay(delayMs, ct);

    private static ChessMindApiError ParseErrorEnvelope(int status, HttpResponseMessage resp, string raw)
    {
        int? retryAfterMs = null;
        if (resp.Headers.RetryAfter?.Delta is { } delta)
            retryAfterMs = (int)Math.Ceiling(delta.TotalMilliseconds);

        string media = resp.Content.Headers.ContentType?.MediaType ?? "";
        if (media.Contains("html", StringComparison.OrdinalIgnoreCase) || raw.TrimStart().StartsWith('<'))
            return new ChessMindApiError(status, "UPSTREAM_ERROR", $"HTTP {status} gateway error.", retryAfterMs, IsHtmlOrNetwork: true);

        try
        {
            using var doc = JsonDocument.Parse(raw);
            if (doc.RootElement.TryGetProperty("error", out var err) && err.ValueKind == JsonValueKind.Object)
            {
                int? bodyRetry = GetNullableInt(err, "retry_after_ms");
                return new ChessMindApiError(
                    HttpStatus: status,
                    Code: GetStr(err, "code", $"HTTP_{status}"),
                    Message: GetStr(err, "message", $"HTTP {status}"),
                    RetryAfterMs: bodyRetry ?? retryAfterMs,
                    RequestId: GetNullableStr(err, "request_id"));
            }
        }
        catch { }

        return new ChessMindApiError(status, $"HTTP_{status}", $"HTTP {status}", retryAfterMs);
    }

    // ==================== Serialization Helpers (AOT-Safe) ====================
    private static string WriteJson(Action<Utf8JsonWriter> writeAction)
    {
        using var ms = new MemoryStream();
        using (var writer = new Utf8JsonWriter(ms))
        {
            writeAction(writer);
        }
        return Encoding.UTF8.GetString(ms.ToArray());
    }

    private static void WriteSyncState(Utf8JsonWriter w, SyncStatePayload s)
    {
        w.WriteStartObject();
        w.WriteNumber("xp", Math.Max(0, s.Xp));
        w.WriteNumber("streak_score", Math.Max(0, s.StreakScore));
        WriteNullableString(w, "last_trained_date", s.LastTrainedDate);

        w.WriteStartArray("trained_dates");
        foreach (string d in s.TrainedDates) w.WriteStringValue(d);
        w.WriteEndArray();

        w.WriteStartObject("daily_activity");
        foreach (var kv in s.DailyActivity) w.WriteNumber(kv.Key, Math.Max(0, kv.Value));
        w.WriteEndObject();

        w.WriteStartObject("daily_checklist");
        w.WriteString("date", s.DailyChecklist.Date);
        w.WriteBoolean("opening_done", s.DailyChecklist.OpeningDone);
        w.WriteBoolean("puzzle_done", s.DailyChecklist.PuzzleDone);
        w.WriteBoolean("play_done", s.DailyChecklist.PlayDone);
        w.WriteEndObject();

        w.WriteStartObject("learned_lines");
        foreach (var kv in s.LearnedLines)
        {
            var v = kv.Value;
            w.WriteStartObject(kv.Key);
            w.WriteString("line_id", string.IsNullOrWhiteSpace(v.LineId) ? kv.Key : v.LineId);
            w.WriteNumber("mastery_points", Math.Clamp(v.MasteryPoints, 0, 10));
            w.WriteNumber("streak", Math.Max(0, v.Streak));
            w.WriteNumber("next_due_utc", Math.Max(0L, v.NextDueUtc));
            w.WriteNumber("mistake_count", Math.Max(0, v.MistakeCount));
            w.WriteNumber("bucket", Math.Clamp(v.Bucket, 0, 2));
            w.WriteBoolean("mastered", v.Mastered);
            w.WriteNumber("repetitions", Math.Max(0, v.Repetitions));
            w.WriteNumber("interval_days", Math.Max(0, v.IntervalDays));
            w.WriteNumber("ease_factor", v.EaseFactor <= 0 ? 2.5 : v.EaseFactor);
            w.WriteNumber("total_reviews", Math.Max(0, v.TotalReviews));
            w.WriteNumber("correct_reviews", Math.Max(0, v.CorrectReviews));
            WriteNullableString(w, "note", v.Note);
            WriteNullableString(w, "lotus_updated_at", v.LotusUpdatedAt);
            WriteNullableString(w, "sm2_updated_at", v.Sm2UpdatedAt);
            w.WriteString("updated_at", v.UpdatedAt);
            w.WriteBoolean("deleted", v.Deleted);
            w.WriteEndObject();
        }
        w.WriteEndObject();

        w.WriteStartArray("repertoire_ids");
        foreach (string id in s.RepertoireIds) w.WriteStringValue(id);
        w.WriteEndArray();

        w.WriteStartArray("custom_lines");
        foreach (var cl in s.CustomLines)
        {
            w.WriteStartObject();
            w.WriteString("id", cl.Id);
            w.WriteString("eco", cl.Eco);
            w.WriteString("name_ar", cl.NameAr);
            w.WriteString("name_en", cl.NameEn);
            w.WriteString("player_side", cl.PlayerSide);
            w.WriteString("category", cl.Category);
            w.WriteStartArray("moves_uci");
            foreach (string m in cl.MovesUci) w.WriteStringValue(m);
            w.WriteEndArray();
            w.WriteStartArray("moves_san");
            foreach (string m in cl.MovesSan) w.WriteStringValue(m);
            w.WriteEndArray();
            w.WriteString("idea_ar", cl.IdeaAr);
            w.WriteString("idea_en", cl.IdeaEn);
            w.WriteString("key_trap_ar", cl.KeyTrapAr);
            w.WriteString("key_trap_en", cl.KeyTrapEn);
            w.WriteNumber("difficulty", Math.Clamp(cl.Difficulty, 1, 3));
            w.WriteBoolean("is_custom", cl.IsCustom);
            w.WriteString("updated_at", cl.UpdatedAt);
            w.WriteBoolean("deleted", cl.Deleted);
            w.WriteEndObject();
        }
        w.WriteEndArray();

        w.WriteStartObject("custom_repertoire_moves");
        foreach (var kv in s.CustomRepertoireMoves)
        {
            var c = kv.Value;
            w.WriteStartObject(kv.Key);
            w.WriteString("fen_key", c.FenKey);
            w.WriteString("chosen_uci", c.ChosenUci);
            w.WriteString("chosen_san", c.ChosenSan);
            w.WriteString("original_uci", c.OriginalUci);
            w.WriteString("course_id", c.CourseId);
            w.WriteString("saved_at", c.SavedAt);
            w.WriteBoolean("deleted", c.Deleted);
            w.WriteEndObject();
        }
        w.WriteEndObject();

        w.WriteStartObject("line_notes");
        foreach (var kv in s.LineNotes)
        {
            w.WriteStartObject(kv.Key);
            w.WriteString("text", kv.Value.Text);
            w.WriteString("updated_at", kv.Value.UpdatedAt);
            w.WriteBoolean("deleted", kv.Value.Deleted);
            w.WriteEndObject();
        }
        w.WriteEndObject();

        w.WriteStartObject("mistake_cards");
        foreach (var kv in s.MistakeCards)
        {
            var mc = kv.Value;
            string normKey = NormalizeMistakeKey(mc.Fen, mc.BestMoveUci);
            w.WriteStartObject(normKey);
            w.WriteString("id", mc.Id);
            w.WriteString("source_title", mc.SourceTitle);
            w.WriteString("fen", mc.Fen);
            w.WriteString("best_move_uci", mc.BestMoveUci);
            w.WriteString("played_uci", mc.PlayedUci);
            w.WriteString("played_san", mc.PlayedSan);
            w.WriteString("best_san", mc.BestSan);
            w.WriteString("explanation_ar", mc.ExplanationAr);
            w.WriteString("explanation_en", mc.ExplanationEn);
            w.WriteNumber("centipawn_loss", Math.Max(0, mc.CentipawnLoss));
            w.WriteString("bucket", mc.Bucket);
            w.WriteNumber("repetitions", Math.Max(0, mc.Repetitions));
            w.WriteString("added_at", mc.AddedAt);
            w.WriteString("updated_at", mc.UpdatedAt);
            w.WriteBoolean("deleted", mc.Deleted);
            w.WriteEndObject();
        }
        w.WriteEndObject();

        w.WriteStartObject("course_progress");
        w.WriteStartArray("completed_lessons");
        foreach (string x in s.CourseProgress.CompletedLessons) w.WriteStringValue(x);
        w.WriteEndArray();
        w.WriteStartArray("completed_checkpoints");
        foreach (string x in s.CourseProgress.CompletedCheckpoints) w.WriteStringValue(x);
        w.WriteEndArray();
        w.WriteStartArray("completed_foundations");
        foreach (string x in s.CourseProgress.CompletedFoundations) w.WriteStringValue(x);
        w.WriteEndArray();
        w.WriteStartArray("completed_cups");
        foreach (string x in s.CourseProgress.CompletedCups) w.WriteStringValue(x);
        w.WriteEndArray();
        w.WriteStartObject("lesson_steps");
        foreach (var kv in s.CourseProgress.LessonSteps) w.WriteNumber(kv.Key, Math.Max(0, kv.Value));
        w.WriteEndObject();
        w.WriteString("updated_at", s.CourseProgress.UpdatedAt);
        w.WriteEndObject();

        w.WriteStartObject("endgame_progress");
        foreach (var kv in s.EndgameProgress)
        {
            w.WriteStartObject(kv.Key);
            w.WriteBoolean("mastered", kv.Value.Mastered);
            w.WriteNumber("attempts", Math.Max(0, kv.Value.Attempts));
            w.WriteString("updated_at", kv.Value.UpdatedAt);
            w.WriteEndObject();
        }
        w.WriteEndObject();

        w.WriteStartArray("solved_puzzles");
        foreach (string id in s.SolvedPuzzles) w.WriteStringValue(id);
        w.WriteEndArray();

        w.WriteStartObject("profile_stats");
        w.WriteNumber("puzzle_elo", Math.Clamp(s.ProfileStats.PuzzleElo, 400, 2800));
        WriteNullableString(w, "puzzle_elo_updated_at", s.ProfileStats.PuzzleEloUpdatedAt);
        w.WriteNumber("puzzle_streak", Math.Max(0, s.ProfileStats.PuzzleStreak));
        w.WriteNumber("best_streak", Math.Max(0, s.ProfileStats.BestStreak));
        w.WriteNumber("puzzle_rush_best", Math.Max(0, s.ProfileStats.PuzzleRushBest));
        w.WriteNumber("best_vision_score", Math.Max(0, s.ProfileStats.BestVisionScore));
        w.WriteNumber("games_reviewed_count", Math.Max(0, s.ProfileStats.GamesReviewedCount));
        w.WriteNumber("flash_reviews_completed", Math.Max(0, s.ProfileStats.FlashReviewsCompleted));
        w.WriteNumber("opening_xp", Math.Max(0, s.ProfileStats.OpeningXp));
        w.WriteStartObject("theme_stats");
        foreach (var kv in s.ProfileStats.ThemeStats)
        {
            string slug = ToCanonicalSnakeTheme(kv.Key);
            if (string.IsNullOrEmpty(slug)) continue;
            w.WriteStartObject(slug);
            w.WriteNumber("attempts", Math.Max(0, kv.Value.Attempts));
            w.WriteNumber("solved", Math.Clamp(kv.Value.Solved, 0, Math.Max(0, kv.Value.Attempts)));
            w.WriteEndObject();
        }
        w.WriteEndObject();
        if (s.ProfileStats.OnlineProfile is { } op)
        {
            w.WriteStartObject("online_profile");
            w.WriteString("platform", op.Platform);
            w.WriteString("username", op.Username);
            WriteNullableString(w, "display_name", op.DisplayName);
            WriteNullableString(w, "title", op.Title);
            WriteNullableString(w, "country_code", op.CountryCode);
            if (op.RapidRating is { } rr) w.WriteNumber("rapid_rating", rr); else w.WriteNull("rapid_rating");
            if (op.BlitzRating is { } br) w.WriteNumber("blitz_rating", br); else w.WriteNull("blitz_rating");
            if (op.BulletRating is { } bur) w.WriteNumber("bullet_rating", bur); else w.WriteNull("bullet_rating");
            if (op.BestRating is { } bestr) w.WriteNumber("best_rating", bestr); else w.WriteNull("best_rating");
            w.WriteNumber("total_wins", Math.Max(0, op.TotalWins));
            w.WriteNumber("total_draws", Math.Max(0, op.TotalDraws));
            w.WriteNumber("total_losses", Math.Max(0, op.TotalLosses));
            w.WriteString("synced_at", op.SyncedAt);
            w.WriteEndObject();
        }
        else
        {
            w.WriteNull("online_profile");
        }
        w.WriteStartArray("saved_games");
        foreach (var sg in s.ProfileStats.SavedGames)
        {
            w.WriteStartObject();
            w.WriteString("id", sg.Id);
            w.WriteString("title", sg.Title);
            w.WriteString("white", sg.White);
            w.WriteString("black", sg.Black);
            w.WriteString("result", sg.Result);
            w.WriteString("pgn", sg.Pgn);
            w.WriteString("played_at", sg.PlayedAt);
            w.WriteString("mode", sg.Mode);
            w.WriteNumber("move_count", Math.Max(0, sg.MoveCount));
            w.WriteString("updated_at", sg.UpdatedAt);
            w.WriteBoolean("deleted", sg.Deleted);
            w.WriteEndObject();
        }
        w.WriteEndArray();
        w.WriteEndObject();

        w.WriteStartObject("settings");
        w.WriteString("updated_at", s.Settings.UpdatedAt);
        w.WriteString("locale", s.Settings.Locale);
        w.WriteString("theme_preference", s.Settings.ThemePreference);
        w.WriteString("board_theme", s.Settings.BoardTheme);
        w.WriteString("piece_style", s.Settings.PieceStyle);
        w.WriteString("text_size", s.Settings.TextSize);
        w.WriteBoolean("sound_enabled", s.Settings.SoundEnabled);
        w.WriteBoolean("haptics_enabled", s.Settings.HapticsEnabled);
        w.WriteBoolean("show_coordinates", s.Settings.ShowCoordinates);
        w.WriteBoolean("show_eval_bar", s.Settings.ShowEvalBar);
        w.WriteBoolean("puzzle_retry_after_mistake", s.Settings.PuzzleRetryAfterMistake);
        w.WriteBoolean("voice_coach_enabled", s.Settings.VoiceCoachEnabled);
        w.WriteBoolean("voice_auto_read", s.Settings.VoiceAutoRead);
        w.WriteBoolean("reduce_motion", s.Settings.ReduceMotion);
        w.WriteBoolean("blindfold_training", s.Settings.BlindfoldTraining);
        w.WriteBoolean("adaptive_puzzles", s.Settings.AdaptivePuzzles);
        w.WriteBoolean("cloud_eval_enabled", s.Settings.CloudEvalEnabled);
        w.WriteBoolean("daily_reminder_enabled", s.Settings.DailyReminderEnabled);
        w.WriteNumber("daily_reminder_hour", Math.Clamp(s.Settings.DailyReminderHour, 0, 23));
        w.WriteBoolean("has_completed_onboarding", s.Settings.HasCompletedOnboarding);
        w.WriteString("preferred_focus", s.Settings.PreferredFocus);
        w.WriteString("active_online_platform", s.Settings.ActiveOnlinePlatform);
        w.WriteString("lichess_username", s.Settings.LichessUsername);
        w.WriteString("chesscom_username", s.Settings.ChesscomUsername);
        w.WriteString("ai_provider", s.Settings.AiProvider);
        w.WriteString("ai_model", s.Settings.AiModel);
        w.WriteString("ai_custom_endpoint", s.Settings.AiCustomEndpoint);
        w.WriteEndObject();

        w.WriteStartObject("rank_progress");
        w.WriteString("current_rank", s.RankProgress.CurrentRank);
        w.WriteNumber("rank_index", Math.Clamp(s.RankProgress.RankIndex, 0, 8));
        w.WriteNumber("passed_rank_tests", Math.Max(0, s.RankProgress.PassedRankTests));
        w.WriteStartArray("completed_cups");
        foreach (string c in s.RankProgress.CompletedCups) w.WriteStringValue(c);
        w.WriteEndArray();
        w.WriteString("updated_at", s.RankProgress.UpdatedAt);
        w.WriteEndObject();

        w.WriteStartObject("player_card_rarity");
        w.WriteString("tier_key", s.PlayerCardRarity.TierKey);
        w.WriteNumber("tier_index", Math.Clamp(s.PlayerCardRarity.TierIndex, 0, 5));
        w.WriteString("updated_at", s.PlayerCardRarity.UpdatedAt);
        w.WriteEndObject();

        w.WriteStartObject("training_plan");
        w.WriteString("preferred_focus", s.TrainingPlan.PreferredFocus);
        w.WriteNumber("effective_elo", Math.Clamp(s.TrainingPlan.EffectiveElo, 400, 2800));
        w.WriteString("skill_tier", s.TrainingPlan.SkillTier);
        w.WriteString("focus_domain", s.TrainingPlan.FocusDomain);
        w.WriteNumber("daily_puzzle_goal", Math.Clamp(s.TrainingPlan.DailyPuzzleGoal, 1, 100));
        w.WriteNumber("target_daily_minutes", Math.Clamp(s.TrainingPlan.TargetDailyMinutes, 5, 240));
        w.WriteNumber("target_daily_lessons", Math.Clamp(s.TrainingPlan.TargetDailyLessons, 1, 20));
        w.WriteNumber("projected_elo_90d", Math.Clamp(s.TrainingPlan.ProjectedElo90d, 400, 3000));
        w.WriteString("updated_at", s.TrainingPlan.UpdatedAt);
        w.WriteEndObject();

        w.WriteStartObject("placement_result");
        w.WriteBoolean("completed", s.PlacementResult.Completed);
        if (s.PlacementResult.Score is { } sc) w.WriteNumber("score", sc); else w.WriteNull("score");
        w.WriteNumber("max_score", s.PlacementResult.MaxScore);
        if (s.PlacementResult.EstimatedElo is { } ee) w.WriteNumber("estimated_elo", ee); else w.WriteNull("estimated_elo");
        w.WriteString("starting_section", s.PlacementResult.StartingSection);
        WriteNullableString(w, "completed_at", s.PlacementResult.CompletedAt);
        w.WriteEndObject();

        w.WriteEndObject();
    }

    private static ChessMindApiResult<SyncResponse> ParseSyncResponse(string raw)
    {
        try
        {
            using var doc = JsonDocument.Parse(raw);
            var r = doc.RootElement;
            var stEl = r.GetProperty("state");

            var dailyActivity = new Dictionary<string, int>(StringComparer.Ordinal);
            if (stEl.TryGetProperty("daily_activity", out var daEl) && daEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in daEl.EnumerateObject())
                    if (prop.Value.TryGetInt32(out int val)) dailyActivity[prop.Name] = val;
            }

            stEl.TryGetProperty("daily_checklist", out var dcEl);
            var checklist = new SyncDailyChecklist(
                Date: dcEl.ValueKind == JsonValueKind.Object ? GetStr(dcEl, "date", string.Empty) : string.Empty,
                OpeningDone: dcEl.ValueKind == JsonValueKind.Object && GetBool(dcEl, "opening_done", false),
                PuzzleDone: dcEl.ValueKind == JsonValueKind.Object && GetBool(dcEl, "puzzle_done", false),
                PlayDone: dcEl.ValueKind == JsonValueKind.Object && GetBool(dcEl, "play_done", false));

            var learnedLines = new Dictionary<string, SyncLearnedLine>(StringComparer.Ordinal);
            if (stEl.TryGetProperty("learned_lines", out var llEl) && llEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in llEl.EnumerateObject())
                {
                    var v = prop.Value;
                    learnedLines[prop.Name] = new SyncLearnedLine(
                        MasteryPoints: GetInt(v, "mastery_points", 0),
                        Streak: GetInt(v, "streak", 0),
                        NextDueUtc: GetLong(v, "next_due_utc", 0),
                        MistakeCount: GetInt(v, "mistake_count", 0),
                        Bucket: GetInt(v, "bucket", 0),
                        Mastered: GetBool(v, "mastered", false),
                        Repetitions: GetInt(v, "repetitions", 0),
                        IntervalDays: GetInt(v, "interval_days", 0),
                        EaseFactor: GetDouble(v, "ease_factor", 2.5),
                        TotalReviews: GetInt(v, "total_reviews", 0),
                        CorrectReviews: GetInt(v, "correct_reviews", 0),
                        Note: GetNullableStr(v, "note"),
                        LotusUpdatedAt: GetNullableStr(v, "lotus_updated_at"),
                        Sm2UpdatedAt: GetNullableStr(v, "sm2_updated_at"),
                        UpdatedAt: GetStr(v, "updated_at", string.Empty),
                        Deleted: GetBool(v, "deleted", false),
                        LineId: GetStr(v, "line_id", prop.Name));
                }
            }

            var customLines = new List<SyncCustomLine>();
            if (stEl.TryGetProperty("custom_lines", out var clEl) && clEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var v in clEl.EnumerateArray())
                {
                    customLines.Add(new SyncCustomLine(
                        Id: GetStr(v, "id", string.Empty),
                        Eco: GetStr(v, "eco", "C00"),
                        NameAr: GetStr(v, "name_ar", string.Empty),
                        NameEn: GetStr(v, "name_en", string.Empty),
                        PlayerSide: GetStr(v, "player_side", "w"),
                        Category: GetStr(v, "category", "custom"),
                        MovesUci: GetStringArray(v, "moves_uci"),
                        MovesSan: GetStringArray(v, "moves_san"),
                        IdeaAr: GetStr(v, "idea_ar", string.Empty),
                        IdeaEn: GetStr(v, "idea_en", string.Empty),
                        KeyTrapAr: GetStr(v, "key_trap_ar", string.Empty),
                        KeyTrapEn: GetStr(v, "key_trap_en", string.Empty),
                        Difficulty: GetInt(v, "difficulty", 2),
                        IsCustom: GetBool(v, "is_custom", true),
                        UpdatedAt: GetStr(v, "updated_at", string.Empty),
                        Deleted: GetBool(v, "deleted", false)));
                }
            }

            var customMoves = new Dictionary<string, SyncCustomMoveChoice>(StringComparer.Ordinal);
            if (stEl.TryGetProperty("custom_repertoire_moves", out var cmEl) && cmEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in cmEl.EnumerateObject())
                {
                    var v = prop.Value;
                    customMoves[prop.Name] = new SyncCustomMoveChoice(
                        FenKey: GetStr(v, "fen_key", prop.Name),
                        ChosenUci: GetStr(v, "chosen_uci", string.Empty),
                        ChosenSan: GetStr(v, "chosen_san", string.Empty),
                        OriginalUci: GetStr(v, "original_uci", string.Empty),
                        CourseId: GetStr(v, "course_id", string.Empty),
                        SavedAt: GetStr(v, "saved_at", string.Empty),
                        Deleted: GetBool(v, "deleted", false));
                }
            }

            var lineNotes = new Dictionary<string, SyncLineNoteEntry>(StringComparer.Ordinal);
            if (stEl.TryGetProperty("line_notes", out var lnEl) && lnEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in lnEl.EnumerateObject())
                {
                    var v = prop.Value;
                    lineNotes[prop.Name] = new SyncLineNoteEntry(
                        Text: GetStr(v, "text", string.Empty),
                        UpdatedAt: GetStr(v, "updated_at", string.Empty),
                        Deleted: GetBool(v, "deleted", false));
                }
            }

            var mistakeCards = new Dictionary<string, SyncMistakeCard>(StringComparer.Ordinal);
            if (stEl.TryGetProperty("mistake_cards", out var mcEl) && mcEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in mcEl.EnumerateObject())
                {
                    var v = prop.Value;
                    mistakeCards[prop.Name] = new SyncMistakeCard(
                        Id: GetStr(v, "id", prop.Name),
                        SourceTitle: GetStr(v, "source_title", string.Empty),
                        Fen: GetStr(v, "fen", string.Empty),
                        BestMoveUci: GetStr(v, "best_move_uci", string.Empty),
                        PlayedUci: GetStr(v, "played_uci", string.Empty),
                        PlayedSan: GetStr(v, "played_san", string.Empty),
                        BestSan: GetStr(v, "best_san", string.Empty),
                        ExplanationAr: GetStr(v, "explanation_ar", string.Empty),
                        ExplanationEn: GetStr(v, "explanation_en", string.Empty),
                        CentipawnLoss: GetInt(v, "centipawn_loss", 0),
                        Bucket: GetStr(v, "bucket", "mistake"),
                        Repetitions: GetInt(v, "repetitions", 0),
                        AddedAt: GetStr(v, "added_at", string.Empty),
                        UpdatedAt: GetStr(v, "updated_at", string.Empty),
                        Deleted: GetBool(v, "deleted", false));
                }
            }

            stEl.TryGetProperty("course_progress", out var cpEl);
            var lessonSteps = new Dictionary<string, int>(StringComparer.Ordinal);
            if (cpEl.ValueKind == JsonValueKind.Object && cpEl.TryGetProperty("lesson_steps", out var lsEl) && lsEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in lsEl.EnumerateObject())
                    if (prop.Value.TryGetInt32(out int stepVal)) lessonSteps[prop.Name] = stepVal;
            }
            var courseProgress = new SyncCourseProgress(
                CompletedLessons: cpEl.ValueKind == JsonValueKind.Object ? GetStringArray(cpEl, "completed_lessons") : Array.Empty<string>(),
                CompletedCheckpoints: cpEl.ValueKind == JsonValueKind.Object ? GetStringArray(cpEl, "completed_checkpoints") : Array.Empty<string>(),
                CompletedFoundations: cpEl.ValueKind == JsonValueKind.Object ? GetStringArray(cpEl, "completed_foundations") : Array.Empty<string>(),
                CompletedCups: cpEl.ValueKind == JsonValueKind.Object ? GetStringArray(cpEl, "completed_cups") : Array.Empty<string>(),
                LessonSteps: lessonSteps,
                UpdatedAt: cpEl.ValueKind == JsonValueKind.Object ? GetStr(cpEl, "updated_at", string.Empty) : string.Empty);

            var endgameProgress = new Dictionary<string, SyncEndgameProgressItem>(StringComparer.Ordinal);
            if (stEl.TryGetProperty("endgame_progress", out var epEl) && epEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in epEl.EnumerateObject())
                {
                    var v = prop.Value;
                    endgameProgress[prop.Name] = new SyncEndgameProgressItem(
                        Mastered: GetBool(v, "mastered", false),
                        Attempts: GetInt(v, "attempts", 1),
                        UpdatedAt: GetStr(v, "updated_at", string.Empty));
                }
            }

            stEl.TryGetProperty("profile_stats", out var psEl);
            var themeStats = new Dictionary<string, SyncThemeStat>(StringComparer.OrdinalIgnoreCase);
            if (psEl.ValueKind == JsonValueKind.Object && psEl.TryGetProperty("theme_stats", out var tsEl) && tsEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in tsEl.EnumerateObject())
                {
                    themeStats[prop.Name] = new SyncThemeStat(GetInt(prop.Value, "attempts", 0), GetInt(prop.Value, "solved", 0));
                }
            }

            SyncOnlineProfile? onlineProfile = null;
            if (psEl.ValueKind == JsonValueKind.Object && psEl.TryGetProperty("online_profile", out var opEl) && opEl.ValueKind == JsonValueKind.Object)
            {
                onlineProfile = new SyncOnlineProfile(
                    Platform: GetStr(opEl, "platform", "lichess"),
                    Username: GetStr(opEl, "username", string.Empty),
                    DisplayName: GetNullableStr(opEl, "display_name"),
                    Title: GetNullableStr(opEl, "title"),
                    CountryCode: GetNullableStr(opEl, "country_code"),
                    RapidRating: GetNullableInt(opEl, "rapid_rating") ?? GetNullableInt(opEl, "rapid_elo"),
                    BlitzRating: GetNullableInt(opEl, "blitz_rating") ?? GetNullableInt(opEl, "blitz_elo"),
                    BulletRating: GetNullableInt(opEl, "bullet_rating") ?? GetNullableInt(opEl, "bullet_elo"),
                    BestRating: GetNullableInt(opEl, "best_rating") ?? GetNullableInt(opEl, "best_elo"),
                    TotalWins: GetInt(opEl, "total_wins", 0),
                    TotalDraws: GetInt(opEl, "total_draws", 0),
                    TotalLosses: GetInt(opEl, "total_losses", 0),
                    SyncedAt: GetStr(opEl, "synced_at", string.Empty));
            }

            var savedGames = new List<SyncSavedGame>();
            if (psEl.ValueKind == JsonValueKind.Object && psEl.TryGetProperty("saved_games", out var sgEl) && sgEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var v in sgEl.EnumerateArray())
                {
                    savedGames.Add(new SyncSavedGame(
                        Id: GetStr(v, "id", string.Empty),
                        Title: GetStr(v, "title", string.Empty),
                        White: GetStr(v, "white", "White"),
                        Black: GetStr(v, "black", "Black"),
                        Result: GetStr(v, "result", "*"),
                        Pgn: GetStr(v, "pgn", string.Empty),
                        PlayedAt: GetStr(v, "played_at", string.Empty),
                        Mode: GetStr(v, "mode", "local"),
                        MoveCount: GetInt(v, "move_count", 0),
                        UpdatedAt: GetStr(v, "updated_at", string.Empty),
                        Deleted: GetBool(v, "deleted", false)));
                }
            }

            var profileStats = new SyncProfileStats(
                PuzzleElo: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "puzzle_elo", 1000) : 1000,
                PuzzleEloUpdatedAt: psEl.ValueKind == JsonValueKind.Object ? GetNullableStr(psEl, "puzzle_elo_updated_at") : null,
                PuzzleStreak: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "puzzle_streak", 0) : 0,
                BestStreak: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "best_streak", 0) : 0,
                PuzzleRushBest: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "puzzle_rush_best", 0) : 0,
                BestVisionScore: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "best_vision_score", 0) : 0,
                GamesReviewedCount: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "games_reviewed_count", 0) : 0,
                FlashReviewsCompleted: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "flash_reviews_completed", 0) : 0,
                OpeningXp: psEl.ValueKind == JsonValueKind.Object ? GetInt(psEl, "opening_xp", 0) : 0,
                ThemeStats: themeStats,
                OnlineProfile: onlineProfile,
                SavedGames: savedGames);

            stEl.TryGetProperty("settings", out var setEl);
            var settings = new SyncUserSettings(
                UpdatedAt: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "updated_at", string.Empty) : string.Empty,
                Locale: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "locale", "ar") : "ar",
                ThemePreference: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "theme_preference", "dark") : "dark",
                BoardTheme: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "board_theme", "walnut_ivory") : "walnut_ivory",
                PieceStyle: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "piece_style", "classic_staunton") : "classic_staunton",
                TextSize: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "text_size", "large") : "large",
                PreferredFocus: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "preferred_focus", "openings") : "openings",
                ActiveOnlinePlatform: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "active_online_platform", string.Empty) : string.Empty,
                LichessUsername: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "lichess_username", string.Empty) : string.Empty,
                ChesscomUsername: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "chesscom_username", string.Empty) : string.Empty,
                AiProvider: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "ai_provider", "none") : "none",
                AiModel: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "ai_model", string.Empty) : string.Empty,
                AiCustomEndpoint: setEl.ValueKind == JsonValueKind.Object ? GetStr(setEl, "ai_custom_endpoint", string.Empty) : string.Empty,
                SoundEnabled: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "sound_enabled", true),
                HapticsEnabled: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "haptics_enabled", true),
                ShowCoordinates: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "show_coordinates", true),
                ShowEvalBar: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "show_eval_bar", true),
                PuzzleRetryAfterMistake: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "puzzle_retry_after_mistake", true),
                VoiceCoachEnabled: setEl.ValueKind == JsonValueKind.Object && GetBool(setEl, "voice_coach_enabled", false),
                VoiceAutoRead: setEl.ValueKind == JsonValueKind.Object && GetBool(setEl, "voice_auto_read", false),
                ReduceMotion: setEl.ValueKind == JsonValueKind.Object && GetBool(setEl, "reduce_motion", false),
                BlindfoldTraining: setEl.ValueKind == JsonValueKind.Object && GetBool(setEl, "blindfold_training", false),
                AdaptivePuzzles: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "adaptive_puzzles", true),
                CloudEvalEnabled: setEl.ValueKind != JsonValueKind.Object || GetBool(setEl, "cloud_eval_enabled", true),
                DailyReminderEnabled: setEl.ValueKind == JsonValueKind.Object && GetBool(setEl, "daily_reminder_enabled", false),
                DailyReminderHour: setEl.ValueKind == JsonValueKind.Object ? GetInt(setEl, "daily_reminder_hour", 20) : 20,
                HasCompletedOnboarding: setEl.ValueKind == JsonValueKind.Object && GetBool(setEl, "has_completed_onboarding", false));

            stEl.TryGetProperty("rank_progress", out var rpEl);
            var rankProgress = new SyncRankProgress(
                CurrentRank: rpEl.ValueKind == JsonValueKind.Object ? GetStr(rpEl, "current_rank", "beginner") : "beginner",
                RankIndex: rpEl.ValueKind == JsonValueKind.Object ? GetInt(rpEl, "rank_index", 0) : 0,
                PassedRankTests: rpEl.ValueKind == JsonValueKind.Object ? GetInt(rpEl, "passed_rank_tests", 0) : 0,
                CompletedCups: rpEl.ValueKind == JsonValueKind.Object ? GetStringArray(rpEl, "completed_cups") : Array.Empty<string>(),
                UpdatedAt: rpEl.ValueKind == JsonValueKind.Object ? GetStr(rpEl, "updated_at", string.Empty) : string.Empty);

            stEl.TryGetProperty("player_card_rarity", out var prEl);
            var rarity = new SyncPlayerCardRarity(
                TierKey: prEl.ValueKind == JsonValueKind.Object ? GetStr(prEl, "tier_key", "base") : "base",
                TierIndex: prEl.ValueKind == JsonValueKind.Object ? GetInt(prEl, "tier_index", 0) : 0,
                UpdatedAt: prEl.ValueKind == JsonValueKind.Object ? GetStr(prEl, "updated_at", string.Empty) : string.Empty);

            stEl.TryGetProperty("training_plan", out var tpEl);
            var trainingPlan = new SyncTrainingPlan(
                PreferredFocus: tpEl.ValueKind == JsonValueKind.Object ? GetStr(tpEl, "preferred_focus", "openings") : "openings",
                EffectiveElo: tpEl.ValueKind == JsonValueKind.Object ? GetInt(tpEl, "effective_elo", 900) : 900,
                SkillTier: tpEl.ValueKind == JsonValueKind.Object ? GetStr(tpEl, "skill_tier", "beginner") : "beginner",
                FocusDomain: tpEl.ValueKind == JsonValueKind.Object ? GetStr(tpEl, "focus_domain", "balanced") : "balanced",
                DailyPuzzleGoal: tpEl.ValueKind == JsonValueKind.Object ? GetInt(tpEl, "daily_puzzle_goal", 10) : 10,
                TargetDailyMinutes: tpEl.ValueKind == JsonValueKind.Object ? GetInt(tpEl, "target_daily_minutes", 15) : 15,
                TargetDailyLessons: tpEl.ValueKind == JsonValueKind.Object ? GetInt(tpEl, "target_daily_lessons", 2) : 2,
                ProjectedElo90d: tpEl.ValueKind == JsonValueKind.Object ? GetInt(tpEl, "projected_elo_90d", 1000) : 1000,
                UpdatedAt: tpEl.ValueKind == JsonValueKind.Object ? GetStr(tpEl, "updated_at", string.Empty) : string.Empty);

            stEl.TryGetProperty("placement_result", out var plEl);
            var placement = new SyncPlacementResult(
                Completed: plEl.ValueKind == JsonValueKind.Object && GetBool(plEl, "completed", false),
                Score: plEl.ValueKind == JsonValueKind.Object ? GetNullableInt(plEl, "score") : null,
                MaxScore: plEl.ValueKind == JsonValueKind.Object ? GetInt(plEl, "max_score", 5) : 5,
                EstimatedElo: plEl.ValueKind == JsonValueKind.Object ? GetNullableInt(plEl, "estimated_elo") : null,
                StartingSection: plEl.ValueKind == JsonValueKind.Object ? GetStr(plEl, "starting_section", "foundations") : "foundations",
                CompletedAt: plEl.ValueKind == JsonValueKind.Object ? GetNullableStr(plEl, "completed_at") : null);

            var payload = new SyncStatePayload(
                Xp: GetInt(stEl, "xp", 0),
                StreakScore: GetInt(stEl, "streak_score", 0),
                LastTrainedDate: GetNullableStr(stEl, "last_trained_date"),
                TrainedDates: GetStringArray(stEl, "trained_dates"),
                DailyActivity: dailyActivity,
                DailyChecklist: checklist,
                LearnedLines: learnedLines,
                RepertoireIds: GetStringArray(stEl, "repertoire_ids"),
                CustomLines: customLines,
                CustomRepertoireMoves: customMoves,
                LineNotes: lineNotes,
                MistakeCards: mistakeCards,
                CourseProgress: courseProgress,
                EndgameProgress: endgameProgress,
                SolvedPuzzles: GetStringArray(stEl, "solved_puzzles"),
                ProfileStats: profileStats,
                Settings: settings,
                RankProgress: rankProgress,
                PlayerCardRarity: rarity,
                TrainingPlan: trainingPlan,
                PlacementResult: placement);

            var conflicts = new List<SyncConflictResolution>();
            if (r.TryGetProperty("conflict_resolutions", out var crEl) && crEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var c in crEl.EnumerateArray())
                {
                    conflicts.Add(new SyncConflictResolution(
                        Field: GetStr(c, "field", string.Empty),
                        Winner: GetStr(c, "winner", "server"),
                        Reason: GetStr(c, "reason", "rule_precedence")));
                }
            }

            return ChessMindApiResult<SyncResponse>.Ok(new SyncResponse(
                SchemaVersion: GetInt(r, "schema_version", 1),
                Initialized: !r.TryGetProperty("initialized", out var initEl) || initEl.ValueKind != JsonValueKind.False,
                ServerUpdatedAt: GetNullableStr(r, "server_updated_at"),
                State: payload,
                ConflictResolutions: conflicts));
        }
        catch (Exception ex)
        {
            return ChessMindApiResult<SyncResponse>.Fail(new ChessMindApiError(500, "PARSE_ERROR", ex.Message));
        }
    }

    private static ApiPuzzleItem ParsePuzzleItem(JsonElement it) => new(
        Id: GetStr(it, "id", string.Empty),
        Fen: GetStr(it, "fen", string.Empty),
        Rating: GetInt(it, "rating", 1200),
        MovesUci: GetStringArray(it, "moves_uci"),
        Themes: GetStringArray(it, "themes"),
        Source: GetStr(it, "source", "lotus"));

    private static MoveClassification ParseClassification(string s) => s.ToLowerInvariant() switch
    {
        "brilliant" => MoveClassification.Brilliant,
        "best" => MoveClassification.Best,
        "book" => MoveClassification.Book,
        "good" => MoveClassification.Good,
        "inaccuracy" => MoveClassification.Inaccuracy,
        "mistake" => MoveClassification.Mistake,
        "blunder" => MoveClassification.Blunder,
        _ => MoveClassification.Good,
    };

    private static void WriteNullableString(Utf8JsonWriter w, string name, string? val)
    {
        if (val is null) w.WriteNull(name);
        else w.WriteString(name, val);
    }

    private static string GetStr(JsonElement el, string name, string fallback) =>
        el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.String ? (p.GetString() ?? fallback) : fallback;

    private static string? GetNullableStr(JsonElement el, string name) =>
        el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.String ? p.GetString() : null;

    private static int GetInt(JsonElement el, string name, int fallback) =>
        el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.Number && p.TryGetInt32(out int v) ? v : fallback;

    private static int? GetNullableInt(JsonElement el, string name) =>
        el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.Number && p.TryGetInt32(out int v) ? v : null;

    private static long GetLong(JsonElement el, string name, long fallback) =>
        el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.Number && p.TryGetInt64(out long v) ? v : fallback;

    private static double GetDouble(JsonElement el, string name, double fallback) =>
        el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.Number && p.TryGetDouble(out double v) ? v : fallback;

    private static bool GetBool(JsonElement el, string name, bool fallback) =>
        el.TryGetProperty(name, out var p) && p.ValueKind is JsonValueKind.True or JsonValueKind.False ? p.GetBoolean() : fallback;

    private static IReadOnlyList<string> GetStringArray(JsonElement el, string name)
    {
        if (!el.TryGetProperty(name, out var p) || p.ValueKind != JsonValueKind.Array)
            return Array.Empty<string>();
        var list = new List<string>();
        foreach (var item in p.EnumerateArray())
        {
            if (item.ValueKind == JsonValueKind.String && item.GetString() is { } s)
                list.Add(s);
        }
        return list;
    }
}
