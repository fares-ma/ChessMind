using ChessMind.Core.Chess;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class PlayPage : ContentPage
{
    private sealed record PlayedRecord(string San, string Uci, string FenAfter, ChessMove Move, int Ply);

    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly ChessAiEngine _engine;
    private readonly MauiVoiceCoachService _voice;
    private readonly ChessMindApiClient? _api;

    private ChessPosition _startPos = ChessPosition.Initial();
    private string _startFen = ChessPosition.InitialFen;
    private ChessPosition _livePos = ChessPosition.Initial();
    private readonly List<PlayedRecord> _history = [];
    private readonly List<(Border Chip, Label Label)> _moveChipRefs = [];
    private int _viewPly;
    private Side _playerSide = Side.White;
    private Side _orientation = Side.White;
    private BotLevel _botLevel = BotCatalog.All[2];
    private bool _isLocalTwoPlayer;
    private TimeControlOption _timeControl = TimeControlOption.Unlimited;
    private int _whiteRemainingMs;
    private int _blackRemainingMs;
    private bool _isThinking;
    private ChessMove? _hintMove;
    private EngineEvaluation? _evaluation = new(Centipawns: 20, Depth: 0);
    private Side? _resignedSide;
    private Side? _timeoutWinner;
    private bool _gameSaved;
    private string _gameId = $"game_{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}";
    private int _sessionToken;
    private IDispatcherTimer? _clockTimer;
    private bool _subscribed;

    // UI elements
    private readonly Label _titleLabel;
    private readonly HorizontalStackLayout _movesStrip;
    private readonly Microsoft.Maui.Controls.ScrollView _movesScroll;
    private readonly Label _bannerLabel;
    private readonly Border _topStrip;
    private readonly BoxView _topSwatch;
    private readonly Label _topNameLabel;
    private readonly ActivityIndicator _topSpinner;
    private readonly Border _topClockBox;
    private readonly Label _topClockLabel;
    private readonly Border _bottomStrip;
    private readonly BoxView _bottomSwatch;
    private readonly Label _bottomNameLabel;
    private readonly ActivityIndicator _bottomSpinner;
    private readonly Border _bottomClockBox;
    private readonly Label _bottomClockLabel;
    private readonly ChessEvalBarView _evalBar;
    private readonly ChessBoardView _boardView;
    private readonly Button _newGameBtn;
    private readonly Button _flipBtn;
    private readonly Button _hintBtn;
    private readonly Button _undoBtn;
    private readonly Button _prevBtn;
    private readonly Button _nextBtn;
    private readonly Button _endActionBtn;
    private readonly Button _coachPlayoutBtn;
    private readonly ContentView _materialStripHost = new();

    public PlayPage(
        AppStateService state,
        MauiSoundService sound,
        ChessAiEngine engine,
        MauiVoiceCoachService voiceCoach,
        ChessMindApiClient? apiClient = null)
    {
        _state = state;
        _sound = sound;
        _engine = engine;
        _voice = voiceCoach;
        _api = apiClient;
        _botLevel = BotCatalog.All.FirstOrDefault(b => b.Id == state.TrainingPlan.RecommendedBotId) ?? BotCatalog.All[2];

        Shell.SetNavBarIsVisible(this, false);
        SafeAreaEdges = SafeAreaEdges.All;

        _titleLabel = new Label { FontSize = LotusUi.Fs(state, 20), FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
        _newGameBtn = new Button { FontSize = LotusUi.Fs(state, 13), CornerRadius = 10, Padding = new Thickness(10, 6) };
        _newGameBtn.Clicked += async (_, _) => await OpenNewGameModalAsync();
        _flipBtn = new Button { Text = "⇅", FontSize = LotusUi.Fs(state, 15), CornerRadius = 10, Padding = new Thickness(12, 6) };
        _flipBtn.Clicked += (_, _) =>
        {
            _orientation = _orientation.Opposite();
            RefreshUi();
        };

        _movesStrip = new HorizontalStackLayout { Spacing = 6, Padding = new Thickness(4, 2) };
        _movesScroll = new Microsoft.Maui.Controls.ScrollView
        {
            Orientation = ScrollOrientation.Horizontal,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
            HeightRequest = 36,
            Content = _movesStrip,
        };
        _bannerLabel = new Label
        {
            FontSize = LotusUi.Fs(state, 14.5),
            FontAttributes = FontAttributes.Bold,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalOptions = LayoutOptions.Center,
            HeightRequest = 36,
        };

        (_topStrip, _topSwatch, _topNameLabel, _topSpinner, _topClockBox, _topClockLabel) = CreatePlayerStrip(state);
        (_bottomStrip, _bottomSwatch, _bottomNameLabel, _bottomSpinner, _bottomClockBox, _bottomClockLabel) = CreatePlayerStrip(state);

        _evalBar = new ChessEvalBarView { WidthRequest = 22, VerticalOptions = LayoutOptions.Center };
        _boardView = new ChessBoardView
        {
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
            ReduceMotion = state.ReduceMotion,
        };
        _boardView.MovePlayed += OnUserMovePlayed;

        _hintBtn = new Button { FontSize = LotusUi.Fs(state, 14), CornerRadius = 10, Padding = new Thickness(6, 8) };
        _hintBtn.Clicked += async (_, _) => await RequestHintAsync();

        _undoBtn = new Button { FontSize = LotusUi.Fs(state, 14), CornerRadius = 10, Padding = new Thickness(6, 8) };
        _undoBtn.Clicked += (_, _) => UndoMove();

        _prevBtn = new Button { Text = "‹", FontSize = LotusUi.Fs(state, 16), CornerRadius = 10, Padding = new Thickness(6, 6) };
        _prevBtn.Clicked += (_, _) => JumpToPly(_viewPly - 1);

        _nextBtn = new Button { Text = "›", FontSize = LotusUi.Fs(state, 16), CornerRadius = 10, Padding = new Thickness(6, 6) };
        _nextBtn.Clicked += (_, _) => JumpToPly(_viewPly + 1);

        _endActionBtn = new Button { FontSize = LotusUi.Fs(state, 14), CornerRadius = 10, Padding = new Thickness(6, 8) };
        _endActionBtn.Clicked += async (_, _) => await OnEndActionClickedAsync();

        _coachPlayoutBtn = new Button
        {
            FontSize = LotusUi.Fs(state, 13.5),
            FontAttributes = FontAttributes.Bold,
            CornerRadius = 10,
            Padding = new Thickness(10, 7),
        };
        _coachPlayoutBtn.Clicked += async (_, _) =>
        {
            await Navigation.PushAsync(new PlayoutPage(
                _state,
                _engine,
                _sound,
                DisplayedPosition.ToFen(),
                _playerSide,
                _state.Strings.PlayoutTitle,
                voiceCoach: _voice,
                api: _api));
        };

        BuildLayout();
        Subscribe();
        RefreshUi();
    }

    private bool IsGameOver => _livePos.IsGameOver || _resignedSide is not null || _timeoutWinner is not null;
    private bool IsViewingLive => _viewPly == _history.Count;

    private ChessPosition DisplayedPosition
    {
        get
        {
            if (_viewPly <= 0) return _startPos;
            if (_viewPly >= _history.Count) return _livePos;
            return ChessPosition.FromFen(_history[_viewPly - 1].FenAfter);
        }
    }

    private ChessMove? DisplayedLastMove =>
        (_viewPly > 0 && _viewPly <= _history.Count) ? _history[_viewPly - 1].Move : null;

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
        ConsumePendingPractice();
        if (_timeControl != TimeControlOption.Unlimited && !IsGameOver && _history.Count > 0 && _clockTimer is not null && !_clockTimer.IsRunning)
            _clockTimer.Start();
        RefreshUi();
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _clockTimer?.Stop();
        _voice?.Stop();
    }

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnSettingsChanged;
        _state.PracticePositionRequested += OnPracticeRequested;
        _subscribed = true;
    }

    private void OnSettingsChanged() => MainThread.BeginInvokeOnMainThread(RefreshUi);

    private void OnPracticeRequested() => MainThread.BeginInvokeOnMainThread(ConsumePendingPractice);

    private void ConsumePendingPractice()
    {
        if (_state.PendingPracticePosition is { } req)
        {
            _state.PendingPracticePosition = null;
            StartFromFen(req.Fen, req.PlayerSide);
        }
    }

    private static (Border Strip, BoxView Swatch, Label Name, ActivityIndicator Spinner, Border ClockBox, Label Clock) CreatePlayerStrip(AppStateService state)
    {
        var swatch = new BoxView { WidthRequest = 20, HeightRequest = 20, CornerRadius = 5, VerticalOptions = LayoutOptions.Center };
        var name = new Label { FontSize = LotusUi.Fs(state, 13.5), FontAttributes = FontAttributes.Bold, LineBreakMode = LineBreakMode.TailTruncation, VerticalOptions = LayoutOptions.Center };
        var spinner = new ActivityIndicator { WidthRequest = 16, HeightRequest = 16, IsVisible = false, IsRunning = false, VerticalOptions = LayoutOptions.Center };
        var clockLabel = new Label { FontSize = LotusUi.Fs(state, 13.5), FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
        var clockBox = new Border
        {
            StrokeThickness = 0,
            StrokeShape = new RoundRectangle { CornerRadius = 8 },
            Padding = new Thickness(8, 4),
            IsVisible = false,
            Content = clockLabel,
        };

        var row = new Grid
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
        row.Add(swatch, 0, 0);
        row.Add(name, 1, 0);
        row.Add(spinner, 2, 0);
        row.Add(clockBox, 3, 0);

        var strip = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(10, 7),
            Content = row,
        };
        return (strip, swatch, name, spinner, clockBox, clockLabel);
    }

    private void BuildLayout()
    {
        var mainGrid = new Grid
        {
            RowSpacing = 8,
            ColumnSpacing = 16,
            Padding = new Thickness(14, 10, 14, 12),
        };

        var header = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 8,
        };
        header.Add(_titleLabel, 0, 0);
        header.Add(_newGameBtn, 1, 0);
        header.Add(_flipBtn, 2, 0);

        var stripContainer = new Grid();
        stripContainer.Add(_movesScroll);
        stripContainer.Add(_bannerLabel);

        var boardRow = new Grid
        {
            FlowDirection = FlowDirection.LeftToRight,
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
            VerticalOptions = LayoutOptions.Center,
            HorizontalOptions = LayoutOptions.Center,
        };
        boardRow.Add(_evalBar, 0, 0);
        boardRow.Add(_boardView, 1, 0);

        var toolbar = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 6,
        };
        toolbar.Add(_hintBtn, 0, 0);
        toolbar.Add(_undoBtn, 1, 0);
        toolbar.Add(_prevBtn, 2, 0);
        toolbar.Add(_nextBtn, 3, 0);
        toolbar.Add(_endActionBtn, 4, 0);

        var controlsStack = new VerticalStackLayout
        {
            Spacing = 6,
            Children = { _materialStripHost, toolbar, _coachPlayoutBtn },
        };

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 10,
            VerticalOptions = LayoutOptions.Center,
            Children = { header, _topStrip, stripContainer, _bottomStrip, controlsStack },
        };

        // Add all elements once for phone portrait vs wide tablet split adaptation without destroying views
        var phoneStack = new Grid
        {
            RowDefinitions =
            [
                new RowDefinition(GridLength.Auto),
                new RowDefinition(GridLength.Auto),
                new RowDefinition(GridLength.Auto),
                new RowDefinition(GridLength.Star),
                new RowDefinition(GridLength.Auto),
                new RowDefinition(GridLength.Auto),
            ],
            RowSpacing = 6,
        };

        bool? lastWide = null;
        double lastBoardSize = 0;

        void AdaptPlayLayout()
        {
            double w = mainGrid.Width;
            double h = mainGrid.Height;
            if (w <= 0) return;

            double evalReserved = _state.ShowEvalBarInPlay ? 32 : 0;
            BoardLayoutMetrics metrics = ResponsiveLayoutCalculator.ComputeBoardLayout(w, h, evalReserved);
            bool isWide = metrics.IsSplitSideBySide;
            double boardSize = isWide
                ? metrics.BoardSize
                : Math.Clamp(Math.Min(metrics.BoardSize, h > 380 ? h - 300 : metrics.BoardSize), 240, 540);

            if (Math.Abs(boardSize - lastBoardSize) >= 6)
            {
                _boardView.WidthRequest = boardSize;
                _boardView.HeightRequest = boardSize;
                _evalBar.HeightRequest = boardSize;
                lastBoardSize = boardSize;
            }

            if (lastWide == isWide) return;
            lastWide = isWide;

            mainGrid.Children.Clear();
            sidePanel.Children.Clear();
            phoneStack.Children.Clear();

            if (isWide)
            {
                mainGrid.RowDefinitions = [new RowDefinition(GridLength.Star)];
                mainGrid.ColumnDefinitions =
                [
                    new ColumnDefinition(new GridLength(1.12, GridUnitType.Star)),
                    new ColumnDefinition(new GridLength(0.88, GridUnitType.Star)),
                ];
                sidePanel.Children.Add(header);
                sidePanel.Children.Add(_topStrip);
                sidePanel.Children.Add(stripContainer);
                sidePanel.Children.Add(_bottomStrip);
                sidePanel.Children.Add(controlsStack);
                mainGrid.Add(boardRow, 0, 0);
                mainGrid.Add(new ScrollView { VerticalOptions = LayoutOptions.Center, Content = sidePanel }, 1, 0);
            }
            else
            {
                mainGrid.RowDefinitions = [new RowDefinition(GridLength.Star)];
                mainGrid.ColumnDefinitions = [new ColumnDefinition(GridLength.Star)];
                phoneStack.Add(header, 0, 0);
                phoneStack.Add(stripContainer, 0, 1);
                phoneStack.Add(_topStrip, 0, 2);
                phoneStack.Add(boardRow, 0, 3);
                phoneStack.Add(_bottomStrip, 0, 4);
                phoneStack.Add(controlsStack, 0, 5);
                mainGrid.Add(phoneStack, 0, 0);
            }
        }

        mainGrid.SizeChanged += (_, _) => AdaptPlayLayout();
        Content = mainGrid;
    }

    private void StartFromFen(string fen, Side playerSide)
    {
        _sessionToken++;
        _clockTimer?.Stop();

        _startFen = string.IsNullOrWhiteSpace(fen) ? ChessPosition.InitialFen : fen;
        _startPos = ChessPosition.FromFen(_startFen);
        _livePos = _startPos;
        _history.Clear();
        _moveChipRefs.Clear();
        _movesStrip.Clear();
        _viewPly = 0;
        _playerSide = playerSide;
        _orientation = playerSide;
        _isLocalTwoPlayer = false;
        _timeControl = TimeControlOption.Unlimited;
        _isThinking = false;
        _hintMove = null;
        _evaluation = new EngineEvaluation(Centipawns: 0, Depth: 0);
        _resignedSide = null;
        _timeoutWinner = null;
        _gameSaved = false;
        _gameId = $"practice_{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}";
        _boardView.ClearSelection();

        RefreshUi();
        if (_livePos.SideToMove != _playerSide)
        {
            _ = RequestEngineMoveAsync();
        }
    }

    private void StartNewGame(
        Side? side,
        bool randomSide,
        BotLevel bot,
        bool twoPlayer,
        TimeControlOption tc)
    {
        _sessionToken++;
        _clockTimer?.Stop();

        Side chosen = randomSide
            ? (Random.Shared.Next(2) == 0 ? Side.White : Side.Black)
            : (side ?? Side.White);

        _startFen = ChessPosition.InitialFen;
        _startPos = ChessPosition.Initial();
        _livePos = _startPos;
        _history.Clear();
        _moveChipRefs.Clear();
        _movesStrip.Clear();
        _viewPly = 0;
        _playerSide = chosen;
        _orientation = twoPlayer ? Side.White : chosen;
        _botLevel = bot;
        _isLocalTwoPlayer = twoPlayer;
        _timeControl = tc;
        _whiteRemainingMs = tc.InitialSeconds() * 1000;
        _blackRemainingMs = tc.InitialSeconds() * 1000;
        _isThinking = false;
        _hintMove = null;
        _evaluation = new EngineEvaluation(Centipawns: 20, Depth: 0);
        _resignedSide = null;
        _timeoutWinner = null;
        _gameSaved = false;
        _gameId = $"game_{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}";
        _boardView.ClearSelection();

        EnsureClockTimer();
        RefreshUi();

        if (!twoPlayer && _livePos.SideToMove != _playerSide)
        {
            _ = RequestEngineMoveAsync();
        }
    }

    private void EnsureClockTimer()
    {
        _clockTimer?.Stop();
        if (_timeControl == TimeControlOption.Unlimited || IsGameOver) return;

        _clockTimer = Dispatcher.CreateTimer();
        _clockTimer.Interval = TimeSpan.FromMilliseconds(250);
        _clockTimer.Tick += (_, _) =>
        {
            if (IsGameOver || _history.Count == 0) return;
            if (_livePos.SideToMove == Side.White)
            {
                _whiteRemainingMs = Math.Max(0, _whiteRemainingMs - 250);
                if (_whiteRemainingMs == 0)
                {
                    _clockTimer?.Stop();
                    _timeoutWinner = Side.Black;
                    OnGameCompleted(showPopup: true);
                    return;
                }
            }
            else
            {
                _blackRemainingMs = Math.Max(0, _blackRemainingMs - 250);
                if (_blackRemainingMs == 0)
                {
                    _clockTimer?.Stop();
                    _timeoutWinner = Side.White;
                    OnGameCompleted(showPopup: true);
                    return;
                }
            }
            RefreshClocksOnly();
        };
        _clockTimer.Start();
    }

    private async void OnUserMovePlayed(object? sender, ChessMove move)
    {
        try
        {
            if (IsGameOver || _isThinking || !IsViewingLive) return;
            if (!_isLocalTwoPlayer && _livePos.SideToMove != _playerSide) return;
            if (!_livePos.IsLegal(move)) return;

            ApplyMove(move);
            RefreshUi();

            if (!IsGameOver && !_isLocalTwoPlayer && _livePos.SideToMove != _playerSide)
            {
                await RequestEngineMoveAsync();
            }
            else if (!IsGameOver)
            {
                _ = RefreshLiveEvaluationAsync();
            }
        }
        catch { }
    }

    private void ApplyMove(ChessMove move)
    {
        var norm = _livePos.NormalizeMove(move);
        bool isCapture = _livePos.PieceAt(norm.To) is not null ||
                         (_livePos.PieceAt(norm.From) is { Role: PieceRole.Pawn } &&
                          _livePos.EnPassantSquare is { } ep && norm.To == ep);
        bool isCastle = _livePos.PieceAt(norm.From) is { Role: PieceRole.King } &&
                        Math.Abs(norm.To.File - norm.From.File) == 2;

        if (_timeControl != TimeControlOption.Unlimited && _history.Count > 0)
        {
            int incMs = _timeControl.IncrementSeconds() * 1000;
            if (_livePos.SideToMove == Side.White) _whiteRemainingMs += incMs;
            else _blackRemainingMs += incMs;
        }

        string san = _livePos.ToSan(norm);
        _livePos = _livePos.PlayUnchecked(norm);
        _history.Add(new PlayedRecord(san, norm.Uci, _livePos.ToFen(), norm, _history.Count + 1));
        _viewPly = _history.Count;
        _hintMove = null;

        if (_livePos.IsGameOver) _sound.Play(SoundType.GameEnd);
        else if (_livePos.IsCheck) _sound.Play(SoundType.Check);
        else if (isCastle) _sound.Play(SoundType.Castle);
        else if (isCapture) _sound.Play(SoundType.Capture);
        else _sound.Play(SoundType.Move);

        if (_livePos.IsGameOver)
        {
            _clockTimer?.Stop();
            OnGameCompleted(showPopup: true);
        }
    }

    private async Task RequestEngineMoveAsync()
    {
        int token = _sessionToken;
        _isThinking = true;
        RefreshUi();

        try
        {
            string? uci = _api is { IsConfigured: true }
                ? await _api.ChooseBotMoveWithFallbackAsync(_livePos.ToFen(), _botLevel.Elo, _botLevel, _engine)
                : await _engine.ChooseBotMoveAsync(_livePos.ToFen(), _botLevel);
            if (token != _sessionToken || IsGameOver) return;
            if (!string.IsNullOrWhiteSpace(uci) && ChessMove.TryParseUci(uci, out var move) && _livePos.IsLegal(move))
            {
                ApplyMove(move);
            }
        }
        finally
        {
            if (token == _sessionToken)
            {
                _isThinking = false;
                RefreshUi();
                if (!IsGameOver) _ = RefreshLiveEvaluationAsync();
            }
        }
    }

    private async Task RefreshLiveEvaluationAsync()
    {
        if (!_state.ShowEvalBarInPlay || IsGameOver) return;
        int token = _sessionToken;
        string fen = _livePos.ToFen();
        try
        {
            var eval = await _engine.EvaluateAsync(fen, maxDepth: 4, timeBudgetMs: 280);
            if (token == _sessionToken && _livePos.ToFen() == fen)
            {
                _evaluation = eval;
                _evalBar.Centipawns = eval.Centipawns;
                _evalBar.MateIn = eval.MateIn;
                _evalBar.Invalidate();
            }
        }
        catch { }
    }

    private async Task RequestHintAsync()
    {
        if (IsGameOver || _isThinking) return;
        int token = _sessionToken;
        var eval = await _engine.EvaluateAsync(DisplayedPosition.ToFen(), maxDepth: 5, timeBudgetMs: 420);
        if (token == _sessionToken && !string.IsNullOrWhiteSpace(eval.BestMoveUci) &&
            ChessMove.TryParseUci(eval.BestMoveUci, out var m))
        {
            _hintMove = m;
            _evaluation = eval;
            RefreshUi();
        }
    }

    private void UndoMove()
    {
        if (_history.Count == 0 || _isThinking) return;
        _sessionToken++;

        int popCount = 1;
        if (!_isLocalTwoPlayer && _history.Count >= 2 && _livePos.SideToMove == _playerSide)
        {
            popCount = 2;
        }
        else if (!_isLocalTwoPlayer && _history.Count == 1 && _playerSide == Side.Black)
        {
            return;
        }

        int removeFrom = Math.Max(0, _history.Count - popCount);
        _history.RemoveRange(removeFrom, _history.Count - removeFrom);
        while (_moveChipRefs.Count > _history.Count)
        {
            int last = _moveChipRefs.Count - 1;
            _movesStrip.Remove(_moveChipRefs[last].Chip);
            _moveChipRefs.RemoveAt(last);
        }
        _livePos = _history.Count == 0
            ? _startPos
            : ChessPosition.FromFen(_history[^1].FenAfter);
        _viewPly = _history.Count;
        _hintMove = null;
        _resignedSide = null;
        _timeoutWinner = null;

        EnsureClockTimer();
        RefreshUi();
        _ = RefreshLiveEvaluationAsync();
    }

    private void JumpToPly(int ply)
    {
        _viewPly = Math.Clamp(ply, 0, _history.Count);
        _hintMove = null;
        RefreshUi();
    }

    private async Task OnEndActionClickedAsync()
    {
        if (IsGameOver)
        {
            _state.RequestOpenReview(BuildPgnString());
            await Shell.Current.GoToAsync("//games");
            return;
        }

        if (_history.Count == 0) return;
        _clockTimer?.Stop();
        _resignedSide = _isLocalTwoPlayer ? _livePos.SideToMove : _playerSide;
        _isThinking = false;
        _sound.Play(SoundType.GameEnd);
        OnGameCompleted(showPopup: true);
    }

    private void OnGameCompleted(bool showPopup)
    {
        if (!_gameSaved && _history.Count > 0)
        {
            bool isAr = _state.IsArabic;
            var s = _state.Strings;
            string opponent = _isLocalTwoPlayer ? (isAr ? "لاعبان" : "Local 2P") : _botLevel.Name(isAr);
            string title = _isLocalTwoPlayer
                ? s.TwoPlayers
                : (isAr ? $"ضد {opponent}" : $"vs {opponent}");

            var saved = new SavedGame(
                Id: _gameId,
                Title: title,
                White: _isLocalTwoPlayer || _playerSide == Side.White ? s.YouLabel : opponent,
                Black: _isLocalTwoPlayer || _playerSide == Side.Black ? s.YouLabel : opponent,
                Result: GetPgnResult(),
                Pgn: BuildPgnString(),
                PlayedAtIso: DateTime.UtcNow.ToString("O"),
                Mode: _isLocalTwoPlayer ? "local" : "ai",
                MoveCount: _history.Count);

            _state.SaveGame(saved);
            _gameSaved = true;
        }

        RefreshUi();

        if (showPopup)
        {
            MainThread.BeginInvokeOnMainThread(async () =>
            {
                var s = _state.Strings;
                string outcome = GetOutcomeText();
                bool review = await DisplayAlertAsync(
                    outcome,
                    $"{s.MovesLabel}: {_history.Count}",
                    s.ReviewGame,
                    s.PlayAgain);
                if (review)
                {
                    _state.RequestOpenReview(BuildPgnString());
                    await Shell.Current.GoToAsync("//games");
                }
                else
                {
                    StartNewGame(_playerSide, false, _botLevel, _isLocalTwoPlayer, _timeControl);
                }
            });
        }
    }

    private string GetPgnResult()
    {
        if (_resignedSide is not null) return _resignedSide == Side.White ? "0-1" : "1-0";
        if (_timeoutWinner is not null) return _timeoutWinner == Side.White ? "1-0" : "0-1";
        var outc = _livePos.Outcome;
        if (outc is null) return "*";
        if (outc.Winner == Side.White) return "1-0";
        if (outc.Winner == Side.Black) return "0-1";
        return "1/2-1/2";
    }

    private string BuildPgnString()
    {
        var sans = _history.Select(h => h.San).ToList();
        string white = _isLocalTwoPlayer || _playerSide == Side.White ? "Player" : _botLevel.NameEn;
        string black = _isLocalTwoPlayer || _playerSide == Side.Black ? "Player" : _botLevel.NameEn;
        string pgn = PgnParser.BuildPgn("Fares Chess Game", "Fares Chess App", white, black, GetPgnResult(), sans);
        if (_startFen != ChessPosition.InitialFen)
        {
            pgn = $"[SetUp \"1\"]\n[FEN \"{_startFen}\"]\n" + pgn;
        }
        return pgn;
    }

    private string GetOutcomeText()
    {
        var s = _state.Strings;
        if (_resignedSide is not null) return _resignedSide == Side.White ? s.ResignedBlackWins : s.ResignedWhiteWins;
        if (_timeoutWinner is not null) return _timeoutWinner == Side.White ? s.TimeoutWhiteWins : s.TimeoutBlackWins;
        var outc = _livePos.Outcome;
        if (outc is null) return string.Empty;
        return outc.Status switch
        {
            GameStatus.Checkmate => outc.Winner == Side.White ? s.CheckmateWhiteWins : s.CheckmateBlackWins,
            GameStatus.Stalemate => s.StalemateDraw,
            GameStatus.InsufficientMaterial => s.InsufficientMaterialDraw,
            GameStatus.ThreefoldRepetition => s.RepetitionDraw,
            GameStatus.FiftyMoveRule => s.FiftyMoveDraw,
            _ => string.Empty,
        };
    }

    private string GetStatusBanner()
    {
        var s = _state.Strings;
        if (IsGameOver) return GetOutcomeText();
        if (_isThinking) return s.Thinking;
        if (_isLocalTwoPlayer) return _livePos.SideToMove == Side.White ? s.WhiteTurn : s.BlackTurn;
        return _livePos.SideToMove == _playerSide ? s.YourTurn : s.Thinking;
    }

    private static string FormatClock(int ms)
    {
        int totalSec = Math.Clamp((int)Math.Ceiling(ms / 1000.0), 0, 359999);
        return $"{totalSec / 60:00}:{totalSec % 60:00}";
    }

    private void RefreshClocksOnly()
    {
        if (_timeControl == TimeControlOption.Unlimited) return;
        bool topIsBlack = _orientation == Side.White;
        int topMs = topIsBlack ? _blackRemainingMs : _whiteRemainingMs;
        int bottomMs = topIsBlack ? _whiteRemainingMs : _blackRemainingMs;
        _topClockLabel.Text = FormatClock(topMs);
        _bottomClockLabel.Text = FormatClock(bottomMs);
    }

    private void RefreshUi()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.NavPlay;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _titleLabel.Text = s.NavPlay;
        _titleLabel.TextColor = p.Text;
        _titleLabel.FontSize = LotusUi.Fs(_state, 20);
        _newGameBtn.Text = $"+ {s.NewGame}";
        _newGameBtn.FontSize = LotusUi.Fs(_state, 13);
        _newGameBtn.BackgroundColor = p.Primary;
        _newGameBtn.TextColor = p.OnPrimary;
        _flipBtn.BackgroundColor = p.SurfaceElevated;
        _flipBtn.TextColor = p.Text;
        _flipBtn.FontSize = LotusUi.Fs(_state, 15);

        _bannerLabel.FontSize = LotusUi.Fs(_state, 14.5);
        _topNameLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _topClockLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _bottomNameLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _bottomClockLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _hintBtn.FontSize = LotusUi.Fs(_state, 14);
        _undoBtn.FontSize = LotusUi.Fs(_state, 14);
        _prevBtn.FontSize = LotusUi.Fs(_state, 16);
        _nextBtn.FontSize = LotusUi.Fs(_state, 16);
        _endActionBtn.FontSize = LotusUi.Fs(_state, 14);

        _coachPlayoutBtn.Text = s.SwitchToCoachPlayoutCta;
        _coachPlayoutBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _coachPlayoutBtn.BackgroundColor = p.Emerald.WithAlpha(0.16f);
        _coachPlayoutBtn.TextColor = p.Emerald;
        _coachPlayoutBtn.BorderColor = p.Emerald.WithAlpha(0.55f);
        _coachPlayoutBtn.BorderWidth = 1;

        var displayed = DisplayedPosition;
        bool canInteract = !IsGameOver && !_isThinking && IsViewingLive;

        _boardView.Position = displayed;
        _boardView.Orientation = _orientation;
        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ShowCoordinates = _state.ShowCoordinates;
        _boardView.ReduceMotion = _state.ReduceMotion;
        _boardView.LastMove = DisplayedLastMove;
        _boardView.AllowBothSides = canInteract && _isLocalTwoPlayer;
        _boardView.InteractiveSide = !canInteract ? null : (_isLocalTwoPlayer ? null : _playerSide);
        _boardView.Arrows = (_hintMove is { } hm && IsViewingLive)
            ? [new BoardArrow(hm.From, hm.To, p.Emerald)]
            : Array.Empty<BoardArrow>();
        _boardView.Invalidate();

        _evalBar.IsVisible = _state.ShowEvalBarInPlay;
        _evalBar.Centipawns = _evaluation?.Centipawns;
        _evalBar.MateIn = _evaluation?.MateIn;
        _evalBar.OrientationWhiteBottom = _orientation == Side.White;
        _evalBar.Invalidate();

        // Moves strip or banner
        if (_history.Count == 0)
        {
            _movesScroll.IsVisible = false;
            _bannerLabel.IsVisible = true;
            _bannerLabel.Text = GetStatusBanner();
            _bannerLabel.TextColor = p.Emerald;
        }
        else
        {
            _bannerLabel.IsVisible = false;
            _movesScroll.IsVisible = true;
            for (int i = _moveChipRefs.Count; i < _history.Count; i++)
            {
                int plyTarget = i + 1;
                var rec = _history[i];
                string num = i % 2 == 0 ? $"{(i / 2) + 1}. " : "";
                var lbl = new Label
                {
                    Text = $"{num}{rec.San}",
                    FontSize = LotusUi.Fs(_state, 14),
                };
                var chip = new Border
                {
                    StrokeThickness = 1,
                    StrokeShape = new RoundRectangle { CornerRadius = 10 },
                    Padding = new Thickness(9, 4),
                    Content = lbl,
                };
                var tap = new TapGestureRecognizer();
                tap.Tapped += (_, _) => JumpToPly(plyTarget);
                chip.GestureRecognizers.Add(tap);
                _moveChipRefs.Add((chip, lbl));
                _movesStrip.Add(chip);
            }

            for (int i = 0; i < _moveChipRefs.Count; i++)
            {
                bool selected = _viewPly == i + 1;
                var (chip, lbl) = _moveChipRefs[i];
                chip.BackgroundColor = selected ? p.Primary.WithAlpha(0.22f) : p.Surface;
                chip.Stroke = selected ? p.Primary : p.Border;
                lbl.FontAttributes = selected ? FontAttributes.Bold : FontAttributes.None;
                lbl.TextColor = selected ? p.Primary : p.Text;
            }
        }

        // Material advantage calculation
        int whiteMat = 0, blackMat = 0;
        for (int sqi = 0; sqi < 64; sqi++)
        {
            var pc = displayed.PieceAt(Square.FromIndex(sqi));
            if (pc is null) continue;
            int pv = pc.Value.Role switch
            {
                PieceRole.Pawn => 1,
                PieceRole.Knight or PieceRole.Bishop => 3,
                PieceRole.Rook => 5,
                PieceRole.Queen => 9,
                _ => 0,
            };
            if (pc.Value.Side == Side.White) whiteMat += pv;
            else blackMat += pv;
        }
        int whiteAdv = whiteMat - blackMat;

        // Player strips
        bool topIsBlack = _orientation == Side.White;
        string topMatSuffix = (topIsBlack ? -whiteAdv : whiteAdv) > 0 ? $"  +{(topIsBlack ? -whiteAdv : whiteAdv)}" : "";
        string bottomMatSuffix = (topIsBlack ? whiteAdv : -whiteAdv) > 0 ? $"  +{(topIsBlack ? whiteAdv : -whiteAdv)}" : "";

        string topName = (_isLocalTwoPlayer
            ? (topIsBlack ? s.Black : s.White)
            : (_playerSide == (topIsBlack ? Side.Black : Side.White)
                ? s.YouLabel
                : $"{_botLevel.Name(isAr)} ({_botLevel.Elo})")) + topMatSuffix;
        string bottomName = (_isLocalTwoPlayer
            ? (topIsBlack ? s.White : s.Black)
            : (_playerSide == (topIsBlack ? Side.White : Side.Black)
                ? s.YouLabel
                : $"{_botLevel.Name(isAr)} ({_botLevel.Elo})")) + bottomMatSuffix;

        bool topActive = !IsGameOver && displayed.SideToMove == (topIsBlack ? Side.Black : Side.White);
        bool bottomActive = !IsGameOver && displayed.SideToMove == (topIsBlack ? Side.White : Side.Black);

        UpdateStrip(
            _topStrip, _topSwatch, _topNameLabel, _topSpinner, _topClockBox, _topClockLabel,
            topName, topIsBlack, topActive, _isThinking && topActive,
            topIsBlack ? _blackRemainingMs : _whiteRemainingMs, p);

        UpdateStrip(
            _bottomStrip, _bottomSwatch, _bottomNameLabel, _bottomSpinner, _bottomClockBox, _bottomClockLabel,
            bottomName, !topIsBlack, bottomActive, _isThinking && bottomActive,
            topIsBlack ? _whiteRemainingMs : _blackRemainingMs, p);

        _materialStripHost.Content = LotusUi.BuildMaterialStrip(displayed, _orientation, p, _state);

        // Toolbar
        StyleToolBtn(_hintBtn, s.Hint, canInteract, p);
        StyleToolBtn(_undoBtn, s.Undo, _history.Count > 0 && !_isThinking, p);
        StyleToolBtn(_prevBtn, "‹", _viewPly > 0, p);
        StyleToolBtn(_nextBtn, "›", _viewPly < _history.Count, p);
        StyleToolBtn(_endActionBtn, IsGameOver ? s.ReviewGame : s.Resign, IsGameOver || _history.Count > 0, p,
            accent: IsGameOver);
    }

    private void UpdateStrip(
        Border strip, BoxView swatch, Label nameLbl, ActivityIndicator spinner,
        Border clockBox, Label clockLbl,
        string name, bool isBlack, bool active, bool thinking, int ms, LotusPalette p)
    {
        strip.BackgroundColor = p.Surface;
        strip.Stroke = active ? p.Primary : p.Border;
        strip.StrokeThickness = active ? 1.5 : 1;
        swatch.Color = isBlack ? Color.FromArgb("#1F2937") : Color.FromArgb("#F3F4F6");
        nameLbl.Text = name;
        nameLbl.TextColor = p.Text;
        spinner.IsVisible = thinking;
        spinner.IsRunning = thinking;
        spinner.Color = p.Primary;

        bool timed = _timeControl != TimeControlOption.Unlimited;
        clockBox.IsVisible = timed;
        if (timed)
        {
            clockBox.BackgroundColor = active ? p.Primary.WithAlpha(0.18f) : p.SurfaceElevated;
            clockLbl.Text = FormatClock(ms);
            clockLbl.TextColor = ms < 30_000 ? p.Coral : p.Text;
        }
    }

    private static void StyleToolBtn(Button btn, string text, bool enabled, LotusPalette p, bool accent = false)
    {
        btn.Text = text;
        btn.IsEnabled = enabled;
        btn.Opacity = enabled ? 1.0 : 0.45;
        btn.BackgroundColor = accent ? p.Primary : p.SurfaceElevated;
        btn.TextColor = accent ? p.OnPrimary : p.Text;
    }

    private async Task OpenNewGameModalAsync()
    {
        var modal = new NewGameModalPage(
            _state,
            _isLocalTwoPlayer,
            _playerSide,
            _botLevel,
            _timeControl,
            (twoP, sideChoice, bot, tc) =>
            {
                Side? s = sideChoice == 1 ? Side.Black : Side.White;
                StartNewGame(s, sideChoice == 2, bot, twoP, tc);
            });
        await Navigation.PushModalAsync(new NavigationPage(modal));
    }

    private sealed class NewGameModalPage : ContentPage
    {
        private readonly AppStateService _state;
        private bool _twoPlayer;
        private int _sideChoice; // 0=White, 1=Black, 2=Random
        private BotLevel _selectedBot;
        private TimeControlOption _tc;
        private readonly Action<bool, int, BotLevel, TimeControlOption> _onStart;

        public NewGameModalPage(
            AppStateService state,
            bool twoPlayer,
            Side currentSide,
            BotLevel currentBot,
            TimeControlOption currentTc,
            Action<bool, int, BotLevel, TimeControlOption> onStart)
        {
            _state = state;
            _twoPlayer = twoPlayer;
            _sideChoice = currentSide == Side.Black ? 1 : 0;
            _selectedBot = currentBot;
            _tc = currentTc;
            _onStart = onStart;

            SafeAreaEdges = SafeAreaEdges.All;
            Rebuild();
        }

        private void Rebuild()
        {
            var p = _state.Palette;
            var s = _state.Strings;
            bool isAr = _state.IsArabic;

            BackgroundColor = p.Bg;
            Title = s.NewGame;
            FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

            ToolbarItems.Clear();
            ToolbarItems.Add(new ToolbarItem(s.Cancel, null, async () => await Navigation.PopModalAsync()));

            var stack = new VerticalStackLayout { Padding = new Thickness(18, 12, 18, 28), Spacing = 16 };

            // Mode toggle
            var modeGrid = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
                ColumnSpacing = 8,
            };
            modeGrid.Add(MakeOptionChip(s.VsAi, !_twoPlayer, p, () => { _twoPlayer = false; Rebuild(); }), 0, 0);
            modeGrid.Add(MakeOptionChip(s.TwoPlayers, _twoPlayer, p, () => { _twoPlayer = true; Rebuild(); }), 1, 0);
            stack.Add(modeGrid);

            if (!_twoPlayer)
            {
                stack.Add(new Label { Text = s.SelectSide, FontSize = LotusUi.Fs(_state, 13.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
                var sideGrid = new Grid
                {
                    ColumnDefinitions =
                    [
                        new ColumnDefinition(GridLength.Star),
                        new ColumnDefinition(GridLength.Star),
                        new ColumnDefinition(GridLength.Star),
                    ],
                    ColumnSpacing = 8,
                };
                sideGrid.Add(MakeOptionChip(s.White, _sideChoice == 0, p, () => { _sideChoice = 0; Rebuild(); }), 0, 0);
                sideGrid.Add(MakeOptionChip(s.Random, _sideChoice == 2, p, () => { _sideChoice = 2; Rebuild(); }), 1, 0);
                sideGrid.Add(MakeOptionChip(s.Black, _sideChoice == 1, p, () => { _sideChoice = 1; Rebuild(); }), 2, 0);
                stack.Add(sideGrid);

                stack.Add(new Label { Text = s.SelectBot, FontSize = LotusUi.Fs(_state, 13.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
                var botRow = new HorizontalStackLayout { Spacing = 10, Padding = new Thickness(2) };
                foreach (var bot in BotCatalog.All)
                {
                    bool selected = bot.Id == _selectedBot.Id;
                    var card = new Border
                    {
                        WidthRequest = 156,
                        BackgroundColor = selected ? p.Primary.WithAlpha(0.16f) : p.Surface,
                        Stroke = selected ? p.Primary : p.Border,
                        StrokeThickness = selected ? 2 : 1,
                        StrokeShape = new RoundRectangle { CornerRadius = 14 },
                        Padding = new Thickness(12),
                        Content = new VerticalStackLayout
                        {
                            Spacing = 6,
                            Children =
                            {
                                new Border
                                {
                                    BackgroundColor = p.Amber.WithAlpha(0.18f),
                                    StrokeThickness = 0,
                                    StrokeShape = new RoundRectangle { CornerRadius = 8 },
                                    Padding = new Thickness(7, 2),
                                    HorizontalOptions = LayoutOptions.Start,
                                    Content = new Label
                                    {
                                        Text = $"Elo {bot.Elo}",
                                        FontSize = LotusUi.Fs(_state, 13),
                                        FontAttributes = FontAttributes.Bold,
                                        TextColor = p.Amber,
                                    },
                                },
                                new Label
                                {
                                    Text = bot.Name(isAr),
                                    FontSize = LotusUi.Fs(_state, 13.5),
                                    FontAttributes = FontAttributes.Bold,
                                    TextColor = p.Text,
                                    MaxLines = 1,
                                    LineBreakMode = LineBreakMode.TailTruncation,
                                },
                                new Label
                                {
                                    Text = bot.Desc(isAr),
                                    FontSize = LotusUi.Fs(_state, 13.5),
                                    TextColor = p.TextMuted,
                                    MaxLines = 2,
                                    LineBreakMode = LineBreakMode.TailTruncation,
                                },
                            },
                        },
                    };
                    var tap = new TapGestureRecognizer();
                    tap.Tapped += (_, _) => { _selectedBot = bot; Rebuild(); };
                    card.GestureRecognizers.Add(tap);
                    botRow.Add(card);
                }
                stack.Add(new Microsoft.Maui.Controls.ScrollView
                {
                    Orientation = ScrollOrientation.Horizontal,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
                    Content = botRow,
                });
            }

            stack.Add(new Label { Text = s.TimeControl, FontSize = LotusUi.Fs(_state, 13.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
            var tcGrid = new Grid
            {
                ColumnDefinitions =
                [
                    new ColumnDefinition(GridLength.Star),
                    new ColumnDefinition(GridLength.Star),
                    new ColumnDefinition(GridLength.Star),
                    new ColumnDefinition(GridLength.Star),
                ],
                ColumnSpacing = 8,
            };
            var allTc = Enum.GetValues<TimeControlOption>();
            for (int i = 0; i < allTc.Length; i++)
            {
                var opt = allTc[i];
                tcGrid.Add(MakeOptionChip(opt.Label(isAr), _tc == opt, p, () => { _tc = opt; Rebuild(); }), i, 0);
            }
            stack.Add(tcGrid);

            var startBtn = new Button
            {
                Text = s.StartGame,
                BackgroundColor = p.Primary,
                TextColor = p.OnPrimary,
                FontAttributes = FontAttributes.Bold,
                FontSize = LotusUi.Fs(_state, 15),
                CornerRadius = 14,
                Padding = new Thickness(16, 14),
                Margin = new Thickness(0, 8, 0, 0),
            };
            startBtn.Clicked += async (_, _) =>
            {
                await Navigation.PopModalAsync();
                _onStart(_twoPlayer, _sideChoice, _selectedBot, _tc);
            };
            stack.Add(startBtn);

            Content = new Microsoft.Maui.Controls.ScrollView { Content = stack };
        }

        private Border MakeOptionChip(string label, bool selected, LotusPalette p, Action onTap)
        {
            var border = new Border
            {
                BackgroundColor = selected ? p.Primary.WithAlpha(0.18f) : p.Surface,
                Stroke = selected ? p.Primary : p.Border,
                StrokeThickness = selected ? 1.5 : 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(8, 10),
                Content = new Label
                {
                    Text = label,
                    FontSize = LotusUi.Fs(_state, 14.5),
                    FontAttributes = selected ? FontAttributes.Bold : FontAttributes.None,
                    TextColor = selected ? p.Primary : p.Text,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            };
            var tap = new TapGestureRecognizer();
            tap.Tapped += (_, _) => onTap();
            border.GestureRecognizers.Add(tap);
            return border;
        }
    }
}
