using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class TrainPage : ContentPage
{
    private enum PuzzleStatus { Playing, Wrong, Solved }

    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly ChessAiEngine _engine;
    private readonly LichessCloudService _cloud;
    private readonly MauiVoiceCoachService _voice;
    private readonly ChessMindApiClient? _api;

    private int _section; // 0 = Puzzles, 1 = Endgames, 2 = Foundations
    private string? _selectedTheme;
    private int? _minEloFilter;
    private int? _maxEloFilter;
    private List<ChessPuzzle> _filteredPuzzles = [.. PuzzlesData.All];
    private readonly HashSet<string> _remotePuzzleIds = new(StringComparer.Ordinal);
    private bool _fullPuzzleDbAttached;
    private ChessPuzzle? _dailyOnlinePuzzle;
    private bool _dailyOnlineIsRawStart;
    private int _puzzleIndex;
    private ChessPosition _puzzlePos = ChessPosition.Initial();
    private Side _puzzlePlayerSide = Side.White;
    private int _moveCursor;
    private PuzzleStatus _puzzleStatus = PuzzleStatus.Playing;
    private int _hintStep;
    private ChessMove? _lastMove;
    private bool _madeMistakeInAttempt;

    // Puzzle Rush state (Lichess-inspired 3m / 3 strikes)
    private bool _rushActive;
    private int _rushRemainingMs;
    private int _rushScore;
    private int _rushStrikes;
    private IDispatcherTimer? _rushTimer;

    private int _renderedSettingsVer = -1;
    private int _renderedStatsVer = -1;
    private bool _chipsBuilt;
    private readonly Dictionary<string, Border> _themeChipMap = new();
    private Border? _allThemeChip;
    private readonly HorizontalStackLayout _eloChipsStack = new() { Spacing = 6, Padding = new Thickness(2, 2) };
    private readonly List<(int? Min, int? Max, Border Chip)> _eloChipRefs = [];
    private readonly HashSet<string> _expandedLotusChapters = new(StringComparer.Ordinal) { "beginner_1" };
    private bool _subscribed;

    // Top controls
    private readonly Border _puzzlesTabBtn = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _puzzlesTabLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _endgamesTabBtn = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _endgamesTabLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _foundationsTabBtn = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(6, 9) };
    private readonly Label _foundationsTabLbl = new() { HorizontalTextAlignment = TextAlignment.Center };
    private Border _segBorder = new();
    private readonly Border _streakBadge = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 16 }, Padding = new Thickness(10, 6), VerticalOptions = LayoutOptions.Center };
    private readonly Label _streakLabel = new() { FontAttributes = FontAttributes.Bold };

    private readonly Grid _puzzlesHost;
    private readonly Microsoft.Maui.Controls.ScrollView _endgamesHost = new();
    private readonly Microsoft.Maui.Controls.ScrollView _foundationsHost = new();

    // Puzzles widgets
    private readonly HorizontalStackLayout _themeChipsStack = new() { Spacing = 6, Padding = new Thickness(4, 2) };
    private readonly Border _puzzleCard = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 14 }, Padding = new Thickness(12, 9) };
    private readonly BoxView _puzzleSideSwatch = new() { WidthRequest = 20, HeightRequest = 20, CornerRadius = 5, VerticalOptions = LayoutOptions.Center };
    private readonly Label _puzzleTitleLabel = new() { FontAttributes = FontAttributes.Bold, LineBreakMode = LineBreakMode.TailTruncation };
    private readonly Label _puzzleSolvedCheck = new() { Text = "✓", FontAttributes = FontAttributes.Bold, IsVisible = false };
    private readonly Label _puzzleStatusLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Border _rushBtn = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 10 }, Padding = new Thickness(10, 5), VerticalOptions = LayoutOptions.Center };
    private readonly Label _rushBtnLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Border _dailyPuzzleBtn = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(12, 9) };
    private readonly Label _dailyPuzzleBtnLbl = new() { FontAttributes = FontAttributes.Bold, HorizontalTextAlignment = TextAlignment.Center };
    private readonly Border _puzzleRatingPill = new() { StrokeThickness = 0, StrokeShape = new RoundRectangle { CornerRadius = 8 }, Padding = new Thickness(8, 4), VerticalOptions = LayoutOptions.Center };
    private readonly Label _puzzleRatingLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _puzzleHintText = new() { FontAttributes = FontAttributes.Bold, HorizontalTextAlignment = TextAlignment.Center, IsVisible = false };
    private readonly ChessBoardView _puzzleBoard = new() { HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center };
    private readonly Border _blindfoldChip = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 12 }, Padding = new Thickness(12, 10) };
    private readonly Label _blindfoldChipLbl = new() { FontAttributes = FontAttributes.Bold, HorizontalTextAlignment = TextAlignment.Center, VerticalOptions = LayoutOptions.Center };
    private readonly Button _prevPuzzleBtn = new() { Text = "‹", CornerRadius = 12, Padding = new Thickness(12, 8) };
    private readonly Button _hintOrRetryBtn = new() { CornerRadius = 12, Padding = new Thickness(10, 10) };
    private readonly Button _solutionOrNextBtn = new() { CornerRadius = 12, Padding = new Thickness(10, 10) };
    private readonly Button _nextPuzzleBtn = new() { Text = "›", CornerRadius = 12, Padding = new Thickness(12, 8) };

    public TrainPage(AppStateService state, MauiSoundService sound, ChessAiEngine engine, LichessCloudService cloud, MauiVoiceCoachService voice, ChessMindApiClient? api = null)
    {
        _state = state;
        _sound = sound;
        _engine = engine;
        _cloud = cloud;
        _voice = voice;
        _api = api;

        Shell.SetNavBarIsVisible(this, false);
        SafeAreaEdges = SafeAreaEdges.All;

        _puzzlesTabBtn.Content = _puzzlesTabLbl;
        AttachTap(_puzzlesTabBtn, () => SwitchSection(0));

        _endgamesTabBtn.Content = _endgamesTabLbl;
        AttachTap(_endgamesTabBtn, () => SwitchSection(1));

        _foundationsTabBtn.Content = _foundationsTabLbl;
        AttachTap(_foundationsTabBtn, () => SwitchSection(2));

        _streakBadge.Content = _streakLabel;
        _rushBtn.Content = _rushBtnLabel;
        AttachTap(_rushBtn, TogglePuzzleRush);
        _dailyPuzzleBtn.Content = _dailyPuzzleBtnLbl;
        MotionKit.AttachSpringPress(_dailyPuzzleBtn, state, LoadGlobalDailyPuzzleAsync);

        _puzzleRatingPill.Content = _puzzleRatingLabel;
        _puzzleBoard.MovePlayed += OnPuzzleMovePlayed;

        _prevPuzzleBtn.Clicked += (_, _) => OpenPuzzleIndex((_puzzleIndex - 1 + _filteredPuzzles.Count) % _filteredPuzzles.Count);
        _hintOrRetryBtn.Clicked += (_, _) =>
        {
            if (_puzzleStatus == PuzzleStatus.Solved) OpenPuzzleIndex(_puzzleIndex);
            else
            {
                _hintStep = Math.Clamp(_hintStep + 1, 1, 2);
                _madeMistakeInAttempt = true;
                RefreshPuzzlesOnly();
            }
        };
        _solutionOrNextBtn.Clicked += (_, _) =>
        {
            if (_puzzleStatus == PuzzleStatus.Solved) AdvanceToNextPuzzle();
            else ShowSolution();
        };
        _nextPuzzleBtn.Clicked += (_, _) => AdvanceToNextPuzzle();

        _puzzlesHost = BuildPuzzlesHost();
        Content = BuildRootGrid();

        Subscribe();
        if (_state.AdaptivePuzzlesEnabled) AdvanceToNextPuzzle(excludeCurrent: false);
        else OpenPuzzleIndex(0);
        ConsumePendingRequests();
        RefreshAll(force: true);
    }

    private ChessPuzzle CurrentPuzzle => _dailyOnlinePuzzle ?? _filteredPuzzles[_puzzleIndex];

    private async Task LoadGlobalDailyPuzzleAsync()
    {
        if (_rushActive) StopRush(recordScore: false);
        bool isAr = _state.IsArabic;
        _dailyPuzzleBtnLbl.Text = isAr ? "جاري جلب لغز اليوم العالمي..." : "Fetching Daily Puzzle...";
        DailyLichessPuzzle? daily = _api is { IsConfigured: true }
            ? await _api.GetDailyPuzzleWithFallbackAsync(_cloud)
            : await _cloud.GetDailyPuzzleAsync();
        if (daily is null)
        {
            _dailyPuzzleBtnLbl.Text = $"{_state.Strings.GlobalDailyPuzzleCta} ({_state.Strings.OfflineNote})";
            return;
        }

        string theme = daily.Themes.FirstOrDefault() ?? "tactics";
        _dailyOnlinePuzzle = new ChessPuzzle(
            Id: $"lichess_daily_{daily.Id}",
            Fen: daily.Fen,
            MovesUci: daily.SolutionUcis,
            Theme: theme,
            Rating: daily.Rating,
            TitleAr: $"لغز Lichess اليومي #{daily.Id}",
            TitleEn: $"Lichess Daily #{daily.Id}",
            HintAr: $"النمط: {string.Join(", ", daily.Themes.Take(3))}",
            HintEn: $"Themes: {string.Join(", ", daily.Themes.Take(3))}");
        _dailyOnlineIsRawStart = true;

        var pos = ChessPosition.FromFen(daily.Fen);
        _puzzlePos = pos;
        _puzzlePlayerSide = pos.SideToMove;
        _moveCursor = 0;
        _puzzleStatus = PuzzleStatus.Playing;
        _hintStep = 0;
        _lastMove = ChessMove.TryParseUci(daily.LastMoveUci, out var lm) ? lm : null;
        _madeMistakeInAttempt = false;
        _puzzleBoard.ClearSelection();
        RefreshPuzzlesOnly();
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
        ConsumePendingRequests();
        RefreshAll(force: false);
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        StopRush(recordScore: false);
    }

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnStateChanged;
        _state.StatsChanged += OnStateChanged;
        _state.PuzzleRequested += OnPendingRequested;
        _state.TrainSectionRequested += OnPendingRequested;
        _subscribed = true;
    }

    private void OnStateChanged() => MainThread.BeginInvokeOnMainThread(() => RefreshAll(force: false));

    private void OnPendingRequested() => MainThread.BeginInvokeOnMainThread(() =>
    {
        ConsumePendingRequests();
        RefreshAll(force: true);
    });

    private void ConsumePendingRequests()
    {
        if (_state.PendingPuzzleId is { } pid)
        {
            _state.PendingPuzzleId = null;
            _section = 0;
            _selectedTheme = null;
            _filteredPuzzles = [.. PuzzlesData.All];
            int idx = _filteredPuzzles.FindIndex(x => x.Id == pid);
            OpenPuzzleIndex(idx >= 0 ? idx : 0);
        }
        if (_state.PendingTrainSection is { } sec)
        {
            _state.PendingTrainSection = null;
            _section = Math.Clamp(sec, 0, 2);
        }
    }

    private void SwitchSection(int section)
    {
        if (_section == section) return;
        _section = section;
        UpdateSectionVisibility();
    }

    private Grid BuildRootGrid()
    {
        var grid = new Grid
        {
            RowDefinitions = [new RowDefinition(GridLength.Auto), new RowDefinition(GridLength.Star)],
            RowSpacing = 8,
            Padding = new Thickness(12, 10, 12, 10),
        };

        var segGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 4,
            Padding = 4,
        };
        segGrid.Add(_puzzlesTabBtn, 0, 0);
        segGrid.Add(_endgamesTabBtn, 1, 0);
        segGrid.Add(_foundationsTabBtn, 2, 0);

        _segBorder = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 13 },
            Content = segGrid,
        };

        var topRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        topRow.Add(_segBorder, 0, 0);
        topRow.Add(_streakBadge, 1, 0);

        grid.Add(topRow, 0, 0);
        grid.Add(_puzzlesHost, 0, 1);
        grid.Add(_endgamesHost, 0, 1);
        grid.Add(_foundationsHost, 0, 1);
        return grid;
    }

    private Grid BuildPuzzlesHost()
    {
        var chipsScroll = new Microsoft.Maui.Controls.ScrollView
        {
            Orientation = ScrollOrientation.Horizontal,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
            HeightRequest = 42,
            Content = _themeChipsStack,
        };

        var eloScroll = new Microsoft.Maui.Controls.ScrollView
        {
            Orientation = ScrollOrientation.Horizontal,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
            HeightRequest = 38,
            Content = _eloChipsStack,
        };

        var titleLine = new HorizontalStackLayout { Spacing = 8, Children = { _puzzleTitleLabel, _puzzleSolvedCheck } };
        var cardRow = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 8,
        };
        cardRow.Add(_puzzleSideSwatch, 0, 0);
        cardRow.Add(new VerticalStackLayout { Spacing = 3, Children = { titleLine, _puzzleStatusLabel } }, 1, 0);
        cardRow.Add(_rushBtn, 2, 0);
        cardRow.Add(_puzzleRatingPill, 3, 0);
        _puzzleCard.Content = cardRow;

        var boardHost = new Grid { VerticalOptions = LayoutOptions.Center, HorizontalOptions = LayoutOptions.Center };
        boardHost.Add(_puzzleBoard);

        var flashcardsBtn = new Border
        {
            BackgroundColor = _state.Palette.Primary.WithAlpha(0.14f),
            Stroke = _state.Palette.Primary.WithAlpha(0.45f),
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(14, 10),
            Content = new HorizontalStackLayout
            {
                Spacing = 8,
                HorizontalOptions = LayoutOptions.Center,
                Children =
                {
                    LotusUi.Icon("ic_flashcard.png", 20),
                    new Label
                    {
                        Text = _state.DueMistakeCardsCount > 0
                            ? $"{_state.Strings.MistakeFlashcardsTitle} ({_state.DueMistakeCardsCount})"
                            : _state.Strings.MistakeFlashcardsTitle,
                        FontSize = LotusUi.Fs(_state, 13.5),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = _state.Palette.Primary,
                        VerticalOptions = LayoutOptions.Center,
                    },
                },
            },
        };
        var flashTap = new TapGestureRecognizer();
        flashTap.Tapped += async (_, _) => await Navigation.PushAsync(new MistakeFlashcardsPage(_state, _sound, _voice));
        flashcardsBtn.GestureRecognizers.Add(flashTap);

        _blindfoldChip.Content = _blindfoldChipLbl;
        AttachTap(_blindfoldChip, () =>
        {
            bool next = !_state.BlindfoldTrainingEnabled;
            _state.SetBlindfoldTraining(next);
            _puzzleBoard.HidePieces = next;
            RefreshPuzzlesOnly();
        });

        var extraToolsRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        extraToolsRow.Add(flashcardsBtn, 0, 0);
        extraToolsRow.Add(_blindfoldChip, 1, 0);

        var btns = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 6,
        };
        btns.Add(_prevPuzzleBtn, 0, 0);
        btns.Add(_hintOrRetryBtn, 1, 0);
        btns.Add(_solutionOrNextBtn, 2, 0);
        btns.Add(_nextPuzzleBtn, 3, 0);

        var sidePanel = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Spacing = 10,
                Children = { chipsScroll, eloScroll, _dailyPuzzleBtn, _puzzleCard, _puzzleHintText, btns, extraToolsRow },
            },
        };

        return LotusUi.BuildResponsiveBoardShell(boardHost, sidePanel, _puzzleBoard);
    }

    private void TogglePuzzleRush()
    {
        if (_rushActive)
        {
            StopRush(recordScore: true);
            return;
        }

        _rushActive = true;
        _rushRemainingMs = 180_000;
        _rushScore = 0;
        _rushStrikes = 0;
        _selectedTheme = null;
        _minEloFilter = null;
        _maxEloFilter = null;
        _filteredPuzzles = PuzzlesDatabase.IsLoaded
            ? PuzzlesDatabase.Instance.AllPuzzles.OrderBy(x => x.Rating).ToList()
            : PuzzlesData.All.OrderBy(x => x.Rating).ToList();

        _rushTimer?.Stop();
        _rushTimer = Dispatcher.CreateTimer();
        _rushTimer.Interval = TimeSpan.FromSeconds(1);
        _rushTimer.Tick += (_, _) =>
        {
            if (!_rushActive) return;
            _rushRemainingMs -= 1000;
            if (_rushRemainingMs <= 0)
            {
                StopRush(recordScore: true);
                return;
            }
            UpdateRushButtonAndHeader();
        };
        _rushTimer.Start();
        OpenPuzzleIndex(0);
    }

    private void StopRush(bool recordScore)
    {
        if (!_rushActive) return;
        _rushActive = false;
        _rushTimer?.Stop();
        if (recordScore && _rushScore > 0)
        {
            _state.RecordRushScore(_rushScore);
            bool isAr = _state.IsArabic;
            _ = DisplayAlertAsync(
                isAr ? "انتهى تحدي السرعة!" : "Puzzle Rush Complete!",
                isAr ? $"النتيجة: {_rushScore} (أفضل رقم: {_state.BestRushScore})"
                     : $"Score: {_rushScore} (Best: {_state.BestRushScore})",
                _state.Strings.Done);
        }
        _filteredPuzzles = PuzzlesDatabase.IsLoaded
            ? [.. PuzzlesDatabase.Instance.Query(_selectedTheme, _minEloFilter, _maxEloFilter)]
            : [.. PuzzlesData.All];
        if (_filteredPuzzles.Count == 0) _filteredPuzzles = [.. PuzzlesData.All];
        RefreshPuzzlesOnly();
    }

    private void SelectTheme(string? theme)
    {
        if (_rushActive) StopRush(recordScore: false);
        _dailyOnlinePuzzle = null;
        _dailyOnlineIsRawStart = false;
        _selectedTheme = theme;
        ApplyPuzzleFilter();
    }

    private void SelectEloBracket(int? minElo, int? maxElo)
    {
        if (_rushActive) StopRush(recordScore: false);
        _dailyOnlinePuzzle = null;
        _dailyOnlineIsRawStart = false;
        _minEloFilter = minElo;
        _maxEloFilter = maxElo;
        ApplyPuzzleFilter();
    }

    private void ApplyPuzzleFilter()
    {
        if (!PuzzlesDatabase.IsLoaded)
        {
            _filteredPuzzles = [.. PuzzlesData.All];
            if (_state.AdaptivePuzzlesEnabled)
                AdvanceToNextPuzzle(excludeCurrent: false);
            else
                OpenPuzzleIndex(0);

            _ = Task.Run(() => _ = PuzzlesDatabase.Instance).ContinueWith(_ =>
            {
                MainThread.BeginInvokeOnMainThread(() =>
                {
                    if (_fullPuzzleDbAttached) return;
                    _fullPuzzleDbAttached = true;
                    MergeLocalDbIntoPoolPreservingActive();
                });
            });
        }
        else
        {
            _fullPuzzleDbAttached = true;
            _filteredPuzzles = [.. PuzzlesDatabase.Instance.Query(_selectedTheme, _minEloFilter, _maxEloFilter)];
            if (_filteredPuzzles.Count == 0)
                _filteredPuzzles = [.. PuzzlesDatabase.Instance.AllPuzzles];

            if (_state.AdaptivePuzzlesEnabled)
                AdvanceToNextPuzzle(excludeCurrent: false);
            else
                OpenPuzzleIndex(0);
        }

        if (_api is { IsConfigured: true })
        {
            string? reqTheme = _selectedTheme;
            int reqMin = _minEloFilter ?? 200;
            int reqMax = _maxEloFilter ?? 3200;
            _ = Task.Run(async () =>
            {
                try
                {
                    var remotePuzzles = await _api.QueryPuzzlesWithFallbackAsync(reqTheme, reqMin, reqMax, limit: 25);
                    if (remotePuzzles.Count > 0 && reqTheme == _selectedTheme)
                    {
                        MainThread.BeginInvokeOnMainThread(() =>
                        {
                            // Append at the end so _puzzleIndex and CurrentPuzzle NEVER shift mid-solve.
                            var seen = new HashSet<string>(_filteredPuzzles.Select(p => p.Id), StringComparer.Ordinal);
                            foreach (var rp in remotePuzzles)
                            {
                                if (seen.Add(rp.Id))
                                {
                                    _filteredPuzzles.Add(rp);
                                    _remotePuzzleIds.Add(rp.Id);
                                }
                            }
                        });
                    }
                }
                catch { }
            });
        }
    }

    private void MergeLocalDbIntoPoolPreservingActive()
    {
        if (!PuzzlesDatabase.IsLoaded) return;
        var extra = PuzzlesDatabase.Instance.Query(_selectedTheme, _minEloFilter, _maxEloFilter);
        var seen = new HashSet<string>(_filteredPuzzles.Select(p => p.Id), StringComparer.Ordinal);
        foreach (var p in extra)
        {
            if (seen.Add(p.Id))
                _filteredPuzzles.Add(p);
        }
    }

    private void AdvanceToNextPuzzle(bool excludeCurrent = true)
    {
        if (_rushActive || !_state.AdaptivePuzzlesEnabled || _filteredPuzzles.Count <= 1)
        {
            OpenPuzzleIndex((_puzzleIndex + 1) % Math.Max(1, _filteredPuzzles.Count));
            return;
        }

        string? excludeId = excludeCurrent && _filteredPuzzles.Count > 0 ? CurrentPuzzle.Id : null;
        int targetElo = _state.PuzzleElo;
        int bestIdx = -1;
        int bestScore = int.MaxValue;
        int fallbackIdx = -1;
        int fallbackDiff = int.MaxValue;

        for (int i = 0; i < _filteredPuzzles.Count; i++)
        {
            ChessPuzzle p = _filteredPuzzles[i];
            if (excludeId is not null && string.Equals(p.Id, excludeId, StringComparison.Ordinal))
                continue;
            int diff = Math.Abs(p.Rating - targetElo);
            bool solved = _state.SolvedPuzzleIds.Contains(p.Id);
            if (!solved)
            {
                // Slight bonus for fresh server puzzles so remote 183k-bank puzzles are actively served.
                int score = _remotePuzzleIds.Contains(p.Id) ? Math.Max(0, diff - 40) : diff;
                if (score < bestScore)
                {
                    bestScore = score;
                    bestIdx = i;
                    if (bestScore == 0) break;
                }
            }
            else if (diff < fallbackDiff)
            {
                fallbackDiff = diff;
                fallbackIdx = i;
            }
        }

        int chosenIdx = bestIdx >= 0 ? bestIdx : (fallbackIdx >= 0 ? fallbackIdx : (_puzzleIndex + 1) % _filteredPuzzles.Count);
        OpenPuzzleIndex(chosenIdx);
    }

    private void OpenPuzzleIndex(int index)
    {
        _dailyOnlinePuzzle = null;
        _dailyOnlineIsRawStart = false;
        _puzzleIndex = Math.Clamp(index, 0, _filteredPuzzles.Count - 1);
        var puzzle = CurrentPuzzle;
        var pos = ChessPosition.FromFen(puzzle.Fen);
        ChessMove? setupMove = null;
        int cursor = 0;

        if (puzzle.MovesUci.Count > 0 && ChessMove.TryParseUci(puzzle.MovesUci[0], out var m0) && pos.IsLegal(m0))
        {
            var norm = pos.NormalizeMove(m0);
            pos = pos.PlayUnchecked(norm);
            setupMove = norm;
            cursor = 1;
        }

        _puzzlePos = pos;
        _puzzlePlayerSide = pos.SideToMove;
        _moveCursor = cursor;
        _puzzleStatus = PuzzleStatus.Playing;
        _hintStep = 0;
        _lastMove = setupMove;
        _madeMistakeInAttempt = false;
        _puzzleBoard.ClearSelection();

        RefreshPuzzlesOnly();
    }

    private void ShowSolution()
    {
        if (_puzzleStatus == PuzzleStatus.Solved) return;
        var puzzle = CurrentPuzzle;
        var pos = _puzzlePos;
        int cursor = _moveCursor;
        ChessMove? last = _lastMove;

        while (cursor < puzzle.MovesUci.Count && ChessMove.TryParseUci(puzzle.MovesUci[cursor], out var m) && pos.IsLegal(m))
        {
            var norm = pos.NormalizeMove(m);
            pos = pos.PlayUnchecked(norm);
            last = norm;
            cursor++;
        }

        _puzzlePos = pos;
        _moveCursor = cursor;
        _puzzleStatus = PuzzleStatus.Solved;
        _lastMove = last;
        _hintStep = 0;
        _madeMistakeInAttempt = true;
        _state.RecordPuzzleResult(puzzle.Id, puzzle.Rating, solvedCleanly: false, theme: puzzle.Theme);
        RefreshPuzzlesOnly();
    }

    private async void OnPuzzleMovePlayed(object? sender, ChessMove move)
    {
        try
        {
            if (_puzzleStatus == PuzzleStatus.Solved) return;
            if (!_puzzlePos.IsLegal(move)) return;
            var puzzle = CurrentPuzzle;
            if (_moveCursor >= puzzle.MovesUci.Count) return;

            var playedNorm = _puzzlePos.NormalizeMove(move);
            var nextAfterUser = _puzzlePos.PlayUnchecked(playedNorm);

            bool expectedValid = ChessMove.TryParseUci(puzzle.MovesUci[_moveCursor], out var expectedRaw);
            ChessMove? expectedNorm = expectedValid ? _puzzlePos.NormalizeMove(expectedRaw) : null;

            bool isCorrect =
                (expectedNorm is { } exp && string.Equals(playedNorm.Uci, exp.Uci, StringComparison.OrdinalIgnoreCase)) ||
                (nextAfterUser.IsCheckmate && _moveCursor == puzzle.MovesUci.Count - 1);

            if (!isCorrect)
            {
                _sound.Play(SoundType.Wrong);
                if (!_madeMistakeInAttempt)
                    _state.RecordPuzzleResult(puzzle.Id, puzzle.Rating, solvedCleanly: false, theme: puzzle.Theme);

                _madeMistakeInAttempt = true;
                _puzzleStatus = PuzzleStatus.Wrong;
                _puzzleBoard.Badges = [new BoardBadge(playedNorm.To, "✗", _state.Palette.Coral)];

                if (_rushActive)
                {
                    _rushStrikes++;
                    if (_rushStrikes >= 3)
                    {
                        StopRush(recordScore: true);
                        return;
                    }
                    OpenPuzzleIndex((_puzzleIndex + 1) % _filteredPuzzles.Count);
                    return;
                }

                if (!_state.PuzzleRetryAfterMistake)
                {
                    ShowSolution();
                    return;
                }

                RefreshPuzzlesOnly();
                return;
            }

            int nextCursor = _moveCursor + 1;
            if (nextCursor >= puzzle.MovesUci.Count || nextAfterUser.IsCheckmate)
            {
                _sound.Play(SoundType.Correct);
                _puzzlePos = nextAfterUser;
                _moveCursor = nextCursor;
                _puzzleStatus = PuzzleStatus.Solved;
                _hintStep = 0;
                _lastMove = playedNorm;
                _state.RecordPuzzleResult(puzzle.Id, puzzle.Rating, solvedCleanly: !_madeMistakeInAttempt, theme: puzzle.Theme);

                if (_rushActive)
                {
                    _rushScore++;
                    UpdateRushButtonAndHeader();
                    await Task.Delay(320);
                    if (_rushActive)
                        OpenPuzzleIndex((_puzzleIndex + 1) % _filteredPuzzles.Count);
                    return;
                }

                RefreshPuzzlesOnly();
                return;
            }

            _sound.Play(SoundType.Move);
            _puzzlePos = nextAfterUser;
            _moveCursor = nextCursor;
            _puzzleStatus = PuzzleStatus.Playing;
            _hintStep = 0;
            _lastMove = playedNorm;
            RefreshPuzzlesOnly();

            string targetId = puzzle.Id;
            await Task.Delay(320);
            if (CurrentPuzzle.Id != targetId || _moveCursor != nextCursor) return;

            if (ChessMove.TryParseUci(puzzle.MovesUci[nextCursor], out var oppRaw) && _puzzlePos.IsLegal(oppRaw))
            {
                var oppNorm = _puzzlePos.NormalizeMove(oppRaw);
                _puzzlePos = _puzzlePos.PlayUnchecked(oppNorm);
                _moveCursor++;
                _lastMove = oppNorm;
                _sound.Play(SoundType.Move);
                RefreshPuzzlesOnly();
            }
        }
        catch { }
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
        BackgroundColor = p.Bg;
        Title = s.NavPuzzles;
        FlowDirection = _state.IsArabic ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        if (settingsDirty)
        {
            BuildThemeChipsOnce();
            RebuildEndgamesList();
            RebuildFoundationsList();
        }
        else if (statsDirty)
        {
            RebuildEndgamesList();
            RebuildFoundationsList();
        }

        UpdateSectionVisibility();
        RefreshPuzzlesOnly();
    }

    private void UpdateSectionVisibility()
    {
        var p = _state.Palette;
        var s = _state.Strings;

        StyleTopSeg(_puzzlesTabBtn, _puzzlesTabLbl, s.PuzzlesTab, _section == 0, p);
        StyleTopSeg(_endgamesTabBtn, _endgamesTabLbl, s.EndgamesTab, _section == 1, p);
        StyleTopSeg(_foundationsTabBtn, _foundationsTabLbl, s.FoundationsTab, _section == 2, p);

        _segBorder.BackgroundColor = p.Surface;
        _segBorder.Stroke = p.Border;

        _streakBadge.BackgroundColor = p.Amber.WithAlpha(0.16f);
        _streakLabel.Text = $"{_state.PuzzleStreak} • {_state.PuzzleElo}";
        _streakLabel.TextColor = p.Amber;
        _streakLabel.FontSize = LotusUi.Fs(_state, 14);
        _puzzlesTabLbl.FontSize = LotusUi.Fs(_state, 14.5);
        _endgamesTabLbl.FontSize = LotusUi.Fs(_state, 14.5);
        _foundationsTabLbl.FontSize = LotusUi.Fs(_state, 14.5);

        _puzzlesHost.IsVisible = _section == 0;
        _endgamesHost.IsVisible = _section == 1;
        _foundationsHost.IsVisible = _section == 2;
    }

    private static void StyleTopSeg(Border btn, Label lbl, string text, bool active, LotusPalette p)
    {
        lbl.Text = text;
        lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
        lbl.TextColor = active ? p.OnPrimary : p.TextMuted;
        btn.BackgroundColor = active ? p.Primary : Colors.Transparent;
    }

    private void BuildThemeChipsOnce()
    {
        _themeChipsStack.Clear();
        _themeChipMap.Clear();

        var s = _state.Strings;
        _allThemeChip = CreateThemeChip(null, s.AllThemes);
        _themeChipsStack.Add(_allThemeChip);

        foreach (string theme in PuzzlesData.Themes)
        {
            var chip = CreateThemeChip(theme, s.ThemeLabel(theme));
            _themeChipMap[theme] = chip;
            _themeChipsStack.Add(chip);
        }

        _eloChipsStack.Clear();
        _eloChipRefs.Clear();
        (int? Min, int? Max, string Label)[] brackets =
        [
            (null, null, _state.IsArabic ? "كل المستويات" : "All Elo"),
            (400, 1000, "400–1000"),
            (1000, 1400, "1000–1400"),
            (1400, 1800, "1400–1800"),
            (1800, 2200, "1800–2200"),
            (2200, 3000, "2200+"),
        ];
        foreach (var (minE, maxE, label) in brackets)
        {
            int? cMin = minE;
            int? cMax = maxE;
            var eChip = new Border
            {
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(10, 4),
                Content = new Label
                {
                    Text = label,
                    FontSize = LotusUi.Fs(_state, 12.5),
                    VerticalOptions = LayoutOptions.Center,
                },
            };
            AttachTap(eChip, () => SelectEloBracket(cMin, cMax));
            _eloChipRefs.Add((cMin, cMax, eChip));
            _eloChipsStack.Add(eChip);
        }
        _chipsBuilt = true;
    }

    private Border CreateThemeChip(string? theme, string text)
    {
        var chip = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = new Thickness(11, 5),
            Content = new Label
            {
                Text = text,
                FontSize = LotusUi.Fs(_state, 14),
                VerticalOptions = LayoutOptions.Center,
            },
        };
        AttachTap(chip, () => SelectTheme(theme));
        return chip;
    }

    private void UpdateThemeChipStyles()
    {
        if (!_chipsBuilt) BuildThemeChipsOnce();
        var p = _state.Palette;
        StyleThemeChip(_allThemeChip, _selectedTheme is null, p);
        foreach (var kv in _themeChipMap)
            StyleThemeChip(kv.Value, _selectedTheme == kv.Key, p);
        foreach (var (minE, maxE, eChip) in _eloChipRefs)
            StyleThemeChip(eChip, _minEloFilter == minE && _maxEloFilter == maxE, p);
    }

    private static void StyleThemeChip(Border? chip, bool active, LotusPalette p)
    {
        if (chip is null) return;
        chip.BackgroundColor = active ? p.Primary.WithAlpha(0.18f) : p.Surface;
        chip.Stroke = active ? p.Primary : p.Border;
        if (chip.Content is Label lbl)
        {
            lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
            lbl.TextColor = active ? p.Primary : p.Text;
        }
    }

    private void UpdateRushButtonAndHeader()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        if (_rushActive)
        {
            int sec = Math.Max(0, _rushRemainingMs / 1000);
            _rushBtn.BackgroundColor = p.Coral.WithAlpha(0.16f);
            _rushBtn.Stroke = p.Coral;
            _rushBtnLabel.TextColor = p.Coral;
            _rushBtnLabel.Text = $"{sec / 60:0}:{sec % 60:00} | {_rushScore} | {new string('✕', _rushStrikes)}";
        }
        else
        {
            _rushBtn.BackgroundColor = p.SurfaceElevated;
            _rushBtn.Stroke = p.Border;
            _rushBtnLabel.TextColor = p.Amber;
            _rushBtnLabel.Text = _state.BestRushScore > 0 ? $"Rush ({_state.BestRushScore})" : "Rush 3m";
        }
        _ = s;
    }

    private void RefreshPuzzlesOnly()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        UpdateThemeChipStyles();
        UpdateRushButtonAndHeader();

        _dailyPuzzleBtn.BackgroundColor = _dailyOnlineIsRawStart ? p.Sky.WithAlpha(0.18f) : p.Surface;
        _dailyPuzzleBtn.Stroke = _dailyOnlineIsRawStart ? p.Sky : p.Border;
        _dailyPuzzleBtnLbl.TextColor = _dailyOnlineIsRawStart ? p.Sky : p.Primary;
        _dailyPuzzleBtnLbl.Text = s.GlobalDailyPuzzleCta;
        _dailyPuzzleBtnLbl.FontSize = LotusUi.Fs(_state, 13.5);

        bool blindfoldOn = _state.BlindfoldTrainingEnabled;
        _blindfoldChip.BackgroundColor = blindfoldOn ? p.Primary.WithAlpha(0.22f) : p.SurfaceElevated;
        _blindfoldChip.Stroke = blindfoldOn ? p.Primary : p.Border;
        _blindfoldChipLbl.Text = blindfoldOn
            ? (isAr ? "الأعمى ✓" : "Blindfold ✓")
            : (isAr ? "وضع أعمى" : "Blindfold");
        _blindfoldChipLbl.TextColor = blindfoldOn ? p.Primary : p.Text;
        _blindfoldChipLbl.FontSize = LotusUi.Fs(_state, 13);

        var puzzle = CurrentPuzzle;
        bool solvedBefore = _state.SolvedPuzzleIds.Contains(puzzle.Id);

        _puzzleCard.BackgroundColor = p.Surface;
        _puzzleCard.Stroke = _puzzleStatus == PuzzleStatus.Solved
            ? p.Emerald
            : (_puzzleStatus == PuzzleStatus.Wrong ? p.Coral : p.Border);

        _puzzleSideSwatch.Color = _puzzlePlayerSide == Side.White
            ? Color.FromArgb("#F6F4F1")
            : Color.FromArgb("#1E293B");
        _puzzleTitleLabel.Text = puzzle.Title(isAr);
        _puzzleTitleLabel.TextColor = p.Text;
        _puzzleTitleLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _puzzleSolvedCheck.IsVisible = solvedBefore;
        _puzzleSolvedCheck.TextColor = p.Emerald;
        _puzzleSolvedCheck.FontSize = LotusUi.Fs(_state, 14);

        _puzzleStatusLabel.Text = _puzzleStatus switch
        {
            PuzzleStatus.Solved => s.PuzzleSolved,
            PuzzleStatus.Wrong => s.WrongMove,
            _ => _puzzlePlayerSide == Side.White ? s.FindBestMoveWhite : s.FindBestMoveBlack,
        };
        _puzzleStatusLabel.FontSize = LotusUi.Fs(_state, 14);
        _puzzleStatusLabel.TextColor = _puzzleStatus switch
        {
            PuzzleStatus.Solved => p.Emerald,
            PuzzleStatus.Wrong => p.Coral,
            _ => p.TextMuted,
        };

        _puzzleRatingPill.BackgroundColor = p.Primary.WithAlpha(0.14f);
        _puzzleRatingLabel.Text = $"{puzzle.Rating} • {_puzzleIndex + 1}/{_filteredPuzzles.Count}";
        _puzzleRatingLabel.TextColor = p.Primary;
        _puzzleRatingLabel.FontSize = LotusUi.Fs(_state, 13.5);

        _rushBtnLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _puzzleHintText.IsVisible = _hintStep > 0 && _puzzleStatus != PuzzleStatus.Solved;
        _puzzleHintText.Text = puzzle.HintText(isAr);
        _puzzleHintText.TextColor = p.Amber;
        _puzzleHintText.FontSize = LotusUi.Fs(_state, 14.5);

        var arrows = new List<BoardArrow>();
        var circles = new List<BoardCircle>();
        var badges = new List<BoardBadge>();

        if (_puzzleStatus != PuzzleStatus.Solved && _hintStep > 0 && _moveCursor < puzzle.MovesUci.Count &&
            ChessMove.TryParseUci(puzzle.MovesUci[_moveCursor], out var exp))
        {
            if (_hintStep == 1) circles.Add(new BoardCircle(exp.From, p.Amber));
            else arrows.Add(new BoardArrow(exp.From, exp.To, p.Emerald));
        }

        if (_lastMove is { } lm && _puzzleStatus == PuzzleStatus.Solved)
            badges.Add(new BoardBadge(lm.To, "✓", p.Emerald));

        _puzzleBoard.Position = _puzzlePos;
        _puzzleBoard.Orientation = _puzzlePlayerSide;
        _puzzleBoard.BoardTheme = _state.BoardTheme;
        _puzzleBoard.PieceStyle = _state.PieceStyle;
        _puzzleBoard.ShowCoordinates = _state.ShowCoordinates;
        _puzzleBoard.ReduceMotion = _state.ReduceMotion;
        _puzzleBoard.HidePieces = _state.BlindfoldTrainingEnabled;
        _puzzleBoard.LastMove = _lastMove;
        _puzzleBoard.InteractiveSide = _puzzleStatus == PuzzleStatus.Solved ? null : _puzzlePlayerSide;
        _puzzleBoard.Arrows = arrows;
        _puzzleBoard.Circles = circles;
        if (_puzzleStatus != PuzzleStatus.Wrong)
            _puzzleBoard.Badges = badges;

        _prevPuzzleBtn.BackgroundColor = p.SurfaceElevated;
        _prevPuzzleBtn.TextColor = p.Text;
        _prevPuzzleBtn.FontSize = LotusUi.Fs(_state, 16);
        _nextPuzzleBtn.BackgroundColor = p.SurfaceElevated;
        _nextPuzzleBtn.TextColor = p.Text;
        _nextPuzzleBtn.FontSize = LotusUi.Fs(_state, 16);
        _hintOrRetryBtn.FontSize = LotusUi.Fs(_state, 13);
        _solutionOrNextBtn.FontSize = LotusUi.Fs(_state, 13);

        _hintOrRetryBtn.Text = _puzzleStatus == PuzzleStatus.Solved ? s.Retry : s.Hint;
        _hintOrRetryBtn.BackgroundColor = p.SurfaceElevated;
        _hintOrRetryBtn.TextColor = p.Text;
        _hintOrRetryBtn.BorderColor = p.Border;
        _hintOrRetryBtn.BorderWidth = 1;

        _solutionOrNextBtn.Text = _puzzleStatus == PuzzleStatus.Solved ? s.NextPuzzle : s.ShowSolution;
        _solutionOrNextBtn.BackgroundColor = _puzzleStatus == PuzzleStatus.Solved ? p.Primary : p.SurfaceElevated;
        _solutionOrNextBtn.TextColor = _puzzleStatus == PuzzleStatus.Solved ? p.OnPrimary : p.Text;
        _solutionOrNextBtn.BorderColor = p.Border;
        _solutionOrNextBtn.BorderWidth = _puzzleStatus == PuzzleStatus.Solved ? 0 : 1;
    }

    private void RebuildEndgamesList()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        var stack = new VerticalStackLayout { Spacing = 10 };
        stack.Add(new Label { Text = s.EndgamesSubtitle, FontSize = LotusUi.Fs(_state, 13), TextColor = p.TextMuted });

        foreach (string cat in EndgamesData.Categories)
        {
            stack.Add(new Label
            {
                Text = s.EndgameCategoryLabel(cat),
                FontSize = LotusUi.Fs(_state, 15.5),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Text,
                Margin = new Thickness(0, 6, 0, 2),
            });

            foreach (var drill in EndgamesData.All.Where(d => d.Category == cat))
            {
                bool done = _state.MasteredEndgameIds.Contains(drill.Id);
                var goalColor = drill.Goal == EndgameGoal.Win ? p.Emerald : p.Sky;

                var row = new Grid
                {
                    ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                    ColumnSpacing = 12,
                };
                row.Add(new Border
                {
                    WidthRequest = 38,
                    HeightRequest = 38,
                    BackgroundColor = (done ? p.Emerald : p.Amber).WithAlpha(0.15f),
                    StrokeThickness = 0,
                    StrokeShape = new RoundRectangle { CornerRadius = 19 },
                    Content = LotusUi.Icon(done ? "ic_check.png" : "ic_crown.png", 20),
                }, 0, 0);

                row.Add(new VerticalStackLayout
                {
                    Spacing = 4,
                    VerticalOptions = LayoutOptions.Center,
                    Children =
                    {
                        new Label { Text = drill.Title(isAr), FontSize = LotusUi.Fs(_state, 14.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                        new HorizontalStackLayout
                        {
                            Spacing = 8,
                            Children =
                            {
                                LotusUi.Pill(drill.Goal == EndgameGoal.Win ? s.GoalWin : s.GoalDraw, goalColor),
                                new Label { Text = new string('★', drill.Difficulty), FontSize = LotusUi.Fs(_state, 14), TextColor = p.Amber, VerticalOptions = LayoutOptions.Center },
                            },
                        },
                    },
                }, 1, 0);
                row.Add(LotusUi.Icon(isAr ? "ic_chevron_left.png" : "ic_chevron_right.png", 18), 2, 0);

                var card = new Border
                {
                    BackgroundColor = p.Surface,
                    Stroke = done ? p.Emerald.WithAlpha(0.5f) : p.Border,
                    StrokeThickness = 1,
                    StrokeShape = new RoundRectangle { CornerRadius = 14 },
                    Padding = new Thickness(12, 10),
                    Content = row,
                };
                AttachTap(card, async () => await Navigation.PushAsync(new EndgamePlayPage(_state, _sound, _engine, drill, _cloud, _voice)));
                stack.Add(card);
            }
        }

        _endgamesHost.Content = LotusUi.ConstrainColumn(stack);
    }

    private void RebuildFoundationsList()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        var stack = new VerticalStackLayout { Spacing = 10 };
        stack.Add(new Label { Text = s.FoundationsSubtitle, FontSize = LotusUi.Fs(_state, 13.5), TextColor = p.TextMuted });

        EloProjection proj = _state.EloProjection;
        stack.Add(LotusUi.BuildCoachBubble(
            p,
            isAr ? $"هدف التصنيف القادم: {proj.TargetElo} Elo" : $"Next Elo Milestone: {proj.TargetElo} Elo",
            isAr ? proj.SummaryAr : proj.SummaryEn,
            badgeText: $"{proj.EstimatedWeeks}w",
            accent: p.Sky,
            state: _state,
            voiceCoach: _voice));

        stack.Add(LotusUi.GroupedSection(
            isAr ? "تحدي الكأس الختامي" : "Mastery Cup Challenge",
            [
                LotusUi.GroupedRow(
                    "ic_trophy.png",
                    s.SectionCupTitle,
                    s.SectionCupSub,
                    p.Amber,
                    p,
                    _state,
                    () => Navigation.PushAsync(RankTestPage.ForSectionCup(_state, _sound, _voice)),
                    badge: _state.CompletedCupIds.Contains("foundations_cup_1") ? "✓" : "8",
                    badgeColor: _state.CompletedCupIds.Contains("foundations_cup_1") ? p.Emerald : p.Amber)
            ],
            p,
            _state));

        // 14-Chapter / 42-Section / 162-Lesson / 5,297-Snippet Lotus Curriculum
        if (!LotusCoursesDatabase.IsLoaded)
        {
            stack.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 16,
                Content = new Label
                {
                    Text = isAr ? "جاري تحميل المسار التعليمي الكامل (14 فصلاً)..." : "Loading complete 14-chapter curriculum...",
                    FontSize = LotusUi.Fs(_state, 14),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            });
            _foundationsHost.Content = LotusUi.ConstrainColumn(stack);
            _ = Task.Run(() => _ = LotusCoursesDatabase.Instance).ContinueWith(_ =>
                MainThread.BeginInvokeOnMainThread(RebuildFoundationsList));
            return;
        }

        var lotusDb = LotusCoursesDatabase.Instance;
        int totalLotusLessons = lotusDb.TotalLessons;
        int doneLotusLessons = lotusDb.Chapters.SelectMany(c => c.AllLessons).Count(l => _state.CompletedCourseLessonIds.Contains(l.Id));

        stack.Add(new Label
        {
            Text = isAr ? $"المسار التعليمي الكامل ({lotusDb.TotalChapters} فصلاً • {totalLotusLessons} درساً)" : $"Complete Mastery Path ({lotusDb.TotalChapters} Chapters • {totalLotusLessons} Lessons)",
            FontSize = LotusUi.Fs(_state, 17),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            LineBreakMode = LineBreakMode.WordWrap,
            Margin = new Thickness(0, 6, 0, 0),
        });
        stack.Add(new Label
        {
            Text = isAr
                ? $"التقدّم: {doneLotusLessons}/{totalLotusLessons} درس • {lotusDb.TotalSnippets:N0} خطوة واختبار تفاعلي"
                : $"Progress: {doneLotusLessons}/{totalLotusLessons} lessons • {lotusDb.TotalSnippets:N0} interactive steps & quizzes",
            FontSize = LotusUi.Fs(_state, 13),
            TextColor = p.TextMuted,
            LineBreakMode = LineBreakMode.WordWrap,
        });

        foreach (LotusCourseChapter chapter in lotusDb.Chapters)
        {
            var chapterLessons = chapter.AllLessons.ToList();
            int doneCount = chapterLessons.Count(l => _state.CompletedCourseLessonIds.Contains(l.Id));
            bool allDone = chapterLessons.Count > 0 && doneCount == chapterLessons.Count;
            bool expanded = _expandedLotusChapters.Contains(chapter.ChapterId);
            Color chAccent = allDone ? p.Emerald : p.Primary;

            var chStack = new VerticalStackLayout { Spacing = 8 };
            var chHeaderGrid = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 8,
            };
            chHeaderGrid.Add(new VerticalStackLayout
            {
                Spacing = 2,
                Children =
                {
                    new Label
                    {
                        Text = chapter.Title(isAr),
                        FontSize = LotusUi.Fs(_state, 14.5),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = p.Text,
                        LineBreakMode = LineBreakMode.WordWrap,
                    },
                    new Label
                    {
                        Text = isAr
                            ? $"{chapter.Sections.Count} أقسام • {chapterLessons.Count} دروس"
                            : $"{chapter.Sections.Count} sections • {chapterLessons.Count} lessons",
                        FontSize = LotusUi.Fs(_state, 12.5),
                        TextColor = p.TextMuted,
                    },
                },
            }, 0, 0);
            chHeaderGrid.Add(LotusUi.Pill($"{doneCount}/{chapterLessons.Count}", chAccent, fontSize: LotusUi.Fs(_state, 11.5)), 1, 0);
            chHeaderGrid.Add(new Label
            {
                Text = expanded ? "▾" : "▸",
                FontSize = LotusUi.Fs(_state, 16),
                TextColor = p.Primary,
                VerticalOptions = LayoutOptions.Center,
            }, 2, 0);

            string capturedChId = chapter.ChapterId;
            AttachTap(chHeaderGrid, () =>
            {
                if (!_expandedLotusChapters.Add(capturedChId))
                    _expandedLotusChapters.Remove(capturedChId);
                RebuildFoundationsList();
            });
            chStack.Add(chHeaderGrid);

            if (expanded)
            {
                foreach (LotusCourseSection sec in chapter.Sections)
                {
                    chStack.Add(new Label
                    {
                        Text = sec.Title(isAr),
                        FontSize = LotusUi.Fs(_state, 13.5),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = p.Primary,
                        LineBreakMode = LineBreakMode.WordWrap,
                        Margin = new Thickness(2, 6, 2, 0),
                    });
                    if (!string.IsNullOrWhiteSpace(sec.Introduction(isAr)))
                    {
                        chStack.Add(new Label
                        {
                            Text = sec.Introduction(isAr),
                            FontSize = LotusUi.Fs(_state, 12),
                            TextColor = p.TextMuted,
                            LineBreakMode = LineBreakMode.WordWrap,
                            Margin = new Thickness(2, 0, 2, 2),
                        });
                    }

                    foreach (LotusCourseLesson cLesson in sec.Lessons)
                    {
                        bool lesDone = _state.CompletedCourseLessonIds.Contains(cLesson.Id);
                        int quizCount = cLesson.Snippets.Count(sn => sn.Quiz is not null);
                        var lesRow = new Grid
                        {
                            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                            ColumnSpacing = 10,
                        };
                        lesRow.Add(LotusUi.Icon(lesDone ? "ic_check.png" : "ic_play_arrow.png", 16), 0, 0);
                        lesRow.Add(new VerticalStackLayout
                        {
                            Spacing = 1,
                            VerticalOptions = LayoutOptions.Center,
                            Children =
                            {
                                new Label
                                {
                                    Text = cLesson.Title(isAr),
                                    FontSize = LotusUi.Fs(_state, 13.5),
                                    FontAttributes = lesDone ? FontAttributes.Bold : FontAttributes.None,
                                    TextColor = lesDone ? p.Emerald : p.Text,
                                    LineBreakMode = LineBreakMode.WordWrap,
                                },
                                new Label
                                {
                                    Text = quizCount > 0
                                        ? (isAr ? $"{cLesson.Snippets.Count} خطوة • {quizCount} اختبار" : $"{cLesson.Snippets.Count} steps • {quizCount} quiz")
                                        : (isAr ? $"{cLesson.Snippets.Count} خطوة" : $"{cLesson.Snippets.Count} steps"),
                                    FontSize = LotusUi.Fs(_state, 11.5),
                                    TextColor = p.TextMuted,
                                },
                            },
                        }, 1, 0);
                        lesRow.Add(LotusUi.Pill($"+{cLesson.XpReward} XP", lesDone ? p.Emerald : p.Primary, fontSize: LotusUi.Fs(_state, 11)), 2, 0);

                        var lesCard = new Border
                        {
                            BackgroundColor = lesDone ? p.Emerald.WithAlpha(0.10f) : p.SurfaceElevated,
                            Stroke = lesDone ? p.Emerald.WithAlpha(0.45f) : p.Border,
                            StrokeThickness = 1,
                            StrokeShape = new RoundRectangle { CornerRadius = 10 },
                            Padding = new Thickness(10, 8),
                            Content = lesRow,
                        };
                        LotusCourseChapter capturedCh = chapter;
                        LotusCourseLesson capturedLes = cLesson;
                        AttachTap(lesCard, async () => await Navigation.PushAsync(new CourseLessonPage(_state, _sound, capturedCh, capturedLes, _voice, _engine, _api)));
                        chStack.Add(lesCard);
                    }
                }
            }

            stack.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = allDone ? p.Emerald.WithAlpha(0.55f) : (expanded ? p.Primary.WithAlpha(0.45f) : p.Border),
                StrokeThickness = expanded ? 1.4 : 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 12,
                Content = chStack,
            });
        }

        if (lotusDb.Checkpoints.Count > 0)
        {
            var cpRows = lotusDb.Checkpoints.Select(cp => LotusUi.GroupedRow(
                "ic_trophy.png",
                cp.Title(isAr),
                cp.Plan(isAr),
                p.Amber,
                p,
                _state,
                () => Navigation.PushAsync(RankTestPage.ForSectionCup(_state, _sound, _voice)),
                badge: _state.CompletedCheckpointIds.Contains(cp.Id) ? "✓" : $"#{cp.Index}",
                badgeColor: _state.CompletedCheckpointIds.Contains(cp.Id) ? p.Emerald : p.Amber)).ToList();
            stack.Add(LotusUi.GroupedSection(isAr ? "نقاط التفتيش الـ 4" : "4 Mastery Checkpoints", cpRows, p, _state));
        }

        stack.Add(new Label
        {
            Text = isAr ? "تمارين تأسيسية سريعة" : "Quick Foundations Drills",
            FontSize = LotusUi.Fs(_state, 15.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            Margin = new Thickness(0, 8, 0, 0),
        });

        foreach (var lesson in FoundationsData.All)
        {
            bool done = _state.CompletedFoundationIds.Contains(lesson.Id);
            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 12,
            };
            row.Add(new Border
            {
                WidthRequest = 40,
                HeightRequest = 40,
                BackgroundColor = (done ? p.Emerald : p.Sky).WithAlpha(0.15f),
                StrokeThickness = 0,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Content = done
                    ? LotusUi.Icon("ic_check.png", 20)
                    : new Label
                    {
                        Text = lesson.Order.ToString(),
                        FontSize = LotusUi.Fs(_state, 16),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = p.Sky,
                        HorizontalTextAlignment = TextAlignment.Center,
                        VerticalTextAlignment = TextAlignment.Center,
                    },
            }, 0, 0);

            row.Add(new VerticalStackLayout
            {
                Spacing = 4,
                VerticalOptions = LayoutOptions.Center,
                Children =
                {
                    new HorizontalStackLayout
                    {
                        Spacing = 6,
                        Children =
                        {
                            LotusUi.Pill(lesson.Badge(isAr), p.Sky),
                        },
                    },
                    new Label { Text = lesson.Title(isAr), FontSize = LotusUi.Fs(_state, 15), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                    new Label { Text = lesson.Description(isAr), FontSize = LotusUi.Fs(_state, 14), TextColor = p.TextMuted, MaxLines = 2, LineBreakMode = LineBreakMode.TailTruncation },
                },
            }, 1, 0);
            row.Add(LotusUi.Icon(isAr ? "ic_chevron_left.png" : "ic_chevron_right.png", 18), 2, 0);

            var card = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = done ? p.Emerald.WithAlpha(0.55f) : p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 12,
                Content = row,
            };
            AttachTap(card, async () => await Navigation.PushAsync(OpeningDrillPage.ForFoundation(_state, _sound, lesson, _voice)));
            stack.Add(card);
        }

        _foundationsHost.Content = LotusUi.ConstrainColumn(stack);
    }

    private static void AttachTap(View v, Action action)
    {
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => action();
        v.GestureRecognizers.Add(tap);
    }
}
