using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class GameAnalysisPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ChessAiEngine _engine;
    private readonly LichessCloudService? _cloud;
    private readonly MauiSoundService? _sound;
    private readonly ExternalAiCoachService? _aiCoach;
    private readonly AiKeyVaultService? _vault;
    private readonly MauiVoiceCoachService? _voice;
    private readonly ChessMindApiClient? _api;
    private readonly string _pgn;

    private GameReviewReport? _report;
    private int _selectedPly;
    private Side _orientation = Side.White;
    private CancellationTokenSource? _cts;
    private CancellationTokenSource? _plyNetCts;
    private readonly List<(Border Chip, Label Text)> _moveChips = [];
    private IReadOnlyList<BoardArrow> _baseMoveArrows = Array.Empty<BoardArrow>();
    private bool _useMastersDb;

    // Show Why interactive PV stepper state
    private bool _isShowingWhy;
    private ChessPosition? _whyBasePos;
    private readonly List<ChessMove> _whyMoves = [];
    private int _whyStep;

    // Persistent controls (60fps scrubbing & zero flicker)
    private readonly Border _progressCard = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 14 }, Padding = 14 };
    private readonly Label _progressLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly ProgressBar _progressBar = new() { HeightRequest = 7 };

    private Grid _reportSplitGrid = new();
    private readonly VerticalStackLayout _leftColumn = new() { Spacing = 10 };
    private readonly VerticalStackLayout _rightColumn = new() { Spacing = 12 };

    private readonly Label _whiteAccLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _whiteNameLabel = new() { LineBreakMode = LineBreakMode.TailTruncation };
    private readonly Label _blackAccLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _blackNameLabel = new() { LineBreakMode = LineBreakMode.TailTruncation };
    private readonly Label _resultLabel = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };

    private readonly ChessEvalBarView _evalBar = new() { WidthRequest = 22, VerticalOptions = LayoutOptions.Center };
    private readonly ChessBoardView _boardView = new() { InteractiveSide = null, VerticalOptions = LayoutOptions.Center };
    private readonly Grid _boardRow = new();
    private readonly ContentView _materialStripHost = new();
    private readonly Border _moveBreakdownCard = new() { IsVisible = false, StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 14 }, Padding = 12 };

    private readonly Border _feedbackCard = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(12, 8) };
    private readonly Border _feedbackBadge = new() { WidthRequest = 28, HeightRequest = 28, StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 14 } };
    private readonly Label _feedbackBadgeLbl = new() { FontAttributes = FontAttributes.Bold, TextColor = Colors.White, HorizontalTextAlignment = TextAlignment.Center, VerticalTextAlignment = TextAlignment.Center };
    private readonly Label _feedbackTitle = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
    private readonly Label _feedbackBestLbl = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
    private readonly Label _topLinesLbl = new() { FontAttributes = FontAttributes.Bold };

    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _whyHost = new() { IsVisible = false, StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(10, 8) };
    private readonly Label _whyStepLbl = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
    private readonly Border _showWhyBtn = new() { IsVisible = false };

    private readonly Border _explorerHost = new() { IsVisible = false, StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(12, 9) };
    private readonly Border _clubTabBtn = new();
    private readonly Border _mastersTabBtn = new();
    private readonly Label _explorerTitleLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _explorerBodyLbl = new();

    private readonly Label _plyCounter = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center, Margin = new Thickness(6, 0) };
    private readonly EvalChartView _evalChart = new() { HeightRequest = 105 };
    private readonly FlexLayout _movesWrap = new() { Wrap = Microsoft.Maui.Layouts.FlexWrap.Wrap, Direction = Microsoft.Maui.Layouts.FlexDirection.Row };
    private readonly Border _phaseAccCard = new() { IsVisible = false, StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(12, 9) };
    private readonly Label _phaseAccLbl = new() { LineHeight = 1.3 };
    private readonly Border _deviationCard = new() { IsVisible = false, StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(12, 9) };
    private readonly Label _deviationLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Border _flashcardsShortcutBtn = new() { IsVisible = false };

    public GameAnalysisPage(
        AppStateService state,
        ChessAiEngine engine,
        string pgn,
        LichessCloudService? cloudService = null,
        MauiSoundService? sound = null,
        ExternalAiCoachService? aiCoach = null,
        AiKeyVaultService? vault = null,
        MauiVoiceCoachService? voiceCoach = null,
        ChessMindApiClient? apiClient = null)
    {
        _state = state;
        _engine = engine;
        _pgn = pgn;
        _cloud = cloudService;
        _sound = sound;
        _aiCoach = aiCoach;
        _vault = vault;
        _voice = voiceCoach;
        _api = apiClient;
        SafeAreaEdges = SafeAreaEdges.All;

        BuildStaticLayout();
        _ = RunAnalysisAsync();
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _cts?.Cancel();
        _plyNetCts?.Cancel();
    }

    private void BuildStaticLayout()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.ReviewGame;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        _boardView.ReduceMotion = _state.ReduceMotion;

        _progressLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _whiteAccLabel.FontSize = LotusUi.Fs(_state, 15.5);
        _whiteNameLabel.FontSize = LotusUi.Fs(_state, 14);
        _blackAccLabel.FontSize = LotusUi.Fs(_state, 15.5);
        _blackNameLabel.FontSize = LotusUi.Fs(_state, 14);
        _resultLabel.FontSize = LotusUi.Fs(_state, 14);
        _feedbackBadgeLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _feedbackTitle.FontSize = LotusUi.Fs(_state, 13.5);
        _feedbackBestLbl.FontSize = LotusUi.Fs(_state, 14);
        _topLinesLbl.FontSize = LotusUi.Fs(_state, 12.5);
        _topLinesLbl.TextColor = p.Sky;
        _whyStepLbl.FontSize = LotusUi.Fs(_state, 14.5);
        _explorerTitleLbl.FontSize = LotusUi.Fs(_state, 14);
        _explorerBodyLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _plyCounter.FontSize = LotusUi.Fs(_state, 13.5);

        ToolbarItems.Add(new ToolbarItem
        {
            Text = s.Flip,
            Command = new Command(() =>
            {
                _orientation = _orientation.Opposite();
                RefreshSelectedPly();
            }),
        });
        ToolbarItems.Add(new ToolbarItem
        {
            Text = s.CopyPgnCta,
            Command = new Command(async () =>
            {
                await Clipboard.Default.SetTextAsync(_pgn);
                await DisplayAlertAsync(s.CopyPgnCta, s.CopiedBadge, s.Done);
            }),
        });

        // Progress card
        _progressLabel.TextColor = p.Text;
        _progressBar.ProgressColor = p.Primary;
        _progressBar.BackgroundColor = p.SurfaceElevated;
        _progressCard.BackgroundColor = p.Surface;
        _progressCard.Stroke = p.Border;
        _progressCard.Margin = new Thickness(16, 14, 16, 0);
        _progressCard.Content = new VerticalStackLayout
        {
            Spacing = 10,
            Children =
            {
                new HorizontalStackLayout
                {
                    Spacing = 10,
                    Children =
                    {
                        new ActivityIndicator { IsRunning = true, Color = p.Primary, WidthRequest = 20, HeightRequest = 20 },
                        _progressLabel,
                    },
                },
                _progressBar,
            },
        };

        // Accuracy header
        var accGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 10,
        };
        accGrid.Add(new VerticalStackLayout { HorizontalOptions = LayoutOptions.Center, Children = { _whiteNameLabel, _whiteAccLabel } }, 0, 0);
        accGrid.Add(_resultLabel, 1, 0);
        accGrid.Add(new VerticalStackLayout { HorizontalOptions = LayoutOptions.Center, Children = { _blackNameLabel, _blackAccLabel } }, 2, 0);

        _leftColumn.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(12, 9),
            Content = accGrid,
        });

        // Eval Bar + ChessBoardView
        _boardRow.FlowDirection = FlowDirection.LeftToRight;
        _boardRow.ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)];
        _boardRow.ColumnSpacing = 8;
        _boardRow.HorizontalOptions = LayoutOptions.Center;
        _boardRow.Add(_evalBar, 0, 0);
        _boardRow.Add(_boardView, 1, 0);
        _leftColumn.Add(_boardRow);
        _leftColumn.Add(_materialStripHost);

        // Nav transport
        var navRow = new HorizontalStackLayout { HorizontalOptions = LayoutOptions.Center, Spacing = 8 };
        navRow.Add(NavButton("ic_first.png", () => SelectPly(0), p));
        navRow.Add(NavButton("ic_chevron_left.png", () => SelectPly(_selectedPly - 1), p));
        _plyCounter.TextColor = p.Text;
        navRow.Add(_plyCounter);
        navRow.Add(NavButton("ic_chevron_right.png", () => SelectPly(_selectedPly + 1), p));
        navRow.Add(NavButton("ic_last.png", () => SelectPly(_report?.Moves.Count ?? 0), p));
        _leftColumn.Add(navRow);

        _phaseAccCard.BackgroundColor = p.Surface;
        _phaseAccCard.Stroke = p.Border;
        _phaseAccLbl.TextColor = p.TextMuted;
        _phaseAccLbl.FontSize = LotusUi.Fs(_state, 13);
        _phaseAccCard.Content = _phaseAccLbl;
        _leftColumn.Add(_phaseAccCard);

        _deviationCard.BackgroundColor = p.Amber.WithAlpha(0.14f);
        _deviationCard.Stroke = p.Amber.WithAlpha(0.55f);
        _deviationLbl.TextColor = p.Amber;
        _deviationLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _deviationCard.Content = _deviationLbl;
        MotionKit.AttachSpringPress(_deviationCard, _state, () =>
        {
            if (_report?.FirstTheoryDeviationPly is { } dPly)
                SelectPly(dPly);
        });
        _leftColumn.Add(_deviationCard);

        // Right column: Feedback, Show Why, Coach Bubble, Explorer, Chart, Moves, Actions
        _feedbackBadge.Content = _feedbackBadgeLbl;
        var fbRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 10,
        };
        fbRow.Add(_feedbackBadge, 0, 0);
        fbRow.Add(_feedbackTitle, 1, 0);
        fbRow.Add(_feedbackBestLbl, 2, 0);
        _feedbackCard.Content = fbRow;
        _rightColumn.Add(_feedbackCard);
        _rightColumn.Add(_topLinesLbl);

        BuildShowWhyControls(p, s, isAr);
        _rightColumn.Add(_showWhyBtn);
        _rightColumn.Add(_whyHost);
        _rightColumn.Add(_coachHost);

        _explorerHost.BackgroundColor = p.Surface;
        _explorerHost.Stroke = p.Border;
        _explorerTitleLbl.TextColor = p.Sky;
        _explorerBodyLbl.TextColor = p.TextMuted;

        ConfigureDbTab(_clubTabBtn, s.ClubDbTab, isSelected: !_useMastersDb, () =>
        {
            if (!_useMastersDb) return;
            _useMastersDb = false;
            UpdateDbTabsVisual();
            AnalyzedMove? cur = _report is not null && _selectedPly > 0 && _selectedPly <= _report.Moves.Count ? _report.Moves[_selectedPly - 1] : null;
            _ = LoadCloudAndExplorerAsync(CurrentFen(), cur);
        });
        ConfigureDbTab(_mastersTabBtn, s.MastersDbTab, isSelected: _useMastersDb, () =>
        {
            if (_useMastersDb) return;
            _useMastersDb = true;
            UpdateDbTabsVisual();
            AnalyzedMove? cur = _report is not null && _selectedPly > 0 && _selectedPly <= _report.Moves.Count ? _report.Moves[_selectedPly - 1] : null;
            _ = LoadCloudAndExplorerAsync(CurrentFen(), cur);
        });
        var explorerTabs = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 6,
        };
        explorerTabs.Add(_clubTabBtn, 0, 0);
        explorerTabs.Add(_mastersTabBtn, 1, 0);

        _explorerHost.Content = new VerticalStackLayout
        {
            Spacing = 4,
            Children = { explorerTabs, _explorerTitleLbl, _explorerBodyLbl },
        };
        _rightColumn.Add(_explorerHost);

        // Practice vs Engine / Coach Playout button row
        var actionButtons = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        actionButtons.Add(LotusUi.GradientButton(s.PlayoutCta, p, async () =>
        {
            string fen = CurrentFen();
            Side side = ChessPosition.FromFen(fen).SideToMove;
            if (_sound is not null)
            {
                await Navigation.PushAsync(new PlayoutPage(_state, _engine, _sound, fen, side, s.PlayoutTitle, voiceCoach: _voice, api: _api));
            }
            else
            {
                _state.RequestPracticePosition(fen, side);
                await Navigation.PopAsync();
                await Shell.Current.GoToAsync("//play");
            }
        }, height: 42, fontSize: LotusUi.Fs(_state, 12.5)), 0, 0);

        ConfigureOutlineBtn(_flashcardsShortcutBtn, s.MistakeFlashcardsTitle, p.SurfaceElevated, p.Primary, p.Primary.WithAlpha(0.55f), async () =>
        {
            if (_sound is not null)
                await Navigation.PushAsync(new MistakeFlashcardsPage(_state, _sound, _voice));
        });
        actionButtons.Add(_flashcardsShortcutBtn, 1, 0);
        _rightColumn.Add(actionButtons);

        if (_aiCoach is not null && _vault is not null)
        {
            var askAiBtn = new Border();
            ConfigureOutlineBtn(askAiBtn, s.AskAiCoachCta, p.Primary.WithAlpha(0.14f), p.Primary, p.Primary.WithAlpha(0.55f), OpenAiSheetAsync);
            _rightColumn.Add(askAiBtn);
        }

        _rightColumn.Add(_moveBreakdownCard);

        _evalChart.PlySelected += (_, ply) =>
        {
            if (_selectedPly != ply || _isShowingWhy) SelectPly(ply);
        };
        _rightColumn.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 8,
            Content = _evalChart,
        });

        _rightColumn.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 10,
            Content = _movesWrap,
        });

        var rightScroll = new ScrollView { Content = _rightColumn };
        _reportSplitGrid = LotusUi.BuildResponsiveBoardShell(_leftColumn, rightScroll, _boardView, sideExtraWidth: 36);
        _reportSplitGrid.IsVisible = false;
        _boardView.SizeChanged += (_, _) => _evalBar.HeightRequest = _boardView.HeightRequest;

        Content = new Grid
        {
            RowDefinitions = [new RowDefinition(GridLength.Auto), new RowDefinition(GridLength.Star)],
            Children = { _progressCard, _reportSplitGrid },
        };
        Grid.SetRow(_reportSplitGrid, 1);
    }

    private void BuildShowWhyControls(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        _showWhyBtn.BackgroundColor = p.Sky.WithAlpha(0.14f);
        _showWhyBtn.Stroke = p.Sky.WithAlpha(0.55f);
        _showWhyBtn.StrokeThickness = 1;
        _showWhyBtn.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        _showWhyBtn.HeightRequest = 40;
        _showWhyBtn.Padding = new Thickness(12, 0);
        _showWhyBtn.Content = new HorizontalStackLayout
        {
            HorizontalOptions = LayoutOptions.Center,
            Spacing = 6,
            Children =
            {
                LotusUi.Icon("ic_why.png", 18),
                new Label
                {
                    Text = s.ShowWhyCta,
                    FontSize = LotusUi.Fs(_state, 13),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Sky,
                    VerticalOptions = LayoutOptions.Center,
                },
            },
        };
        var showTap = new TapGestureRecognizer();
        showTap.Tapped += (_, _) => EnterShowWhyMode();
        _showWhyBtn.GestureRecognizers.Add(showTap);

        _whyHost.BackgroundColor = p.SurfaceElevated;
        _whyHost.Stroke = p.Sky;
        var prevStepBtn = NavButton("ic_chevron_left.png", () => StepShowWhy(-1), p);
        var nextStepBtn = NavButton("ic_chevron_right.png", () => StepShowWhy(1), p);
        var exitBtn = new Border
        {
            BackgroundColor = p.Coral.WithAlpha(0.16f),
            Stroke = p.Coral.WithAlpha(0.55f),
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 8 },
            Padding = new Thickness(10, 6),
            Content = new Label { Text = s.HideWhyCta, FontSize = LotusUi.Fs(_state, 13.5), FontAttributes = FontAttributes.Bold, TextColor = p.Coral },
        };
        var exitTap = new TapGestureRecognizer();
        exitTap.Tapped += (_, _) => ExitShowWhyMode();
        exitBtn.GestureRecognizers.Add(exitTap);

        _whyStepLbl.TextColor = p.Text;
        _whyHost.Content = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
            Children =
            {
                new HorizontalStackLayout { Spacing = 6, Children = { prevStepBtn, _whyStepLbl, nextStepBtn } },
                new Label
                {
                    Text = isAr ? "خط العقاب" : "Refutation PV",
                    FontSize = LotusUi.Fs(_state, 13.5),
                    TextColor = p.TextMuted,
                    VerticalOptions = LayoutOptions.Center,
                    HorizontalOptions = LayoutOptions.Center,
                },
                exitBtn,
            },
        };
        if (_whyHost.Content is Grid wg && wg.Children.Count == 3)
        {
            Grid.SetColumn((BindableObject)wg.Children[1], 1);
            Grid.SetColumn((BindableObject)wg.Children[2], 2);
        }
    }

    private void ConfigureOutlineBtn(Border b, string text, Color bg, Color fg, Color stroke, Func<Task> onTapAsync)
    {
        b.BackgroundColor = bg;
        b.Stroke = stroke;
        b.StrokeThickness = 1;
        b.StrokeShape = new RoundRectangle { CornerRadius = 14 };
        b.HeightRequest = 42;
        b.Padding = new Thickness(12, 0);
        b.Content = new Label
        {
            Text = text,
            FontSize = LotusUi.Fs(_state, 14.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = fg,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += async (_, _) => await onTapAsync();
        b.GestureRecognizers.Add(tap);
    }

    private void ConfigureDbTab(Border tab, string text, bool isSelected, Action onTap)
    {
        var p = _state.Palette;
        tab.StrokeThickness = 1;
        tab.StrokeShape = new RoundRectangle { CornerRadius = 8 };
        tab.Padding = new Thickness(8, 5);
        tab.BackgroundColor = isSelected ? p.Primary.WithAlpha(0.18f) : p.SurfaceElevated;
        tab.Stroke = isSelected ? p.Primary : p.Border;
        tab.Content = new Label
        {
            Text = text,
            FontSize = LotusUi.Fs(_state, 12),
            FontAttributes = isSelected ? FontAttributes.Bold : FontAttributes.None,
            TextColor = isSelected ? p.Primary : p.TextMuted,
            HorizontalTextAlignment = TextAlignment.Center,
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        tab.GestureRecognizers.Add(tap);
    }

    private void UpdateDbTabsVisual()
    {
        var p = _state.Palette;
        ApplyDbTabStyle(_clubTabBtn, !_useMastersDb, p);
        ApplyDbTabStyle(_mastersTabBtn, _useMastersDb, p);
    }

    private static void ApplyDbTabStyle(Border tab, bool active, LotusPalette p)
    {
        tab.BackgroundColor = active ? p.Primary.WithAlpha(0.18f) : p.SurfaceElevated;
        tab.Stroke = active ? p.Primary : p.Border;
        if (tab.Content is Label lbl)
        {
            lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
            lbl.TextColor = active ? p.Primary : p.TextMuted;
        }
    }

    private string CurrentFen()
    {
        if (_report is null) return ChessPosition.InitialFen;
        if (_selectedPly <= 0 || _selectedPly > _report.Moves.Count) return _report.InitialFen;
        return _report.Moves[_selectedPly - 1].FenAfter;
    }

    private async Task RunAnalysisAsync()
    {
        _cts?.Cancel();
        _cts?.Dispose();
        _cts = new CancellationTokenSource();
        var cts = _cts;

        var parsed = PgnParser.Parse(_pgn);
        if (parsed is null)
        {
            _progressCard.IsVisible = false;
            await DisplayAlertAsync(_state.Strings.ReviewGame, _state.Strings.InvalidPgn, _state.Strings.Done);
            return;
        }

        _progressLabel.Text = $"{_state.Strings.AnalyzingPly}: 0/{parsed.Plies.Count}";
        _progressBar.Progress = 0;

        try
        {
            var progress = new Progress<(int Done, int Total)>(pr =>
            {
                MainThread.BeginInvokeOnMainThread(() =>
                {
                    if (cts.IsCancellationRequested) return;
                    _progressLabel.Text = $"{_state.Strings.AnalyzingPly}: {pr.Done}/{pr.Total}";
                    _progressBar.Progress = pr.Total > 0 ? (double)pr.Done / pr.Total : 0;
                });
            });

            var customMap = _state.CustomRepertoireMoves.ToDictionary(kv => kv.Key, kv => kv.Value.ChosenUci, StringComparer.Ordinal);
            var report = _api is { IsConfigured: true }
                ? await _api.AnalyzeGameWithFallbackAsync(
                    _pgn,
                    _engine,
                    serverDepth: 10,
                    serverMovetimeMs: 120,
                    sampleRate: 1,
                    localDepth: 3,
                    localTimePerMoveMs: 90,
                    progress: progress,
                    customRepertoireMoves: customMap,
                    ct: cts.Token)
                : await GameReviewService.AnalyzePgnAsync(
                    _pgn,
                    _engine,
                    depth: 3,
                    timePerMoveMs: 90,
                    progress: progress,
                    ct: cts.Token,
                    customRepertoireMoves: customMap);

            if (!cts.IsCancellationRequested)
            {
                _report = report;
                if (!string.IsNullOrEmpty(_state.ActiveOnlineUsername) &&
                    string.Equals(report.BlackName, _state.ActiveOnlineUsername, StringComparison.OrdinalIgnoreCase))
                {
                    _orientation = Side.Black;
                }
                HarvestMistakeCards(report);
                _state.RecordGameReviewed();
                PopulateReportOnce(report);
                _progressCard.IsVisible = false;
                _reportSplitGrid.IsVisible = true;
                SelectPly(0);
            }
        }
        catch (OperationCanceledException) { }
    }

    private void HarvestMistakeCards(GameReviewReport report)
    {
        string user = _state.ActiveOnlineUsername;
        Side? filterSide = null;
        if (!string.IsNullOrEmpty(user))
        {
            if (string.Equals(report.WhiteName, user, StringComparison.OrdinalIgnoreCase)) filterSide = Side.White;
            else if (string.Equals(report.BlackName, user, StringComparison.OrdinalIgnoreCase)) filterSide = Side.Black;
        }

        List<PersonalMistakeCard> harvested = [];
        string title = $"{report.WhiteName} vs {report.BlackName}";
        foreach (AnalyzedMove m in report.Moves.Where(m =>
                     m.Classification is MoveClassification.Blunder or MoveClassification.Mistake &&
                     m.CentipawnLoss >= 150 &&
                     !string.IsNullOrWhiteSpace(m.BestMoveUci) &&
                     (filterSide is null || m.MoverSide == filterSide.Value))
                 .OrderByDescending(m => m.CentipawnLoss)
                 .Take(8))
        {
            MoveCoachExplanation expl = ChessCoachExplainer.ExplainAnalyzedMove(m);
            ChessPosition beforePos = ChessPosition.FromFen(m.FenBefore);
            string bestSan = ChessMove.TryParseUci(m.BestMoveUci!, out ChessMove bm) && beforePos.IsLegal(bm)
                ? beforePos.ToSan(bm)
                : m.BestMoveUci!;

            harvested.Add(new PersonalMistakeCard(
                Id: $"mc_{Guid.NewGuid():N}",
                SourceTitle: title,
                Fen: m.FenBefore,
                BestMoveUci: m.BestMoveUci!,
                PlayedUci: m.Uci,
                PlayedSan: m.San,
                BestSan: bestSan,
                ExplanationAr: $"{expl.HeadlineAr} — {expl.SummaryAr}",
                ExplanationEn: $"{expl.HeadlineEn} — {expl.SummaryEn}",
                CentipawnLoss: m.CentipawnLoss,
                Bucket: MistakeBucket.Mistake,
                Repetitions: 0,
                AddedAtIso: DateTime.UtcNow.ToString("O")));
        }

        if (harvested.Count > 0)
            _state.AddOrUpdateMistakeCards(harvested);

        _flashcardsShortcutBtn.IsVisible = _sound is not null && _state.MistakeCards.Count > 0;
    }

    private void PopulateReportOnce(GameReviewReport report)
    {
        var p = _state.Palette;
        _whiteNameLabel.Text = report.WhiteName;
        _whiteNameLabel.TextColor = p.TextMuted;
        _whiteAccLabel.Text = $"{report.WhiteAccuracy:F1}%";
        _whiteAccLabel.TextColor = p.Text;

        _resultLabel.Text = report.Result;
        _resultLabel.TextColor = p.Amber;

        _blackNameLabel.Text = report.BlackName;
        _blackNameLabel.TextColor = p.TextMuted;
        _blackAccLabel.Text = $"{report.BlackAccuracy:F1}%";
        _blackAccLabel.TextColor = p.Text;

        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ShowCoordinates = _state.ShowCoordinates;
        _boardView.ReduceMotion = _state.ReduceMotion;

        var s = _state.Strings;
        _phaseAccLbl.Text =
            $"{s.PhaseAccuracyTitle}\n" +
            $"{s.White}: {s.OpeningPhase} {report.WhiteOpeningAccuracy:F0}% • {s.MiddlegamePhase} {report.WhiteMiddlegameAccuracy:F0}% • {s.EndgamePhase} {report.WhiteEndgameAccuracy:F0}%\n" +
            $"{s.Black}: {s.OpeningPhase} {report.BlackOpeningAccuracy:F0}% • {s.MiddlegamePhase} {report.BlackMiddlegameAccuracy:F0}% • {s.EndgamePhase} {report.BlackEndgameAccuracy:F0}%";
        _phaseAccCard.IsVisible = report.Moves.Count >= 6;

        EcoOpeningLine? detectedEco = OpeningBook.IdentifyEcoOpening(
            report.Moves.Select(m => m.Uci).ToArray(),
            _state.CustomEcoLines);
        if (detectedEco is not null)
            _resultLabel.Text = $"{detectedEco.Eco} • {report.Result}";

        if (report.FirstTheoryDeviationPly is { } dPly)
        {
            string lineTxt = string.IsNullOrWhiteSpace(report.FirstTheoryDeviationLineName)
                ? string.Empty
                : $" ({report.FirstTheoryDeviationLineName})";
            string expTxt = string.IsNullOrWhiteSpace(report.FirstTheoryDeviationExpectedUci)
                ? string.Empty
                : $" • {s.BestMoveLabel}: {report.FirstTheoryDeviationExpectedUci}";
            _deviationLbl.Text = $"{s.TheoryDeviationLabel} #{(dPly + 1) / 2}{lineTxt}{expTxt}";
            _deviationCard.IsVisible = true;
        }
        else
        {
            _deviationCard.IsVisible = false;
        }

        _evalChart.Report = report;

        RenderMoveBreakdownCard(report);

        _movesWrap.Clear();
        _moveChips.Clear();
        foreach (var m in report.Moves)
        {
            var clsColor = Color.FromArgb(m.Classification.HexColor());
            string prefix = m.Ply % 2 == 1 ? $"{(m.Ply + 1) / 2}. " : "";
            var lbl = new Label
            {
                Text = $"{prefix}{m.San} {m.Classification.Symbol()}",
                FontSize = LotusUi.Fs(_state, 13.5),
                TextColor = clsColor,
            };
            var chip = new Border
            {
                BackgroundColor = p.SurfaceElevated,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 8 },
                Padding = new Thickness(7, 4),
                Margin = new Thickness(0, 0, 5, 5),
                Content = lbl,
            };
            int targetPly = m.Ply;
            var tap = new TapGestureRecognizer();
            tap.Tapped += (_, _) => SelectPly(targetPly);
            chip.GestureRecognizers.Add(tap);
            _moveChips.Add((chip, lbl));
            _movesWrap.Add(chip);
        }
    }

    private void RenderMoveBreakdownCard(GameReviewReport report)
    {
        var p = _state.Palette;
        var s = _state.Strings;
        SideMoveStats w = GameReviewService.ComputeSideStats(report, Side.White);
        SideMoveStats b = GameReviewService.ComputeSideStats(report, Side.Black);

        _moveBreakdownCard.BackgroundColor = p.Surface;
        _moveBreakdownCard.Stroke = p.Border;

        var grid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 12,
            RowSpacing = 5,
        };

        void AddRow(int r, string label, string whiteVal, string blackVal, Color accent, bool bold = false)
        {
            grid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
            FontAttributes attr = bold ? FontAttributes.Bold : FontAttributes.None;
            grid.Add(new Label { Text = label, FontSize = LotusUi.Fs(_state, 12.5), FontAttributes = attr, TextColor = accent }, 0, r);
            grid.Add(new Label { Text = whiteVal, FontSize = LotusUi.Fs(_state, 12.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, HorizontalTextAlignment = TextAlignment.Center }, 1, r);
            grid.Add(new Label { Text = blackVal, FontSize = LotusUi.Fs(_state, 12.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text, HorizontalTextAlignment = TextAlignment.Center }, 2, r);
        }

        AddRow(0, s.MoveBreakdownTitle, s.White, s.Black, p.Primary, bold: true);
        AddRow(1, $"!! {s.ClassificationLabel("brilliant")}", $"{w.Brilliant}", $"{b.Brilliant}", Color.FromArgb("#1BADA6"));
        AddRow(2, $"★ {s.ClassificationLabel("best")}", $"{w.Best}", $"{b.Best}", p.Emerald);
        AddRow(3, $"📖 {s.ClassificationLabel("book")}", $"{w.Book}", $"{b.Book}", Color.FromArgb("#A88865"));
        AddRow(4, $"✓ {s.ClassificationLabel("good")}", $"{w.Good}", $"{b.Good}", p.Sky);
        AddRow(5, $"?! {s.ClassificationLabel("inaccuracy")}", $"{w.Inaccuracy}", $"{b.Inaccuracy}", p.Amber);
        AddRow(6, $"? {s.ClassificationLabel("mistake")}", $"{w.Mistake}", $"{b.Mistake}", Color.FromArgb("#FF9F0A"));
        AddRow(7, $"?? {s.ClassificationLabel("blunder")}", $"{w.Blunder}", $"{b.Blunder}", p.Coral);
        AddRow(8, s.EstimatedPerfLabel, $"~{w.EstimatedPerformanceElo}", $"~{b.EstimatedPerformanceElo}", p.Primary, bold: true);

        _moveBreakdownCard.Content = grid;
        _moveBreakdownCard.IsVisible = report.Moves.Count > 0;
    }

    private void SelectPly(int ply)
    {
        if (_report is null) return;
        _isShowingWhy = false;
        _whyHost.IsVisible = false;
        _selectedPly = Math.Clamp(ply, 0, _report.Moves.Count);
        RefreshSelectedPly();
    }

    private void RefreshSelectedPly()
    {
        if (_report is null) return;
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        var currentMove = (_selectedPly > 0 && _selectedPly <= _report.Moves.Count)
            ? _report.Moves[_selectedPly - 1]
            : null;

        var pos = currentMove is not null
            ? ChessPosition.FromFen(currentMove.FenAfter)
            : ChessPosition.FromFen(_report.InitialFen);
        var currentEval = currentMove?.EvalAfter ?? _report.InitialEval;

        var arrows = new List<BoardArrow>();
        var circles = new List<BoardCircle>();
        var badges = new List<BoardBadge>();
        if (currentMove is not null)
        {
            var clsColor = Color.FromArgb(currentMove.Classification.HexColor());
            badges.Add(new BoardBadge(currentMove.Move.To, currentMove.Classification.Symbol(), clsColor));

            MoveCoachExplanation expl = ChessCoachExplainer.ExplainAnalyzedMove(currentMove);
            foreach (CoachBoardArrow a in expl.Arrows)
                arrows.Add(new BoardArrow(a.From, a.To, a.IsWarning ? p.Coral : p.Emerald));
            foreach (CoachBoardHighlight h in expl.Highlights)
                circles.Add(new BoardCircle(h.Square, h.IsDanger ? p.Coral : p.Emerald));

            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? expl.HeadlineAr : expl.HeadlineEn,
                isAr ? expl.SummaryAr : expl.SummaryEn,
                badgeText: currentMove.CentipawnLoss >= 50 ? $"-{(currentMove.CentipawnLoss / 100.0):0.0}" : null,
                accent: clsColor,
                state: _state,
                voiceCoach: _voice);

            bool hasRefutationPv = currentMove.Classification is MoveClassification.Inaccuracy or MoveClassification.Mistake or MoveClassification.Blunder &&
                                   (currentMove.EvalAfter.PrincipalVariation.Count > 0 || currentMove.EvalBefore.PrincipalVariation.Count > 0);
            _showWhyBtn.IsVisible = hasRefutationPv;
        }
        else
        {
            _showWhyBtn.IsVisible = false;
            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? "بداية المباراة" : "Starting Position",
                isAr ? "تصفح النقلات أو اضغط على أي قفزة في الرسم البياني لقراءة تحليل المدرب لكل خطوة." : "Step through moves or tap the eval graph to inspect move-by-move coaching.",
                accent: p.Primary,
                state: _state,
                voiceCoach: _voice);
        }

        _baseMoveArrows = arrows;
        _boardView.Orientation = _orientation;
        _boardView.Position = pos;
        _boardView.LastMove = currentMove?.Move;
        _boardView.Arrows = arrows;
        _boardView.Circles = circles;
        _boardView.Badges = badges;
        _materialStripHost.Content = LotusUi.BuildMaterialStrip(pos, _orientation, p, _state);

        _evalBar.OrientationWhiteBottom = _orientation == Side.White;
        _evalBar.Centipawns = currentEval.Centipawns;
        _evalBar.MateIn = currentEval.MateIn;

        _evalChart.SelectedPly = _selectedPly;
        _plyCounter.Text = $"{_selectedPly} / {_report.Moves.Count}";

        if (currentMove is null)
        {
            _feedbackCard.IsVisible = false;
        }
        else
        {
            _feedbackCard.IsVisible = true;
            var clsColor = Color.FromArgb(currentMove.Classification.HexColor());
            _feedbackCard.BackgroundColor = clsColor.WithAlpha(0.14f);
            _feedbackCard.Stroke = clsColor.WithAlpha(0.45f);
            _feedbackBadge.BackgroundColor = clsColor;
            _feedbackBadgeLbl.Text = currentMove.Classification.Symbol();
            _feedbackTitle.Text = $"{currentMove.San} — {s.ClassificationLabel(currentMove.Classification.Key())}";
            _feedbackTitle.TextColor = clsColor;
            _feedbackBestLbl.Text = (!string.IsNullOrWhiteSpace(currentMove.BestMoveUci) && currentMove.BestMoveUci != currentMove.Uci)
                ? $"{s.BestMoveLabel}: {currentMove.BestMoveUci}"
                : string.Empty;
            _feedbackBestLbl.TextColor = p.Emerald;
        }

        for (int i = 0; i < _moveChips.Count; i++)
        {
            bool active = i + 1 == _selectedPly;
            var (chip, lbl) = _moveChips[i];
            chip.BackgroundColor = active ? p.Primary.WithAlpha(0.24f) : p.SurfaceElevated;
            chip.Stroke = active ? p.Primary : p.Border;
            lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
        }

        _ = LoadCloudAndExplorerAsync(pos.ToFen(), currentMove);
    }

    private async Task LoadCloudAndExplorerAsync(string fen, AnalyzedMove? currentMove)
    {
        _explorerHost.IsVisible = false;

        _plyNetCts?.Cancel();
        _plyNetCts?.Dispose();
        _plyNetCts = new CancellationTokenSource();
        CancellationToken ct = _plyNetCts.Token;

        try
        {
            Task<IReadOnlyList<CandidateMoveLine>> multiPvTask = _engine.GetTopMovesAsync(fen, maxLines: 3, maxDepth: 4, timeBudgetMs: 320, ct);

            Task<OpeningExplorerResult?> expTask = (_cloud is not null && _selectedPly <= 24)
                ? (_useMastersDb
                    ? _cloud.GetMastersExplorerAsync(fen, ct)
                    : _cloud.GetOpeningExplorerAsync(fen, _state.TrainingPlan.EffectiveElo, ct))
                : Task.FromResult<OpeningExplorerResult?>(null);
            Task<CloudEvalResult?> evalTask = _cloud is not null
                ? _cloud.GetCloudEvalAsync(fen, ct)
                : Task.FromResult<CloudEvalResult?>(null);
            Task<TablebaseResult?> tbTask = LichessCloudService.CountFenPieces(fen) <= 7
                ? (_api is { IsConfigured: true }
                    ? _api.ProbeSyzygyWithFallbackAsync(fen, _cloud, ct)
                    : (_cloud is not null ? _cloud.GetTablebaseAsync(fen, ct) : Task.FromResult<TablebaseResult?>(null)))
                : Task.FromResult<TablebaseResult?>(null);

            await Task.WhenAll(multiPvTask, expTask, evalTask, tbTask).ConfigureAwait(false);
            if (ct.IsCancellationRequested) return;

            IReadOnlyList<CandidateMoveLine> topLines = multiPvTask.Result;
            OpeningExplorerResult? exp = expTask.Result;
            CloudEvalResult? cloudEval = evalTask.Result;
            TablebaseResult? tb = tbTask.Result;

            MainThread.BeginInvokeOnMainThread(() =>
            {
                if (ct.IsCancellationRequested) return;
                bool isAr = _state.IsArabic;
                var p = _state.Palette;

                _topLinesLbl.Text = topLines.Count > 0
                    ? $"{_state.Strings.TopLinesHeader}: " + string.Join("  •  ", topLines.Select((line, idx) =>
                    {
                        string sc = line.MateIn is { } lm ? $"#M{lm}" : $"{(line.Centipawns ?? 0) / 100.0:+0.0;-0.0;0.0}";
                        return $"#{idx + 1} {line.San} ({sc})";
                    }))
                    : string.Empty;

                if (!_isShowingWhy && topLines.Count > 0)
                {
                    var combinedArrows = new List<BoardArrow>(_baseMoveArrows);
                    Color[] lineColors = [p.Emerald, p.Sky, p.Primary];
                    for (int i = 0; i < Math.Min(3, topLines.Count); i++)
                    {
                        if (ChessMove.TryParseUci(topLines[i].Uci, out ChessMove cm) &&
                            !combinedArrows.Any(a => a.From == cm.From && a.To == cm.To))
                        {
                            combinedArrows.Add(new BoardArrow(cm.From, cm.To, lineColors[i]));
                        }
                    }
                    _boardView.Arrows = combinedArrows;
                }

                if (cloudEval is not null)
                {
                    string scoreText = cloudEval.MateIn is { } m
                        ? $"M{m}"
                        : $"{(cloudEval.Centipawns ?? 0) / 100.0:+0.0;-0.0;0.0}";
                    _feedbackBestLbl.Text = $"{_state.Strings.CloudEvalBadge} D{cloudEval.Depth}: {scoreText}";
                }

                if (tb is not null)
                {
                    string dtz = tb.Dtz is { } d ? $" • DTZ {Math.Abs(d)}" : "";
                    string topTb = string.Join("  •  ", tb.Moves.Take(3).Select(m => $"{m.San} ({m.Category})"));
                    _explorerTitleLbl.Text = $"{_state.Strings.SyzygyExactLabel}: {tb.Category}{dtz}";
                    _explorerBodyLbl.Text = string.IsNullOrEmpty(topTb) ? tb.Category : topTb;
                    _explorerHost.IsVisible = true;
                }
                else if (exp is { TotalGames: > 0 })
                {
                    int w = (int)Math.Round(100.0 * exp.WhiteWins / exp.TotalGames);
                    int d = (int)Math.Round(100.0 * exp.Draws / exp.TotalGames);
                    int b = Math.Max(0, 100 - w - d);
                    string topLine = string.Join("  •  ", exp.TopMoves.Take(3).Select(m => $"{m.San} ({m.WhitePct}%/{m.DrawPct}%/{m.BlackPct}%)"));

                    _explorerTitleLbl.Text = string.IsNullOrWhiteSpace(exp.OpeningName)
                        ? (isAr ? $"قاعدة Lichess ({exp.TotalGames:N0} دور)" : $"Lichess Explorer ({exp.TotalGames:N0} games)")
                        : $"{exp.OpeningName} ({exp.TotalGames:N0})";
                    _explorerBodyLbl.Text = isAr
                        ? $"الأبيض {w}% • تعادل {d}% • الأسود {b}%\nالأكثر لعباً: {topLine}"
                        : $"White {w}% • Draw {d}% • Black {b}%\nPopular: {topLine}";
                    _explorerHost.IsVisible = true;
                }
                else if (_report is not null && _report.InitialFen == ChessPosition.InitialFen && _selectedPly <= 24)
                {
                    string[] prefixUci = _report.Moves.Take(_selectedPly).Select(m => m.Uci).ToArray();
                    OpeningPositionStats? offStats = OpeningStatsDatabase.Instance.StatsForPrefix(prefixUci);
                    if (offStats is { TotalGames: > 0 })
                    {
                        int w = (int)Math.Round(100.0 * offStats.WhiteWins / offStats.TotalGames);
                        int d = (int)Math.Round(100.0 * offStats.Draws / offStats.TotalGames);
                        int b = Math.Max(0, 100 - w - d);
                        string topLine = string.Join("  •  ", offStats.Moves.Take(3).Select(mv => $"{mv.San} ({mv.WhitePct:F0}%/{mv.DrawPct:F0}%/{mv.BlackPct:F0}%)"));
                        EcoOpeningLine? hit = EcoDatabase.Instance.IdentifyOpening(prefixUci, _state.CustomEcoLines);

                        _explorerTitleLbl.Text = hit is not null
                            ? $"{hit.Eco} {hit.Name(isAr)} • {(isAr ? "قاعدة أوفلاين" : "Offline DB")} ({offStats.TotalGames:N0})"
                            : (isAr ? $"قاعدة الافتتاحيات أوفلاين ({offStats.TotalGames:N0})" : $"Offline Opening DB ({offStats.TotalGames:N0})");
                        _explorerBodyLbl.Text = isAr
                            ? $"الأبيض {w}% • تعادل {d}% • الأسود {b}%\nالأشهر: {topLine}"
                            : $"White {w}% • Draw {d}% • Black {b}%\nTop: {topLine}";
                        _explorerHost.IsVisible = true;
                    }
                }
            });
        }
        catch (OperationCanceledException) { }
    }

    private void EnterShowWhyMode()
    {
        if (_report is null || _selectedPly <= 0 || _selectedPly > _report.Moves.Count) return;
        AnalyzedMove m = _report.Moves[_selectedPly - 1];

        IReadOnlyList<string> rawPv = m.EvalAfter.PrincipalVariation.Count > 0
            ? m.EvalAfter.PrincipalVariation
            : m.EvalBefore.PrincipalVariation;
        ChessPosition basePos = m.EvalAfter.PrincipalVariation.Count > 0
            ? ChessPosition.FromFen(m.FenAfter)
            : ChessPosition.FromFen(m.FenBefore);

        _whyMoves.Clear();
        ChessPosition walker = basePos;
        foreach (string uci in rawPv.Take(6))
        {
            if (ChessMove.TryParseUci(uci, out ChessMove mv) && walker.IsLegal(mv))
            {
                _whyMoves.Add(mv);
                walker = walker.PlayUnchecked(mv);
            }
            else break;
        }

        if (_whyMoves.Count == 0) return;

        _isShowingWhy = true;
        _whyBasePos = basePos;
        _whyStep = 1;
        _whyHost.IsVisible = true;
        _showWhyBtn.IsVisible = false;
        RenderShowWhyStep();
    }

    private void StepShowWhy(int delta)
    {
        if (!_isShowingWhy || _whyMoves.Count == 0) return;
        _whyStep = Math.Clamp(_whyStep + delta, 0, _whyMoves.Count);
        RenderShowWhyStep();
    }

    private void ExitShowWhyMode()
    {
        _isShowingWhy = false;
        _whyHost.IsVisible = false;
        RefreshSelectedPly();
    }

    private void RenderShowWhyStep()
    {
        if (_whyBasePos is null) return;
        ChessPosition pos = _whyBasePos;
        ChessMove? last = null;
        for (int i = 0; i < _whyStep && i < _whyMoves.Count; i++)
        {
            last = _whyMoves[i];
            pos = pos.PlayUnchecked(last.Value);
        }

        _boardView.Position = pos;
        _boardView.LastMove = last;
        _boardView.Circles = Array.Empty<BoardCircle>();
        _boardView.Badges = Array.Empty<BoardBadge>();
        _boardView.Arrows = last is { } lm
            ? [new BoardArrow(lm.From, lm.To, _state.Palette.Sky)]
            : Array.Empty<BoardArrow>();
        _whyStepLbl.Text = $"{_whyStep}/{_whyMoves.Count}";
    }

    private async Task OpenAiSheetAsync()
    {
        if (_aiCoach is null || _vault is null || _report is null) return;
        AnalyzedMove? m = (_selectedPly > 0 && _selectedPly <= _report.Moves.Count) ? _report.Moves[_selectedPly - 1] : null;
        string fen = CurrentFen();
        EngineEvaluation eval = m?.EvalAfter ?? _report.InitialEval;
        string evalStr = eval.MateIn is { } mi ? $"Mate in {mi}" : $"{(eval.Centipawns ?? 0) / 100.0:+0.0;-0.0;0.0}";
        string? offlineHead = null;
        string? offlineBody = null;
        if (m is not null)
        {
            MoveCoachExplanation expl = ChessCoachExplainer.ExplainAnalyzedMove(m);
            offlineHead = _state.IsArabic ? expl.HeadlineAr : expl.HeadlineEn;
            offlineBody = _state.IsArabic ? expl.SummaryAr : expl.SummaryEn;
        }
        var ctx = new AiCoachPositionContext(
            Fen: m?.FenBefore ?? fen,
            PlayedSan: m?.San,
            BestMoveSan: m?.BestMoveUci ?? eval.BestMoveUci,
            EvaluationText: evalStr,
            PvMoves: eval.PrincipalVariation,
            OfflineSummary: offlineBody,
            IsArabic: _state.IsArabic);
        await Navigation.PushAsync(new AiCoachSheetPage(_state, _aiCoach, _vault, ctx, offlineHead ?? _state.Strings.CoachInsightTitle, _voice));
    }

    private static Border NavButton(string iconPng, Action onTap, LotusPalette p)
    {
        var b = new Border
        {
            WidthRequest = 44,
            HeightRequest = 38,
            BackgroundColor = p.SurfaceElevated,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Content = LotusUi.Icon(iconPng, 18),
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        b.GestureRecognizers.Add(tap);
        return b;
    }
}
