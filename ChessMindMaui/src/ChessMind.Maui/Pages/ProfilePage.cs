using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.ApplicationModel.DataTransfer;
using Microsoft.Maui.Controls.Shapes;
using Microsoft.Maui.Storage;

namespace ChessMind.Maui.Pages;

public sealed class ProfilePage : ContentPage
{
    private readonly AppStateService _state;
    private readonly OnlineGameImporter _importer;
    private readonly ExternalAiCoachService _aiCoach;
    private readonly AiKeyVaultService _vault;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService _voice;
    private readonly ChessAiEngine _engine;
    private readonly IDailyReminderService _reminder;
    private readonly ChessMindApiClient _apiClient;

    private string _draftServerUrl = ChessMindApiClient.DefaultBaseUrl;
    private string _draftServerKey = string.Empty;
    private string _cloudStatusMsg = string.Empty;
    private Color? _cloudStatusColor;

    private ExternalAiProvider _draftProvider;
    private string _draftApiKey = string.Empty;
    private string _draftModel = string.Empty;
    private string _draftEndpoint = string.Empty;
    private string _aiStatusMsg = string.Empty;
    private Color? _aiStatusColor;
    private string _draftUciPath = string.Empty;
    private int _draftUciThreads = 2;
    private bool _draftUciEnabled;
    private string _uciStatusMsg = string.Empty;
    private Color? _uciStatusColor;
    private string _reminderStatusMsg = string.Empty;

    private int _subTab; // 0 = Stats, 1 = Ranks, 2 = Settings
    private int? _selectedLookbackDays;
    private int _renderedSettingsVer = -1;
    private int _renderedStatsVer = -1;
    private bool _subscribed;

    private readonly Border _playerCardHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _statsTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(8, 10) };
    private readonly Label _statsLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _ranksTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(8, 10) };
    private readonly Label _ranksLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _settingsTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(8, 10) };
    private readonly Label _settingsLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private Border _segBorder = new();

    private readonly VerticalStackLayout _statsHost = new() { Spacing = 14 };
    private readonly VerticalStackLayout _ranksHost = new() { Spacing = 12 };
    private readonly VerticalStackLayout _settingsHost = new() { Spacing = 16 };

    private MiniBoardPreviewView? _livePreview;

    public ProfilePage(
        AppStateService state,
        OnlineGameImporter importer,
        ExternalAiCoachService aiCoach,
        AiKeyVaultService vault,
        MauiSoundService sound,
        MauiVoiceCoachService voice,
        ChessAiEngine engine,
        IDailyReminderService reminder,
        ChessMindApiClient? apiClient = null)
    {
        _state = state;
        _importer = importer;
        _aiCoach = aiCoach;
        _vault = vault;
        _sound = sound;
        _voice = voice;
        _engine = engine;
        _reminder = reminder;
        _apiClient = apiClient ?? new ChessMindApiClient();
        _draftServerUrl = state.ServerBaseUrl;
        _draftProvider = state.AiProvider;
        _draftModel = state.AiModel;
        _draftEndpoint = state.AiCustomEndpoint;
        _draftUciPath = state.ExternalUciPath;
        _draftUciThreads = state.ExternalUciThreads;
        _draftUciEnabled = state.ExternalUciEnabled;

        Shell.SetNavBarIsVisible(this, false);
        SafeAreaEdges = SafeAreaEdges.All;

        _statsTab.Content = _statsLbl;
        _ranksTab.Content = _ranksLbl;
        _settingsTab.Content = _settingsLbl;
        AddTap(_statsTab, () => SwitchSubTab(0));
        AddTap(_ranksTab, () => SwitchSubTab(1));
        AddTap(_settingsTab, () => SwitchSubTab(2));

        var segGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 4,
            Padding = 4,
        };
        segGrid.Add(_statsTab, 0, 0);
        segGrid.Add(_ranksTab, 1, 0);
        segGrid.Add(_settingsTab, 2, 0);
        _segBorder = new Border { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 13 }, Content = segGrid };

        var root = new VerticalStackLayout { Spacing = 14 };
        root.Add(_playerCardHost);
        root.Add(_segBorder);
        root.Add(_statsHost);
        root.Add(_ranksHost);
        root.Add(_settingsHost);

        Content = new Microsoft.Maui.Controls.ScrollView
        {
            Content = LotusUi.ConstrainColumn(root),
            VerticalScrollBarVisibility = ScrollBarVisibility.Default,
        };

        Subscribe();
        RefreshAll(force: true);
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
        RefreshAll(force: false);
    }

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnChanged;
        _state.StatsChanged += OnChanged;
        _subscribed = true;
    }

    private void OnChanged() => MainThread.BeginInvokeOnMainThread(() => RefreshAll(force: false));

    private void SwitchSubTab(int tab)
    {
        if (_subTab == tab) return;
        _subTab = tab;
        UpdateSubTabVisibility();
    }

    private void RefreshAll(bool force)
    {
        bool settingsDirty = force || _renderedSettingsVer != _state.SettingsVersion;
        bool statsDirty = force || _renderedStatsVer != _state.StatsVersion;
        if (!settingsDirty && !statsDirty) return;

        _renderedSettingsVer = _state.SettingsVersion;
        _renderedStatsVer = _state.StatsVersion;

        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.NavProfile;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _playerCardHost.Content = LotusUi.BuildPlayerCard(_state, p, () =>
        {
            _ = Navigation.PushModalAsync(new OnboardingPage(_state, _importer, isModalMode: true));
        });

        BuildStatsHost(p, s, isAr);
        BuildRanksHost(p, s, isAr);
        if (settingsDirty)
            BuildSettingsHost(p, s, isAr);

        UpdateSubTabVisibility();
    }

    private void UpdateSubTabVisibility()
    {
        var p = _state.Palette;
        var s = _state.Strings;

        _segBorder.BackgroundColor = p.Surface;
        _segBorder.Stroke = p.Border;

        StyleSeg(_statsTab, _statsLbl, s.StatsTab, _subTab == 0, p);
        StyleSeg(_ranksTab, _ranksLbl, s.RanksTab, _subTab == 1, p);
        StyleSeg(_settingsTab, _settingsLbl, s.SettingsTab, _subTab == 2, p);

        _statsHost.IsVisible = _subTab == 0;
        _ranksHost.IsVisible = _subTab == 1;
        _settingsHost.IsVisible = _subTab == 2;
    }

    private void StyleSeg(Border btn, Label lbl, string text, bool active, LotusPalette p)
    {
        lbl.Text = text;
        lbl.FontSize = LotusUi.Fs(_state, 14.5);
        lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
        lbl.TextColor = active ? p.OnPrimary : p.TextMuted;
        btn.BackgroundColor = active ? p.Primary : Colors.Transparent;
    }

    private void BuildStatsHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _statsHost.Clear();

        int totalLines = OpeningsData.All.Sum(c => c.Lines.Count);
        var grid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            RowDefinitions = [new RowDefinition(GridLength.Auto), new RowDefinition(GridLength.Auto)],
            ColumnSpacing = 10,
            RowSpacing = 10,
        };
        grid.Add(MetricBox(s.PuzzleRating, _state.PuzzleElo.ToString(), p.Amber, p), 0, 0);
        grid.Add(MetricBox(isAr ? "تحدي السرعة" : "Best Rush", _state.BestRushScore.ToString(), p.Coral, p), 1, 0);
        grid.Add(MetricBox(s.NavOpenings, $"{_state.MasteredOpeningLineIds.Count}/{totalLines}", p.Primary, p), 0, 1);
        grid.Add(MetricBox(s.EndgamesTab, $"{_state.MasteredEndgameIds.Count}/{EndgamesData.All.Count}", p.Emerald, p), 1, 1);
        _statsHost.Add(grid);

        _statsHost.Add(LotusUi.GradientButton(s.ShareCardCta, p, async () =>
        {
            var rank = LotusRankCatalog.ForMasteredLines(_state.MasteredOpeningLineIds.Count);
            string summary = isAr
                ? $"فارس الشطرنج • {rank.Name(true)} ({_state.RarityInfo.Name(true)})\nتصنيف الألغاز: {_state.PuzzleElo} • نقاط الإتقان: {_state.TotalMasteryPoints}\nالهدف القادم: {_state.EloProjection.TargetElo} Elo • رؤية الرقعة: {_state.BestVisionScore}"
                : $"Fares Chess • {rank.Name(false)} ({_state.RarityInfo.Name(false)})\nPuzzle Elo: {_state.PuzzleElo} • Opening Mastery: {_state.TotalMasteryPoints} pts\nNext Elo Target: {_state.EloProjection.TargetElo} Elo • Board Vision Best: {_state.BestVisionScore}";
            await Share.Default.RequestAsync(new ShareTextRequest
            {
                Title = "Fares Chess",
                Text = summary,
            });
        }, height: 42, fontSize: LotusUi.Fs(_state, 14)));

        if (_state.CachedOnlineGames.Count > 0)
        {
            var lookbackRow = new HorizontalStackLayout { Spacing = 8 };
            (int? Days, string Label)[] windows =
            [
                (null, s.LookbackAll),
                (7, s.Lookback7d),
                (30, s.Lookback30d),
                (90, s.Lookback90d),
            ];
            foreach (var (days, wLabel) in windows)
            {
                bool active = _selectedLookbackDays == days;
                lookbackRow.Add(ChoiceChip(wLabel, active, p, () =>
                {
                    _selectedLookbackDays = days;
                    BuildStatsHost(p, s, isAr);
                }));
            }
            _statsHost.Add(lookbackRow);
        }

        OnlineAnalyticsResult analytics = _selectedLookbackDays is { } lb && _state.CachedOnlineGames.Count > 0
            ? OnlineAnalyticsService.AnalyzeGames(_state.ActiveOnlineUsername, _state.CachedOnlineGames, lb)
            : _state.OnlineAnalytics;
        var plan = _state.TrainingPlan;
        _statsHost.Add(LotusUi.BuildCoachBubble(
            p,
            $"{s.YourTrainingPlanTitle} • {(isAr ? plan.LevelTitleAr : plan.LevelTitleEn)} (~{plan.EffectiveElo})",
            isAr ? plan.CoachSummaryAr : plan.CoachSummaryEn,
            badgeText: $"{_state.DueMistakeCardsCount} {(isAr ? "بطاقات أخطاء" : "Flashcards")}",
            accent: p.Primary,
            state: _state,
            voiceCoach: _voice));

        // 1. Opening Elo Impact + Strongest / Weakest + 90-Day Expected Gain
        if (analytics.OpeningStats.Count > 0)
        {
            var impactRows = new List<View>();
            if (analytics.StrongestOpening is { } stOp)
            {
                impactRows.Add(LotusUi.GroupedRow(
                    "ic_trophy.png",
                    $"{s.StrongestWeaponLabel}: {stOp.Name}",
                    $"{stOp.WinRate:F0}% WR ({stOp.Games}) • +{Math.Max(0, stOp.EloImpactScore):F0} Elo",
                    p.Emerald,
                    p,
                    _state,
                    () =>
                    {
                        var c = OpeningsData.All.FirstOrDefault(x => x.Id == stOp.RecommendedCourseId);
                        return c is not null ? Navigation.PushAsync(OpeningDrillPage.ForCourse(_state, _sound, c, voiceCoach: _voice)) : Task.CompletedTask;
                    },
                    badge: $"+{Math.Max(0, stOp.EloImpactScore):F0}",
                    badgeColor: p.Emerald));
            }
            if (analytics.WeakestOpening is { } wkOp)
            {
                impactRows.Add(LotusUi.GroupedRow(
                    "ic_target.png",
                    $"{s.BiggestWeaknessLabel}: {wkOp.Name}",
                    $"{wkOp.WinRate:F0}% WR ({wkOp.Games}) • +{analytics.ExpectedEloGain90Days} Elo (90d)",
                    p.Coral,
                    p,
                    _state,
                    () =>
                    {
                        var c = OpeningsData.All.FirstOrDefault(x => x.Id == wkOp.RecommendedCourseId);
                        return c is not null ? Navigation.PushAsync(OpeningDrillPage.ForCourse(_state, _sound, c, voiceCoach: _voice)) : Task.CompletedTask;
                    },
                    badge: $"{wkOp.EloImpactScore:F0}",
                    badgeColor: p.Coral));
            }
            if (impactRows.Count > 0)
                _statsHost.Add(LotusUi.GroupedSection($"{s.ExpectedGainLabel}: +{analytics.ExpectedEloGain90Days} Elo", impactRows, p, _state));
        }

        // 2. Your Rivals & Longest Win Streak
        if (analytics.Rivals is { Count: > 0 } rivals)
        {
            var rivalRows = rivals.Select(rv =>
                LotusUi.GroupedRow(
                    "ic_account.png",
                    rv.OpponentName,
                    rv.AvgOpponentElo is { } elo ? $"~{elo} Elo • {rv.Games} {s.MovesLabel}" : $"{rv.Games} games",
                    rv.Wins >= rv.Losses ? p.Emerald : p.Coral,
                    p,
                    _state,
                    () => Task.CompletedTask,
                    badge: $"{rv.Wins}W-{rv.Draws}D-{rv.Losses}L",
                    badgeColor: rv.Wins >= rv.Losses ? p.Emerald : p.Coral))
                .ToList();
            string rivalHdr = $"{s.RivalsTitle} • Streak {analytics.LongestWinStreak}W";
            _statsHost.Add(LotusUi.GroupedSection(rivalHdr, rivalRows, p, _state));
        }

        // 2b. Best Wins Showcase
        if (analytics.BestWins is { Count: > 0 } bestWins)
        {
            var winRows = bestWins.Select(win =>
                LotusUi.GroupedRow(
                    "ic_trophy.png",
                    $"{win.OpponentName} ({win.OpponentRating})",
                    $"{win.OpeningName} • {win.TimeClass} • {win.DateLabel}",
                    p.Amber,
                    p,
                    _state,
                    async () =>
                    {
                        if (!string.IsNullOrWhiteSpace(win.Pgn))
                            _state.RequestOpenReview(win.Pgn);
                        await Task.CompletedTask;
                    },
                    badge: $"{win.OpponentRating}",
                    badgeColor: p.Amber))
                .ToList();
            _statsHost.Add(LotusUi.GroupedSection(s.BestWinsTitle, winRows, p, _state));
        }

        // 3. Tactical Motif Accuracy
        if (_state.ThemeStats.Count > 0)
        {
            var motifWrap = new FlexLayout { Wrap = Microsoft.Maui.Layouts.FlexWrap.Wrap, Direction = Microsoft.Maui.Layouts.FlexDirection.Row };
            foreach (var kv in _state.ThemeStats.OrderBy(k => (double)k.Value.Solved / Math.Max(1, k.Value.Attempts)).Take(8))
            {
                double pct = kv.Value.Attempts > 0 ? (kv.Value.Solved * 100.0) / kv.Value.Attempts : 0;
                Color tone = pct >= 70 ? p.Emerald : (pct >= 45 ? p.Amber : p.Coral);
                var pill = LotusUi.Pill($"{s.ThemeLabel(kv.Key)} {pct:F0}%", tone, fontSize: LotusUi.Fs(_state, 12.5));
                pill.Margin = new Thickness(0, 0, 6, 6);
                motifWrap.Children.Add(pill);
            }
            _statsHost.Add(Section(s.MotifAccuracyTitle, motifWrap, p));
        }

        // 4. 30-Day Forgiving Streak Calendar
        var calGrid = new Grid { ColumnSpacing = 4, RowSpacing = 4 };
        for (int c = 0; c < 10; c++) calGrid.ColumnDefinitions.Add(new ColumnDefinition(GridLength.Star));
        for (int r = 0; r < 3; r++) calGrid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
        for (int d = 29; d >= 0; d--)
        {
            string key = DateTime.Today.AddDays(-d).ToString("yyyy-MM-dd");
            bool hit = _state.TrainedDates.Contains(key);
            int idx = 29 - d;
            calGrid.Add(new BoxView
            {
                HeightRequest = 14,
                CornerRadius = 4,
                Color = hit ? p.Primary : p.SurfaceElevated,
            }, idx % 10, idx / 10);
        }
        _statsHost.Add(Section($"{s.ForgivingStreakTitle} ({_state.DailyStreak} {s.DayStreak})", new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 12,
            Content = calGrid,
        }, p));

        // 5. 16-Week Activity Heatmap (112 days)
        IReadOnlyList<IReadOnlyList<StreakHeatmapCell>> heatCols = AchievementsCatalog.Build16WeekHeatmap(_state.DailyActivityCounts);
        var heatRow = new HorizontalStackLayout { Spacing = 4 };
        foreach (IReadOnlyList<StreakHeatmapCell> weekCol in heatCols)
        {
            var weekStack = new VerticalStackLayout { Spacing = 4 };
            foreach (StreakHeatmapCell cell in weekCol)
            {
                Color cellColor = cell.Level switch
                {
                    1 => p.Emerald.WithAlpha(0.32f),
                    2 => p.Emerald.WithAlpha(0.56f),
                    3 => p.Emerald.WithAlpha(0.82f),
                    4 => p.Primary,
                    _ => p.SurfaceElevated,
                };
                weekStack.Add(new BoxView
                {
                    WidthRequest = 14,
                    HeightRequest = 14,
                    CornerRadius = 3,
                    Color = cellColor,
                });
            }
            heatRow.Add(weekStack);
        }
        _statsHost.Add(Section(s.Heatmap16WeeksTitle, new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 12,
            Content = new ScrollView
            {
                Orientation = ScrollOrientation.Horizontal,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
                Content = heatRow,
            },
        }, p));

        // 6. 12 Achievement Badges
        IReadOnlyList<AchievementBadgeInfo> badges = AchievementsCatalog.Evaluate(_state.GetAchievementSnapshot());
        int unlockedCount = badges.Count(b => b.IsUnlocked);
        var badgesGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
            RowSpacing = 8,
        };
        for (int r = 0; r < (badges.Count + 1) / 2; r++)
            badgesGrid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));

        for (int i = 0; i < badges.Count; i++)
        {
            AchievementBadgeInfo badge = badges[i];
            Color accent = Color.FromArgb(badge.AccentHex);
            var bCard = new Border
            {
                BackgroundColor = badge.IsUnlocked ? accent.WithAlpha(0.12f) : p.Surface,
                Stroke = badge.IsUnlocked ? accent.WithAlpha(0.60f) : p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = 10,
                Opacity = badge.IsUnlocked ? 1.0 : 0.62,
                Content = new VerticalStackLayout
                {
                    Spacing = 4,
                    Children =
                    {
                        new HorizontalStackLayout
                        {
                            Spacing = 6,
                            Children =
                            {
                                LotusUi.Icon(badge.IconPng, 18),
                                new Label
                                {
                                    Text = badge.Title(isAr),
                                    FontSize = LotusUi.Fs(_state, 13.5),
                                    FontAttributes = FontAttributes.Bold,
                                    TextColor = badge.IsUnlocked ? accent : p.Text,
                                    VerticalOptions = LayoutOptions.Center,
                                },
                            },
                        },
                        new Label
                        {
                            Text = badge.Description(isAr),
                            FontSize = LotusUi.Fs(_state, 12),
                            TextColor = p.TextMuted,
                            MaxLines = 2,
                            LineBreakMode = LineBreakMode.TailTruncation,
                        },
                    },
                },
            };
            badgesGrid.Add(bCard, i % 2, i / 2);
        }
        _statsHost.Add(Section($"{s.AchievementsTitle} ({unlockedCount}/{badges.Count})", badgesGrid, p));

        // Online Opening Win Rates (from linked Chess.com/Lichess account)
        var openingStats = analytics.OpeningStats;
        _statsHost.Add(new Label
        {
            Text = s.OpeningWinRatesTitle,
            FontSize = LotusUi.Fs(_state, 15.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            Margin = new Thickness(0, 4, 0, 0),
        });

        if (openingStats.Count == 0)
        {
            _statsHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 14,
                Content = new Label
                {
                    Text = isAr ? "اربط حساب Chess.com أو Lichess لعرض نسب فوزك في كل افتتاحية." : "Connect Chess.com or Lichess to compute real win rates per opening.",
                    FontSize = LotusUi.Fs(_state, 13),
                    TextColor = p.TextMuted,
                },
            });
            return;
        }

        foreach (var os in openingStats)
        {
            Color wrColor = os.WinRate >= 55 ? p.Emerald : (os.WinRate >= 45 ? p.Amber : p.Coral);
            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 10,
            };
            row.Add(new BoxView
            {
                WidthRequest = 12,
                HeightRequest = 24,
                CornerRadius = 4,
                Color = os.PlayerSide == Side.White ? Color.FromArgb("#F6F4F1") : Color.FromArgb("#1E293B"),
                VerticalOptions = LayoutOptions.Center,
            }, 0, 0);
            row.Add(new VerticalStackLayout
            {
                Spacing = 2,
                Children =
                {
                    new Label { Text = os.Name, FontSize = LotusUi.Fs(_state, 13.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, LineBreakMode = LineBreakMode.TailTruncation },
                    new Label { Text = $"{os.Eco} • {os.Wins}W / {os.Draws}D / {os.Losses}L", FontSize = LotusUi.Fs(_state, 13.5), TextColor = p.TextMuted },
                },
            }, 1, 0);
            row.Add(LotusUi.Pill($"{os.WinRate:F0}%", wrColor), 2, 0);

            _statsHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(12, 9),
                Content = row,
            });
        }
    }

    private void BuildRanksHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _ranksHost.Clear();

        var rarity = _state.RarityInfo;
        Color rarCol = Color.FromArgb(rarity.AccentHex);
        _ranksHost.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = rarCol.WithAlpha(0.65f),
            StrokeThickness = 1.4,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = new VerticalStackLayout
            {
                Spacing = 8,
                Children =
                {
                    new HorizontalStackLayout
                    {
                        Spacing = 8,
                        Children =
                        {
                            new Label { Text = s.RarityFrameTitle, FontSize = LotusUi.Fs(_state, 15), FontAttributes = FontAttributes.Bold, TextColor = p.Text, VerticalOptions = LayoutOptions.Center },
                            LotusUi.Pill(rarity.Name(isAr), rarCol, fontSize: LotusUi.Fs(_state, 12)),
                        },
                    },
                    new Label
                    {
                        Text = rarity.NextTierName(isAr) is { } nextRar
                            ? (isAr ? $"الإطار التالي ({nextRar}): مباريات {rarity.GamesCurrent}/{rarity.GamesGoal} • سلسلة {rarity.StreakCurrent}/{rarity.StreakGoal} • إتقان {rarity.MasteryCurrent}/{rarity.MasteryGoal}"
                                    : $"Next ({nextRar}): Games {rarity.GamesCurrent}/{rarity.GamesGoal} • Streak {rarity.StreakCurrent}/{rarity.StreakGoal} • Mastery {rarity.MasteryCurrent}/{rarity.MasteryGoal}")
                            : (isAr ? "أعلى إطار ندرة مفتوح بالكامل!" : "Top Rarity Frame Unlocked!"),
                        FontSize = LotusUi.Fs(_state, 13),
                        TextColor = p.TextMuted,
                    },
                    LotusUi.GradientButton(s.RankTestTitle, p, () => Navigation.PushAsync(RankTestPage.ForOpeningRankTest(_state, _sound, _voice)), height: 42, fontSize: LotusUi.Fs(_state, 14)),
                },
            },
        });

        int mastered = _state.MasteredOpeningLineIds.Count;
        var current = LotusRankCatalog.ForMasteredLines(mastered);
        var next = LotusRankCatalog.NextRank(current);

        _ranksHost.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = current.Accent.WithAlpha(0.55f),
            StrokeThickness = 1.2,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = new VerticalStackLayout
            {
                Spacing = 8,
                Children =
                {
                    new Label { Text = s.RankProgressionTitle, FontSize = LotusUi.Fs(_state, 15), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                    new Label
                    {
                        Text = next is null
                            ? (isAr ? "وصلت إلى أعلى رتبة في الافتتاحيات!" : "You reached the highest Opening Rank!")
                            : (isAr ? $"الرتبة التالية: {next.Name(true)} عند {next.RequiredLines} تفريع متقن (الحالي: {mastered})"
                                    : $"Next rank: {next.Name(false)} at {next.RequiredLines} mastered lines (Current: {mastered})"),
                        FontSize = LotusUi.Fs(_state, 14.5),
                        TextColor = p.TextMuted,
                    },
                    new ProgressBar
                    {
                        Progress = next is null ? 1.0 : Math.Clamp((double)mastered / next.RequiredLines, 0, 1),
                        ProgressColor = current.Accent,
                        BackgroundColor = p.SurfaceElevated,
                        HeightRequest = 7,
                    },
                },
            },
        });

        foreach (var rank in LotusRankCatalog.All)
        {
            bool unlocked = mastered >= rank.RequiredLines;
            bool isCurrent = rank.Index == current.Index;

            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 12,
            };
            row.Add(new Border
            {
                WidthRequest = 36,
                HeightRequest = 36,
                BackgroundColor = unlocked ? rank.Accent.WithAlpha(0.18f) : p.SurfaceElevated,
                StrokeThickness = 0,
                StrokeShape = new RoundRectangle { CornerRadius = 18 },
                Content = LotusUi.Icon(unlocked ? "ic_crown.png" : "ic_target.png", 18),
            }, 0, 0);
            row.Add(new VerticalStackLayout
            {
                Spacing = 1,
                VerticalOptions = LayoutOptions.Center,
                Children =
                {
                    new Label { Text = rank.Name(isAr), FontSize = LotusUi.Fs(_state, 14.5), FontAttributes = FontAttributes.Bold, TextColor = unlocked ? p.Text : p.TextMuted },
                    new Label { Text = isAr ? $"{rank.RequiredLines}+ تفريعات" : $"{rank.RequiredLines}+ lines", FontSize = LotusUi.Fs(_state, 13.5), TextColor = p.TextMuted },
                },
            }, 1, 0);
            if (isCurrent)
            {
                row.Add(LotusUi.Pill(isAr ? "الحالية" : "Current", rank.Accent), 2, 0);
            }
            else if (unlocked)
            {
                row.Add(LotusUi.Icon("ic_check.png", 18), 2, 0);
            }

            _ranksHost.Add(new Border
            {
                BackgroundColor = isCurrent ? rank.Accent.WithAlpha(0.10f) : p.Surface,
                Stroke = isCurrent ? rank.Accent : p.Border,
                StrokeThickness = isCurrent ? 1.5 : 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(12, 9),
                Content = row,
            });
        }
    }

    private void BuildSettingsHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _settingsHost.Clear();

        // Account + Onboarding & Placement Test shortcuts
        _settingsHost.Add(LotusUi.GradientButton(s.SwitchAccount, p, async () =>
        {
            await Navigation.PushModalAsync(new OnboardingPage(_state, _importer, isModalMode: true));
        }, height: 44, fontSize: LotusUi.Fs(_state, 14)));

        var placementBtn = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Emerald.WithAlpha(0.55f),
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            HeightRequest = 44,
            Padding = new Thickness(14, 0),
            Content = new Label
            {
                Text = s.RedoPlacementTest,
                FontSize = LotusUi.Fs(_state, 13.5),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Emerald,
                HorizontalTextAlignment = TextAlignment.Center,
                VerticalTextAlignment = TextAlignment.Center,
            },
        };
        var placementTap = new TapGestureRecognizer();
        placementTap.Tapped += async (_, _) =>
        {
            await Navigation.PushModalAsync(new OnboardingPage(_state, _importer, isModalMode: true, startAtPlacementTest: true));
        };
        placementBtn.GestureRecognizers.Add(placementTap);
        _settingsHost.Add(placementBtn);

        // Live Board & Piece Preview
        _livePreview = new MiniBoardPreviewView(_state.BoardTheme, _state.PieceStyle, size: 96);
        var previewCard = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 12,
            Content = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
                ColumnSpacing = 14,
                Children = { _livePreview },
            },
        };
        ((Grid)previewCard.Content!).Add(new VerticalStackLayout
        {
            Spacing = 3,
            VerticalOptions = LayoutOptions.Center,
            Children =
            {
                new Label { Text = s.BoardTheme, FontSize = LotusUi.Fs(_state, 14), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                new Label { Text = $"{_state.BoardTheme.Label(isAr)} • {_state.PieceStyle.Label(isAr)}", FontSize = LotusUi.Fs(_state, 14), TextColor = p.TextMuted },
            },
        }, 1, 0);
        _settingsHost.Add(previewCard);

        // Language
        var langGrid = new Grid { ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)], ColumnSpacing = 8 };
        langGrid.Add(ChoiceChip("العربية", _state.IsArabic, p, () => _state.SetArabic(true)), 0, 0);
        langGrid.Add(ChoiceChip("English", !_state.IsArabic, p, () => _state.SetArabic(false)), 1, 0);
        _settingsHost.Add(Section(s.Language, langGrid, p));

        // Theme
        var themeGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        themeGrid.Add(ChoiceChip(s.DarkTheme, _state.ThemePreference == AppThemePreference.Dark, p, () => _state.SetThemePreference(AppThemePreference.Dark)), 0, 0);
        themeGrid.Add(ChoiceChip(s.LightTheme, _state.ThemePreference == AppThemePreference.Light, p, () => _state.SetThemePreference(AppThemePreference.Light)), 1, 0);
        themeGrid.Add(ChoiceChip(s.SystemTheme, _state.ThemePreference == AppThemePreference.System, p, () => _state.SetThemePreference(AppThemePreference.System)), 2, 0);
        _settingsHost.Add(Section(s.Appearance, themeGrid, p));

        // Text & Interface Size (Normal / Large / Extra Large)
        var textSizes = Enum.GetValues<TextSizeOption>();
        var sizeGrid = new Grid { ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)], ColumnSpacing = 8 };
        for (int i = 0; i < textSizes.Length; i++)
        {
            TextSizeOption opt = textSizes[i];
            sizeGrid.Add(ChoiceChip(opt.Label(isAr), _state.TextSize == opt, p, () => _state.SetTextSize(opt)), i, 0);
        }
        _settingsHost.Add(Section(s.TextSizeLabel, sizeGrid, p));

        // External AI Coach (Optional BYOK)
        _settingsHost.Add(BuildExternalAiCard(p, s, isAr));

        // Board Colors
        var boards = Enum.GetValues<BoardThemeOption>();
        var boardGrid = new Grid { ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)], ColumnSpacing = 8, RowSpacing = 8 };
        for (int r = 0; r < (boards.Length + 1) / 2; r++) boardGrid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
        for (int i = 0; i < boards.Length; i++)
        {
            var opt = boards[i];
            boardGrid.Add(ChoiceChip(opt.Label(isAr), _state.BoardTheme == opt, p, () => _state.SetBoardTheme(opt)), i % 2, i / 2);
        }
        _settingsHost.Add(Section(s.BoardTheme, boardGrid, p));

        // Piece Style
        var pieces = new[] { PieceStyleOption.ClassicStaunton, PieceStyleOption.Chessnut };
        var pieceGrid = new Grid { ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)], ColumnSpacing = 8 };
        pieceGrid.Add(ChoiceChip(pieces[0].Label(isAr), _state.PieceStyle == pieces[0] || _state.PieceStyle == PieceStyleOption.LotusAmber, p, () => _state.SetPieceStyle(pieces[0])), 0, 0);
        pieceGrid.Add(ChoiceChip(pieces[1].Label(isAr), _state.PieceStyle == pieces[1] || _state.PieceStyle == PieceStyleOption.NeoModern, p, () => _state.SetPieceStyle(pieces[1])), 1, 0);
        _settingsHost.Add(Section(s.PieceStyle, pieceGrid, p));

        // Switches card
        var swStack = new VerticalStackLayout { Spacing = 0 };
        swStack.Add(SwitchRow(s.SoundEffects, _state.SoundEnabled, p, _state.SetSoundEnabled));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.HapticFeedback, _state.HapticsEnabled, p, _state.SetHapticsEnabled));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.ShowCoordinates, _state.ShowCoordinates, p, _state.SetShowCoordinates));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.ShowEvalBar, _state.ShowEvalBarInPlay, p, _state.SetShowEvalBarInPlay));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.PuzzleRetrySetting, _state.PuzzleRetryAfterMistake, p, _state.SetPuzzleRetryAfterMistake));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.VoiceCoachLabel, _state.VoiceCoachEnabled, p, _state.SetVoiceCoachEnabled));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.ReduceMotionLabel, _state.ReduceMotion, p, _state.SetReduceMotion));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.BlindfoldModeLabel, _state.BlindfoldTrainingEnabled, p, _state.SetBlindfoldTraining));
        swStack.Add(new BoxView { HeightRequest = 1, Color = p.Border.WithAlpha(0.7f) });
        swStack.Add(SwitchRow(s.AdaptivePuzzlesLabel, _state.AdaptivePuzzlesEnabled, p, _state.SetAdaptivePuzzlesEnabled));

        _settingsHost.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Content = swStack,
        });

        _settingsHost.Add(BuildCloudSyncCard(p, s, isAr));
        _settingsHost.Add(BuildDailyReminderCard(p, s, isAr));
        _settingsHost.Add(BuildExternalUciCard(p, s, isAr));

        // Backup Export / Import (JSON)
        var exportBtn = new Button
        {
            Text = s.ExportBackupCta,
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.Primary.WithAlpha(0.14f),
            TextColor = p.Primary,
            BorderColor = p.Primary.WithAlpha(0.55f),
            BorderWidth = 1,
            CornerRadius = 14,
            HeightRequest = 44,
        };
        exportBtn.Clicked += async (_, _) =>
        {
            try
            {
                string json = _state.ExportBackupJson();
                string path = System.IO.Path.Combine(FileSystem.CacheDirectory, $"FaresChess-backup-{DateTime.UtcNow:yyyyMMdd}.json");
                await System.IO.File.WriteAllTextAsync(path, json);
                try { await Clipboard.Default.SetTextAsync(json); } catch { }
                await Share.Default.RequestAsync(new ShareFileRequest
                {
                    Title = s.ExportBackupCta,
                    File = new ShareFile(path),
                });
            }
            catch { }
        };

        var importBtn = new Button
        {
            Text = s.ImportBackupCta,
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Text,
            BorderColor = p.Border,
            BorderWidth = 1,
            CornerRadius = 14,
            HeightRequest = 44,
        };
        importBtn.Clicked += async (_, _) =>
        {
            try
            {
                FileResult? picked = await FilePicker.Default.PickAsync(new PickOptions
                {
                    PickerTitle = s.ImportBackupCta,
                });
                if (picked is null) return;
                using var stream = await picked.OpenReadAsync();
                using var reader = new System.IO.StreamReader(stream);
                string raw = await reader.ReadToEndAsync();
                bool ok = _state.TryImportBackupJson(raw);
                await DisplayAlertAsync(
                    s.ImportBackupCta,
                    ok ? s.BackupSuccessMsg : s.BackupInvalidMsg,
                    s.Done);
                if (ok)
                    BuildStatsHost(p, s, isAr);
            }
            catch
            {
                try { await DisplayAlertAsync(s.ImportBackupCta, s.BackupInvalidMsg, s.Done); } catch { }
            }
        };

        var backupRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 10,
        };
        backupRow.Add(exportBtn, 0, 0);
        backupRow.Add(importBtn, 1, 0);
        _settingsHost.Add(backupRow);

        // Reset Stats button
        var resetBtn = new Button
        {
            Text = s.ClearProgress,
            BackgroundColor = p.Coral.WithAlpha(0.10f),
            TextColor = p.Coral,
            BorderColor = p.Coral.WithAlpha(0.6f),
            BorderWidth = 1.2,
            CornerRadius = 14,
            HeightRequest = 44,
            FontAttributes = FontAttributes.Bold,
        };
        resetBtn.Clicked += async (_, _) =>
        {
            bool ok = await DisplayAlertAsync(
                s.ClearProgress,
                isAr ? "سيتم مسح الألغاز المحلولة والنهايات وتقدم الافتتاحيات والمباريات المحفوظة. متابعة؟"
                     : "Clear solved puzzles, endgames, opening progress, and saved games?",
                s.Confirm,
                s.Cancel);
            if (ok) _state.ResetAllStats();
        };
        _settingsHost.Add(resetBtn);
    }

    private Border BuildCloudSyncCard(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        var stack = new VerticalStackLayout { Spacing = 10 };
        var hdr = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        hdr.Add(new Label
        {
            Text = isAr ? "خادم ChessMind والمزامنة السحابية" : "ChessMind Server & Cloud Sync",
            FontSize = LotusUi.Fs(_state, 15.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            VerticalOptions = LayoutOptions.Center,
        }, 0, 0);
        string badgeText = _state.SyncDirty
            ? (isAr ? "تغييرات محلية" : "Pending Sync")
            : (string.IsNullOrEmpty(_state.LastSyncUtc) ? (isAr ? "غير متزامن" : "Local") : (isAr ? "متزامن ✓" : "Synced ✓"));
        Color badgeColor = _state.SyncDirty ? p.Amber : (string.IsNullOrEmpty(_state.LastSyncUtc) ? p.TextMuted : p.Emerald);
        hdr.Add(LotusUi.Pill(badgeText, badgeColor, fontSize: LotusUi.Fs(_state, 11.5)), 1, 0);
        stack.Add(hdr);

        var urlEntry = new Entry
        {
            Text = _draftServerUrl,
            Placeholder = ChessMindApiClient.DefaultBaseUrl,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 13.5),
            Keyboard = Keyboard.Url,
        };
        urlEntry.TextChanged += (_, e) => _draftServerUrl = e.NewTextValue ?? string.Empty;
        stack.Add(WrapInput(urlEntry, p));

        var keyEntry = new Entry
        {
            Text = _draftServerKey,
            IsPassword = true,
            Placeholder = isAr ? "مفتاح X-ChessMind-Key (محفوظ في Keystore)" : "X-ChessMind-Key (stored in Keystore)",
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 13.5),
        };
        keyEntry.TextChanged += (_, e) => _draftServerKey = e.NewTextValue ?? string.Empty;
        stack.Add(WrapInput(keyEntry, p));

        var syncNowBtn = LotusUi.GradientButton(isAr ? "مزامنة الآن" : "Sync Now", p, async () =>
        {
            _state.SetServerBaseUrl(_draftServerUrl);
            if (!string.IsNullOrWhiteSpace(_draftServerKey))
                await _vault.SetServerApiKeyAsync(_draftServerKey);
            var (ok, msg) = await _state.SyncNowAsync(_apiClient, _vault);
            _cloudStatusMsg = msg;
            _cloudStatusColor = ok ? p.Emerald : p.Coral;
            MainThread.BeginInvokeOnMainThread(() => BuildSettingsHost(_state.Palette, _state.Strings, _state.IsArabic));
        }, height: 44, fontSize: LotusUi.Fs(_state, 14));

        var testBtn = new Button
        {
            Text = isAr ? "فحص الخادم" : "Check Health",
            FontSize = LotusUi.Fs(_state, 13.5),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Primary,
            BorderColor = p.Primary.WithAlpha(0.55f),
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 42,
        };
        testBtn.Clicked += async (_, _) =>
        {
            _state.SetServerBaseUrl(_draftServerUrl);
            string key = string.IsNullOrWhiteSpace(_draftServerKey)
                ? await _vault.GetServerApiKeyAsync()
                : _draftServerKey.Trim();
            if (!string.IsNullOrWhiteSpace(_draftServerKey))
                await _vault.SetServerApiKeyAsync(key);
            _apiClient.Configure(_state.ServerBaseUrl, key);
            var health = await _apiClient.GetHealthAsync();
            if (health.Success && health.Data is { } h)
            {
                _cloudStatusMsg = isAr
                    ? $"✓ متصل: {h.StockfishVersion} • {h.PuzzlesCount:N0} لغز • {h.OpeningsCount:N0} افتتاح"
                    : $"✓ Online: {h.StockfishVersion} • {h.PuzzlesCount:N0} puzzles • {h.OpeningsCount:N0} openings";
                _cloudStatusColor = p.Emerald;
            }
            else
            {
                _cloudStatusMsg = isAr ? "غير متصل — يعمل التطبيق بالكامل محلياً." : "Offline — using local Stockfish & databases.";
                _cloudStatusColor = p.Amber;
            }
            MainThread.BeginInvokeOnMainThread(() => BuildSettingsHost(_state.Palette, _state.Strings, _state.IsArabic));
        };

        var btnRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        btnRow.Add(syncNowBtn, 0, 0);
        btnRow.Add(testBtn, 1, 0);
        stack.Add(btnRow);

        if (!string.IsNullOrWhiteSpace(_cloudStatusMsg))
        {
            stack.Add(new Label
            {
                Text = _cloudStatusMsg,
                FontSize = LotusUi.Fs(_state, 12.5),
                TextColor = _cloudStatusColor ?? p.TextMuted,
                LineBreakMode = LineBreakMode.WordWrap,
            });
        }
        else if (!string.IsNullOrEmpty(_state.LastSyncUtc))
        {
            stack.Add(new Label
            {
                Text = isAr ? $"آخر مزامنة: {_state.LastSyncUtc}" : $"Last sync: {_state.LastSyncUtc}",
                FontSize = LotusUi.Fs(_state, 12),
                TextColor = p.TextMuted,
            });
        }

        return new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = stack,
        };
    }

    private Border BuildDailyReminderCard(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        var stack = new VerticalStackLayout { Spacing = 10 };
        stack.Add(new Label
        {
            Text = s.DailyReminderTitle,
            FontSize = LotusUi.Fs(_state, 15.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
        });
        stack.Add(new Label
        {
            Text = s.DailyReminderSub,
            FontSize = LotusUi.Fs(_state, 12.5),
            TextColor = p.TextMuted,
        });

        var toggle = new Switch
        {
            IsToggled = _state.DailyReminderEnabled,
            OnColor = p.Primary,
            ThumbColor = Colors.White,
        };
        toggle.Toggled += async (_, e) =>
        {
            try
            {
                if (e.Value)
                {
                    bool granted = await _reminder.EnableDailyReminderAsync(_state.DailyReminderHour, 0, _state.IsArabic);
                    _state.SetDailyReminderSettings(granted, _state.DailyReminderHour);
                    _reminderStatusMsg = granted
                        ? (isAr ? $"✓ مفعّل الساعة {_state.DailyReminderHour:00}:00" : $"✓ Scheduled daily at {_state.DailyReminderHour:00}:00")
                        : (isAr ? "يرجى منح صلاحية الإشعارات." : "Notification permission denied.");
                    if (!granted) toggle.IsToggled = false;
                }
                else
                {
                    await _reminder.DisableDailyReminderAsync();
                    _state.SetDailyReminderSettings(false, _state.DailyReminderHour);
                    _reminderStatusMsg = isAr ? "تم إيقاف التذكير اليومي." : "Daily reminder disabled.";
                }
                BuildSettingsHost(p, s, isAr);
            }
            catch { }
        };

        var headerRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
        };
        headerRow.Add(new Label
        {
            Text = s.ReminderTimeLabel,
            FontSize = LotusUi.Fs(_state, 13.5),
            TextColor = p.Text,
            VerticalOptions = LayoutOptions.Center,
        }, 0, 0);
        headerRow.Add(toggle, 1, 0);
        stack.Add(headerRow);

        var hoursGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };
        int[] hours = [18, 20, 21];
        for (int i = 0; i < hours.Length; i++)
        {
            int h = hours[i];
            hoursGrid.Add(ChoiceChip($"{h:00}:00", _state.DailyReminderHour == h, p, () =>
            {
                _ = Task.Run(async () =>
                {
                    try
                    {
                        if (_state.DailyReminderEnabled)
                            await _reminder.EnableDailyReminderAsync(h, 0, _state.IsArabic);
                    }
                    catch { }
                });
                _state.SetDailyReminderSettings(_state.DailyReminderEnabled, h);
                BuildSettingsHost(p, s, isAr);
            }), i, 0);
        }
        stack.Add(hoursGrid);

        var testBtn = new Button
        {
            Text = s.SendTestNotificationCta,
            FontSize = LotusUi.Fs(_state, 13.5),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Primary,
            BorderColor = p.Primary.WithAlpha(0.5f),
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 40,
        };
        testBtn.Clicked += async (_, _) =>
        {
            try
            {
                bool ok = await _reminder.SendTestNotificationAsync(_state.IsArabic);
                _reminderStatusMsg = ok
                    ? (isAr ? "✓ تم إرسال الإشعار التجريبي!" : "✓ Test notification triggered!")
                    : (isAr ? "تعذر إرسال الإشعار (افحص الصلاحيات)." : "Notification unavailable or permission missing.");
                BuildSettingsHost(p, s, isAr);
            }
            catch { }
        };
        stack.Add(testBtn);

        if (!string.IsNullOrWhiteSpace(_reminderStatusMsg))
        {
            stack.Add(new Label
            {
                Text = _reminderStatusMsg,
                FontSize = LotusUi.Fs(_state, 12.5),
                TextColor = p.Emerald,
            });
        }

        return new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = stack,
        };
    }

    private Border BuildExternalUciCard(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        var stack = new VerticalStackLayout { Spacing = 10 };
        var topRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        topRow.Add(new Label
        {
            Text = s.ExternalEngineSectionTitle,
            FontSize = LotusUi.Fs(_state, 15.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            VerticalOptions = LayoutOptions.Center,
        }, 0, 0);
        topRow.Add(LotusUi.Pill(_engine.EngineDisplayName, _engine.IsExternalUciActive ? p.Emerald : p.Primary, fontSize: LotusUi.Fs(_state, 11.5)), 1, 0);
        stack.Add(topRow);

        var pathEntry = new Entry
        {
            Text = _draftUciPath,
            Placeholder = s.ExternalEnginePathPlaceholder,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            BackgroundColor = p.SurfaceElevated,
            FontSize = LotusUi.Fs(_state, 13.5),
        };
        pathEntry.TextChanged += (_, e) => _draftUciPath = e.NewTextValue ?? string.Empty;
        stack.Add(pathEntry);

        var threadsGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 6,
        };
        threadsGrid.Add(new Label
        {
            Text = s.EngineThreadsLabel,
            FontSize = LotusUi.Fs(_state, 13),
            TextColor = p.TextMuted,
            VerticalOptions = LayoutOptions.Center,
        }, 0, 0);
        int[] tCounts = [1, 2, 4];
        for (int i = 0; i < tCounts.Length; i++)
        {
            int tc = tCounts[i];
            threadsGrid.Add(ChoiceChip($"{tc}T", _draftUciThreads == tc, p, () =>
            {
                _draftUciThreads = tc;
                BuildSettingsHost(p, s, isAr);
            }), i + 1, 0);
        }
        stack.Add(threadsGrid);

        var pickBtn = new Button
        {
            Text = s.PickEngineBinaryCta,
            FontSize = LotusUi.Fs(_state, 13.5),
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Text,
            BorderColor = p.Border,
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 40,
        };
        pickBtn.Clicked += async (_, _) =>
        {
            try
            {
                FileResult? picked = await FilePicker.Default.PickAsync(new PickOptions { PickerTitle = s.PickEngineBinaryCta });
                if (picked is null) return;
                _draftUciPath = picked.FullPath;
                BuildSettingsHost(p, s, isAr);
            }
            catch { }
        };

        var testConnectBtn = new Button
        {
            Text = _engine.IsExternalUciActive ? (isAr ? "فصل / استخدام المدمج" : "Detach External") : s.TestEngineCta,
            FontSize = LotusUi.Fs(_state, 13.5),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.Primary.WithAlpha(0.16f),
            TextColor = p.Primary,
            BorderColor = p.Primary.WithAlpha(0.55f),
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 40,
        };
        testConnectBtn.Clicked += async (_, _) =>
        {
            try
            {
                if (_engine.IsExternalUciActive)
                {
                    _engine.DetachExternalUciBackend();
                    _draftUciEnabled = false;
                    _state.SetExternalUciSettings(_draftUciPath, false, _draftUciThreads);
                    _uciStatusMsg = isAr ? "تم التحويل للمحرك المدمج v4." : "Switched back to built-in v4 engine.";
                    _uciStatusColor = p.TextMuted;
                    BuildSettingsHost(p, s, isAr);
                    return;
                }

                string path = _draftUciPath.Trim();
                var (ok, msg) = await UciProcessEngine.VerifyHandshakeAsync(path, _draftUciThreads);
                if (!ok)
                {
                    _uciStatusMsg = $"✗ {msg}";
                    _uciStatusColor = p.Coral;
                    BuildSettingsHost(p, s, isAr);
                    return;
                }

                var backend = new UciProcessEngine(path, _draftUciThreads);
                await backend.StartAndHandshakeAsync();
                _engine.AttachExternalUciBackend(backend);
                _draftUciEnabled = true;
                _state.SetExternalUciSettings(path, true, _draftUciThreads);
                _uciStatusMsg = $"✓ {backend.EngineName}";
                _uciStatusColor = p.Emerald;
                BuildSettingsHost(p, s, isAr);
            }
            catch (Exception ex)
            {
                _uciStatusMsg = $"✗ {ex.Message}";
                _uciStatusColor = p.Coral;
                BuildSettingsHost(p, s, isAr);
            }
        };

        var actionsGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        actionsGrid.Add(pickBtn, 0, 0);
        actionsGrid.Add(testConnectBtn, 1, 0);
        stack.Add(actionsGrid);

        if (!string.IsNullOrWhiteSpace(_uciStatusMsg))
        {
            stack.Add(new Label
            {
                Text = _uciStatusMsg,
                FontSize = LotusUi.Fs(_state, 12.5),
                TextColor = _uciStatusColor ?? p.TextMuted,
            });
        }

        return new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = stack,
        };
    }

    private Border BuildExternalAiCard(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        var providers = new[]
        {
            (ExternalAiProvider.None, isAr ? "مغلق" : "Off"),
            (ExternalAiProvider.Gemini, "Gemini"),
            (ExternalAiProvider.OpenAI, "OpenAI"),
            (ExternalAiProvider.Claude, "Claude"),
            (ExternalAiProvider.CustomOpenAiCompatible, "Custom/Groq"),
        };

        var provWrap = new FlexLayout { Wrap = Microsoft.Maui.Layouts.FlexWrap.Wrap, Direction = Microsoft.Maui.Layouts.FlexDirection.Row };
        foreach (var (prov, label) in providers)
        {
            bool sel = _draftProvider == prov;
            var chip = ChoiceChip(label, sel, p, () =>
            {
                _draftProvider = prov;
                if (string.IsNullOrWhiteSpace(_draftModel) ||
                    providers.Any(x => ExternalAiCoachService.DefaultModelFor(x.Item1) == _draftModel))
                {
                    _draftModel = ExternalAiCoachService.DefaultModelFor(prov);
                }
                BuildSettingsHost(_state.Palette, _state.Strings, _state.IsArabic);
            });
            chip.Margin = new Thickness(0, 0, 8, 8);
            provWrap.Add(chip);
        }

        var keyEntry = new Entry
        {
            Placeholder = _state.HasAiKey
                ? (isAr ? "•••••••• (مفتاح محفوظ — اكتب مفتاحاً جديداً لاستبداله)" : "•••••••• (Key saved — type new to replace)")
                : (isAr ? "ألصق مفتاح API هنا (اختياري)..." : "Paste API Key here (optional)..."),
            Text = _draftApiKey,
            IsPassword = true,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 14),
        };
        keyEntry.TextChanged += (_, e) => _draftApiKey = e.NewTextValue ?? string.Empty;

        var modelEntry = new Entry
        {
            Placeholder = isAr ? $"الموديل (الافتراضي: {ExternalAiCoachService.DefaultModelFor(_draftProvider)})" : $"Model (default: {ExternalAiCoachService.DefaultModelFor(_draftProvider)})",
            Text = _draftModel,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 14),
        };
        modelEntry.TextChanged += (_, e) => _draftModel = e.NewTextValue ?? string.Empty;

        var endpointEntry = new Entry
        {
            Placeholder = "https://api.groq.com/openai/v1/chat/completions",
            Text = _draftEndpoint,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 13.5),
        };
        endpointEntry.TextChanged += (_, e) => _draftEndpoint = e.NewTextValue ?? string.Empty;

        var statusLbl = new Label
        {
            Text = _aiStatusMsg,
            FontSize = LotusUi.Fs(_state, 13),
            TextColor = _aiStatusColor ?? p.TextMuted,
            IsVisible = !string.IsNullOrWhiteSpace(_aiStatusMsg),
        };

        var saveBtn = LotusUi.GradientButton(s.SaveAiKeyCta, p, async () =>
        {
            string keyToSave = string.IsNullOrWhiteSpace(_draftApiKey)
                ? await _vault.GetApiKeyAsync()
                : _draftApiKey.Trim();
            if (_draftProvider == ExternalAiProvider.None)
                keyToSave = string.Empty;

            await _vault.SetApiKeyAsync(keyToSave);
            _state.SetExternalAiSettings(_draftProvider, _draftModel, _draftEndpoint, !string.IsNullOrEmpty(keyToSave));
            _aiStatusMsg = isAr ? "تم حفظ إعدادات المدرب الذكي بأمان ✓" : "AI Coach settings saved securely ✓";
            _aiStatusColor = p.Emerald;
            BuildSettingsHost(_state.Palette, _state.Strings, _state.IsArabic);
        }, height: 46, fontSize: LotusUi.Fs(_state, 14));

        var testBtn = new Button
        {
            Text = s.TestAiConnectionCta,
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Primary,
            BorderColor = p.Primary.WithAlpha(0.55f),
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 46,
            FontSize = LotusUi.Fs(_state, 13.5),
            FontAttributes = FontAttributes.Bold,
        };
        testBtn.Clicked += async (_, _) =>
        {
            testBtn.IsEnabled = false;
            string key = string.IsNullOrWhiteSpace(_draftApiKey)
                ? await _vault.GetApiKeyAsync()
                : _draftApiKey.Trim();
            var cfg = new ExternalAiConfig(_draftProvider, key, _draftModel, _draftEndpoint);
            ExternalAiReply reply = await _aiCoach.TestConnectionAsync(cfg, isAr);
            _aiStatusMsg = reply.Success ? $"✓ {reply.Text}" : (reply.ErrorMessage ?? "Error");
            _aiStatusColor = reply.Success ? p.Emerald : p.Coral;
            BuildSettingsHost(_state.Palette, _state.Strings, _state.IsArabic);
        };

        var clearBtn = new Button
        {
            Text = s.ClearAiKeyCta,
            BackgroundColor = p.Coral.WithAlpha(0.12f),
            TextColor = p.Coral,
            BorderColor = p.Coral.WithAlpha(0.5f),
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 46,
            FontSize = LotusUi.Fs(_state, 13.5),
        };
        clearBtn.Clicked += async (_, _) =>
        {
            _draftApiKey = string.Empty;
            _draftProvider = ExternalAiProvider.None;
            await _vault.ClearApiKeyAsync();
            _state.SetExternalAiSettings(ExternalAiProvider.None, string.Empty, string.Empty, hasKey: false);
            _aiStatusMsg = isAr ? "تم مسح المفتاح من الجهاز." : "API key removed.";
            _aiStatusColor = p.TextMuted;
            BuildSettingsHost(_state.Palette, _state.Strings, _state.IsArabic);
        };

        var btnRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        btnRow.Add(testBtn, 0, 0);
        btnRow.Add(clearBtn, 1, 0);

        var fields = new VerticalStackLayout
        {
            Spacing = 10,
            Children =
            {
                new HorizontalStackLayout
                {
                    Spacing = 8,
                    Children =
                    {
                        LotusUi.Icon("ic_coach.png", 22),
                        new Label
                        {
                            Text = s.ExternalAiSectionTitle,
                            FontSize = LotusUi.Fs(_state, 16),
                            FontAttributes = FontAttributes.Bold,
                            TextColor = p.Text,
                        },
                    },
                },
                new Label
                {
                    Text = s.ExternalAiSectionSub,
                    FontSize = LotusUi.Fs(_state, 13),
                    LineHeight = 1.32,
                    TextColor = p.TextMuted,
                },
                provWrap,
            },
        };

        if (_draftProvider != ExternalAiProvider.None)
        {
            fields.Add(WrapInput(keyEntry, p));
            fields.Add(WrapInput(modelEntry, p));
            if (_draftProvider == ExternalAiProvider.CustomOpenAiCompatible)
                fields.Add(WrapInput(endpointEntry, p));
            fields.Add(statusLbl);
            fields.Add(saveBtn);
            fields.Add(btnRow);
        }
        else if (!string.IsNullOrWhiteSpace(_aiStatusMsg))
        {
            fields.Add(statusLbl);
        }

        return new Border
        {
            BackgroundColor = p.Surface,
            Stroke = _state.HasAiKey ? p.Emerald.WithAlpha(0.55f) : p.Border,
            StrokeThickness = 1.2,
            StrokeShape = new RoundRectangle { CornerRadius = 18 },
            Padding = 16,
            Content = fields,
        };
    }

    private static Border WrapInput(Entry entry, LotusPalette p) => new()
    {
        BackgroundColor = p.SurfaceElevated,
        Stroke = p.Border,
        StrokeThickness = 1,
        StrokeShape = new RoundRectangle { CornerRadius = 12 },
        Padding = new Thickness(12, 4),
        Content = entry,
    };

    private Border MetricBox(string label, string value, Color accent, LotusPalette p) => new()
    {
        BackgroundColor = p.Surface,
        Stroke = p.Border,
        StrokeThickness = 1,
        StrokeShape = new RoundRectangle { CornerRadius = 14 },
        Padding = new Thickness(14, 12),
        Content = new VerticalStackLayout
        {
            Spacing = 3,
            Children =
            {
                new Label { Text = value, FontSize = LotusUi.Fs(_state, 19.5), FontAttributes = FontAttributes.Bold, TextColor = accent },
                new Label { Text = label, FontSize = LotusUi.Fs(_state, 13), TextColor = p.TextMuted },
            },
        },
    };

    private View Section(string title, View body, LotusPalette p) => new VerticalStackLayout
    {
        Spacing = 7,
        Children =
        {
            new Label { Text = title, FontSize = LotusUi.Fs(_state, 14), FontAttributes = FontAttributes.Bold, TextColor = p.TextMuted },
            body,
        },
    };

    private Border ChoiceChip(string label, bool selected, LotusPalette p, Action onTap)
    {
        var border = new Border
        {
            BackgroundColor = selected ? p.Primary.WithAlpha(0.15f) : p.Surface,
            Stroke = selected ? p.Primary : p.Border,
            StrokeThickness = selected ? 1.8 : 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(12, 12),
            Content = new Label
            {
                Text = label,
                FontSize = LotusUi.Fs(_state, 13.5),
                FontAttributes = selected ? FontAttributes.Bold : FontAttributes.None,
                TextColor = selected ? p.Primary : p.Text,
                HorizontalTextAlignment = TextAlignment.Center,
            },
        };
        AddTap(border, onTap);
        return border;
    }

    private View SwitchRow(string title, bool val, LotusPalette p, Action<bool> onChanged)
    {
        var row = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 12,
            Padding = new Thickness(14, 12),
        };
        row.Add(new Label { Text = title, FontSize = LotusUi.Fs(_state, 14.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, VerticalOptions = LayoutOptions.Center }, 0, 0);
        var sw = new Switch { IsToggled = val, OnColor = p.Primary, ThumbColor = Colors.White, VerticalOptions = LayoutOptions.Center };
        sw.Toggled += (_, e) => onChanged(e.Value);
        row.Add(sw, 1, 0);
        return row;
    }

    private static void AddTap(View v, Action action)
    {
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => action();
        v.GestureRecognizers.Add(tap);
    }
}
