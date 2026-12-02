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

public sealed class GamesPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ChessAiEngine _engine;
    private readonly OnlineGameImporter _importer;
    private readonly LichessCloudService _cloud;
    private readonly MauiSoundService _sound;
    private readonly ExternalAiCoachService _aiCoach;
    private readonly AiKeyVaultService _vault;
    private readonly TourneyRadarService _tourney;
    private readonly MauiVoiceCoachService _voice;
    private readonly ChessMindApiClient? _api;

    private int _tab; // 0 = Online, 1 = Saved, 2 = Classic & PGN, 3 = Tournaments
    private string _timeFilter = "all"; // all, bullet, blitz, rapid
    private string _resultFilter = "all"; // all, won, lost, draw
    private bool _sortByHighestElo;
    private string _tourneyQuery = string.Empty;
    private IReadOnlyList<ChessTournamentInfo> _tournaments = Array.Empty<ChessTournamentInfo>();
    private bool _tournamentsLoaded;
    private string _pgnInput = SampleGamesData.DefaultSamplePgn;
    private bool _isRefreshing;
    private int _renderedSettingsVer = -1;
    private int _renderedStatsVer = -1;
    private bool _subscribed;

    private readonly Border _onlineTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _onlineLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _savedTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _savedLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _pgnTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _pgnLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _tourneyTab = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _tourneyLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private Border _segBorder = new();

    private readonly VerticalStackLayout _onlineHost = new() { Spacing = 10 };
    private readonly VerticalStackLayout _savedHost = new() { Spacing = 10 };
    private readonly VerticalStackLayout _pgnHost = new() { Spacing = 10 };
    private readonly VerticalStackLayout _tourneyHost = new() { Spacing = 10 };

    public GamesPage(
        AppStateService state,
        ChessAiEngine engine,
        OnlineGameImporter importer,
        LichessCloudService cloud,
        MauiSoundService sound,
        ExternalAiCoachService aiCoach,
        AiKeyVaultService vault,
        TourneyRadarService tourney,
        MauiVoiceCoachService voice,
        ChessMindApiClient? apiClient = null)
    {
        _state = state;
        _engine = engine;
        _importer = importer;
        _cloud = cloud;
        _sound = sound;
        _aiCoach = aiCoach;
        _vault = vault;
        _tourney = tourney;
        _voice = voice;
        _api = apiClient;

        Shell.SetNavBarIsVisible(this, false);
        SafeAreaEdges = SafeAreaEdges.All;

        _onlineTab.Content = _onlineLbl;
        _savedTab.Content = _savedLbl;
        _pgnTab.Content = _pgnLbl;
        _tourneyTab.Content = _tourneyLbl;
        AddTap(_onlineTab, () => SwitchTab(0));
        AddTap(_savedTab, () => SwitchTab(1));
        AddTap(_pgnTab, () => SwitchTab(2));
        AddTap(_tourneyTab, () => SwitchTab(3));

        var segGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 4,
            Padding = 4,
        };
        segGrid.Add(_onlineTab, 0, 0);
        segGrid.Add(_savedTab, 1, 0);
        segGrid.Add(_pgnTab, 2, 0);
        segGrid.Add(_tourneyTab, 3, 0);
        _segBorder = new Border { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 13 }, Content = segGrid };

        var root = new VerticalStackLayout { Spacing = 14 };
        root.Add(BuildTitleBar());
        root.Add(_segBorder);
        root.Add(_onlineHost);
        root.Add(_savedHost);
        root.Add(_pgnHost);
        root.Add(_tourneyHost);

        Content = new Microsoft.Maui.Controls.ScrollView
        {
            Content = LotusUi.ConstrainColumn(root),
            VerticalScrollBarVisibility = ScrollBarVisibility.Default,
        };

        Subscribe();
        ConsumePendingReview();
        RefreshAll(force: true);
    }

    private readonly Label _pageTitle = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
    private readonly Border _refreshPill = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(10, 6) };

    private View BuildTitleBar()
    {
        var row = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        row.Add(_pageTitle, 0, 0);
        _refreshPill.Content = LotusUi.Icon("ic_refresh.png", 18);
        AddTap(_refreshPill, () => _ = RefreshOnlineGamesAsync());
        row.Add(_refreshPill, 1, 0);
        return row;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
        ConsumePendingReview();
        RefreshAll(force: false);
    }

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnChanged;
        _state.StatsChanged += OnChanged;
        _state.ReviewRequested += OnReviewRequested;
        _subscribed = true;
    }

    private void OnChanged() => MainThread.BeginInvokeOnMainThread(() => RefreshAll(force: false));

    private void OnReviewRequested() => MainThread.BeginInvokeOnMainThread(ConsumePendingReview);

    private void ConsumePendingReview()
    {
        if (_state.PendingReviewPgn is { } pgn)
        {
            _state.PendingReviewPgn = null;
            _ = Navigation.PushAsync(new GameAnalysisPage(_state, _engine, pgn, _cloud, _sound, _aiCoach, _vault, _voice, _api));
        }
    }

    private void SwitchTab(int tab)
    {
        if (_tab == tab) return;
        _tab = tab;
        UpdateTabVisibility();
        if (tab == 3 && !_tournamentsLoaded)
            _ = LoadTournamentsAsync();
    }

    private void RefreshAll(bool force)
    {
        bool dirty = force || _renderedSettingsVer != _state.SettingsVersion || _renderedStatsVer != _state.StatsVersion;
        if (!dirty) return;

        _renderedSettingsVer = _state.SettingsVersion;
        _renderedStatsVer = _state.StatsVersion;

        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.NavGames;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _pageTitle.Text = s.NavGames;
        _pageTitle.TextColor = p.Text;
        _pageTitle.FontSize = LotusUi.Fs(_state, 22);
        _onlineLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _savedLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _pgnLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _tourneyLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _refreshPill.BackgroundColor = p.Surface;
        _refreshPill.Stroke = p.Border;

        RebuildOnlineHost(p, s, isAr);
        RebuildSavedHost(p, s, isAr);
        RebuildPgnHost(p, s, isAr);
        RebuildTourneyHost(p, s, isAr);
        UpdateTabVisibility();
    }

    private void UpdateTabVisibility()
    {
        var p = _state.Palette;
        var s = _state.Strings;

        _segBorder.BackgroundColor = p.Surface;
        _segBorder.Stroke = p.Border;

        StyleSeg(_onlineTab, _onlineLbl, s.GamesOnlineTab, _tab == 0, p);
        StyleSeg(_savedTab, _savedLbl, s.GamesSavedTab, _tab == 1, p);
        StyleSeg(_pgnTab, _pgnLbl, s.GamesPgnTab, _tab == 2, p);
        StyleSeg(_tourneyTab, _tourneyLbl, s.GamesTournamentsTab, _tab == 3, p);

        _onlineHost.IsVisible = _tab == 0;
        _savedHost.IsVisible = _tab == 1;
        _pgnHost.IsVisible = _tab == 2;
        _tourneyHost.IsVisible = _tab == 3;
        _refreshPill.IsVisible = _tab == 0 && !string.IsNullOrEmpty(_state.ActiveOnlineUsername);
    }

    private static void StyleSeg(Border btn, Label lbl, string text, bool active, LotusPalette p)
    {
        lbl.Text = text;
        lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
        lbl.TextColor = active ? p.OnPrimary : p.TextMuted;
        btn.BackgroundColor = active ? p.Primary : Colors.Transparent;
    }

    private void RebuildOnlineHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _onlineHost.Clear();

        if (string.IsNullOrEmpty(_state.ActiveOnlineUsername))
        {
            var card = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Primary.WithAlpha(0.45f),
                StrokeThickness = 1.2,
                StrokeShape = new RoundRectangle { CornerRadius = 18 },
                Padding = 16,
                Content = new VerticalStackLayout
                {
                    Spacing = 12,
                    Children =
                    {
                        new HorizontalStackLayout
                        {
                            Spacing = 10,
                            Children =
                            {
                                LotusUi.Icon("ic_account.png", 26),
                                new Label { Text = s.ConnectAccountCta, FontSize = LotusUi.Fs(_state, 16.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, VerticalOptions = LayoutOptions.Center },
                            },
                        },
                        new Label { Text = s.ConnectAccountDesc, FontSize = LotusUi.Fs(_state, 14), TextColor = p.TextMuted },
                        LotusUi.GradientButton(s.ConnectAndAnalyze, p, async () =>
                        {
                            await Navigation.PushModalAsync(new OnboardingPage(_state, _importer, isModalMode: true));
                        }, height: 48, fontSize: LotusUi.Fs(_state, 14.5)),
                    },
                },
            };
            _onlineHost.Add(card);

            var analyzerBtn = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Sky.WithAlpha(0.45f),
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(14, 12),
                Content = new HorizontalStackLayout
                {
                    Spacing = 10,
                    Children =
                    {
                        LotusUi.Icon("ic_why.png", 22),
                        new Label
                        {
                            Text = $"{s.PositionAnalyzerTitle} — {s.PositionAnalyzerSub}",
                            FontSize = LotusUi.Fs(_state, 13.5),
                            FontAttributes = FontAttributes.Bold,
                            TextColor = p.Sky,
                            LineBreakMode = LineBreakMode.WordWrap,
                        },
                    },
                },
            };
            AddTap(analyzerBtn, async () => await Navigation.PushAsync(new PositionAnalyzerPage(_state, _engine, _cloud, _aiCoach, _vault, _sound, voiceCoach: _voice)));
            _onlineHost.Add(analyzerBtn);
            return;
        }

        // Highlights horizontal strip
        var analytics = _state.OnlineAnalytics;
        if (analytics.Highlights.Count > 0)
        {
            _onlineHost.Add(new Label { Text = s.HighlightsTitle, FontSize = LotusUi.Fs(_state, 15), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
            var hStack = new HorizontalStackLayout { Spacing = 10 };
            foreach (var hl in analytics.Highlights)
            {
                var hCard = new Border
                {
                    WidthRequest = 240,
                    BackgroundColor = p.Surface,
                    Stroke = p.Primary.WithAlpha(0.4f),
                    StrokeThickness = 1,
                    StrokeShape = new RoundRectangle { CornerRadius = 14 },
                    Padding = 12,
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
                                    LotusUi.Icon(hl.Kind == "best_win" ? "ic_trophy.png" : "ic_spark.png", 16),
                                    new Label { Text = isAr ? hl.TitleAr : hl.TitleEn, FontSize = LotusUi.Fs(_state, 13), FontAttributes = FontAttributes.Bold, TextColor = p.Primary },
                                },
                            },
                            new Label { Text = isAr ? hl.SubtitleAr : hl.SubtitleEn, FontSize = LotusUi.Fs(_state, 13.5), TextColor = p.TextMuted, LineBreakMode = LineBreakMode.TailTruncation },
                        },
                    },
                };
                AddTap(hCard, async () => await Navigation.PushAsync(new GameAnalysisPage(_state, _engine, hl.Pgn, _cloud, _sound, _aiCoach, _vault, _voice, _api)));
                hStack.Add(hCard);
            }
            _onlineHost.Add(new Microsoft.Maui.Controls.ScrollView
            {
                Orientation = ScrollOrientation.Horizontal,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
                Content = hStack,
            });
        }

        // Pro Filter Chips Strip (Time Control + Result + Sort)
        var filtersRow = new HorizontalStackLayout { Spacing = 6 };
        foreach (string tf in new[] { "all", "bullet", "blitz", "rapid" })
        {
            string lbl = tf == "all" ? s.AllThemes : char.ToUpperInvariant(tf[0]) + tf[1..];
            bool active = _timeFilter == tf;
            var chip = LotusUi.Pill(lbl, active ? p.Primary : p.TextMuted, fontSize: LotusUi.Fs(_state, 12.5));
            AddTap(chip, () => { _timeFilter = tf; RebuildOnlineHost(_state.Palette, _state.Strings, _state.IsArabic); });
            filtersRow.Add(chip);
        }
        foreach (string rf in new[] { "won", "lost", "draw" })
        {
            string lbl = rf switch { "won" => (isAr ? "فوز" : "Won"), "lost" => (isAr ? "خسارة" : "Lost"), _ => (isAr ? "تعادل" : "Draw") };
            bool active = _resultFilter == rf;
            var chip = LotusUi.Pill(lbl, active ? p.Emerald : p.TextMuted, fontSize: LotusUi.Fs(_state, 12.5));
            AddTap(chip, () => { _resultFilter = active ? "all" : rf; RebuildOnlineHost(_state.Palette, _state.Strings, _state.IsArabic); });
            filtersRow.Add(chip);
        }
        var sortChip = LotusUi.Pill(isAr ? (_sortByHighestElo ? "أعلى Elo ✓" : "الأحدث") : (_sortByHighestElo ? "Top Elo ✓" : "Latest"), _sortByHighestElo ? p.Amber : p.Sky, fontSize: LotusUi.Fs(_state, 12.5));
        AddTap(sortChip, () => { _sortByHighestElo = !_sortByHighestElo; RebuildOnlineHost(_state.Palette, _state.Strings, _state.IsArabic); });
        filtersRow.Add(sortChip);
        _onlineHost.Add(new Microsoft.Maui.Controls.ScrollView { Orientation = ScrollOrientation.Horizontal, HorizontalScrollBarVisibility = ScrollBarVisibility.Never, Content = filtersRow });

        IEnumerable<ImportedOnlineGame> filteredGames = _state.CachedOnlineGames;
        if (_timeFilter != "all")
            filteredGames = filteredGames.Where(g => string.Equals(g.TimeClass, _timeFilter, StringComparison.OrdinalIgnoreCase));
        if (_resultFilter != "all")
        {
            filteredGames = filteredGames.Where(g =>
            {
                bool uw = string.Equals(g.White, _state.ActiveOnlineUsername, StringComparison.OrdinalIgnoreCase);
                bool won = (uw && g.Result == "1-0") || (!uw && g.Result == "0-1");
                bool draw = g.Result == "1/2-1/2";
                bool lost = !won && !draw;
                return _resultFilter switch { "won" => won, "lost" => lost, _ => draw };
            });
        }
        if (_sortByHighestElo)
        {
            filteredGames = filteredGames.OrderByDescending(g =>
            {
                bool uw = string.Equals(g.White, _state.ActiveOnlineUsername, StringComparison.OrdinalIgnoreCase);
                return (uw ? g.BlackRating : g.WhiteRating) ?? 0;
            });
        }

        // Online games list
        foreach (var g in filteredGames)
        {
            bool userIsWhite = string.Equals(g.White, _state.ActiveOnlineUsername, StringComparison.OrdinalIgnoreCase);
            bool userWon = (userIsWhite && g.Result == "1-0") || (!userIsWhite && g.Result == "0-1");
            bool isDraw = g.Result == "1/2-1/2";
            Color dotColor = userWon ? p.Emerald : (isDraw ? p.Amber : p.Coral);

            string wRating = g.WhiteRating is { } wr ? $" ({wr})" : "";
            string bRating = g.BlackRating is { } br ? $" ({br})" : "";
            string opening = !string.IsNullOrWhiteSpace(g.OpeningName) ? g.OpeningName : (!string.IsNullOrWhiteSpace(g.Eco) ? $"ECO {g.Eco}" : g.TimeClass);

            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 10,
            };
            row.Add(new BoxView
            {
                WidthRequest = 10,
                HeightRequest = 36,
                CornerRadius = 5,
                Color = dotColor,
                VerticalOptions = LayoutOptions.Center,
            }, 0, 0);
            row.Add(new VerticalStackLayout
            {
                Spacing = 2,
                Children =
                {
                    new Label { Text = $"{g.White}{wRating} vs {g.Black}{bRating}", FontSize = LotusUi.Fs(_state, 13.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, LineBreakMode = LineBreakMode.TailTruncation },
                    new Label { Text = $"{g.Result} • {opening} • {g.DateLabel}", FontSize = LotusUi.Fs(_state, 13), TextColor = p.TextMuted, LineBreakMode = LineBreakMode.TailTruncation },
                },
            }, 1, 0);
            var copyPill = LotusUi.Pill(s.CopyPgnCta, p.Sky, fontSize: LotusUi.Fs(_state, 11.5));
            AddTap(copyPill, async () =>
            {
                await Clipboard.Default.SetTextAsync(g.Pgn);
                await DisplayAlertAsync(s.CopyPgnCta, s.CopiedBadge, s.Done);
            });
            var sharePill = LotusUi.Pill(s.SharePgnCta, p.Primary, fontSize: LotusUi.Fs(_state, 11.5));
            AddTap(sharePill, async () =>
            {
                await Share.Default.RequestAsync(new ShareTextRequest
                {
                    Title = $"{g.White} vs {g.Black}",
                    Text = g.Pgn,
                });
            });
            row.Add(new HorizontalStackLayout { Spacing = 6, Children = { copyPill, sharePill } }, 2, 0);
            row.Add(LotusUi.Icon("ic_play_arrow.png", 16), 3, 0);

            var gCard = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(12, 10),
                Content = row,
            };
            AddTap(gCard, async () => await Navigation.PushAsync(new GameAnalysisPage(_state, _engine, g.Pgn, _cloud, _sound, _aiCoach, _vault, _voice, _api)));
            _onlineHost.Add(gCard);
        }
    }

    private void RebuildSavedHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _savedHost.Clear();
        if (_state.SavedGames.Count == 0)
        {
            _savedHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 16,
                Content = new Label
                {
                    Text = isAr ? "لا توجد مباريات محفوظة بعد. العب ضد الذكاء الاصطناعي وستظهر هنا تلقائياً." : "No saved games yet. Finish a game in Play and it appears here.",
                    FontSize = LotusUi.Fs(_state, 13),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            });
            return;
        }

        foreach (var sg in _state.SavedGames)
        {
            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 8,
            };
            row.Add(new VerticalStackLayout
            {
                Spacing = 2,
                Children =
                {
                    new Label { Text = $"{sg.Title} ({sg.Result})", FontSize = LotusUi.Fs(_state, 14), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                    new Label { Text = $"{sg.MoveCount} {s.MovesLabel} • {s.TapToReview}", FontSize = LotusUi.Fs(_state, 14), TextColor = p.TextMuted },
                },
            }, 0, 0);
            var shareSavedPill = LotusUi.Pill(s.SharePgnCta, p.Primary, fontSize: LotusUi.Fs(_state, 11.5));
            AddTap(shareSavedPill, async () =>
            {
                await Share.Default.RequestAsync(new ShareTextRequest
                {
                    Title = sg.Title,
                    Text = sg.Pgn,
                });
            });
            row.Add(shareSavedPill, 1, 0);
            row.Add(LotusUi.Icon("ic_play_arrow.png", 16), 2, 0);

            var card = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(12, 10),
                Content = row,
            };
            AddTap(card, async () => await Navigation.PushAsync(new GameAnalysisPage(_state, _engine, sg.Pgn, _cloud, _sound, _aiCoach, _vault, _voice, _api)));
            _savedHost.Add(card);
        }
    }

    private void RebuildPgnHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _pgnHost.Clear();

        var editor = new Editor
        {
            Text = _pgnInput,
            Placeholder = s.PastePgnHint,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            BackgroundColor = p.SurfaceElevated,
            HeightRequest = 105,
            FontSize = LotusUi.Fs(_state, 14.5),
        };
        editor.TextChanged += (_, e) => _pgnInput = e.NewTextValue ?? string.Empty;

        var importFileBtn = new Border
        {
            BackgroundColor = p.SurfaceElevated,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            HeightRequest = 44,
            Padding = new Thickness(12, 0),
            Content = new Label
            {
                Text = s.ImportPgnFileCta,
                FontSize = LotusUi.Fs(_state, 13.5),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Sky,
                HorizontalTextAlignment = TextAlignment.Center,
                VerticalTextAlignment = TextAlignment.Center,
            },
        };
        AddTap(importFileBtn, async () =>
        {
            try
            {
                FileResult? picked = await FilePicker.Default.PickAsync(new PickOptions
                {
                    PickerTitle = s.ImportPgnFileCta,
                });
                if (picked is null) return;

                await using Stream stream = await picked.OpenReadAsync();
                using var reader = new StreamReader(stream);
                string fileText = await reader.ReadToEndAsync();
                if (string.IsNullOrWhiteSpace(fileText)) return;

                _pgnInput = fileText.Trim();
                editor.Text = _pgnInput;
                if (PgnParser.Parse(_pgnInput) is not null)
                    await Navigation.PushAsync(new GameAnalysisPage(_state, _engine, _pgnInput, _cloud, _sound, _aiCoach, _vault, _voice, _api));
                else
                    await DisplayAlertAsync(s.ImportPgn, s.InvalidPgn, s.Done);
            }
            catch
            {
                await DisplayAlertAsync(s.ImportPgn, s.InvalidPgn, s.Done);
            }
        });

        var pgnBtnGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        pgnBtnGrid.Add(LotusUi.GradientButton(s.AnalyzeNow, p, async () =>
        {
            if (PgnParser.Parse(_pgnInput) is null)
            {
                await DisplayAlertAsync(s.ImportPgn, s.InvalidPgn, s.Done);
                return;
            }
            await Navigation.PushAsync(new GameAnalysisPage(_state, _engine, _pgnInput, _cloud, _sound, _aiCoach, _vault, _voice));
        }, height: 44, fontSize: LotusUi.Fs(_state, 14)), 0, 0);
        pgnBtnGrid.Add(importFileBtn, 1, 0);

        _pgnHost.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = new VerticalStackLayout
            {
                Spacing = 10,
                Children =
                {
                    new Label { Text = s.ImportPgn, FontSize = LotusUi.Fs(_state, 15), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                    editor,
                    pgnBtnGrid,
                },
            },
        });

        if (!SampleGamesData.IsLoaded)
        {
            _pgnHost.Add(new Label
            {
                Text = isAr ? "جاري تحميل مباريات الأساتذة..." : "Loading master games...",
                FontSize = LotusUi.Fs(_state, 13.5),
                TextColor = p.TextMuted,
                HorizontalTextAlignment = TextAlignment.Center,
                Margin = new Thickness(0, 8),
            });
            _ = Task.Run(() => _ = SampleGamesData.All).ContinueWith(_ =>
                MainThread.BeginInvokeOnMainThread(() => RebuildPgnHost(_state.Palette, _state.Strings, _state.IsArabic)));
            return;
        }

        foreach (var g in SampleGamesData.All)
        {
            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 10,
            };
            row.Add(new VerticalStackLayout
            {
                Spacing = 2,
                Children =
                {
                    new Label { Text = g.Title(isAr), FontSize = LotusUi.Fs(_state, 14), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                    new Label { Text = g.Subtitle(isAr), FontSize = LotusUi.Fs(_state, 14), TextColor = p.TextMuted },
                },
            }, 0, 0);
            row.Add(LotusUi.Icon("ic_play_arrow.png", 16), 1, 0);

            var card = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(12, 10),
                Content = row,
            };
            AddTap(card, async () => await Navigation.PushAsync(new GameAnalysisPage(_state, _engine, g.Pgn, _cloud, _sound, _aiCoach, _vault, _voice, _api)));
            _pgnHost.Add(card);
        }
    }

    private async Task LoadTournamentsAsync()
    {
        _tournamentsLoaded = true;
        _tournaments = await _tourney.GetUpcomingTournamentsAsync(_tourneyQuery, limit: 20);
        MainThread.BeginInvokeOnMainThread(() => RebuildTourneyHost(_state.Palette, _state.Strings, _state.IsArabic));
    }

    private void RebuildTourneyHost(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _tourneyHost.Clear();

        var queryEntry = new Entry
        {
            Text = _tourneyQuery,
            Placeholder = isAr ? "ابحث بالمدينة أو الدولة أو الاسم (مثال: Cairo, Egypt)..." : "Search city, country, or event name...",
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 14),
            BackgroundColor = Colors.Transparent,
        };
        queryEntry.TextChanged += (_, e) => _tourneyQuery = e.NewTextValue ?? string.Empty;

        var searchBtn = LotusUi.Pill(isAr ? "بحث" : "Search", p.Primary, fontSize: LotusUi.Fs(_state, 13.5));
        AddTap(searchBtn, () => _ = LoadTournamentsAsync());

        var searchRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        searchRow.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(10, 2),
            Content = queryEntry,
        }, 0, 0);
        searchRow.Add(searchBtn, 1, 0);
        _tourneyHost.Add(searchRow);

        if (_tournaments.Count == 0)
        {
            _tourneyHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 16,
                Content = new Label
                {
                    Text = isAr ? "اضغط بحث أو تأكد من الاتصال لعرض بطولات الشطرنج المباشرة (TourneyRadar)." : "Tap Search or connect online to browse upcoming live & OTB tournaments via TourneyRadar.",
                    FontSize = LotusUi.Fs(_state, 13.5),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            });
            return;
        }

        foreach (ChessTournamentInfo t in _tournaments)
        {
            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 12,
            };
            row.Add(LotusUi.Icon("ic_calendar.png", 22), 0, 0);
            row.Add(new VerticalStackLayout
            {
                Spacing = 2,
                Children =
                {
                    new Label { Text = t.Name, FontSize = LotusUi.Fs(_state, 14.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, LineBreakMode = LineBreakMode.TailTruncation },
                    new Label { Text = $"{t.City}, {t.Country} • {t.Date} • {t.Category}", FontSize = LotusUi.Fs(_state, 13), TextColor = p.TextMuted, LineBreakMode = LineBreakMode.TailTruncation },
                },
            }, 1, 0);
            if (t.FideRated)
                row.Add(LotusUi.Pill("FIDE", p.Emerald, fontSize: LotusUi.Fs(_state, 12)), 2, 0);

            _tourneyHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(12, 10),
                Content = row,
            });
        }
    }

    private async Task RefreshOnlineGamesAsync()
    {
        if (_isRefreshing || string.IsNullOrEmpty(_state.ActiveOnlineUsername)) return;
        _isRefreshing = true;
        _refreshPill.Opacity = 0.5;
        await _state.SyncOnlineAccountAsync(_importer, _state.ActiveOnlinePlatform, _state.ActiveOnlineUsername);
        _isRefreshing = false;
        _refreshPill.Opacity = 1.0;
    }

    private static void AddTap(View v, Action action)
    {
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => action();
        v.GestureRecognizers.Add(tap);
    }
}
