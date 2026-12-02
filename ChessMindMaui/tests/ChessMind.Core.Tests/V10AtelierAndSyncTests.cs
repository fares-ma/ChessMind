using System.Net;
using System.Text;
using System.Text.Json;
using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;

namespace ChessMind.Core.Tests;

public sealed class V10AtelierAndSyncTests
{
    private sealed class StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> handler) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(handler(request));
    }

    [Fact]
    public void EndgamesData_HasAtLeast60ValidBilingualDrillsAcross5Categories()
    {
        Assert.True(EndgamesData.All.Count >= 60, $"Expected >= 60 endgames, got {EndgamesData.All.Count}");
        var ids = EndgamesData.All.Select(e => e.Id).ToList();
        Assert.Equal(ids.Count, ids.Distinct(StringComparer.Ordinal).Count());

        var cats = EndgamesData.All.Select(e => e.Category).ToHashSet(StringComparer.Ordinal);
        foreach (string req in EndgamesData.Categories)
            Assert.Contains(req, cats);

        foreach (var eg in EndgamesData.All)
        {
            var pos = ChessPosition.FromFen(eg.Fen);
            Assert.Equal(pos.SideToMove, eg.PlayerSide);
            Assert.NotEmpty(pos.GetLegalMoves());
            Assert.False(string.IsNullOrWhiteSpace(eg.TitleEn));
            Assert.False(string.IsNullOrWhiteSpace(eg.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(eg.GoalAr));
            Assert.False(string.IsNullOrWhiteSpace(eg.TipAr));
        }
    }

    [Fact]
    public void SampleGamesData_Has17MasterGamesAndAllReplayLegally()
    {
        Assert.True(SampleGamesData.All.Count >= 17, $"Expected >= 17 master games, got {SampleGamesData.All.Count}");
        Assert.Equal("opera_game", SampleGamesData.All[0].Id);

        var ids = SampleGamesData.All.Select(g => g.Id).ToList();
        Assert.Equal(ids.Count, ids.Distinct(StringComparer.Ordinal).Count());

        foreach (var game in SampleGamesData.All)
        {
            Assert.False(string.IsNullOrWhiteSpace(game.TitleEn));
            Assert.False(string.IsNullOrWhiteSpace(game.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(game.SubtitleEn));
            Assert.False(string.IsNullOrWhiteSpace(game.SubtitleAr));

            var parsed = PgnParser.Parse(game.Pgn);
            Assert.NotNull(parsed);
            Assert.NotEmpty(parsed!.Plies);

            var pos = ChessPosition.FromFen(parsed.InitialFen);
            foreach (var ply in parsed.Plies)
            {
                Assert.True(pos.IsLegal(ply.Move), $"Game {game.Id}: illegal ply {ply.San}");
                pos = pos.Play(ply.Move);
            }
        }
    }

    [Fact]
    public void LotusCoursesDatabase_Loads14Chapters_42Sections_162Lessons_5297Snippets_148Quizzes()
    {
        var db = LotusCoursesDatabase.Instance;
        Assert.Equal(14, db.TotalChapters);
        Assert.Equal(42, db.TotalSections);
        Assert.Equal(162, db.TotalLessons);
        Assert.Equal(5297, db.TotalSnippets);
        Assert.Equal(148, db.TotalQuizzes);
        Assert.Equal(4, db.Checkpoints.Count);
        Assert.True(db.ArabicDictionary.Count >= 3005);

        var allSnippets = db.Chapters.SelectMany(c => c.AllLessons).SelectMany(l => l.Snippets).ToList();
        Assert.Equal(4435, allSnippets.Count(s => s.Type == LotusSnippetType.Lesson));
        Assert.Equal(381, allSnippets.Count(s => s.Type == LotusSnippetType.KeyPosition));
        Assert.Equal(206, allSnippets.Count(s => s.Type == LotusSnippetType.PlayableExercise));
        Assert.Equal(188, allSnippets.Count(s => s.Type == LotusSnippetType.Puzzle));
        Assert.Equal(60, allSnippets.Count(s => s.Type == LotusSnippetType.MoveToPlay));
        Assert.Equal(22, allSnippets.Count(s => s.Type == LotusSnippetType.MoveToSquare));
        Assert.Equal(5, allSnippets.Count(s => s.Type == LotusSnippetType.MoveFourTimes));
    }

    [Fact]
    public void TutorialMoves_SupportKinglessFensWithoutAlteringGetLegalMoves()
    {
        var kingless = ChessPosition.FromFen("8/8/8/8/4R3/8/8/8 w - - 0 0");
        Assert.Empty(kingless.GetLegalMoves());

        var tutMoves = kingless.GetTutorialMoves();
        Assert.Equal(14, tutMoves.Count);

        var m1 = ChessMove.ParseUci("e4e8");
        Assert.True(kingless.IsTutorialMoveLegal(m1));
        var next = kingless.PlayTutorialMove(m1, keepSideIfOpponentHasNoPieces: true);
        Assert.Equal(Side.White, next.SideToMove);
        Assert.Equal(PieceRole.Rook, next.PieceAt(Square.Parse("e8"))?.Role);
    }

    [Fact]
    public async Task ChessMindApiClient_HandlesContractsAndOfflineFallbacksCleanly()
    {
        using var okHttp = new HttpClient(new StubHttpMessageHandler(req =>
        {
            string path = req.RequestUri!.AbsolutePath;
            if (path == "/v1/health")
            {
                return new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent(
                        """{"status":"ok","version":"1.0.0","stockfish_ready":true,"stockfish_version":"Stockfish 17 NNUE","puzzles_count":183954,"openings_count":260000,"syzygy_cached_count":5,"active_analyses":0,"max_concurrent_analyses":2,"server_time_utc":"2026-12-01T12:00:00Z"}""",
                        Encoding.UTF8, "application/json")
                };
            }
            if (path == "/v1/engine/analyze")
            {
                return new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent(
                        """{"fen":"rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1","depth":12,"eval_cp":28,"mate_in":null,"best_move_uci":"e7e5","pv":["e7e5","g1f3"],"lines":[{"rank":1,"eval_cp":28,"mate_in":null,"pv":["e7e5","g1f3"],"depth":12}],"cached":false,"elapsed_ms":42}""",
                        Encoding.UTF8, "application/json")
                };
            }
            return new HttpResponseMessage(HttpStatusCode.BadGateway)
            {
                Content = new StringContent("<html><body>502 Bad Gateway</body></html>", Encoding.UTF8, "text/html")
            };
        }));

        var client = new ChessMindApiClient(okHttp);
        client.Configure("https://chess.digitbox.tech", "test-key-v10");

        var health = await client.GetHealthAsync();
        Assert.True(health.Success);
        Assert.True(health.Data!.StockfishReady);
        Assert.Equal(183954, health.Data.PuzzlesCount);

        var analyze = await client.AnalyzePositionAsync("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1");
        Assert.True(analyze.Success);
        Assert.Equal("e7e5", analyze.Data!.BestMoveUci);

        // 502 HTML from /v1/syzygy/probe must not throw and must fall back cleanly
        var syz = await client.ProbeSyzygyAsync("8/8/8/8/8/4k3/4P3/4K3 w - - 0 1");
        Assert.False(syz.Success);
        Assert.True(syz.Error!.IsHtmlOrNetwork);

        // Offline fallback for AnalyzePositionWithFallbackAsync when server errors
        using var deadHttp = new HttpClient(new StubHttpMessageHandler(_ => throw new HttpRequestException("offline")));
        var offlineClient = new ChessMindApiClient(deadHttp);
        offlineClient.Configure("http://127.0.0.1:1", "test-key-v10");

        var localEngine = new ChessAiEngine();
        var fallbackEval = await offlineClient.AnalyzePositionWithFallbackAsync(ChessPosition.InitialFen, localEngine, serverDepth: 10, localDepth: 2, movetimeMs: 120);
        Assert.False(string.IsNullOrWhiteSpace(fallbackEval.BestMoveUci));
        Assert.True(ChessPosition.Initial().IsLegal(ChessMove.ParseUci(fallbackEval.BestMoveUci!)));

        Assert.Equal("8/8/8/8/8/4k3/4P3/4K3 w - -|e2e4", ChessMindApiClient.NormalizeMistakeKey("8/8/8/8/8/4k3/4P3/4K3 w - - 0 1", "E2E4"));
        Assert.Equal("discovered_attack", ChessMindApiClient.ToCanonicalSnakeTheme("discoveredAttack"));
        Assert.Equal("mate_in1", ChessMindApiClient.ToCanonicalSnakeTheme("mateIn1"));
    }

    [Fact]
    public async Task SyncPushPayload_MatchesStrictOpenApi27SettingsKeys_LineId_OnlineProfile_AndLineNotes()
    {
        string? capturedBody = null;
        using var http = new HttpClient(new StubHttpMessageHandler(req =>
        {
            capturedBody = req.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
            using var reqDoc = JsonDocument.Parse(capturedBody);
            string stateJson = reqDoc.RootElement.GetProperty("state").GetRawText();
            string respJson = $$"""{"schema_version":1,"initialized":true,"server_updated_at":"2026-12-01T15:00:00Z","state":{{stateJson}},"conflict_resolutions":[]}""";
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(respJson, Encoding.UTF8, "application/json")
            };
        }));

        var client = new ChessMindApiClient(http);
        client.Configure("https://chess.digitbox.tech", "test-key-v10");

        var payload = new SyncStatePayload(
            Xp: 420,
            StreakScore: 5,
            LastTrainedDate: "2026-12-01",
            TrainedDates: ["2026-11-30", "2026-12-01"],
            DailyActivity: new Dictionary<string, int> { ["2026-12-01"] = 3 },
            DailyChecklist: new SyncDailyChecklist("2026-12-01", true, true, false),
            LearnedLines: new Dictionary<string, SyncLearnedLine>
            {
                ["italian_main"] = new(
                    MasteryPoints: 7, Streak: 3, NextDueUtc: 1796130000, MistakeCount: 1, Bucket: 1, Mastered: false,
                    Repetitions: 4, IntervalDays: 12, EaseFactor: 2.6, TotalReviews: 5, CorrectReviews: 4,
                    Note: "Watch Ng5", LotusUpdatedAt: "2026-12-01T10:00:00Z", Sm2UpdatedAt: "2026-12-01T09:00:00Z",
                    UpdatedAt: "2026-12-01T10:00:00Z", Deleted: false, LineId: "italian_main")
            },
            RepertoireIds: ["italian_main"],
            CustomLines: [],
            CustomRepertoireMoves: new Dictionary<string, SyncCustomMoveChoice>(),
            LineNotes: new Dictionary<string, SyncLineNoteEntry>
            {
                ["italian_main"] = new("Watch Ng5", "2026-12-01T10:00:00Z", Deleted: false),
                ["sicilian_old"] = new("", "2026-12-01T08:00:00Z", Deleted: true)
            },
            MistakeCards: new Dictionary<string, SyncMistakeCard>
            {
                ["ignored_raw_key"] = new(
                    "mc_1", "Game 1", "8/8/8/8/8/4k3/4P3/4K3 w - - 0 1", "e2e4", "e1d1", "Kd1", "e4",
                    "شرح", "Explanation", 210, "mistake", 1, "2026-12-01T09:00:00Z", "2026-12-01T09:05:00Z", false)
            },
            CourseProgress: new SyncCourseProgress(["beginner_1:s1:l1"], [], [], [], new Dictionary<string, int> { ["beginner_1:s1:l1"] = 4 }, "2026-12-01T10:00:00Z"),
            EndgameProgress: new Dictionary<string, SyncEndgameProgressItem> { ["mate_kq_k"] = new(true, 2, "2026-12-01T10:00:00Z") },
            SolvedPuzzles: ["pz_1"],
            ProfileStats: new SyncProfileStats(
                PuzzleElo: 1450, PuzzleEloUpdatedAt: "2026-12-01T10:00:00Z", PuzzleStreak: 3, BestStreak: 7,
                PuzzleRushBest: 18, BestVisionScore: 22, GamesReviewedCount: 4, FlashReviewsCompleted: 2, OpeningXp: 420,
                ThemeStats: new Dictionary<string, SyncThemeStat> { ["discoveredAttack"] = new(10, 8) },
                OnlineProfile: new SyncOnlineProfile("lichess", "fares_gm", "Fares", "FM", "EG", 1850, 1780, 1650, 1850, 120, 15, 65, "2026-12-01T09:00:00Z"),
                SavedGames: []),
            Settings: new SyncUserSettings(
                UpdatedAt: "2026-12-01T10:00:00Z", Locale: "ar", ThemePreference: "dark", BoardTheme: "walnut_ivory",
                PieceStyle: "classic_staunton", TextSize: "large", PreferredFocus: "openings", ActiveOnlinePlatform: "lichess",
                LichessUsername: "fares_gm", ChesscomUsername: "", AiProvider: "none", AiModel: "", AiCustomEndpoint: "",
                SoundEnabled: true, HapticsEnabled: true, ShowCoordinates: true, ShowEvalBar: true,
                PuzzleRetryAfterMistake: true, VoiceCoachEnabled: false, VoiceAutoRead: true, ReduceMotion: false,
                BlindfoldTraining: true, AdaptivePuzzles: true, CloudEvalEnabled: true, DailyReminderEnabled: true,
                DailyReminderHour: 20, HasCompletedOnboarding: true),
            RankProgress: new SyncRankProgress("novice", 1, 1, ["cup_1"], "2026-12-01T10:00:00Z"),
            PlayerCardRarity: new SyncPlayerCardRarity("bronze", 1, "2026-12-01T10:00:00Z"),
            TrainingPlan: new SyncTrainingPlan("openings", 1450, "intermediate", "tactics", 12, 20, 2, 1600, "2026-12-01T10:00:00Z"),
            PlacementResult: new SyncPlacementResult(true, 4, 5, 1400, "openings", "2026-12-01T08:00:00Z"));

        var res = await client.PushSyncAsync("maui-test-dev", "android", payload);
        Assert.True(res.Success, res.Error?.Message);
        Assert.NotNull(capturedBody);

        using var doc = JsonDocument.Parse(capturedBody!);
        var state = doc.RootElement.GetProperty("state");

        // 1. Exact 27 OpenAPI UserSettings keys (additionalProperties: false)
        var settingsEl = state.GetProperty("settings");
        var actualKeys = settingsEl.EnumerateObject().Select(p => p.Name).ToHashSet(StringComparer.Ordinal);
        string[] expected27Keys =
        [
            "updated_at", "locale", "theme_preference", "board_theme", "piece_style", "text_size",
            "sound_enabled", "haptics_enabled", "show_coordinates", "show_eval_bar",
            "puzzle_retry_after_mistake", "voice_coach_enabled", "voice_auto_read", "reduce_motion",
            "blindfold_training", "adaptive_puzzles", "cloud_eval_enabled", "daily_reminder_enabled",
            "daily_reminder_hour", "has_completed_onboarding", "preferred_focus",
            "active_online_platform", "lichess_username", "chesscom_username",
            "ai_provider", "ai_model", "ai_custom_endpoint"
        ];
        Assert.Equal(27, actualKeys.Count);
        Assert.True(actualKeys.SetEquals(expected27Keys));
        Assert.DoesNotContain("show_eval_bar_in_play", actualKeys);
        Assert.DoesNotContain("blindfold_training_enabled", actualKeys);
        Assert.DoesNotContain("adaptive_puzzles_enabled", actualKeys);
        Assert.DoesNotContain("ai_api_key", actualKeys);
        Assert.DoesNotContain("has_ai_key", actualKeys);

        // 2. learned_lines[id] includes required line_id and SM-2 fields
        var ll = state.GetProperty("learned_lines").GetProperty("italian_main");
        Assert.Equal("italian_main", ll.GetProperty("line_id").GetString());
        Assert.Equal(4, ll.GetProperty("repetitions").GetInt32());
        Assert.Equal("2026-12-01T09:00:00Z", ll.GetProperty("sm2_updated_at").GetString());

        // 3. online_profile uses OpenAPI fields (no bullet_elo/total_games)
        var op = state.GetProperty("profile_stats").GetProperty("online_profile");
        Assert.Equal(1850, op.GetProperty("rapid_rating").GetInt32());
        Assert.Equal(120, op.GetProperty("total_wins").GetInt32());
        Assert.Equal(15, op.GetProperty("total_draws").GetInt32());
        Assert.Equal(65, op.GetProperty("total_losses").GetInt32());
        Assert.False(op.TryGetProperty("total_games", out _));
        Assert.False(op.TryGetProperty("rapid_elo", out _));

        // 4. line_notes & canonical mistake_cards key
        var ln = state.GetProperty("line_notes").GetProperty("sicilian_old");
        Assert.True(ln.GetProperty("deleted").GetBoolean());
        Assert.True(state.GetProperty("mistake_cards").TryGetProperty("8/8/8/8/8/4k3/4P3/4K3 w - -|e2e4", out _));

        // 5. Round-trip parse verification
        Assert.True(res.Data!.State.Settings.VoiceAutoRead);
        Assert.True(res.Data.State.Settings.CloudEvalEnabled);
        Assert.True(res.Data.State.Settings.HasCompletedOnboarding);
        Assert.True(res.Data.State.Settings.BlindfoldTraining);
        Assert.Equal("italian_main", res.Data.State.LearnedLines["italian_main"].LineId);
        Assert.Equal(120, res.Data.State.ProfileStats.OnlineProfile!.TotalWins);
        Assert.True(res.Data.State.LineNotes["sicilian_old"].Deleted);
    }

    [Fact]
    public async Task SyncRetryBackoff_FollowsExponential1s3s9sPlusJitter_AndRetries503()
    {
        Assert.Equal(1050, ChessMindApiClient.ComputeRetryDelayMs("/v1/sync", 0, null, 50));
        Assert.Equal(3120, ChessMindApiClient.ComputeRetryDelayMs("/v1/sync", 1, null, 120));
        Assert.Equal(9200, ChessMindApiClient.ComputeRetryDelayMs("/v1/sync", 2, null, 200));

        int attempts = 0;
        var recordedDelays = new List<int>();
        using var http = new HttpClient(new StubHttpMessageHandler(_ =>
        {
            attempts++;
            if (attempts <= 2)
            {
                return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable)
                {
                    Content = new StringContent("""{"error":{"code":"ENGINE_BUSY","message":"busy","retry_after_ms":500}}""", Encoding.UTF8, "application/json")
                };
            }
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent("""{"schema_version":1,"initialized":false,"server_updated_at":null,"state":{"xp":0,"streak_score":0,"last_trained_date":null,"trained_dates":[],"daily_activity":{},"daily_checklist":{"date":"","opening_done":false,"puzzle_done":false,"play_done":false},"learned_lines":{},"repertoire_ids":[],"custom_lines":[],"custom_repertoire_moves":{},"line_notes":{},"mistake_cards":{},"course_progress":{"completed_lessons":[],"completed_checkpoints":[],"completed_foundations":[],"completed_cups":[],"lesson_steps":{},"updated_at":""},"endgame_progress":{},"solved_puzzles":[],"profile_stats":{"puzzle_elo":1000,"puzzle_elo_updated_at":null,"puzzle_streak":0,"best_streak":0,"puzzle_rush_best":0,"best_vision_score":0,"games_reviewed_count":0,"flash_reviews_completed":0,"opening_xp":0,"theme_stats":{},"online_profile":null,"saved_games":[]},"settings":{"updated_at":"","locale":"ar","theme_preference":"dark","board_theme":"walnut_ivory","piece_style":"classic_staunton","text_size":"large","sound_enabled":true,"haptics_enabled":true,"show_coordinates":true,"show_eval_bar":true,"puzzle_retry_after_mistake":true,"voice_coach_enabled":false,"voice_auto_read":false,"reduce_motion":false,"blindfold_training":false,"adaptive_puzzles":true,"cloud_eval_enabled":true,"daily_reminder_enabled":false,"daily_reminder_hour":20,"has_completed_onboarding":false,"preferred_focus":"openings","active_online_platform":"","lichess_username":"","chesscom_username":"","ai_provider":"none","ai_model":"","ai_custom_endpoint":""},"rank_progress":{"current_rank":"beginner","rank_index":0,"passed_rank_tests":0,"completed_cups":[],"updated_at":""},"player_card_rarity":{"tier_key":"base","tier_index":0,"updated_at":""},"training_plan":{"preferred_focus":"openings","effective_elo":900,"skill_tier":"beginner","focus_domain":"balanced","daily_puzzle_goal":10,"target_daily_minutes":15,"target_daily_lessons":2,"projected_elo_90d":1000,"updated_at":""},"placement_result":{"completed":false,"score":null,"max_score":5,"estimated_elo":null,"starting_section":"openings","completed_at":null}},"conflict_resolutions":[]}""", Encoding.UTF8, "application/json")
            };
        }));

        var client = new ChessMindApiClient(http)
        {
            DelayAsyncOverride = (ms, _) =>
            {
                recordedDelays.Add(ms);
                return Task.CompletedTask;
            }
        };
        client.Configure("https://chess.digitbox.tech", "test-key-v10");

        var res = await client.GetSyncAsync();
        Assert.True(res.Success);
        Assert.Equal(3, attempts);
        Assert.Equal(2, recordedDelays.Count);
        Assert.InRange(recordedDelays[0], 1000, 1250);
        Assert.InRange(recordedDelays[1], 3000, 3250);
    }

    [Fact]
    public async Task GameAndPlayoutFallbacks_WorkOfflineWithoutThrowing()
    {
        using var deadHttp = new HttpClient(new StubHttpMessageHandler(_ => throw new HttpRequestException("offline")));
        var client = new ChessMindApiClient(deadHttp);
        client.Configure("http://127.0.0.1:1", "test-key-v10");
        var engine = new ChessAiEngine();

        var report = await client.AnalyzeGameWithFallbackAsync("1. e4 e5 2. Nf3 Nc6 *", engine, localDepth: 2, localTimePerMoveMs: 60);
        Assert.Equal(4, report.Moves.Count);

        var (moveUci, _, _) = await client.GetPlayoutMoveWithFallbackAsync(ChessPosition.InitialFen, BotCatalog.All[0], engine, mode: "free");
        Assert.False(string.IsNullOrWhiteSpace(moveUci));
        Assert.True(ChessPosition.Initial().IsLegal(ChessMove.ParseUci(moveUci!)));
    }
}
