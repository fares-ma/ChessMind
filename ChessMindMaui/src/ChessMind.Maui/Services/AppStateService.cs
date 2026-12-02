using System.Text.Json;
using ChessMind.Core.Data;
using ChessMind.Core.Services;
using ChessMind.Maui.Localization;
using ChessMind.Maui.Models;
using Microsoft.Maui.ApplicationModel;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Storage;

namespace ChessMind.Maui.Services;

public sealed class AppStateService
{
    private const string KeyIsArabic = "cm_is_arabic";
    private const string KeyThemePref = "cm_theme_pref";
    private const string KeyBoardTheme = "cm_board_theme";
    private const string KeyPieceStyle = "cm_piece_style";
    private const string KeySoundEnabled = "cm_sound_enabled";
    private const string KeyHapticsEnabled = "cm_haptics_enabled";
    private const string KeyShowCoordinates = "cm_show_coordinates";
    private const string KeyShowEvalBar = "cm_show_eval_bar";
    private const string KeyPuzzleRetry = "cm_puzzle_retry";

    private const string KeyOnboardingDone = "cm_onboarding_done";
    private const string KeyPreferredFocus = "cm_preferred_focus";
    private const string KeyActivePlatform = "cm_active_platform";
    private const string KeyChessComUser = "cm_chesscom_user";
    private const string KeyLichessUser = "cm_lichess_user";
    private const string KeyOnlineProfile = "cm_online_profile_json";
    private const string KeyCachedOnlineGames = "cm_cached_online_games_json";

    private const string KeyPuzzleElo = "cm_puzzle_elo";
    private const string KeyPuzzleStreak = "cm_puzzle_streak";
    private const string KeyBestStreak = "cm_best_streak";
    private const string KeyBestRushScore = "cm_best_rush_score";
    private const string KeySolvedPuzzles = "cm_solved_puzzles";
    private const string KeyMasteredEndgames = "cm_mastered_endgames";
    private const string KeyMasteredOpenings = "cm_mastered_openings";
    private const string KeyOpeningSrsUtc = "cm_opening_srs_utc";
    private const string KeyLineMasteryJson = "cm_line_mastery_json";
    private const string KeyCustomRepertoireJson = "cm_custom_repertoire_json";
    private const string KeyThemeStatsJson = "cm_theme_stats_json";
    private const string KeyCompletedCups = "cm_completed_cups";
    private const string KeyPassedRankTests = "cm_passed_rank_tests";
    private const string KeyTrainedDatesJson = "cm_trained_dates_json";
    private const string KeyCompletedFoundations = "cm_completed_foundations";
    private const string KeyCompletedCourseLessons = "cm_completed_course_lessons";
    private const string KeyCompletedCheckpoints = "cm_completed_checkpoints";
    private const string KeyCustomEcoLinesJson = "cm_custom_eco_lines_json";
    private const string KeyDailyActivityJson = "cm_daily_activity_json";
    private const string KeyLineNotesJson = "cm_line_notes_json";
    private const string KeyGamesReviewedCount = "cm_games_reviewed_count";
    private const string KeyOpeningXp = "cm_opening_xp";
    private const string KeySavedGames = "cm_saved_games";
    private const string KeyMistakeCards = "cm_mistake_cards_json";
    private const string KeyProficiencyScore = "cm_proficiency_score";
    private const string KeyTextSize = "cm_text_size";
    private const string KeyAiProvider = "cm_ai_provider";
    private const string KeyAiModel = "cm_ai_model";
    private const string KeyAiEndpoint = "cm_ai_endpoint";
    private const string KeyAiHasKey = "cm_ai_has_key";
    private const string KeyVoiceCoach = "cm_voice_coach_enabled";
    private const string KeyVoiceAutoRead = "cm_voice_auto_read";
    private const string KeyCloudEvalEnabled = "cm_cloud_eval_enabled";
    private const string KeyReduceMotion = "cm_reduce_motion";
    private const string KeyBestVisionScore = "cm_best_vision_score";
    private const string KeyBlindfoldTraining = "cm_blindfold_training";
    private const string KeyExternalUciPath = "cm_external_uci_path";
    private const string KeyExternalUciEnabled = "cm_external_uci_enabled";
    private const string KeyExternalUciThreads = "cm_external_uci_threads";
    private const string KeyDailyReminderEnabled = "cm_daily_reminder_enabled";
    private const string KeyDailyReminderHour = "cm_daily_reminder_hour";
    private const string KeyAdaptivePuzzles = "cm_adaptive_puzzles";

    private const string KeyDailyDate = "cm_daily_date";
    private const string KeyDailyStreak = "cm_daily_streak";
    private const string KeyDailyLastStreakDate = "cm_daily_last_streak_date";
    private const string KeyDailyOpeningDone = "cm_daily_opening_done";
    private const string KeyDailyPuzzleDone = "cm_daily_puzzle_done";
    private const string KeyDailyPlayDone = "cm_daily_play_done";

    private const string KeyServerUrl = "cm_server_url";
    private const string KeyDeviceId = "cm_device_id";
    private const string KeyLastSyncUtc = "cm_last_sync_utc";
    private const string KeySyncDirty = "cm_sync_dirty";
    private const string KeySettingsUpdatedAt = "cm_settings_updated_at";
    private const string KeyPuzzleEloUpdatedAt = "cm_puzzle_elo_updated_at";
    private const string KeyCourseUpdatedAt = "cm_course_updated_at";
    private const string KeyPlacementCompletedAt = "cm_placement_completed_at";
    private const string KeyCourseLessonStepsJson = "cm_course_lesson_steps_json";
    private const string KeyLineNoteUpdatedAtJson = "cm_line_note_updated_at_json";
    private const string KeyEndgameUpdatedAtJson = "cm_endgame_updated_at_json";
    private const string KeyMistakeUpdatedAtJson = "cm_mistake_updated_at_json";
    private const string KeyPeerSm2Json = "cm_peer_sm2_json";
    private const string KeyDeletedLineNotesJson = "cm_deleted_line_notes_json";
    private const string KeyDeletedMistakesJson = "cm_deleted_mistakes_json";
    private const string KeyDeletedSavedGamesJson = "cm_deleted_saved_games_json";
    private const string KeyLineMasteryUpdatedAtJson = "cm_line_mastery_updated_at_json";
    private const string KeyCustomLinesUpdatedAtJson = "cm_custom_lines_updated_at_json";
    private const string KeyDeletedCustomLinesJson = "cm_deleted_custom_lines_json";
    private const string KeyDeletedCustomMovesJson = "cm_deleted_custom_moves_json";
    private const string KeyRankUpdatedAt = "cm_rank_updated_at";
    private const string KeyRarityUpdatedAt = "cm_rarity_updated_at";
    private const string KeyTrainingPlanUpdatedAt = "cm_training_plan_updated_at";
    private const string EpochFallbackIso = "1970-01-01T00:00:00Z";

    private readonly SemaphoreSlim _syncLock = new(1, 1);

    private readonly HashSet<string> _solvedPuzzleIds = new(StringComparer.Ordinal);
    private readonly HashSet<string> _masteredEndgameIds = new(StringComparer.Ordinal);
    private readonly HashSet<string> _masteredOpeningLineIds = new(StringComparer.Ordinal);
    private readonly HashSet<string> _completedFoundationIds = new(StringComparer.Ordinal);
    private readonly Dictionary<string, long> _openingLineNextReviewUtc = new(StringComparer.Ordinal);
    private readonly Dictionary<string, MasteryProgress> _lineMastery = new(StringComparer.Ordinal);
    private readonly Dictionary<string, CustomMoveChoice> _customRepertoireMoves = new(StringComparer.Ordinal);
    private readonly Dictionary<string, ThemeStatRecord> _themeStats = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> _completedCupIds = new(StringComparer.Ordinal);
    private readonly HashSet<string> _completedCourseLessonIds = new(StringComparer.Ordinal);
    private readonly HashSet<string> _completedCheckpointIds = new(StringComparer.Ordinal);
    private readonly Dictionary<string, int> _dailyActivityCounts = new(StringComparer.Ordinal);
    private readonly List<EcoOpeningLine> _customEcoLines = [];
    private readonly Dictionary<string, string> _lineNotes = new(StringComparer.Ordinal);
    private readonly HashSet<string> _trainedDates = new(StringComparer.Ordinal);
    private readonly List<SavedGame> _savedGames = [];
    private readonly List<ImportedOnlineGame> _cachedOnlineGames = [];
    private readonly List<PersonalMistakeCard> _mistakeCards = [];
    private readonly Dictionary<string, int> _courseLessonSteps = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _lineNoteUpdatedAt = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _endgameUpdatedAt = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _mistakeUpdatedAt = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _peerSm2Serialized = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _deletedLineNotes = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _deletedMistakes = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _deletedSavedGames = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _lineMasteryUpdatedAt = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _customLinesUpdatedAt = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _deletedCustomLines = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _deletedCustomMoves = new(StringComparer.Ordinal);

    private string _dailyDate = string.Empty;
    private string _lastStreakDate = string.Empty;
    private string _settingsUpdatedAt = string.Empty;
    private string _puzzleEloUpdatedAt = string.Empty;
    private string _courseUpdatedAt = string.Empty;
    private string _placementCompletedAt = string.Empty;
    private string _rankUpdatedAt = string.Empty;
    private string _rarityUpdatedAt = string.Empty;
    private string _trainingPlanUpdatedAt = string.Empty;

    public AppStateService()
    {
        LoadSettings();
        LoadStats();
        EnsureDailyRollover(persistIfChanged: true);
        ApplyAppTheme();
    }

    // ==================== Versions (Zero-Work OnAppearing) ====================
    public int SettingsVersion { get; private set; } = 1;
    public int StatsVersion { get; private set; } = 1;

    // ==================== Cloud Server & Sync ====================
    public string ServerBaseUrl { get; private set; } = ChessMindApiClient.DefaultBaseUrl;
    public string DeviceId { get; private set; } = string.Empty;
    public string LastSyncUtc { get; private set; } = string.Empty;
    public string LastSyncStatus { get; private set; } = string.Empty;
    public bool SyncDirty { get; private set; }
    public IReadOnlyDictionary<string, int> CourseLessonSteps => _courseLessonSteps;

    // ==================== Onboarding & Account ====================
    public bool HasCompletedOnboarding { get; private set; }
    public UserFocusOption PreferredFocus { get; private set; } = UserFocusOption.Openings;
    public string ActiveOnlinePlatform { get; private set; } = string.Empty;
    public string ActiveOnlineUsername => ActiveOnlinePlatform == "Lichess"
        ? SavedLichessUser
        : (ActiveOnlinePlatform == "Chess.com" ? SavedChessComUser : (!string.IsNullOrEmpty(SavedChessComUser) ? SavedChessComUser : SavedLichessUser));
    public OnlinePlayerProfile? OnlineProfile { get; private set; }
    public IReadOnlyList<ImportedOnlineGame> CachedOnlineGames => _cachedOnlineGames;
    public OnlineAnalyticsResult OnlineAnalytics { get; private set; } = new(
        Array.Empty<OpeningStatSummary>(), Array.Empty<GameHighlightItem>(), 0, 0, 0, null, null);

    // ==================== Settings ====================
    public bool IsArabic { get; private set; } = true;
    public AppThemePreference ThemePreference { get; private set; } = AppThemePreference.Dark;

    public bool IsDarkEffective => ThemePreference switch
    {
        AppThemePreference.Dark => true,
        AppThemePreference.Light => false,
        AppThemePreference.System => Application.Current?.RequestedTheme != AppTheme.Light,
        _ => true,
    };

    public LotusPalette Palette => LotusPalette.Get(IsDarkEffective);
    public AppStrings Strings { get; private set; } = AppStrings.Of(true);

    public BoardThemeOption BoardTheme { get; private set; } = BoardThemeOption.RoyalObsidian;
    public PieceStyleOption PieceStyle { get; private set; } = PieceStyleOption.ClassicStaunton;
    public TextSizeOption TextSize { get; private set; } = TextSizeOption.Large;
    public ExternalAiProvider AiProvider { get; private set; } = ExternalAiProvider.None;
    public string AiModel { get; private set; } = string.Empty;
    public string AiCustomEndpoint { get; private set; } = string.Empty;
    public bool HasAiKey { get; private set; }
    public bool VoiceCoachEnabled { get; private set; }
    public bool VoiceAutoRead { get; private set; }
    public bool CloudEvalEnabled { get; private set; } = true;
    public bool ReduceMotion { get; private set; }
    public bool BlindfoldTrainingEnabled { get; private set; }
    public int BestVisionScore { get; private set; }
    public bool SoundEnabled { get; private set; } = true;
    public bool HapticsEnabled { get; private set; } = true;
    public bool ShowCoordinates { get; private set; } = true;
    public bool ShowEvalBarInPlay { get; private set; } = true;
    public bool PuzzleRetryAfterMistake { get; private set; } = true;
    public string ExternalUciPath { get; private set; } = string.Empty;
    public bool ExternalUciEnabled { get; private set; }
    public int ExternalUciThreads { get; private set; } = 2;
    public bool DailyReminderEnabled { get; private set; }
    public int DailyReminderHour { get; private set; } = 20;
    public bool AdaptivePuzzlesEnabled { get; private set; } = true;
    public string SavedChessComUser { get; private set; } = string.Empty;
    public string SavedLichessUser { get; private set; } = string.Empty;

    // ==================== Stats ====================
    public int PuzzleElo { get; private set; } = 1000;
    public int PuzzleStreak { get; private set; }
    public int BestStreak { get; private set; }
    public int BestRushScore { get; private set; }
    public IReadOnlySet<string> SolvedPuzzleIds => _solvedPuzzleIds;
    public IReadOnlySet<string> MasteredEndgameIds => _masteredEndgameIds;
    public IReadOnlySet<string> MasteredOpeningLineIds => _masteredOpeningLineIds;
    public IReadOnlySet<string> CompletedFoundationIds => _completedFoundationIds;
    public IReadOnlyDictionary<string, long> OpeningLineNextReviewUtc => _openingLineNextReviewUtc;
    public IReadOnlyDictionary<string, MasteryProgress> LineMastery => _lineMastery;
    public IReadOnlyDictionary<string, CustomMoveChoice> CustomRepertoireMoves => _customRepertoireMoves;
    public IReadOnlyDictionary<string, ThemeStatRecord> ThemeStats => _themeStats;
    public IReadOnlySet<string> CompletedCupIds => _completedCupIds;
    public IReadOnlySet<string> CompletedCourseLessonIds => _completedCourseLessonIds;
    public IReadOnlySet<string> CompletedCheckpointIds => _completedCheckpointIds;
    public IReadOnlyDictionary<string, int> DailyActivityCounts => _dailyActivityCounts;
    public IReadOnlyList<EcoOpeningLine> CustomEcoLines => _customEcoLines;
    public IReadOnlyDictionary<string, string> LineNotes => _lineNotes;
    public IReadOnlySet<string> TrainedDates => _trainedDates;
    public int GamesReviewedCount { get; private set; }
    public int PassedRankTests { get; private set; }
    public int TotalMasteryPoints => _lineMastery.Values.Sum(m => m.Points);
    public PlayerRarityInfo RarityInfo { get; private set; } = PlayerRarityCalculator.Compute(0, 0, 0);
    public EloProjection EloProjection { get; private set; } = SkillCalibrator.ComputeEloProjection(900, 0, 40, 2);
    public int OpeningXp { get; private set; }
    public int DailyStreak { get; private set; }
    public bool DailyOpeningDone { get; private set; }
    public bool DailyPuzzleDone { get; private set; }
    public bool DailyPlayDone { get; private set; }
    public int DailyCompletedCount =>
        (DailyOpeningDone ? 1 : 0) + (DailyPuzzleDone ? 1 : 0) + (DailyPlayDone ? 1 : 0);

    public IReadOnlyList<SavedGame> SavedGames => _savedGames;
    public IReadOnlyList<PersonalMistakeCard> MistakeCards => _mistakeCards;
    public int DueMistakeCardsCount => _mistakeCards.Count(c => c.Bucket != MistakeBucket.Mastered);
    public int? ProficiencyScore { get; private set; }
    public CalibratedTrainingPlan TrainingPlan { get; private set; } = SkillCalibrator.BuildPlan(null, null);

    // ==================== Cross-Tab Requests ====================
    public string? PendingReviewPgn { get; set; }
    public string? PendingPuzzleId { get; set; }
    public int? PendingTrainSection { get; set; }
    public (string Fen, ChessMind.Core.Chess.Side PlayerSide)? PendingPracticePosition { get; set; }

    public event Action? SettingsChanged;
    public event Action? StatsChanged;
    public event Action? ReviewRequested;
    public event Action? PuzzleRequested;
    public event Action? TrainSectionRequested;
    public event Action? PracticePositionRequested;
    public event Action? OnboardingCompleted;

    private void TouchSettingsUpdated()
    {
        _settingsUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeySettingsUpdatedAt, _settingsUpdatedAt);
        MarkSyncDirty();
    }

    private void TouchTrainingPlanUpdated()
    {
        _trainingPlanUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeyTrainingPlanUpdatedAt, _trainingPlanUpdatedAt);
    }

    private void TouchRankUpdated()
    {
        _rankUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeyRankUpdatedAt, _rankUpdatedAt);
    }

    private void TouchRarityUpdated()
    {
        _rarityUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeyRarityUpdatedAt, _rarityUpdatedAt);
    }

    // ==================== Setters ====================
    public void ToggleLanguage() => SetArabic(!IsArabic);

    public void SetArabic(bool isArabic)
    {
        if (IsArabic == isArabic) return;
        IsArabic = isArabic;
        Strings = AppStrings.Of(isArabic);
        Preferences.Default.Set(KeyIsArabic, isArabic);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetThemePreference(AppThemePreference preference)
    {
        if (ThemePreference == preference) return;
        ThemePreference = preference;
        Preferences.Default.Set(KeyThemePref, (int)preference);
        ApplyAppTheme();
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetBoardTheme(BoardThemeOption option)
    {
        if (BoardTheme == option) return;
        BoardTheme = option;
        Preferences.Default.Set(KeyBoardTheme, (int)option);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetPieceStyle(PieceStyleOption option)
    {
        if (PieceStyle == option) return;
        PieceStyle = option;
        Preferences.Default.Set(KeyPieceStyle, (int)option);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetTextSize(TextSizeOption option)
    {
        if (TextSize == option) return;
        TextSize = option;
        Preferences.Default.Set(KeyTextSize, (int)option);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetVoiceCoachEnabled(bool enabled)
    {
        if (VoiceCoachEnabled == enabled) return;
        VoiceCoachEnabled = enabled;
        Preferences.Default.Set(KeyVoiceCoach, enabled);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetReduceMotion(bool reduce)
    {
        if (ReduceMotion == reduce) return;
        ReduceMotion = reduce;
        Preferences.Default.Set(KeyReduceMotion, reduce);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetAdaptivePuzzlesEnabled(bool enabled)
    {
        if (AdaptivePuzzlesEnabled == enabled) return;
        AdaptivePuzzlesEnabled = enabled;
        Preferences.Default.Set(KeyAdaptivePuzzles, enabled);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetDailyReminderSettings(bool enabled, int hour)
    {
        DailyReminderEnabled = enabled;
        DailyReminderHour = Math.Clamp(hour, 0, 23);
        Preferences.Default.Set(KeyDailyReminderEnabled, DailyReminderEnabled);
        Preferences.Default.Set(KeyDailyReminderHour, DailyReminderHour);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetExternalUciSettings(string? path, bool enabled, int threads)
    {
        ExternalUciPath = (path ?? string.Empty).Trim();
        ExternalUciEnabled = enabled && !string.IsNullOrEmpty(ExternalUciPath);
        ExternalUciThreads = Math.Clamp(threads, 1, 8);
        Preferences.Default.Set(KeyExternalUciPath, ExternalUciPath);
        Preferences.Default.Set(KeyExternalUciEnabled, ExternalUciEnabled);
        Preferences.Default.Set(KeyExternalUciThreads, ExternalUciThreads);
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetExternalAiSettings(ExternalAiProvider provider, string? model, string? endpoint, bool hasKey)
    {
        AiProvider = provider;
        AiModel = (model ?? string.Empty).Trim();
        AiCustomEndpoint = (endpoint ?? string.Empty).Trim();
        HasAiKey = hasKey && provider != ExternalAiProvider.None;

        Preferences.Default.Set(KeyAiProvider, (int)AiProvider);
        Preferences.Default.Set(KeyAiModel, AiModel);
        Preferences.Default.Set(KeyAiEndpoint, AiCustomEndpoint);
        Preferences.Default.Set(KeyAiHasKey, HasAiKey);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetSoundEnabled(bool enabled)
    {
        if (SoundEnabled == enabled) return;
        SoundEnabled = enabled;
        Preferences.Default.Set(KeySoundEnabled, enabled);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetHapticsEnabled(bool enabled)
    {
        if (HapticsEnabled == enabled) return;
        HapticsEnabled = enabled;
        Preferences.Default.Set(KeyHapticsEnabled, enabled);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetShowCoordinates(bool show)
    {
        if (ShowCoordinates == show) return;
        ShowCoordinates = show;
        Preferences.Default.Set(KeyShowCoordinates, show);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetShowEvalBarInPlay(bool show)
    {
        if (ShowEvalBarInPlay == show) return;
        ShowEvalBarInPlay = show;
        Preferences.Default.Set(KeyShowEvalBar, show);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetPuzzleRetryAfterMistake(bool allowRetry)
    {
        if (PuzzleRetryAfterMistake == allowRetry) return;
        PuzzleRetryAfterMistake = allowRetry;
        Preferences.Default.Set(KeyPuzzleRetry, allowRetry);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetBlindfoldTraining(bool enabled)
    {
        if (BlindfoldTrainingEnabled == enabled) return;
        BlindfoldTrainingEnabled = enabled;
        Preferences.Default.Set(KeyBlindfoldTraining, enabled);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void SetPreferredFocus(UserFocusOption focus)
    {
        PreferredFocus = focus;
        Preferences.Default.Set(KeyPreferredFocus, (int)focus);
        TouchTrainingPlanUpdated();
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void CompleteOnboarding(UserFocusOption focus)
    {
        PreferredFocus = focus;
        HasCompletedOnboarding = true;
        Preferences.Default.Set(KeyPreferredFocus, (int)focus);
        Preferences.Default.Set(KeyOnboardingDone, true);
        TouchTrainingPlanUpdated();
        TouchSettingsUpdated();
        SettingsVersion++;
        OnboardingCompleted?.Invoke();
    }

    public void SetOnlineUsernames(string chessCom, string lichess)
    {
        string nextChessCom = (chessCom ?? string.Empty).Trim();
        string nextLichess = (lichess ?? string.Empty).Trim();
        if (SavedChessComUser == nextChessCom && SavedLichessUser == nextLichess) return;

        SavedChessComUser = nextChessCom;
        SavedLichessUser = nextLichess;
        Preferences.Default.Set(KeyChessComUser, nextChessCom);
        Preferences.Default.Set(KeyLichessUser, nextLichess);
        TouchSettingsUpdated();
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public async Task<(bool Success, string? ErrorKey)> SyncOnlineAccountAsync(
        OnlineGameImporter importer,
        string platform,
        string username,
        CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(importer);
        ParsedOnlineAccount? parsed = OnlineAccountParser.Parse(username, platform);
        string cleanUser = parsed?.Username ?? (username ?? string.Empty).Trim();
        if (string.IsNullOrEmpty(cleanUser))
            return (false, "empty");

        bool isLichess = parsed is not null
            ? string.Equals(parsed.Platform, "lichess", StringComparison.OrdinalIgnoreCase)
            : string.Equals(platform, "Lichess", StringComparison.OrdinalIgnoreCase);
        string canonicalPlatform = isLichess ? "Lichess" : "Chess.com";

        try
        {
            OnlinePlayerProfile? profile = isLichess
                ? await importer.FetchLichessProfileAsync(cleanUser, ct)
                : await importer.FetchChessComProfileAsync(cleanUser, ct);

            IReadOnlyList<ImportedOnlineGame> games = isLichess
                ? await importer.FetchLichessGamesAsync(cleanUser, 30, ct)
                : await importer.FetchChessComGamesAsync(cleanUser, 30, ct);

            if (profile is null && games.Count == 0)
                return (false, "not_found");

            ActiveOnlinePlatform = canonicalPlatform;
            Preferences.Default.Set(KeyActivePlatform, canonicalPlatform);

            if (isLichess)
            {
                SavedLichessUser = profile?.Username ?? cleanUser;
                Preferences.Default.Set(KeyLichessUser, SavedLichessUser);
            }
            else
            {
                SavedChessComUser = profile?.Username ?? cleanUser;
                Preferences.Default.Set(KeyChessComUser, SavedChessComUser);
            }

            OnlineProfile = profile ?? new OnlinePlayerProfile(
                Platform: canonicalPlatform,
                Username: cleanUser,
                DisplayName: cleanUser,
                Title: null,
                CountryCode: null,
                RapidRating: null,
                BlitzRating: null,
                BulletRating: null,
                BestRating: null,
                TotalWins: 0,
                TotalDraws: 0,
                TotalLosses: 0,
                SyncedAtIso: DateTime.UtcNow.ToString("O"));

            Preferences.Default.Set(KeyOnlineProfile, JsonSerializer.Serialize(OnlineProfile, AppJsonContext.Default.OnlinePlayerProfile));

            _cachedOnlineGames.Clear();
            _cachedOnlineGames.AddRange(games.Take(30));
            Preferences.Default.Set(KeyCachedOnlineGames, JsonSerializer.Serialize(_cachedOnlineGames, AppJsonContext.Default.ListImportedOnlineGame));

            RecomputeAnalytics();
            StatsVersion++;
            SettingsVersion++;
            StatsChanged?.Invoke();
            SettingsChanged?.Invoke();
            return (true, null);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch
        {
            return (false, "network");
        }
    }

    public bool IsOpeningLineDueForReview(string lineId)
    {
        if (!_masteredOpeningLineIds.Contains(lineId))
            return false;
        if (!_openingLineNextReviewUtc.TryGetValue(lineId, out long dueUnix))
            return false;
        return DateTimeOffset.UtcNow.ToUnixTimeSeconds() >= dueUnix;
    }

    // ==================== Stats Mutations ====================
    public bool RecordVisionScore(int score)
    {
        if (score <= BestVisionScore) return false;
        BestVisionScore = score;
        Preferences.Default.Set(KeyBestVisionScore, score);
        StatsVersion++;
        StatsChanged?.Invoke();
        return true;
    }

    public void RecordPuzzleResult(string id, int rating, bool solvedCleanly, string? theme = null)
    {
        EnsureDailyRollover(persistIfChanged: false);

        double expected = 1.0 / (1.0 + Math.Pow(10.0, (rating - PuzzleElo) / 400.0));
        double score = solvedCleanly ? 1.0 : 0.0;
        int delta = (int)Math.Round(28.0 * (score - expected));

        PuzzleElo = Math.Clamp(PuzzleElo + delta, 400, 2800);
        if (solvedCleanly)
        {
            PuzzleStreak++;
            if (PuzzleStreak > BestStreak) BestStreak = PuzzleStreak;
            if (!string.IsNullOrWhiteSpace(id)) _solvedPuzzleIds.Add(id);
            MarkDailyCompletionInternal(puzzle: true);
        }
        else
        {
            PuzzleStreak = 0;
        }

        if (!string.IsNullOrWhiteSpace(theme))
        {
            _themeStats.TryGetValue(theme, out ThemeStatRecord? prev);
            int att = (prev?.Attempts ?? 0) + 1;
            int sol = (prev?.Solved ?? 0) + (solvedCleanly ? 1 : 0);
            _themeStats[theme] = new ThemeStatRecord(att, sol);
            SaveThemeStats();
        }

        Preferences.Default.Set(KeyPuzzleElo, PuzzleElo);
        _puzzleEloUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeyPuzzleEloUpdatedAt, _puzzleEloUpdatedAt);
        Preferences.Default.Set(KeyPuzzleStreak, PuzzleStreak);
        Preferences.Default.Set(KeyBestStreak, BestStreak);
        SaveStringSet(KeySolvedPuzzles, _solvedPuzzleIds);
        MarkSyncDirty();
        PersistDailyState();
        RefreshDerivedMetrics();

        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void RecordRushScore(int score)
    {
        if (score > BestRushScore)
        {
            BestRushScore = score;
            Preferences.Default.Set(KeyBestRushScore, BestRushScore);
            StatsVersion++;
            StatsChanged?.Invoke();
        }
    }

    public void MarkEndgameMastered(string id)
    {
        EnsureDailyRollover(persistIfChanged: false);

        if (!string.IsNullOrWhiteSpace(id) && _masteredEndgameIds.Add(id))
            SaveStringSet(KeyMasteredEndgames, _masteredEndgameIds);
        if (!string.IsNullOrWhiteSpace(id))
        {
            _endgameUpdatedAt[id] = UtcNowIso();
            SaveDict(KeyEndgameUpdatedAtJson, _endgameUpdatedAt);
        }

        MarkSyncDirty();
        MarkDailyCompletionInternal(play: true);
        PersistDailyState();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void MarkFoundationCompleted(string id)
    {
        EnsureDailyRollover(persistIfChanged: false);
        if (!string.IsNullOrWhiteSpace(id) && _completedFoundationIds.Add(id))
            SaveStringSet(KeyCompletedFoundations, _completedFoundationIds);

        MarkDailyCompletionInternal(opening: true);
        PersistDailyState();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void CompleteCourseLesson(string lessonId, string chapterId, bool isCheckpoint, int xpReward)
    {
        EnsureDailyRollover(persistIfChanged: false);
        bool addedLesson = !string.IsNullOrWhiteSpace(lessonId) && _completedCourseLessonIds.Add(lessonId);
        if (addedLesson)
            SaveStringSet(KeyCompletedCourseLessons, _completedCourseLessonIds);

        if (isCheckpoint && !string.IsNullOrWhiteSpace(chapterId) && _completedCheckpointIds.Add(chapterId))
            SaveStringSet(KeyCompletedCheckpoints, _completedCheckpointIds);

        if (addedLesson && xpReward > 0)
        {
            OpeningXp += xpReward;
            Preferences.Default.Set(KeyOpeningXp, OpeningXp);
        }

        _courseUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeyCourseUpdatedAt, _courseUpdatedAt);
        MarkSyncDirty();

        MarkDailyCompletionInternal(opening: true);
        PersistDailyState();
        RefreshDerivedMetrics();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void AddCustomEcoLine(EcoOpeningLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        _customEcoLines.RemoveAll(l => string.Equals(l.Id, line.Id, StringComparison.Ordinal));
        _customEcoLines.Insert(0, line with { IsCustom = true });
        _customLinesUpdatedAt[line.Id] = UtcNowIso();
        _deletedCustomLines.Remove(line.Id);
        SaveDict(KeyCustomLinesUpdatedAtJson, _customLinesUpdatedAt);
        SaveDict(KeyDeletedCustomLinesJson, _deletedCustomLines);
        SaveCustomEcoLines();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void DeleteCustomEcoLine(string id)
    {
        if (_customEcoLines.RemoveAll(l => string.Equals(l.Id, id, StringComparison.Ordinal)) > 0)
        {
            string now = UtcNowIso();
            _customLinesUpdatedAt[id] = now;
            _deletedCustomLines[id] = now;
            SaveDict(KeyCustomLinesUpdatedAtJson, _customLinesUpdatedAt);
            SaveDict(KeyDeletedCustomLinesJson, _deletedCustomLines);
            SaveCustomEcoLines();
            MarkSyncDirty();
            StatsVersion++;
            StatsChanged?.Invoke();
        }
    }

    public void RecordGameReviewed()
    {
        EnsureDailyRollover(persistIfChanged: false);
        GamesReviewedCount++;
        Preferences.Default.Set(KeyGamesReviewedCount, GamesReviewedCount);
        MarkDailyCompletionInternal(play: true);
        MarkSyncDirty();
        PersistDailyState();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public AchievementSnapshot GetAchievementSnapshot() => new(
        SolvedPuzzles: _solvedPuzzleIds.Count,
        LongestStreak: Math.Max(BestStreak, DailyStreak),
        CurrentStreak: DailyStreak,
        BestRushScore: BestRushScore,
        MasteredEndgames: _masteredEndgameIds.Count,
        CompletedCourseLessons: _completedCourseLessonIds.Count,
        CompletedCheckpoints: _completedCheckpointIds.Count,
        RepertoireLinesCount: _masteredOpeningLineIds.Count + _customRepertoireMoves.Count + _customEcoLines.Count,
        GamesReviewedCount: GamesReviewedCount,
        BestVisionScore: BestVisionScore);

    public int GetLineMasteryPoints(string lineId) =>
        _lineMastery.TryGetValue(lineId, out MasteryProgress? m) ? m.Points : 0;

    public void RecordLineMasteryAttempt(string lineId, bool solvedCleanly)
    {
        if (string.IsNullOrWhiteSpace(lineId)) return;
        EnsureDailyRollover(persistIfChanged: false);

        _lineMastery.TryGetValue(lineId, out MasteryProgress? prev);
        MasteryProgress next = MasteryScheduler.RecordAttempt(prev, lineId, solvedCleanly);
        _lineMastery[lineId] = next;
        _openingLineNextReviewUtc[lineId] = next.NextDueUtc;
        _lineMasteryUpdatedAt[lineId] = UtcNowIso();
        SaveLineMastery();
        SaveDict(KeyLineMasteryUpdatedAtJson, _lineMasteryUpdatedAt);
        Preferences.Default.Set(
            KeyOpeningSrsUtc,
            JsonSerializer.Serialize(_openingLineNextReviewUtc, AppJsonContext.Default.DictionaryStringInt64));

        if (solvedCleanly)
        {
            bool firstTime = _masteredOpeningLineIds.Add(lineId);
            if (firstTime)
            {
                OpeningXp += 25;
                Preferences.Default.Set(KeyOpeningXp, OpeningXp);
                SaveStringSet(KeyMasteredOpenings, _masteredOpeningLineIds);
                TouchRankUpdated();
            }
            MarkDailyCompletionInternal(opening: true);
        }

        TouchRarityUpdated();
        MarkSyncDirty();
        PersistDailyState();
        RefreshDerivedMetrics();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void SaveCustomMove(CustomMoveChoice choice)
    {
        ArgumentNullException.ThrowIfNull(choice);
        _customRepertoireMoves[choice.FenKey] = choice;
        _deletedCustomMoves.Remove(choice.FenKey);
        SaveDict(KeyDeletedCustomMovesJson, _deletedCustomMoves);
        SaveCustomRepertoire();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void ResetCustomMovesForCourse(string courseId)
    {
        var keys = _customRepertoireMoves
            .Where(kv => string.Equals(kv.Value.CourseId, courseId, StringComparison.Ordinal))
            .Select(kv => kv.Key)
            .ToList();
        if (keys.Count == 0) return;
        string now = UtcNowIso();
        foreach (string k in keys)
        {
            _customRepertoireMoves.Remove(k);
            _deletedCustomMoves[k] = now;
        }
        SaveDict(KeyDeletedCustomMovesJson, _deletedCustomMoves);
        SaveCustomRepertoire();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void MarkCupCompleted(string cupId)
    {
        EnsureDailyRollover(persistIfChanged: false);
        if (!string.IsNullOrWhiteSpace(cupId) && _completedCupIds.Add(cupId))
            SaveStringSet(KeyCompletedCups, _completedCupIds);
        TouchRankUpdated();
        MarkSyncDirty();
        MarkDailyCompletionInternal(opening: true);
        PersistDailyState();
        RefreshDerivedMetrics();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void RecordRankTestPassed(int rankIndex)
    {
        EnsureDailyRollover(persistIfChanged: false);
        PassedRankTests = Math.Max(PassedRankTests + 1, rankIndex + 1);
        Preferences.Default.Set(KeyPassedRankTests, PassedRankTests);
        OpeningXp += 50;
        Preferences.Default.Set(KeyOpeningXp, OpeningXp);
        TouchRankUpdated();
        TouchRarityUpdated();
        MarkSyncDirty();
        MarkDailyCompletionInternal(opening: true);
        PersistDailyState();
        RefreshDerivedMetrics();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void MarkOpeningLineMastered(string lineId) =>
        RecordLineMasteryAttempt(lineId, solvedCleanly: true);

    public void AwardTrainingXp(int xp, bool markOpeningDaily = true)
    {
        if (xp <= 0) return;
        EnsureDailyRollover(persistIfChanged: false);
        OpeningXp += xp;
        Preferences.Default.Set(KeyOpeningXp, OpeningXp);
        if (markOpeningDaily) MarkDailyCompletionInternal(opening: true);
        PersistDailyState();
        RefreshDerivedMetrics();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void MarkDailyPlayDone()
    {
        EnsureDailyRollover(persistIfChanged: false);
        MarkDailyCompletionInternal(play: true);
        PersistDailyState();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void SaveGame(SavedGame game)
    {
        ArgumentNullException.ThrowIfNull(game);
        EnsureDailyRollover(persistIfChanged: false);

        _savedGames.RemoveAll(g => string.Equals(g.Id, game.Id, StringComparison.Ordinal));
        _savedGames.Insert(0, game);
        if (_savedGames.Count > 30)
            _savedGames.RemoveRange(30, _savedGames.Count - 30);

        SaveSavedGames();
        _deletedSavedGames.Remove(game.Id);
        SaveDict(KeyDeletedSavedGamesJson, _deletedSavedGames);
        TouchRarityUpdated();
        MarkSyncDirty();
        MarkDailyCompletionInternal(play: true);
        PersistDailyState();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void DeleteGame(string id)
    {
        int removed = _savedGames.RemoveAll(g => string.Equals(g.Id, id, StringComparison.Ordinal));
        if (removed == 0) return;

        _deletedSavedGames[id] = UtcNowIso();
        SaveDict(KeyDeletedSavedGamesJson, _deletedSavedGames);
        SaveSavedGames();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void SetProficiencyScore(int score)
    {
        int clamped = Math.Clamp(score, 0, ChessMind.Core.Data.ProficiencyTestData.Questions.Count);
        ProficiencyScore = clamped;
        _placementCompletedAt = UtcNowIso();
        Preferences.Default.Set(KeyProficiencyScore, clamped);
        Preferences.Default.Set(KeyPlacementCompletedAt, _placementCompletedAt);
        MarkSyncDirty();
        RecomputeAnalytics();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void AddOrUpdateMistakeCards(IEnumerable<PersonalMistakeCard> cards)
    {
        bool changed = false;
        foreach (PersonalMistakeCard card in cards)
        {
            if (string.IsNullOrWhiteSpace(card.Fen) || string.IsNullOrWhiteSpace(card.BestMoveUci))
                continue;

            int existingIdx = _mistakeCards.FindIndex(c =>
                string.Equals(c.Fen, card.Fen, StringComparison.Ordinal) &&
                string.Equals(c.BestMoveUci, card.BestMoveUci, StringComparison.OrdinalIgnoreCase));

            if (existingIdx >= 0)
            {
                PersonalMistakeCard prev = _mistakeCards[existingIdx];
                if (prev.Bucket == MistakeBucket.Mastered)
                {
                    _mistakeCards[existingIdx] = prev with
                    {
                        Bucket = MistakeBucket.Unsure,
                        ExplanationAr = card.ExplanationAr,
                        ExplanationEn = card.ExplanationEn,
                        AddedAtIso = card.AddedAtIso
                    };
                    changed = true;
                }
            }
            else
            {
                _mistakeCards.Insert(0, card);
                changed = true;
            }
        }

        if (!changed) return;

        if (_mistakeCards.Count > 120)
            _mistakeCards.RemoveRange(120, _mistakeCards.Count - 120);

        string now = UtcNowIso();
        foreach (PersonalMistakeCard c in cards)
        {
            if (string.IsNullOrWhiteSpace(c.Fen) || string.IsNullOrWhiteSpace(c.BestMoveUci)) continue;
            string nk = ChessMindApiClient.NormalizeMistakeKey(c.Fen, c.BestMoveUci);
            _mistakeUpdatedAt[nk] = now;
        }
        SaveDict(KeyMistakeUpdatedAtJson, _mistakeUpdatedAt);
        SaveMistakeCards();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public void RecordMistakeCardAttempt(string cardId, bool solvedCleanly)
    {
        int idx = _mistakeCards.FindIndex(c => string.Equals(c.Id, cardId, StringComparison.Ordinal));
        if (idx < 0) return;

        PersonalMistakeCard current = _mistakeCards[idx];
        MistakeBucket nextBucket = solvedCleanly
            ? current.Bucket switch
            {
                MistakeBucket.Mistake => MistakeBucket.Unsure,
                MistakeBucket.Unsure => MistakeBucket.Mastered,
                _ => MistakeBucket.Mastered
            }
            : MistakeBucket.Mistake;

        _mistakeCards[idx] = current with
        {
            Bucket = nextBucket,
            Repetitions = current.Repetitions + 1
        };

        string nk = ChessMindApiClient.NormalizeMistakeKey(current.Fen, current.BestMoveUci);
        _mistakeUpdatedAt[nk] = UtcNowIso();
        SaveDict(KeyMistakeUpdatedAtJson, _mistakeUpdatedAt);
        SaveMistakeCards();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public string GetLineNote(string lineId)
    {
        if (string.IsNullOrWhiteSpace(lineId)) return string.Empty;
        return _lineNotes.TryGetValue(lineId, out string? note) ? note : string.Empty;
    }

    public void SetLineNote(string lineId, string? note)
    {
        if (string.IsNullOrWhiteSpace(lineId)) return;
        string trimmed = note?.Trim() ?? string.Empty;
        string now = UtcNowIso();
        if (string.IsNullOrEmpty(trimmed))
        {
            _lineNotes.Remove(lineId);
            _deletedLineNotes[lineId] = now;
            SaveDict(KeyDeletedLineNotesJson, _deletedLineNotes);
        }
        else
        {
            _lineNotes[lineId] = trimmed;
            _deletedLineNotes.Remove(lineId);
            SaveDict(KeyDeletedLineNotesJson, _deletedLineNotes);
        }
        _lineNoteUpdatedAt[lineId] = now;
        SaveDict(KeyLineNoteUpdatedAtJson, _lineNoteUpdatedAt);
        SaveLineNotes();
        MarkSyncDirty();
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    public string ExportBackupJson()
    {
        var snap = new ProgressBackupSnapshot(
            Version: 7,
            ExportedAtUtc: DateTime.UtcNow.ToString("O"),
            PuzzleElo: PuzzleElo,
            PuzzleStreak: PuzzleStreak,
            BestStreak: BestStreak,
            BestRushScore: BestRushScore,
            BestVisionScore: BestVisionScore,
            OpeningXp: OpeningXp,
            GamesReviewedCount: GamesReviewedCount,
            PassedRankTests: PassedRankTests,
            DailyStreak: DailyStreak,
            ProficiencyScore: ProficiencyScore,
            SolvedPuzzleIds: [.. _solvedPuzzleIds],
            MasteredEndgameIds: [.. _masteredEndgameIds],
            MasteredOpeningLineIds: [.. _masteredOpeningLineIds],
            CompletedFoundationIds: [.. _completedFoundationIds],
            CompletedCupIds: [.. _completedCupIds],
            CompletedCourseLessonIds: [.. _completedCourseLessonIds],
            CompletedCheckpointIds: [.. _completedCheckpointIds],
            TrainedDates: [.. _trainedDates],
            OpeningLineNextReviewUtc: new Dictionary<string, long>(_openingLineNextReviewUtc, StringComparer.Ordinal),
            LineMastery: new Dictionary<string, MasteryProgress>(_lineMastery, StringComparer.Ordinal),
            CustomRepertoireMoves: new Dictionary<string, CustomMoveChoice>(_customRepertoireMoves, StringComparer.Ordinal),
            ThemeStats: new Dictionary<string, ThemeStatRecord>(_themeStats, StringComparer.OrdinalIgnoreCase),
            DailyActivityCounts: new Dictionary<string, int>(_dailyActivityCounts, StringComparer.Ordinal),
            CustomEcoLines: [.. _customEcoLines],
            SavedGames: [.. _savedGames],
            MistakeCards: [.. _mistakeCards],
            LineNotes: new Dictionary<string, string>(_lineNotes, StringComparer.Ordinal));
        return JsonSerializer.Serialize(snap, AppJsonContext.Default.ProgressBackupSnapshot);
    }

    public bool TryImportBackupJson(string json)
    {
        if (string.IsNullOrWhiteSpace(json)) return false;
        try
        {
            ProgressBackupSnapshot? snap = JsonSerializer.Deserialize(json, AppJsonContext.Default.ProgressBackupSnapshot);
            if (snap is null || snap.Version <= 0) return false;

            PuzzleElo = Math.Clamp(snap.PuzzleElo, 400, 2800);
            PuzzleStreak = Math.Max(0, snap.PuzzleStreak);
            BestStreak = Math.Max(0, snap.BestStreak);
            BestRushScore = Math.Max(0, snap.BestRushScore);
            BestVisionScore = Math.Max(0, snap.BestVisionScore);
            OpeningXp = Math.Max(0, snap.OpeningXp);
            GamesReviewedCount = Math.Max(0, snap.GamesReviewedCount);
            PassedRankTests = Math.Max(0, snap.PassedRankTests);
            DailyStreak = Math.Max(0, snap.DailyStreak);
            ProficiencyScore = snap.ProficiencyScore;

            Preferences.Default.Set(KeyPuzzleElo, PuzzleElo);
            Preferences.Default.Set(KeyPuzzleStreak, PuzzleStreak);
            Preferences.Default.Set(KeyBestStreak, BestStreak);
            Preferences.Default.Set(KeyBestRushScore, BestRushScore);
            Preferences.Default.Set(KeyBestVisionScore, BestVisionScore);
            Preferences.Default.Set(KeyOpeningXp, OpeningXp);
            Preferences.Default.Set(KeyGamesReviewedCount, GamesReviewedCount);
            Preferences.Default.Set(KeyPassedRankTests, PassedRankTests);
            Preferences.Default.Set(KeyDailyStreak, DailyStreak);
            if (ProficiencyScore is int prof)
                Preferences.Default.Set(KeyProficiencyScore, prof);
            else
                Preferences.Default.Remove(KeyProficiencyScore);

            ReplaceSet(snap.SolvedPuzzleIds, _solvedPuzzleIds, KeySolvedPuzzles);
            ReplaceSet(snap.MasteredEndgameIds, _masteredEndgameIds, KeyMasteredEndgames);
            ReplaceSet(snap.MasteredOpeningLineIds, _masteredOpeningLineIds, KeyMasteredOpenings);
            ReplaceSet(snap.CompletedFoundationIds, _completedFoundationIds, KeyCompletedFoundations);
            ReplaceSet(snap.CompletedCupIds, _completedCupIds, KeyCompletedCups);
            ReplaceSet(snap.CompletedCourseLessonIds, _completedCourseLessonIds, KeyCompletedCourseLessons);
            ReplaceSet(snap.CompletedCheckpointIds, _completedCheckpointIds, KeyCompletedCheckpoints);
            ReplaceSet(snap.TrainedDates, _trainedDates, KeyTrainedDatesJson);

            _openingLineNextReviewUtc.Clear();
            foreach (var kv in snap.OpeningLineNextReviewUtc) _openingLineNextReviewUtc[kv.Key] = kv.Value;
            Preferences.Default.Set(KeyOpeningSrsUtc, JsonSerializer.Serialize(_openingLineNextReviewUtc, AppJsonContext.Default.DictionaryStringInt64));

            _lineMastery.Clear();
            foreach (var kv in snap.LineMastery) _lineMastery[kv.Key] = kv.Value;
            SaveLineMastery();

            _customRepertoireMoves.Clear();
            foreach (var kv in snap.CustomRepertoireMoves) _customRepertoireMoves[kv.Key] = kv.Value;
            SaveCustomRepertoire();

            _themeStats.Clear();
            foreach (var kv in snap.ThemeStats) _themeStats[kv.Key] = kv.Value;
            SaveThemeStats();

            _dailyActivityCounts.Clear();
            foreach (var kv in snap.DailyActivityCounts) _dailyActivityCounts[kv.Key] = kv.Value;
            SaveDailyActivity();

            _customEcoLines.Clear();
            _customEcoLines.AddRange(snap.CustomEcoLines.Take(80));
            SaveCustomEcoLines();

            _savedGames.Clear();
            _savedGames.AddRange(snap.SavedGames.Take(30));
            SaveSavedGames();

            _mistakeCards.Clear();
            _mistakeCards.AddRange(snap.MistakeCards.Take(120));
            SaveMistakeCards();

            _lineNotes.Clear();
            foreach (var kv in snap.LineNotes)
            {
                if (!string.IsNullOrWhiteSpace(kv.Key) && !string.IsNullOrWhiteSpace(kv.Value))
                    _lineNotes[kv.Key] = kv.Value;
            }
            SaveLineNotes();

            RecomputeAnalytics();
            StatsVersion++;
            StatsChanged?.Invoke();
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static void ReplaceSet(List<string>? source, HashSet<string> target, string prefKey)
    {
        target.Clear();
        if (source is not null)
        {
            foreach (string s in source)
                if (!string.IsNullOrWhiteSpace(s)) target.Add(s);
        }
        SaveStringSet(prefKey, target);
    }

    public void ResetAllStats()
    {
        PuzzleElo = 1000;
        PuzzleStreak = 0;
        BestStreak = 0;
        BestRushScore = 0;
        BestVisionScore = 0;
        _solvedPuzzleIds.Clear();
        _masteredEndgameIds.Clear();
        _masteredOpeningLineIds.Clear();
        _completedFoundationIds.Clear();
        _openingLineNextReviewUtc.Clear();
        _lineMastery.Clear();
        _customRepertoireMoves.Clear();
        _themeStats.Clear();
        _completedCupIds.Clear();
        _completedCourseLessonIds.Clear();
        _completedCheckpointIds.Clear();
        _dailyActivityCounts.Clear();
        _customEcoLines.Clear();
        _lineNotes.Clear();
        _trainedDates.Clear();
        GamesReviewedCount = 0;
        PassedRankTests = 0;
        OpeningXp = 0;
        _savedGames.Clear();
        _mistakeCards.Clear();
        ProficiencyScore = null;

        DailyStreak = 0;
        DailyOpeningDone = false;
        DailyPuzzleDone = false;
        DailyPlayDone = false;
        _dailyDate = TodayKey();
        _lastStreakDate = string.Empty;

        string[] toRemove =
        [
            KeyPuzzleElo, KeyPuzzleStreak, KeyBestStreak, KeyBestRushScore, KeyBestVisionScore,
            KeySolvedPuzzles, KeyMasteredEndgames, KeyMasteredOpenings, KeyOpeningSrsUtc,
            KeyLineMasteryJson, KeyCustomRepertoireJson, KeyThemeStatsJson,
            KeyCompletedCups, KeyCompletedCourseLessons, KeyCompletedCheckpoints,
            KeyCustomEcoLinesJson, KeyDailyActivityJson, KeyLineNotesJson, KeyGamesReviewedCount,
            KeyPassedRankTests, KeyTrainedDatesJson,
            KeyCompletedFoundations, KeyOpeningXp, KeySavedGames, KeyMistakeCards, KeyProficiencyScore,
            KeyDailyStreak, KeyDailyLastStreakDate, KeyDailyOpeningDone, KeyDailyPuzzleDone, KeyDailyPlayDone
        ];
        foreach (string k in toRemove) Preferences.Default.Remove(k);
        Preferences.Default.Set(KeyDailyDate, _dailyDate);
        RecomputeAnalytics();

        StatsVersion++;
        StatsChanged?.Invoke();
    }

    // ==================== Cross-Tab Navigation Requests ====================
    public void RequestOpenReview(string pgn)
    {
        PendingReviewPgn = pgn;
        ReviewRequested?.Invoke();
    }

    public void RequestOpenPuzzle(string puzzleId)
    {
        PendingPuzzleId = puzzleId;
        PuzzleRequested?.Invoke();
    }

    public void RequestOpenTrainSection(int section)
    {
        PendingTrainSection = section;
        TrainSectionRequested?.Invoke();
    }

    public void RequestPracticePosition(string fen, ChessMind.Core.Chess.Side side)
    {
        PendingPracticePosition = (fen, side);
        PracticePositionRequested?.Invoke();
    }

    // ==================== Private Persistence ====================
    private void LoadSettings()
    {
        HasCompletedOnboarding = Preferences.Default.Get(KeyOnboardingDone, false);
        int focusRaw = Preferences.Default.Get(KeyPreferredFocus, (int)UserFocusOption.Openings);
        PreferredFocus = Enum.IsDefined(typeof(UserFocusOption), focusRaw)
            ? (UserFocusOption)focusRaw
            : UserFocusOption.Openings;

        IsArabic = Preferences.Default.Get(KeyIsArabic, true);
        Strings = AppStrings.Of(IsArabic);

        int themeRaw = Preferences.Default.Get(KeyThemePref, (int)AppThemePreference.Dark);
        ThemePreference = Enum.IsDefined(typeof(AppThemePreference), themeRaw)
            ? (AppThemePreference)themeRaw
            : AppThemePreference.Dark;

        int boardRaw = Preferences.Default.Get(KeyBoardTheme, (int)BoardThemeOption.WalnutIvory);
        BoardTheme = Enum.IsDefined(typeof(BoardThemeOption), boardRaw)
            ? (BoardThemeOption)boardRaw
            : BoardThemeOption.WalnutIvory;

        ServerBaseUrl = Preferences.Default.Get(KeyServerUrl, ChessMindApiClient.DefaultBaseUrl);
        if (string.IsNullOrWhiteSpace(ServerBaseUrl)) ServerBaseUrl = ChessMindApiClient.DefaultBaseUrl;
        DeviceId = Preferences.Default.Get(KeyDeviceId, string.Empty);
        if (string.IsNullOrWhiteSpace(DeviceId))
        {
            DeviceId = $"maui-{Guid.NewGuid():N}"[..20];
            Preferences.Default.Set(KeyDeviceId, DeviceId);
        }
        LastSyncUtc = Preferences.Default.Get(KeyLastSyncUtc, string.Empty);
        SyncDirty = Preferences.Default.Get(KeySyncDirty, false);
        _settingsUpdatedAt = Preferences.Default.Get(KeySettingsUpdatedAt, string.Empty);

        int pieceRaw = Preferences.Default.Get(KeyPieceStyle, (int)PieceStyleOption.ClassicStaunton);
        PieceStyle = Enum.IsDefined(typeof(PieceStyleOption), pieceRaw)
            ? (PieceStyleOption)pieceRaw
            : PieceStyleOption.ClassicStaunton;

        int textSizeRaw = Preferences.Default.Get(KeyTextSize, (int)TextSizeOption.Large);
        TextSize = Enum.IsDefined(typeof(TextSizeOption), textSizeRaw)
            ? (TextSizeOption)textSizeRaw
            : TextSizeOption.Large;

        int aiProvRaw = Preferences.Default.Get(KeyAiProvider, (int)ExternalAiProvider.None);
        AiProvider = Enum.IsDefined(typeof(ExternalAiProvider), aiProvRaw)
            ? (ExternalAiProvider)aiProvRaw
            : ExternalAiProvider.None;
        AiModel = Preferences.Default.Get(KeyAiModel, string.Empty);
        AiCustomEndpoint = Preferences.Default.Get(KeyAiEndpoint, string.Empty);
        HasAiKey = Preferences.Default.Get(KeyAiHasKey, false);
        VoiceCoachEnabled = Preferences.Default.Get(KeyVoiceCoach, false);
        VoiceAutoRead = Preferences.Default.Get(KeyVoiceAutoRead, false);
        CloudEvalEnabled = Preferences.Default.Get(KeyCloudEvalEnabled, true);
        ReduceMotion = Preferences.Default.Get(KeyReduceMotion, false);
        BlindfoldTrainingEnabled = Preferences.Default.Get(KeyBlindfoldTraining, false);

        SoundEnabled = Preferences.Default.Get(KeySoundEnabled, true);
        HapticsEnabled = Preferences.Default.Get(KeyHapticsEnabled, true);
        ShowCoordinates = Preferences.Default.Get(KeyShowCoordinates, true);
        ShowEvalBarInPlay = Preferences.Default.Get(KeyShowEvalBar, true);
        PuzzleRetryAfterMistake = Preferences.Default.Get(KeyPuzzleRetry, true);
        ExternalUciPath = Preferences.Default.Get(KeyExternalUciPath, string.Empty);
        ExternalUciEnabled = Preferences.Default.Get(KeyExternalUciEnabled, false);
        ExternalUciThreads = Math.Clamp(Preferences.Default.Get(KeyExternalUciThreads, 2), 1, 8);
        DailyReminderEnabled = Preferences.Default.Get(KeyDailyReminderEnabled, false);
        DailyReminderHour = Math.Clamp(Preferences.Default.Get(KeyDailyReminderHour, 20), 0, 23);
        AdaptivePuzzlesEnabled = Preferences.Default.Get(KeyAdaptivePuzzles, true);

        ActiveOnlinePlatform = Preferences.Default.Get(KeyActivePlatform, string.Empty);
        SavedChessComUser = Preferences.Default.Get(KeyChessComUser, string.Empty);
        SavedLichessUser = Preferences.Default.Get(KeyLichessUser, string.Empty);
    }

    private void LoadStats()
    {
        PuzzleElo = Math.Clamp(Preferences.Default.Get(KeyPuzzleElo, 1000), 400, 2800);
        PuzzleStreak = Math.Max(0, Preferences.Default.Get(KeyPuzzleStreak, 0));
        BestStreak = Math.Max(0, Preferences.Default.Get(KeyBestStreak, 0));
        BestRushScore = Math.Max(0, Preferences.Default.Get(KeyBestRushScore, 0));
        BestVisionScore = Math.Max(0, Preferences.Default.Get(KeyBestVisionScore, 0));
        OpeningXp = Math.Max(0, Preferences.Default.Get(KeyOpeningXp, 0));

        int savedProf = Preferences.Default.Get(KeyProficiencyScore, -1);
        ProficiencyScore = savedProf >= 0 ? savedProf : null;

        LoadStringSet(KeySolvedPuzzles, _solvedPuzzleIds);
        LoadStringSet(KeyMasteredEndgames, _masteredEndgameIds);
        LoadStringSet(KeyMasteredOpenings, _masteredOpeningLineIds);
        LoadStringSet(KeyCompletedFoundations, _completedFoundationIds);
        LoadStringSet(KeyCompletedCups, _completedCupIds);
        LoadStringSet(KeyCompletedCourseLessons, _completedCourseLessonIds);
        LoadStringSet(KeyCompletedCheckpoints, _completedCheckpointIds);
        LoadStringSet(KeyTrainedDatesJson, _trainedDates);
        GamesReviewedCount = Math.Max(0, Preferences.Default.Get(KeyGamesReviewedCount, 0));
        PassedRankTests = Math.Max(0, Preferences.Default.Get(KeyPassedRankTests, 0));
        LoadLineMastery();
        LoadCustomRepertoire();
        LoadCustomEcoLines();
        LoadLineNotes();
        LoadDailyActivity();
        LoadThemeStats();
        LoadSrsDict();
        LoadSavedGames();
        LoadMistakeCards();
        LoadOnlineCache();
        LoadIntDict(KeyCourseLessonStepsJson, _courseLessonSteps);
        LoadDict(KeyLineNoteUpdatedAtJson, _lineNoteUpdatedAt);
        LoadDict(KeyEndgameUpdatedAtJson, _endgameUpdatedAt);
        LoadDict(KeyMistakeUpdatedAtJson, _mistakeUpdatedAt);
        LoadDict(KeyPeerSm2Json, _peerSm2Serialized);
        LoadDict(KeyDeletedLineNotesJson, _deletedLineNotes);
        LoadDict(KeyDeletedMistakesJson, _deletedMistakes);
        LoadDict(KeyDeletedSavedGamesJson, _deletedSavedGames);
        LoadDict(KeyLineMasteryUpdatedAtJson, _lineMasteryUpdatedAt);
        LoadDict(KeyCustomLinesUpdatedAtJson, _customLinesUpdatedAt);
        LoadDict(KeyDeletedCustomLinesJson, _deletedCustomLines);
        LoadDict(KeyDeletedCustomMovesJson, _deletedCustomMoves);
        _puzzleEloUpdatedAt = Preferences.Default.Get(KeyPuzzleEloUpdatedAt, string.Empty);
        _courseUpdatedAt = Preferences.Default.Get(KeyCourseUpdatedAt, string.Empty);
        _placementCompletedAt = Preferences.Default.Get(KeyPlacementCompletedAt, string.Empty);
        _rankUpdatedAt = Preferences.Default.Get(KeyRankUpdatedAt, string.Empty);
        _rarityUpdatedAt = Preferences.Default.Get(KeyRarityUpdatedAt, string.Empty);
        _trainingPlanUpdatedAt = Preferences.Default.Get(KeyTrainingPlanUpdatedAt, string.Empty);

        _dailyDate = Preferences.Default.Get(KeyDailyDate, string.Empty);
        _lastStreakDate = Preferences.Default.Get(KeyDailyLastStreakDate, string.Empty);
        DailyStreak = Math.Max(0, Preferences.Default.Get(KeyDailyStreak, 0));
        DailyOpeningDone = Preferences.Default.Get(KeyDailyOpeningDone, false);
        DailyPuzzleDone = Preferences.Default.Get(KeyDailyPuzzleDone, false);
        DailyPlayDone = Preferences.Default.Get(KeyDailyPlayDone, false);
        RefreshDerivedMetrics();
    }

    private void LoadSrsDict()
    {
        _openingLineNextReviewUtc.Clear();
        string raw = Preferences.Default.Get(KeyOpeningSrsUtc, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var dict = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringInt64);
            if (dict is null) return;
            foreach (var kv in dict) _openingLineNextReviewUtc[kv.Key] = kv.Value;
        }
        catch { }
    }

    private void LoadOnlineCache()
    {
        string profileRaw = Preferences.Default.Get(KeyOnlineProfile, string.Empty);
        if (!string.IsNullOrWhiteSpace(profileRaw))
        {
            try
            {
                OnlineProfile = JsonSerializer.Deserialize(profileRaw, AppJsonContext.Default.OnlinePlayerProfile);
            }
            catch { }
        }

        _cachedOnlineGames.Clear();
        string gamesRaw = Preferences.Default.Get(KeyCachedOnlineGames, string.Empty);
        if (!string.IsNullOrWhiteSpace(gamesRaw))
        {
            try
            {
                var list = JsonSerializer.Deserialize(gamesRaw, AppJsonContext.Default.ListImportedOnlineGame);
                if (list is not null) _cachedOnlineGames.AddRange(list);
            }
            catch { }
        }

        RecomputeAnalytics();
    }

    private void RecomputeAnalytics()
    {
        OnlineAnalytics = OnlineAnalyticsService.AnalyzeGames(ActiveOnlineUsername, _cachedOnlineGames);
        TrainingPlan = SkillCalibrator.BuildPlan(
            OnlineProfile,
            OnlineAnalytics,
            ProficiencyScore,
            ChessMind.Core.Data.ProficiencyTestData.Questions.Count,
            PuzzleElo);
        RefreshDerivedMetrics();
    }

    private void RefreshDerivedMetrics()
    {
        int totalGames = _cachedOnlineGames.Count + _savedGames.Count;
        RarityInfo = PlayerRarityCalculator.Compute(totalGames, DailyStreak, TotalMasteryPoints + (_masteredOpeningLineIds.Count * 2));
        int completedCount = _completedFoundationIds.Count + _masteredOpeningLineIds.Count + _masteredEndgameIds.Count;
        int totalItems = ChessMind.Core.Data.FoundationsData.All.Count +
                         ChessMind.Core.Data.OpeningsData.All.Sum(c => c.Lines.Count) +
                         ChessMind.Core.Data.EndgamesData.FastCount;
        EloProjection = SkillCalibrator.ComputeEloProjection(TrainingPlan.EffectiveElo, completedCount, totalItems, lessonsPerDay: 2);
    }

    private void LoadLineMastery()
    {
        _lineMastery.Clear();
        string raw = Preferences.Default.Get(KeyLineMasteryJson, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var dict = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringMasteryProgress);
            if (dict is null) return;
            foreach (var kv in dict) _lineMastery[kv.Key] = kv.Value;
        }
        catch { }
    }

    private void SaveLineMastery()
    {
        Preferences.Default.Set(
            KeyLineMasteryJson,
            JsonSerializer.Serialize(_lineMastery, AppJsonContext.Default.DictionaryStringMasteryProgress));
    }

    private void LoadCustomRepertoire()
    {
        _customRepertoireMoves.Clear();
        string raw = Preferences.Default.Get(KeyCustomRepertoireJson, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var dict = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringCustomMoveChoice);
            if (dict is null) return;
            foreach (var kv in dict) _customRepertoireMoves[kv.Key] = kv.Value;
        }
        catch { }
    }

    private void SaveCustomRepertoire()
    {
        Preferences.Default.Set(
            KeyCustomRepertoireJson,
            JsonSerializer.Serialize(_customRepertoireMoves, AppJsonContext.Default.DictionaryStringCustomMoveChoice));
    }

    private void LoadThemeStats()
    {
        _themeStats.Clear();
        string raw = Preferences.Default.Get(KeyThemeStatsJson, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var dict = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringThemeStatRecord);
            if (dict is null) return;
            foreach (var kv in dict) _themeStats[kv.Key] = kv.Value;
        }
        catch { }
    }

    private void SaveThemeStats()
    {
        Preferences.Default.Set(
            KeyThemeStatsJson,
            JsonSerializer.Serialize(_themeStats, AppJsonContext.Default.DictionaryStringThemeStatRecord));
    }

    private void LoadLineNotes()
    {
        _lineNotes.Clear();
        string raw = Preferences.Default.Get(KeyLineNotesJson, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var dict = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringString);
            if (dict is null) return;
            foreach (var kv in dict)
            {
                if (!string.IsNullOrWhiteSpace(kv.Key) && !string.IsNullOrWhiteSpace(kv.Value))
                    _lineNotes[kv.Key] = kv.Value;
            }
        }
        catch { }
    }

    private void SaveLineNotes()
    {
        Preferences.Default.Set(
            KeyLineNotesJson,
            JsonSerializer.Serialize(_lineNotes, AppJsonContext.Default.DictionaryStringString));
    }

    private void LoadCustomEcoLines()
    {
        _customEcoLines.Clear();
        string raw = Preferences.Default.Get(KeyCustomEcoLinesJson, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var items = JsonSerializer.Deserialize(raw, AppJsonContext.Default.ListEcoOpeningLine);
            if (items is not null) _customEcoLines.AddRange(items);
        }
        catch { }
    }

    private void SaveCustomEcoLines()
    {
        Preferences.Default.Set(
            KeyCustomEcoLinesJson,
            JsonSerializer.Serialize(_customEcoLines, AppJsonContext.Default.ListEcoOpeningLine));
    }

    private void LoadDailyActivity()
    {
        _dailyActivityCounts.Clear();
        string raw = Preferences.Default.Get(KeyDailyActivityJson, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var dict = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringInt32);
            if (dict is null) return;
            foreach (var kv in dict) _dailyActivityCounts[kv.Key] = kv.Value;
        }
        catch { }
    }

    private void SaveDailyActivity()
    {
        Preferences.Default.Set(
            KeyDailyActivityJson,
            JsonSerializer.Serialize(_dailyActivityCounts, AppJsonContext.Default.DictionaryStringInt32));
    }

    private void LoadMistakeCards()
    {
        _mistakeCards.Clear();
        string raw = Preferences.Default.Get(KeyMistakeCards, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var items = JsonSerializer.Deserialize(raw, AppJsonContext.Default.ListPersonalMistakeCard);
            if (items is not null) _mistakeCards.AddRange(items.Take(120));
        }
        catch { }
    }

    private void SaveMistakeCards()
    {
        string json = JsonSerializer.Serialize(_mistakeCards, AppJsonContext.Default.ListPersonalMistakeCard);
        Preferences.Default.Set(KeyMistakeCards, json);
    }

    private void EnsureDailyRollover(bool persistIfChanged)
    {
        string today = TodayKey();
        if (string.Equals(_dailyDate, today, StringComparison.Ordinal)) return;

        DailyStreak = PlayerRarityCalculator.ComputeForgivingStreak(DailyStreak, _lastStreakDate, today);

        _dailyDate = today;
        DailyOpeningDone = false;
        DailyPuzzleDone = false;
        DailyPlayDone = false;

        if (persistIfChanged) PersistDailyState();
    }

    private void MarkDailyCompletionInternal(bool opening = false, bool puzzle = false, bool play = false)
    {
        if (opening) DailyOpeningDone = true;
        if (puzzle) DailyPuzzleDone = true;
        if (play) DailyPlayDone = true;

        string today = TodayKey();
        if (opening || puzzle || play)
        {
            _dailyActivityCounts[today] = _dailyActivityCounts.TryGetValue(today, out int cnt) ? cnt + 1 : 1;
            SaveDailyActivity();
        }
        if ((DailyOpeningDone || DailyPuzzleDone || DailyPlayDone) &&
            !string.Equals(_lastStreakDate, today, StringComparison.Ordinal))
        {
            DailyStreak++;
            _lastStreakDate = today;
            if (_trainedDates.Add(today))
            {
                if (_trainedDates.Count > 90)
                {
                    var keep = _trainedDates.OrderDescending().Take(90).ToHashSet(StringComparer.Ordinal);
                    _trainedDates.Clear();
                    foreach (string d in keep) _trainedDates.Add(d);
                }
                SaveStringSet(KeyTrainedDatesJson, _trainedDates);
            }
        }
    }

    private void PersistDailyState()
    {
        Preferences.Default.Set(KeyDailyDate, _dailyDate);
        Preferences.Default.Set(KeyDailyLastStreakDate, _lastStreakDate);
        Preferences.Default.Set(KeyDailyStreak, DailyStreak);
        Preferences.Default.Set(KeyDailyOpeningDone, DailyOpeningDone);
        Preferences.Default.Set(KeyDailyPuzzleDone, DailyPuzzleDone);
        Preferences.Default.Set(KeyDailyPlayDone, DailyPlayDone);
    }

    private static string TodayKey() => DateTime.Today.ToString("yyyy-MM-dd");

    private static void LoadStringSet(string key, HashSet<string> target)
    {
        target.Clear();
        string raw = Preferences.Default.Get(key, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var items = JsonSerializer.Deserialize(raw, AppJsonContext.Default.ListString);
            if (items is null) return;
            foreach (string item in items)
            {
                if (!string.IsNullOrWhiteSpace(item)) target.Add(item);
            }
        }
        catch { }
    }

    private static void SaveStringSet(string key, HashSet<string> source)
    {
        string json = JsonSerializer.Serialize(source.ToList(), AppJsonContext.Default.ListString);
        Preferences.Default.Set(key, json);
    }

    private void LoadSavedGames()
    {
        _savedGames.Clear();
        string raw = Preferences.Default.Get(KeySavedGames, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var items = JsonSerializer.Deserialize(raw, AppJsonContext.Default.ListSavedGame);
            if (items is null) return;
            foreach (var game in items.Take(30)) _savedGames.Add(game);
        }
        catch { }
    }

    private void SaveSavedGames()
    {
        string json = JsonSerializer.Serialize(_savedGames, AppJsonContext.Default.ListSavedGame);
        Preferences.Default.Set(KeySavedGames, json);
    }

    private void ApplyAppTheme()
    {
        if (Application.Current is not { } app) return;
        app.UserAppTheme = ThemePreference switch
        {
            AppThemePreference.Dark => AppTheme.Dark,
            AppThemePreference.Light => AppTheme.Light,
            _ => AppTheme.Unspecified,
        };
    }

    // ==================== Cloud Sync (Unified /v1/sync) ====================
    public void SetServerBaseUrl(string? url)
    {
        string clean = string.IsNullOrWhiteSpace(url) ? ChessMindApiClient.DefaultBaseUrl : url.Trim().TrimEnd('/');
        if (!clean.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
            !clean.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            clean = "https://" + clean;
        }
        ServerBaseUrl = clean;
        Preferences.Default.Set(KeyServerUrl, ServerBaseUrl);
        SettingsVersion++;
        SettingsChanged?.Invoke();
    }

    public void RecordCourseStepProgress(string lessonId, int stepIndex)
    {
        if (string.IsNullOrWhiteSpace(lessonId)) return;
        int prev = _courseLessonSteps.TryGetValue(lessonId, out int pVal) ? pVal : 0;
        int next = Math.Max(prev, stepIndex);
        if (next == prev && _courseLessonSteps.ContainsKey(lessonId)) return;
        _courseLessonSteps[lessonId] = next;
        _courseUpdatedAt = UtcNowIso();
        Preferences.Default.Set(KeyCourseUpdatedAt, _courseUpdatedAt);
        SaveIntDict(KeyCourseLessonStepsJson, _courseLessonSteps);
        MarkSyncDirty();
    }

    public async Task<(bool Success, string Message)> SyncNowAsync(
        ChessMindApiClient apiClient,
        AiKeyVaultService vault,
        CancellationToken ct = default)
    {
        if (!await _syncLock.WaitAsync(0, ct).ConfigureAwait(false))
        {
            return (false, IsArabic ? "المزامنة قيد التنفيذ..." : "Sync already in progress.");
        }

        try
        {
            string key = await vault.GetServerApiKeyAsync().ConfigureAwait(false);
            apiClient.Configure(ServerBaseUrl, key);
            if (!apiClient.IsConfigured)
            {
                string msg = IsArabic ? "مفتاح الخادم غير مضبوط." : "Server key not configured.";
                await MainThread.InvokeOnMainThreadAsync(() => LastSyncStatus = msg).ConfigureAwait(false);
                return (false, msg);
            }

            string platform = OperatingSystem.IsAndroid() ? "android"
                : (OperatingSystem.IsIOS() ? "ios"
                : (OperatingSystem.IsMacCatalyst() || OperatingSystem.IsMacOS() ? "macos"
                : (OperatingSystem.IsLinux() ? "linux" : "windows")));

            bool isFirstSyncClean = await MainThread.InvokeOnMainThreadAsync(
                () => string.IsNullOrEmpty(LastSyncUtc) && !SyncDirty).ConfigureAwait(false);

            ChessMindApiResult<SyncResponse> res;
            if (isFirstSyncClean)
            {
                var pulled = await apiClient.GetSyncAsync(ct).ConfigureAwait(false);
                if (pulled.Success && pulled.Data is { Initialized: true })
                {
                    res = pulled;
                }
                else
                {
                    SyncStatePayload initialPayload = await MainThread.InvokeOnMainThreadAsync(BuildSyncStatePayload).ConfigureAwait(false);
                    res = await apiClient.PushSyncAsync(DeviceId, platform, initialPayload, ct).ConfigureAwait(false);
                }
            }
            else
            {
                SyncStatePayload payload = await MainThread.InvokeOnMainThreadAsync(BuildSyncStatePayload).ConfigureAwait(false);
                res = await apiClient.PushSyncAsync(DeviceId, platform, payload, ct).ConfigureAwait(false);
            }

            if (!res.Success || res.Data is null)
            {
                string failMsg = res.Error is { } err
                    ? $"{err.Code}: {err.Message}"
                    : (IsArabic ? "تعذر الاتصال بالخادم — محفوظ محلياً." : "Offline — changes saved locally.");
                await MainThread.InvokeOnMainThreadAsync(() =>
                {
                    MarkSyncDirty();
                    LastSyncStatus = failMsg;
                }).ConfigureAwait(false);
                return (false, failMsg);
            }

            SyncResponse synced = res.Data;
            string okMsg = await MainThread.InvokeOnMainThreadAsync(() =>
            {
                ApplyMergedSyncState(synced.State, synced.ServerUpdatedAt);
                SyncDirty = false;
                Preferences.Default.Set(KeySyncDirty, false);
                LastSyncUtc = synced.ServerUpdatedAt ?? UtcNowIso();
                Preferences.Default.Set(KeyLastSyncUtc, LastSyncUtc);
                LastSyncStatus = IsArabic
                    ? $"تمت المزامنة ({synced.ConflictResolutions.Count} دمج)"
                    : $"Synced ({synced.ConflictResolutions.Count} merged)";
                return LastSyncStatus;
            }).ConfigureAwait(false);

            return (true, okMsg);
        }
        finally
        {
            _syncLock.Release();
        }
    }

    public SyncStatePayload BuildSyncStatePayload()
    {
        string settingsTs = string.IsNullOrEmpty(_settingsUpdatedAt) ? EpochFallbackIso : _settingsUpdatedAt;
        string courseTs = string.IsNullOrEmpty(_courseUpdatedAt) ? EpochFallbackIso : _courseUpdatedAt;
        string rankTs = string.IsNullOrEmpty(_rankUpdatedAt) ? EpochFallbackIso : _rankUpdatedAt;
        string rarityTs = string.IsNullOrEmpty(_rarityUpdatedAt) ? EpochFallbackIso : _rarityUpdatedAt;
        string planTs = string.IsNullOrEmpty(_trainingPlanUpdatedAt) ? EpochFallbackIso : _trainingPlanUpdatedAt;

        var learned = new Dictionary<string, SyncLearnedLine>(StringComparer.Ordinal);
        foreach (string id in _masteredOpeningLineIds.Union(_lineMastery.Keys, StringComparer.Ordinal).Union(_peerSm2Serialized.Keys, StringComparer.Ordinal))
        {
            _lineMastery.TryGetValue(id, out MasteryProgress? m);
            long due = _openingLineNextReviewUtc.TryGetValue(id, out long d) ? d : (m?.NextDueUtc ?? 0L);
            bool hasLotusLocal = m is not null || _masteredOpeningLineIds.Contains(id);
            string? lotusTs = _lineMasteryUpdatedAt.TryGetValue(id, out string? lt) && !string.IsNullOrEmpty(lt)
                ? lt
                : (hasLotusLocal ? EpochFallbackIso : null);

            var (reps, interval, ease, totalRev, corrRev, sm2Ts) = ParsePeerSm2(id);
            string lineUpd = MaxIso(lotusTs, sm2Ts) ?? EpochFallbackIso;
            _lineNotes.TryGetValue(id, out string? noteText);

            learned[id] = new SyncLearnedLine(
                MasteryPoints: m?.Points ?? (_masteredOpeningLineIds.Contains(id) ? 6 : 0),
                Streak: m?.Streak ?? 0,
                NextDueUtc: due,
                MistakeCount: m?.MistakeCount ?? 0,
                Bucket: m?.Bucket ?? (_masteredOpeningLineIds.Contains(id) ? 2 : 0),
                Mastered: _masteredOpeningLineIds.Contains(id) || (m?.Bucket == 2),
                Repetitions: reps,
                IntervalDays: interval,
                EaseFactor: ease,
                TotalReviews: totalRev,
                CorrectReviews: corrRev,
                Note: string.IsNullOrWhiteSpace(noteText) ? null : noteText,
                LotusUpdatedAt: lotusTs,
                Sm2UpdatedAt: sm2Ts,
                UpdatedAt: lineUpd,
                Deleted: false,
                LineId: id);
        }

        var lineNotes = new Dictionary<string, SyncLineNoteEntry>(StringComparer.Ordinal);
        foreach (var kv in _lineNotes)
        {
            string ts = _lineNoteUpdatedAt.TryGetValue(kv.Key, out string? t) && !string.IsNullOrEmpty(t) ? t : EpochFallbackIso;
            lineNotes[kv.Key] = new SyncLineNoteEntry(kv.Value, ts, Deleted: false);
        }
        foreach (var kv in _deletedLineNotes)
        {
            if (!lineNotes.ContainsKey(kv.Key))
                lineNotes[kv.Key] = new SyncLineNoteEntry(string.Empty, kv.Value, Deleted: true);
        }

        var customMoves = new Dictionary<string, SyncCustomMoveChoice>(StringComparer.Ordinal);
        foreach (var kv in _customRepertoireMoves)
        {
            string ts = NormalizeIsoOrNow(kv.Value.SavedAtIso, EpochFallbackIso);
            customMoves[kv.Key] = new SyncCustomMoveChoice(
                FenKey: kv.Value.FenKey,
                ChosenUci: kv.Value.ChosenUci,
                ChosenSan: kv.Value.ChosenSan,
                OriginalUci: kv.Value.OriginalUci,
                CourseId: kv.Value.CourseId,
                SavedAt: ts,
                Deleted: false);
        }
        foreach (var kv in _deletedCustomMoves)
        {
            if (!customMoves.ContainsKey(kv.Key))
            {
                customMoves[kv.Key] = new SyncCustomMoveChoice(
                    FenKey: kv.Key,
                    ChosenUci: string.Empty,
                    ChosenSan: string.Empty,
                    OriginalUci: string.Empty,
                    CourseId: string.Empty,
                    SavedAt: NormalizeIsoOrNow(kv.Value, EpochFallbackIso),
                    Deleted: true);
            }
        }

        var customLines = _customEcoLines.Select(cl => new SyncCustomLine(
            Id: cl.Id,
            Eco: cl.Eco,
            NameAr: cl.NameAr,
            NameEn: cl.NameEn,
            PlayerSide: cl.PlayerSide == ChessMind.Core.Chess.Side.Black ? "b" : "w",
            Category: cl.Category switch
            {
                "semiOpen" or "semi_open" => "semi_open",
                "open" or "closed" or "indian" or "flank" or "custom" => cl.Category,
                _ => "custom"
            },
            MovesUci: cl.MovesUci,
            MovesSan: cl.MovesSan,
            IdeaAr: cl.IdeaAr,
            IdeaEn: cl.IdeaEn,
            KeyTrapAr: cl.KeyTrapAr,
            KeyTrapEn: cl.KeyTrapEn,
            Difficulty: cl.Difficulty,
            IsCustom: cl.IsCustom,
            UpdatedAt: _customLinesUpdatedAt.TryGetValue(cl.Id, out string? clTs) && !string.IsNullOrEmpty(clTs) ? clTs : EpochFallbackIso,
            Deleted: false)).ToList();
        foreach (var kv in _deletedCustomLines)
        {
            if (!customLines.Any(x => x.Id == kv.Key))
            {
                customLines.Add(new SyncCustomLine(
                    Id: kv.Key, Eco: "C00", NameAr: "", NameEn: "", PlayerSide: "w", Category: "custom",
                    MovesUci: Array.Empty<string>(), MovesSan: Array.Empty<string>(),
                    IdeaAr: "", IdeaEn: "", KeyTrapAr: "", KeyTrapEn: "",
                    Difficulty: 1, IsCustom: true,
                    UpdatedAt: NormalizeIsoOrNow(kv.Value, EpochFallbackIso),
                    Deleted: true));
            }
        }

        var mistakeCards = new Dictionary<string, SyncMistakeCard>(StringComparer.Ordinal);
        foreach (var mc in _mistakeCards)
        {
            string normKey = ChessMindApiClient.NormalizeMistakeKey(mc.Fen, mc.BestMoveUci);
            string added = NormalizeIsoOrNow(mc.AddedAtIso, EpochFallbackIso);
            string upd = _mistakeUpdatedAt.TryGetValue(normKey, out string? u) && !string.IsNullOrEmpty(u) ? u : added;
            string bucket = mc.Bucket switch
            {
                MistakeBucket.Unsure => "unsure",
                MistakeBucket.Mastered => "mastered",
                _ => "mistake"
            };
            mistakeCards[normKey] = new SyncMistakeCard(
                Id: mc.Id,
                SourceTitle: mc.SourceTitle,
                Fen: mc.Fen,
                BestMoveUci: mc.BestMoveUci,
                PlayedUci: mc.PlayedUci,
                PlayedSan: mc.PlayedSan,
                BestSan: mc.BestSan,
                ExplanationAr: mc.ExplanationAr,
                ExplanationEn: mc.ExplanationEn,
                CentipawnLoss: mc.CentipawnLoss,
                Bucket: bucket,
                Repetitions: mc.Repetitions,
                AddedAt: added,
                UpdatedAt: upd,
                Deleted: false);
        }

        var endgameProgress = new Dictionary<string, SyncEndgameProgressItem>(StringComparer.Ordinal);
        foreach (string id in _masteredEndgameIds)
        {
            string ts = _endgameUpdatedAt.TryGetValue(id, out string? t) && !string.IsNullOrEmpty(t) ? t : EpochFallbackIso;
            endgameProgress[id] = new SyncEndgameProgressItem(Mastered: true, Attempts: 1, UpdatedAt: ts);
        }

        var themeStats = new Dictionary<string, SyncThemeStat>(StringComparer.Ordinal);
        foreach (var kv in _themeStats)
        {
            string slug = ChessMindApiClient.ToCanonicalSnakeTheme(kv.Key);
            if (!string.IsNullOrEmpty(slug))
                themeStats[slug] = new SyncThemeStat(kv.Value.Attempts, kv.Value.Solved);
        }

        var savedGames = _savedGames.Select(g => new SyncSavedGame(
            Id: g.Id,
            Title: g.Title,
            White: g.White,
            Black: g.Black,
            Result: g.Result is "1-0" or "0-1" or "1/2-1/2" or "*" ? g.Result : "*",
            Pgn: g.Pgn,
            PlayedAt: NormalizeIsoOrNow(g.PlayedAtIso, EpochFallbackIso),
            Mode: g.Mode.ToLowerInvariant() switch
            {
                "ai" or "lichess" or "chesscom" or "local" => g.Mode.ToLowerInvariant(),
                "chess.com" => "chesscom",
                _ => "local"
            },
            MoveCount: g.MoveCount,
            UpdatedAt: NormalizeIsoOrNow(g.PlayedAtIso, EpochFallbackIso),
            Deleted: false)).ToList();
        foreach (var kv in _deletedSavedGames)
        {
            if (!savedGames.Any(x => x.Id == kv.Key))
            {
                savedGames.Add(new SyncSavedGame(kv.Key, "", "White", "Black", "*", "", kv.Value, "local", 0, kv.Value, Deleted: true));
            }
        }

        SyncOnlineProfile? onlineProf = OnlineProfile is null ? null : new SyncOnlineProfile(
            Platform: OnlineProfile.Platform.Equals("Lichess", StringComparison.OrdinalIgnoreCase) ? "lichess" : "chesscom",
            Username: OnlineProfile.Username,
            DisplayName: OnlineProfile.DisplayName,
            Title: OnlineProfile.Title,
            CountryCode: OnlineProfile.CountryCode,
            RapidRating: OnlineProfile.RapidRating,
            BlitzRating: OnlineProfile.BlitzRating,
            BulletRating: OnlineProfile.BulletRating,
            BestRating: OnlineProfile.BestRating,
            TotalWins: OnlineProfile.TotalWins,
            TotalDraws: OnlineProfile.TotalDraws,
            TotalLosses: OnlineProfile.TotalLosses,
            SyncedAt: NormalizeIsoOrNow(OnlineProfile.SyncedAtIso, EpochFallbackIso));

        var rank = LotusRankCatalog.ForMasteredLines(_masteredOpeningLineIds.Count);
        var settings = new SyncUserSettings(
            UpdatedAt: settingsTs,
            Locale: IsArabic ? "ar" : "en",
            ThemePreference: ThemePreference switch
            {
                AppThemePreference.Light => "light",
                AppThemePreference.System => "system",
                _ => "dark"
            },
            BoardTheme: BoardTheme switch
            {
                BoardThemeOption.WalnutIvory => "walnut_ivory",
                BoardThemeOption.RoyalObsidian => "royal_obsidian",
                BoardThemeOption.LotusWarm => "lotus_warm",
                BoardThemeOption.ClassicGreen => "classic_green",
                BoardThemeOption.LotusSlate => "lotus_slate",
                BoardThemeOption.ClassicWood => "classic_wood",
                BoardThemeOption.OceanBlue => "ocean_blue",
                BoardThemeOption.RoyalAmethyst => "royal_amethyst",
                _ => "walnut_ivory"
            },
            PieceStyle: PieceStyle switch
            {
                PieceStyleOption.Chessnut => "chessnut",
                PieceStyleOption.LotusAmber => "lotus_amber",
                PieceStyleOption.NeoModern => "neo_modern",
                _ => "classic_staunton"
            },
            TextSize: TextSize switch
            {
                TextSizeOption.Normal => "normal",
                TextSizeOption.ExtraLarge => "extra_large",
                _ => "large"
            },
            PreferredFocus: PreferredFocus switch
            {
                UserFocusOption.Endgames => "endgames",
                UserFocusOption.Foundations => "foundations",
                _ => "openings"
            },
            ActiveOnlinePlatform: ActiveOnlinePlatform.Equals("Lichess", StringComparison.OrdinalIgnoreCase) ? "lichess"
                : (ActiveOnlinePlatform.Equals("Chess.com", StringComparison.OrdinalIgnoreCase) ? "chesscom" : ""),
            LichessUsername: SavedLichessUser,
            ChesscomUsername: SavedChessComUser,
            AiProvider: AiProvider switch
            {
                ExternalAiProvider.Gemini => "gemini",
                ExternalAiProvider.OpenAI => "openai",
                ExternalAiProvider.Claude => "claude",
                ExternalAiProvider.CustomOpenAiCompatible => "custom_openai_compatible",
                _ => "none"
            },
            AiModel: AiModel,
            AiCustomEndpoint: AiCustomEndpoint,
            SoundEnabled: SoundEnabled,
            HapticsEnabled: HapticsEnabled,
            ShowCoordinates: ShowCoordinates,
            ShowEvalBar: ShowEvalBarInPlay,
            PuzzleRetryAfterMistake: PuzzleRetryAfterMistake,
            VoiceCoachEnabled: VoiceCoachEnabled,
            VoiceAutoRead: VoiceAutoRead,
            ReduceMotion: ReduceMotion,
            BlindfoldTraining: BlindfoldTrainingEnabled,
            AdaptivePuzzles: AdaptivePuzzlesEnabled,
            CloudEvalEnabled: CloudEvalEnabled,
            DailyReminderEnabled: DailyReminderEnabled,
            DailyReminderHour: DailyReminderHour,
            HasCompletedOnboarding: HasCompletedOnboarding);

        string skillTier = TrainingPlan.Tier switch
        {
            ChessSkillTier.Beginner => "beginner",
            ChessSkillTier.Improver => "improver",
            ChessSkillTier.Intermediate => "intermediate",
            ChessSkillTier.Club => "club",
            ChessSkillTier.Advanced => "advanced",
            ChessSkillTier.Master => "master",
            _ => "beginner"
        };
        string focusDomain = TrainingPlan.FocusDomain.ToLowerInvariant() switch
        {
            "opening" or "tactics" or "endgame" or "conversion" => TrainingPlan.FocusDomain.ToLowerInvariant(),
            _ => "balanced"
        };

        return new SyncStatePayload(
            Xp: OpeningXp,
            StreakScore: DailyStreak,
            LastTrainedDate: string.IsNullOrWhiteSpace(_lastStreakDate) ? null : _lastStreakDate,
            TrainedDates: _trainedDates.OrderBy(d => d, StringComparer.Ordinal).TakeLast(90).ToList(),
            DailyActivity: new Dictionary<string, int>(_dailyActivityCounts, StringComparer.Ordinal),
            DailyChecklist: new SyncDailyChecklist(_dailyDate, DailyOpeningDone, DailyPuzzleDone, DailyPlayDone),
            LearnedLines: learned,
            RepertoireIds: [.. _masteredOpeningLineIds],
            CustomLines: customLines,
            CustomRepertoireMoves: customMoves,
            LineNotes: lineNotes,
            MistakeCards: mistakeCards,
            CourseProgress: new SyncCourseProgress(
                [.. _completedCourseLessonIds],
                [.. _completedCheckpointIds],
                [.. _completedFoundationIds],
                [.. _completedCupIds],
                new Dictionary<string, int>(_courseLessonSteps, StringComparer.Ordinal),
                courseTs),
            EndgameProgress: endgameProgress,
            SolvedPuzzles: [.. _solvedPuzzleIds],
            ProfileStats: new SyncProfileStats(
                PuzzleElo: PuzzleElo,
                PuzzleEloUpdatedAt: string.IsNullOrEmpty(_puzzleEloUpdatedAt) ? null : _puzzleEloUpdatedAt,
                PuzzleStreak: PuzzleStreak,
                BestStreak: BestStreak,
                PuzzleRushBest: BestRushScore,
                BestVisionScore: BestVisionScore,
                GamesReviewedCount: GamesReviewedCount,
                FlashReviewsCompleted: 0,
                OpeningXp: OpeningXp,
                ThemeStats: themeStats,
                OnlineProfile: onlineProf,
                SavedGames: savedGames),
            Settings: settings,
            RankProgress: new SyncRankProgress(rank.Key, rank.Index, PassedRankTests, [.. _completedCupIds], rankTs),
            PlayerCardRarity: new SyncPlayerCardRarity(RarityInfo.Key, RarityInfo.TierIndex, rarityTs),
            TrainingPlan: new SyncTrainingPlan(
                settings.PreferredFocus,
                Math.Clamp(TrainingPlan.EffectiveElo, 400, 2800),
                skillTier,
                focusDomain,
                Math.Clamp(TrainingPlan.DailyPuzzleGoal, 1, 100),
                Math.Clamp(TrainingPlan.TargetDailyMinutes, 5, 240),
                2,
                Math.Clamp(EloProjection.TargetElo, 400, 3000),
                planTs),
            PlacementResult: new SyncPlacementResult(
                Completed: ProficiencyScore is not null,
                Score: ProficiencyScore,
                MaxScore: 5,
                EstimatedElo: ProficiencyScore is int ps ? ChessMind.Core.Data.ProficiencyTestData.EstimateEloFromScore(ps) : null,
                StartingSection: PreferredFocus switch
                {
                    UserFocusOption.Endgames => "endgames",
                    UserFocusOption.Foundations => "foundations",
                    _ => "openings"
                },
                CompletedAt: string.IsNullOrEmpty(_placementCompletedAt) ? null : _placementCompletedAt));
    }

    public void ApplyMergedSyncState(SyncStatePayload merged, string? serverUpdatedAt = null)
    {
        OpeningXp = Math.Max(OpeningXp, merged.Xp);
        DailyStreak = Math.Max(0, merged.StreakScore);
        if (!string.IsNullOrWhiteSpace(merged.LastTrainedDate))
            _lastStreakDate = merged.LastTrainedDate;

        foreach (string d in merged.TrainedDates)
            if (!string.IsNullOrWhiteSpace(d)) _trainedDates.Add(d);
        SaveStringSet(KeyTrainedDatesJson, _trainedDates);

        foreach (var kv in merged.DailyActivity)
            _dailyActivityCounts[kv.Key] = Math.Max(_dailyActivityCounts.GetValueOrDefault(kv.Key), kv.Value);
        SaveDailyActivity();

        if (string.Equals(merged.DailyChecklist.Date, _dailyDate, StringComparison.Ordinal))
        {
            DailyOpeningDone |= merged.DailyChecklist.OpeningDone;
            DailyPuzzleDone |= merged.DailyChecklist.PuzzleDone;
            DailyPlayDone |= merged.DailyChecklist.PlayDone;
        }
        PersistDailyState();

        foreach (string id in merged.SolvedPuzzles) _solvedPuzzleIds.Add(id);
        SaveStringSet(KeySolvedPuzzles, _solvedPuzzleIds);

        foreach (string id in merged.RepertoireIds) _masteredOpeningLineIds.Add(id);
        foreach (var kv in merged.LearnedLines)
        {
            if (kv.Value.Deleted)
            {
                _lineMastery.Remove(kv.Key);
                _masteredOpeningLineIds.Remove(kv.Key);
                continue;
            }
            if (kv.Value.Mastered) _masteredOpeningLineIds.Add(kv.Key);
            _lineMastery[kv.Key] = new MasteryProgress(
                kv.Key,
                Math.Clamp(kv.Value.MasteryPoints, 0, 10),
                kv.Value.Streak,
                kv.Value.NextDueUtc,
                kv.Value.MistakeCount,
                Math.Clamp(kv.Value.Bucket, 0, 2));
            if (kv.Value.NextDueUtc > 0)
                _openingLineNextReviewUtc[kv.Key] = kv.Value.NextDueUtc;
            if (!string.IsNullOrWhiteSpace(kv.Value.LotusUpdatedAt))
                _lineMasteryUpdatedAt[kv.Key] = kv.Value.LotusUpdatedAt;
            else if (!string.IsNullOrWhiteSpace(kv.Value.UpdatedAt))
                _lineMasteryUpdatedAt[kv.Key] = kv.Value.UpdatedAt;
            _peerSm2Serialized[kv.Key] = $"{kv.Value.Repetitions}|{kv.Value.IntervalDays}|{kv.Value.EaseFactor.ToString(System.Globalization.CultureInfo.InvariantCulture)}|{kv.Value.TotalReviews}|{kv.Value.CorrectReviews}|{kv.Value.Sm2UpdatedAt ?? ""}";
        }
        SaveStringSet(KeyMasteredOpenings, _masteredOpeningLineIds);
        SaveLineMastery();
        SaveDict(KeyLineMasteryUpdatedAtJson, _lineMasteryUpdatedAt);
        SaveDict(KeyPeerSm2Json, _peerSm2Serialized);
        Preferences.Default.Set(KeyOpeningSrsUtc, JsonSerializer.Serialize(_openingLineNextReviewUtc, AppJsonContext.Default.DictionaryStringInt64));

        _lineNotes.Clear();
        _deletedLineNotes.Clear();
        foreach (var kv in merged.LineNotes)
        {
            _lineNoteUpdatedAt[kv.Key] = kv.Value.UpdatedAt;
            if (kv.Value.Deleted || string.IsNullOrWhiteSpace(kv.Value.Text))
                _deletedLineNotes[kv.Key] = kv.Value.UpdatedAt;
            else
                _lineNotes[kv.Key] = kv.Value.Text;
        }
        SaveLineNotes();
        SaveDict(KeyLineNoteUpdatedAtJson, _lineNoteUpdatedAt);
        SaveDict(KeyDeletedLineNotesJson, _deletedLineNotes);

        // Apply synced CustomLines (with tombstones)
        _customEcoLines.Clear();
        _deletedCustomLines.Clear();
        foreach (var cl in merged.CustomLines)
        {
            if (string.IsNullOrWhiteSpace(cl.Id)) continue;
            if (!string.IsNullOrWhiteSpace(cl.UpdatedAt))
                _customLinesUpdatedAt[cl.Id] = cl.UpdatedAt;
            if (cl.Deleted)
            {
                _deletedCustomLines[cl.Id] = string.IsNullOrWhiteSpace(cl.UpdatedAt) ? UtcNowIso() : cl.UpdatedAt;
                continue;
            }
            _customEcoLines.Add(new EcoOpeningLine(
                Id: cl.Id,
                Eco: cl.Eco,
                NameAr: cl.NameAr,
                NameEn: cl.NameEn,
                PlayerSide: string.Equals(cl.PlayerSide, "b", StringComparison.OrdinalIgnoreCase)
                    ? ChessMind.Core.Chess.Side.Black
                    : ChessMind.Core.Chess.Side.White,
                Category: cl.Category,
                MovesUci: cl.MovesUci,
                MovesSan: cl.MovesSan,
                IdeaAr: cl.IdeaAr,
                IdeaEn: cl.IdeaEn,
                KeyTrapAr: cl.KeyTrapAr,
                KeyTrapEn: cl.KeyTrapEn,
                Difficulty: Math.Clamp(cl.Difficulty, 1, 3),
                IsCustom: cl.IsCustom));
        }
        if (_customEcoLines.Count > 80) _customEcoLines.RemoveRange(80, _customEcoLines.Count - 80);
        SaveCustomEcoLines();
        SaveDict(KeyCustomLinesUpdatedAtJson, _customLinesUpdatedAt);
        SaveDict(KeyDeletedCustomLinesJson, _deletedCustomLines);

        // Apply synced CustomRepertoireMoves (with tombstones)
        _customRepertoireMoves.Clear();
        _deletedCustomMoves.Clear();
        foreach (var kv in merged.CustomRepertoireMoves)
        {
            if (kv.Value.Deleted || string.IsNullOrWhiteSpace(kv.Value.ChosenUci))
            {
                _deletedCustomMoves[kv.Key] = string.IsNullOrWhiteSpace(kv.Value.SavedAt) ? UtcNowIso() : kv.Value.SavedAt;
                continue;
            }
            _customRepertoireMoves[kv.Key] = new CustomMoveChoice(
                FenKey: kv.Value.FenKey,
                ChosenUci: kv.Value.ChosenUci,
                ChosenSan: kv.Value.ChosenSan,
                OriginalUci: kv.Value.OriginalUci,
                CourseId: kv.Value.CourseId,
                SavedAtIso: kv.Value.SavedAt);
        }
        SaveCustomRepertoire();
        SaveDict(KeyDeletedCustomMovesJson, _deletedCustomMoves);

        foreach (string id in merged.CourseProgress.CompletedLessons) _completedCourseLessonIds.Add(id);
        foreach (string id in merged.CourseProgress.CompletedCheckpoints) _completedCheckpointIds.Add(id);
        foreach (string id in merged.CourseProgress.CompletedFoundations) _completedFoundationIds.Add(id);
        foreach (string id in merged.CourseProgress.CompletedCups) _completedCupIds.Add(id);
        foreach (var kv in merged.CourseProgress.LessonSteps)
            _courseLessonSteps[kv.Key] = Math.Max(_courseLessonSteps.GetValueOrDefault(kv.Key), kv.Value);
        if (!string.IsNullOrWhiteSpace(merged.CourseProgress.UpdatedAt))
        {
            _courseUpdatedAt = merged.CourseProgress.UpdatedAt;
            Preferences.Default.Set(KeyCourseUpdatedAt, _courseUpdatedAt);
        }
        SaveStringSet(KeyCompletedCourseLessons, _completedCourseLessonIds);
        SaveStringSet(KeyCompletedCheckpoints, _completedCheckpointIds);
        SaveStringSet(KeyCompletedFoundations, _completedFoundationIds);
        SaveStringSet(KeyCompletedCups, _completedCupIds);
        SaveIntDict(KeyCourseLessonStepsJson, _courseLessonSteps);

        foreach (var kv in merged.EndgameProgress)
        {
            if (kv.Value.Mastered) _masteredEndgameIds.Add(kv.Key);
            _endgameUpdatedAt[kv.Key] = kv.Value.UpdatedAt;
        }
        SaveStringSet(KeyMasteredEndgames, _masteredEndgameIds);
        SaveDict(KeyEndgameUpdatedAtJson, _endgameUpdatedAt);

        _mistakeCards.Clear();
        foreach (var kv in merged.MistakeCards)
        {
            if (kv.Value.Deleted) continue;
            var b = kv.Value.Bucket switch
            {
                "unsure" => MistakeBucket.Unsure,
                "mastered" => MistakeBucket.Mastered,
                _ => MistakeBucket.Mistake
            };
            _mistakeCards.Add(new PersonalMistakeCard(
                kv.Value.Id, kv.Value.SourceTitle, kv.Value.Fen, kv.Value.BestMoveUci,
                kv.Value.PlayedUci, kv.Value.PlayedSan, kv.Value.BestSan,
                kv.Value.ExplanationAr, kv.Value.ExplanationEn, kv.Value.CentipawnLoss,
                b, kv.Value.Repetitions, kv.Value.AddedAt));
            _mistakeUpdatedAt[kv.Key] = kv.Value.UpdatedAt;
        }
        SaveMistakeCards();
        SaveDict(KeyMistakeUpdatedAtJson, _mistakeUpdatedAt);

        // Apply ThemeStats (monotonic max)
        foreach (var kv in merged.ProfileStats.ThemeStats)
        {
            _themeStats.TryGetValue(kv.Key, out ThemeStatRecord? prev);
            int att = Math.Max(prev?.Attempts ?? 0, kv.Value.Attempts);
            int sol = Math.Min(att, Math.Max(prev?.Solved ?? 0, kv.Value.Solved));
            _themeStats[kv.Key] = new ThemeStatRecord(att, sol);
        }
        SaveThemeStats();

        // Apply SavedGames (with tombstones)
        _savedGames.Clear();
        _deletedSavedGames.Clear();
        foreach (var sg in merged.ProfileStats.SavedGames)
        {
            if (string.IsNullOrWhiteSpace(sg.Id)) continue;
            if (sg.Deleted)
            {
                _deletedSavedGames[sg.Id] = string.IsNullOrWhiteSpace(sg.UpdatedAt) ? UtcNowIso() : sg.UpdatedAt;
                continue;
            }
            _savedGames.Add(new SavedGame(
                Id: sg.Id,
                Title: sg.Title,
                White: sg.White,
                Black: sg.Black,
                Result: sg.Result,
                Pgn: sg.Pgn,
                PlayedAtIso: sg.PlayedAt,
                Mode: sg.Mode,
                MoveCount: sg.MoveCount));
        }
        if (_savedGames.Count > 30) _savedGames.RemoveRange(30, _savedGames.Count - 30);
        SaveSavedGames();
        SaveDict(KeyDeletedSavedGamesJson, _deletedSavedGames);

        // Apply OnlineProfile if server has one
        if (merged.ProfileStats.OnlineProfile is { } sop && !string.IsNullOrWhiteSpace(sop.Username))
        {
            string normPlat = string.Equals(sop.Platform, "lichess", StringComparison.OrdinalIgnoreCase) ? "Lichess" : "Chess.com";
            OnlineProfile = new OnlinePlayerProfile(
                Platform: normPlat,
                Username: sop.Username,
                DisplayName: sop.DisplayName,
                Title: sop.Title,
                CountryCode: sop.CountryCode,
                RapidRating: sop.RapidRating,
                BlitzRating: sop.BlitzRating,
                BulletRating: sop.BulletRating,
                BestRating: sop.BestRating,
                TotalWins: sop.TotalWins,
                TotalDraws: sop.TotalDraws,
                TotalLosses: sop.TotalLosses,
                SyncedAtIso: sop.SyncedAt);
            Preferences.Default.Set(KeyOnlineProfile, JsonSerializer.Serialize(OnlineProfile, AppJsonContext.Default.OnlinePlayerProfile));
        }

        // Apply portable Settings (STRICTLY preserving local secrets: SecureStorage AI key, HasAiKey, ExternalUci*, CachedOnlineGames)
        bool settingsChanged = ApplySyncedSettings(merged.Settings);

        PuzzleElo = Math.Clamp(merged.ProfileStats.PuzzleElo, 400, 2800);
        if (!string.IsNullOrWhiteSpace(merged.ProfileStats.PuzzleEloUpdatedAt))
        {
            _puzzleEloUpdatedAt = merged.ProfileStats.PuzzleEloUpdatedAt;
            Preferences.Default.Set(KeyPuzzleEloUpdatedAt, _puzzleEloUpdatedAt);
        }
        BestStreak = Math.Max(BestStreak, merged.ProfileStats.BestStreak);
        BestRushScore = Math.Max(BestRushScore, merged.ProfileStats.PuzzleRushBest);
        BestVisionScore = Math.Max(BestVisionScore, merged.ProfileStats.BestVisionScore);
        GamesReviewedCount = Math.Max(GamesReviewedCount, merged.ProfileStats.GamesReviewedCount);
        PassedRankTests = Math.Max(PassedRankTests, merged.RankProgress.PassedRankTests);
        if (!string.IsNullOrWhiteSpace(merged.RankProgress.UpdatedAt))
        {
            _rankUpdatedAt = merged.RankProgress.UpdatedAt;
            Preferences.Default.Set(KeyRankUpdatedAt, _rankUpdatedAt);
        }
        if (!string.IsNullOrWhiteSpace(merged.PlayerCardRarity.UpdatedAt))
        {
            _rarityUpdatedAt = merged.PlayerCardRarity.UpdatedAt;
            Preferences.Default.Set(KeyRarityUpdatedAt, _rarityUpdatedAt);
        }
        if (!string.IsNullOrWhiteSpace(merged.TrainingPlan.UpdatedAt))
        {
            _trainingPlanUpdatedAt = merged.TrainingPlan.UpdatedAt;
            Preferences.Default.Set(KeyTrainingPlanUpdatedAt, _trainingPlanUpdatedAt);
        }
        if (merged.PlacementResult.Completed && merged.PlacementResult.Score is int pScore)
        {
            ProficiencyScore = Math.Clamp(pScore, 0, 5);
            Preferences.Default.Set(KeyProficiencyScore, ProficiencyScore.Value);
            if (!string.IsNullOrWhiteSpace(merged.PlacementResult.CompletedAt))
            {
                _placementCompletedAt = merged.PlacementResult.CompletedAt;
                Preferences.Default.Set(KeyPlacementCompletedAt, _placementCompletedAt);
            }
        }

        Preferences.Default.Set(KeyOpeningXp, OpeningXp);
        Preferences.Default.Set(KeyPuzzleElo, PuzzleElo);
        Preferences.Default.Set(KeyBestStreak, BestStreak);
        Preferences.Default.Set(KeyBestRushScore, BestRushScore);
        Preferences.Default.Set(KeyBestVisionScore, BestVisionScore);
        Preferences.Default.Set(KeyGamesReviewedCount, GamesReviewedCount);
        Preferences.Default.Set(KeyPassedRankTests, PassedRankTests);
        if (!string.IsNullOrEmpty(serverUpdatedAt))
        {
            LastSyncUtc = serverUpdatedAt;
            Preferences.Default.Set(KeyLastSyncUtc, serverUpdatedAt);
        }

        RecomputeAnalytics();
        if (settingsChanged)
        {
            SettingsVersion++;
            SettingsChanged?.Invoke();
        }
        StatsVersion++;
        StatsChanged?.Invoke();
    }

    private bool ApplySyncedSettings(SyncUserSettings s)
    {
        if (string.IsNullOrWhiteSpace(s.UpdatedAt))
            return false;

        bool nextArabic = string.Equals(s.Locale, "ar", StringComparison.OrdinalIgnoreCase);
        AppThemePreference nextTheme = s.ThemePreference switch
        {
            "light" => AppThemePreference.Light,
            "system" => AppThemePreference.System,
            _ => AppThemePreference.Dark,
        };
        BoardThemeOption nextBoard = s.BoardTheme switch
        {
            "walnut_ivory" => BoardThemeOption.WalnutIvory,
            "royal_obsidian" => BoardThemeOption.RoyalObsidian,
            "lotus_warm" => BoardThemeOption.LotusWarm,
            "classic_green" => BoardThemeOption.ClassicGreen,
            "lotus_slate" => BoardThemeOption.LotusSlate,
            "classic_wood" or "wood2" => BoardThemeOption.ClassicWood,
            "ocean_blue" => BoardThemeOption.OceanBlue,
            "royal_amethyst" => BoardThemeOption.RoyalAmethyst,
            _ => BoardTheme,
        };
        PieceStyleOption nextPiece = s.PieceStyle switch
        {
            "chessnut" => PieceStyleOption.Chessnut,
            "lotus_amber" => PieceStyleOption.LotusAmber,
            "neo_modern" => PieceStyleOption.NeoModern,
            "classic_staunton" => PieceStyleOption.ClassicStaunton,
            _ => PieceStyle,
        };
        TextSizeOption nextTextSize = s.TextSize switch
        {
            "normal" => TextSizeOption.Normal,
            "extra_large" => TextSizeOption.ExtraLarge,
            _ => TextSizeOption.Large,
        };
        UserFocusOption nextFocus = s.PreferredFocus switch
        {
            "endgames" => UserFocusOption.Endgames,
            "foundations" => UserFocusOption.Foundations,
            _ => UserFocusOption.Openings,
        };
        string nextPlatform = s.ActiveOnlinePlatform.ToLowerInvariant() switch
        {
            "lichess" => "Lichess",
            "chesscom" => "Chess.com",
            _ => string.Empty,
        };
        ExternalAiProvider nextAi = s.AiProvider switch
        {
            "gemini" => ExternalAiProvider.Gemini,
            "openai" => ExternalAiProvider.OpenAI,
            "claude" => ExternalAiProvider.Claude,
            "custom_openai_compatible" => ExternalAiProvider.CustomOpenAiCompatible,
            _ => ExternalAiProvider.None,
        };

        IsArabic = nextArabic;
        Strings = AppStrings.Of(IsArabic);
        ThemePreference = nextTheme;
        BoardTheme = nextBoard;
        PieceStyle = nextPiece;
        TextSize = nextTextSize;
        PreferredFocus = nextFocus;
        ActiveOnlinePlatform = nextPlatform;
        SavedLichessUser = s.LichessUsername ?? string.Empty;
        SavedChessComUser = s.ChesscomUsername ?? string.Empty;
        AiProvider = nextAi;
        AiModel = s.AiModel ?? string.Empty;
        AiCustomEndpoint = s.AiCustomEndpoint ?? string.Empty;
        SoundEnabled = s.SoundEnabled;
        HapticsEnabled = s.HapticsEnabled;
        ShowCoordinates = s.ShowCoordinates;
        ShowEvalBarInPlay = s.ShowEvalBar;
        PuzzleRetryAfterMistake = s.PuzzleRetryAfterMistake;
        VoiceCoachEnabled = s.VoiceCoachEnabled;
        VoiceAutoRead = s.VoiceAutoRead;
        ReduceMotion = s.ReduceMotion;
        BlindfoldTrainingEnabled = s.BlindfoldTraining;
        AdaptivePuzzlesEnabled = s.AdaptivePuzzles;
        CloudEvalEnabled = s.CloudEvalEnabled;
        DailyReminderEnabled = s.DailyReminderEnabled;
        DailyReminderHour = Math.Clamp(s.DailyReminderHour, 0, 23);
        if (s.HasCompletedOnboarding) HasCompletedOnboarding = true;

        _settingsUpdatedAt = s.UpdatedAt;
        Preferences.Default.Set(KeySettingsUpdatedAt, _settingsUpdatedAt);
        Preferences.Default.Set(KeyIsArabic, IsArabic);
        Preferences.Default.Set(KeyThemePref, (int)ThemePreference);
        Preferences.Default.Set(KeyBoardTheme, (int)BoardTheme);
        Preferences.Default.Set(KeyPieceStyle, (int)PieceStyle);
        Preferences.Default.Set(KeyTextSize, (int)TextSize);
        Preferences.Default.Set(KeyPreferredFocus, (int)PreferredFocus);
        Preferences.Default.Set(KeyActivePlatform, ActiveOnlinePlatform);
        Preferences.Default.Set(KeyLichessUser, SavedLichessUser);
        Preferences.Default.Set(KeyChessComUser, SavedChessComUser);
        Preferences.Default.Set(KeyAiProvider, (int)AiProvider);
        Preferences.Default.Set(KeyAiModel, AiModel);
        Preferences.Default.Set(KeyAiEndpoint, AiCustomEndpoint);
        Preferences.Default.Set(KeySoundEnabled, SoundEnabled);
        Preferences.Default.Set(KeyHapticsEnabled, HapticsEnabled);
        Preferences.Default.Set(KeyShowCoordinates, ShowCoordinates);
        Preferences.Default.Set(KeyShowEvalBar, ShowEvalBarInPlay);
        Preferences.Default.Set(KeyPuzzleRetry, PuzzleRetryAfterMistake);
        Preferences.Default.Set(KeyVoiceCoach, VoiceCoachEnabled);
        Preferences.Default.Set(KeyVoiceAutoRead, VoiceAutoRead);
        Preferences.Default.Set(KeyReduceMotion, ReduceMotion);
        Preferences.Default.Set(KeyBlindfoldTraining, BlindfoldTrainingEnabled);
        Preferences.Default.Set(KeyAdaptivePuzzles, AdaptivePuzzlesEnabled);
        Preferences.Default.Set(KeyCloudEvalEnabled, CloudEvalEnabled);
        Preferences.Default.Set(KeyDailyReminderEnabled, DailyReminderEnabled);
        Preferences.Default.Set(KeyDailyReminderHour, DailyReminderHour);
        Preferences.Default.Set(KeyOnboardingDone, HasCompletedOnboarding);
        ApplyAppTheme();
        return true;
    }

    private static string? MaxIso(string? a, string? b)
    {
        if (string.IsNullOrWhiteSpace(a)) return string.IsNullOrWhiteSpace(b) ? null : b;
        if (string.IsNullOrWhiteSpace(b)) return a;
        return string.CompareOrdinal(a, b) >= 0 ? a : b;
    }

    private void MarkSyncDirty()
    {
        SyncDirty = true;
        Preferences.Default.Set(KeySyncDirty, true);
    }

    private (int Reps, int Interval, double Ease, int Total, int Correct, string? Sm2UpdatedAt) ParsePeerSm2(string lineId)
    {
        if (!_peerSm2Serialized.TryGetValue(lineId, out string? raw) || string.IsNullOrWhiteSpace(raw))
            return (0, 0, 2.5, 0, 0, null);
        string[] p = raw.Split('|');
        if (p.Length < 6) return (0, 0, 2.5, 0, 0, null);
        int.TryParse(p[0], out int reps);
        int.TryParse(p[1], out int interval);
        double.TryParse(p[2], System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out double ease);
        int.TryParse(p[3], out int total);
        int.TryParse(p[4], out int corr);
        string? ts = string.IsNullOrWhiteSpace(p[5]) ? null : p[5];
        return (reps, interval, ease <= 0 ? 2.5 : ease, total, corr, ts);
    }

    private static string UtcNowIso() => DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", System.Globalization.CultureInfo.InvariantCulture);

    private static string NormalizeIsoOrNow(string? iso, string fallback)
    {
        if (!string.IsNullOrWhiteSpace(iso) && DateTimeOffset.TryParse(iso, out var dto))
            return dto.UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ssZ", System.Globalization.CultureInfo.InvariantCulture);
        return fallback;
    }

    private static void LoadDict(string key, Dictionary<string, string> target)
    {
        target.Clear();
        string raw = Preferences.Default.Get(key, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var d = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringString);
            if (d is not null) foreach (var kv in d) target[kv.Key] = kv.Value;
        }
        catch { }
    }

    private static void SaveDict(string key, Dictionary<string, string> source) =>
        Preferences.Default.Set(key, JsonSerializer.Serialize(source, AppJsonContext.Default.DictionaryStringString));

    private static void LoadIntDict(string key, Dictionary<string, int> target)
    {
        target.Clear();
        string raw = Preferences.Default.Get(key, string.Empty);
        if (string.IsNullOrWhiteSpace(raw)) return;
        try
        {
            var d = JsonSerializer.Deserialize(raw, AppJsonContext.Default.DictionaryStringInt32);
            if (d is not null) foreach (var kv in d) target[kv.Key] = kv.Value;
        }
        catch { }
    }

    private static void SaveIntDict(string key, Dictionary<string, int> source) =>
        Preferences.Default.Set(key, JsonSerializer.Serialize(source, AppJsonContext.Default.DictionaryStringInt32));
}
