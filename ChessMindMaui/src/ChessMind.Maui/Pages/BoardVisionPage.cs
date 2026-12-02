using ChessMind.Core.Chess;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class BoardVisionPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService _voice;

    private readonly ChessBoardView _boardView;
    private readonly Label _titleLabel;
    private readonly Label _subtitleLabel;
    private readonly Label _targetCoordLabel;
    private readonly Label _timerLabel;
    private readonly Label _scoreLabel;
    private readonly Label _bestLabel;
    private readonly Label _feedbackLabel;
    private readonly Button _startBtn;
    private readonly Button _flipBtn;
    private readonly Switch _blindfoldSwitch;
    private readonly Switch _hideCoordsSwitch;
    private readonly VerticalStackLayout _rootStack;

    private CancellationTokenSource? _timerCts;
    private Square _targetSquare = Square.Parse("e4");
    private bool _roundActive;
    private int _score;
    private int _attempts;
    private double _secondsLeft = 30.0;

    public BoardVisionPage(
        AppStateService state,
        MauiSoundService sound,
        MauiVoiceCoachService voice)
    {
        _state = state;
        _sound = sound;
        _voice = voice;

        LotusPalette p = state.Palette;
        Shell.SetNavBarIsVisible(this, true);
        SafeAreaEdges = SafeAreaEdges.All;
        BackgroundColor = p.Bg;

        _boardView = new ChessBoardView
        {
            Position = ChessPosition.FromFen(ChessPosition.InitialFen),
            InteractiveSide = null,
            AllowBothSides = false,
            ShowCoordinates = false,
            HidePieces = _state.BlindfoldTrainingEnabled,
            BoardTheme = _state.BoardTheme,
            PieceStyle = _state.PieceStyle,
            ReduceMotion = _state.ReduceMotion,
            MaximumWidthRequest = 480,
            HorizontalOptions = LayoutOptions.Center,
        };
        _boardView.SquareTapped += OnBoardSquareTapped;

        _titleLabel = new Label
        {
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
        };
        _subtitleLabel = new Label
        {
            TextColor = p.TextMuted,
        };

        _targetCoordLabel = new Label
        {
            Text = "e4",
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Primary,
            HorizontalOptions = LayoutOptions.Center,
            HorizontalTextAlignment = TextAlignment.Center,
        };

        _timerLabel = new Label
        {
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Primary,
            HorizontalOptions = LayoutOptions.Center,
        };
        _scoreLabel = new Label
        {
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            HorizontalOptions = LayoutOptions.Center,
        };
        _bestLabel = new Label
        {
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Emerald,
            HorizontalOptions = LayoutOptions.Center,
        };

        _feedbackLabel = new Label
        {
            TextColor = p.TextMuted,
            HorizontalOptions = LayoutOptions.Center,
            HorizontalTextAlignment = TextAlignment.Center,
        };

        _startBtn = new Button
        {
            BackgroundColor = p.Primary,
            TextColor = p.OnPrimary,
            FontAttributes = FontAttributes.Bold,
            CornerRadius = 12,
            HeightRequest = 48,
        };
        _startBtn.Clicked += (_, _) => StartRound();

        _flipBtn = new Button
        {
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Text,
            CornerRadius = 12,
            HeightRequest = 48,
        };
        _flipBtn.Clicked += (_, _) =>
        {
            _boardView.Orientation = _boardView.Orientation == Side.White ? Side.Black : Side.White;
            RefreshTexts();
        };

        _blindfoldSwitch = new Switch
        {
            IsToggled = _state.BlindfoldTrainingEnabled,
            OnColor = p.Primary,
        };
        _blindfoldSwitch.Toggled += (_, e) =>
        {
            _boardView.HidePieces = e.Value;
            _state.SetBlindfoldTraining(e.Value);
        };

        _hideCoordsSwitch = new Switch
        {
            IsToggled = true,
            OnColor = p.Primary,
        };
        _hideCoordsSwitch.Toggled += (_, e) => _boardView.ShowCoordinates = !e.Value;

        var hudGrid = new Grid
        {
            ColumnDefinitions =
            {
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            },
            ColumnSpacing = 8,
        };
        hudGrid.Add(WrapMetric(_timerLabel, p), 0, 0);
        hudGrid.Add(WrapMetric(_scoreLabel, p), 1, 0);
        hudGrid.Add(WrapMetric(_bestLabel, p), 2, 0);

        var targetCard = WrapCard(new VerticalStackLayout
        {
            Spacing = 4,
            Children =
            {
                _feedbackLabel,
                _targetCoordLabel,
            }
        }, p);

        var actionsGrid = new Grid
        {
            ColumnDefinitions =
            {
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            },
            ColumnSpacing = 10,
        };
        actionsGrid.Add(_startBtn, 0, 0);
        actionsGrid.Add(_flipBtn, 1, 0);

        var switchesStack = new VerticalStackLayout { Spacing = 8 };
        switchesStack.Add(BuildToggleRow(
            () => _state.Strings.BlindfoldModeLabel,
            _blindfoldSwitch,
            p));
        switchesStack.Add(BuildToggleRow(
            () => _state.IsArabic ? "إخفاء الإحداثيات (التحدي الحقيقي)" : "Hide Edge Coordinates",
            _hideCoordsSwitch,
            p));

        _rootStack = new VerticalStackLayout
        {
            Spacing = 12,
            Padding = new Thickness(16, 12, 16, 28),
            MaximumWidthRequest = 720,
            HorizontalOptions = LayoutOptions.Center,
            Children =
            {
                _titleLabel,
                _subtitleLabel,
                hudGrid,
                targetCard,
                _boardView,
                actionsGrid,
                WrapCard(switchesStack, p),
            }
        };

        Content = new ScrollView { Content = _rootStack };
        RefreshTexts();
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ReduceMotion = _state.ReduceMotion;
        _boardView.HidePieces = _blindfoldSwitch.IsToggled;
        RefreshTexts();
        if (!_state.ReduceMotion)
            _ = MotionKit.FadeSlideInAsync(_rootStack, _state);
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        StopTimer();
    }

    private static Border WrapMetric(Label label, LotusPalette p) => new()
    {
        BackgroundColor = p.Surface,
        Stroke = p.Border,
        StrokeThickness = 1,
        StrokeShape = new RoundRectangle { CornerRadius = 12 },
        Padding = new Thickness(10, 8),
        Content = label,
    };

    private static Border WrapCard(View content, LotusPalette p) => new()
    {
        BackgroundColor = p.Surface,
        Stroke = p.Border,
        StrokeThickness = 1,
        StrokeShape = new RoundRectangle { CornerRadius = 14 },
        Padding = new Thickness(14, 10),
        Content = content,
    };

    private Grid BuildToggleRow(Func<string> labelFactory, Switch sw, LotusPalette p)
    {
        var lbl = new Label
        {
            Text = labelFactory(),
            TextColor = p.Text,
            FontSize = LotusUi.Fs(_state, 14),
            VerticalOptions = LayoutOptions.Center,
        };
        var row = new Grid
        {
            ColumnDefinitions =
            {
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            },
            ColumnSpacing = 12,
        };
        row.Add(lbl, 0, 0);
        row.Add(sw, 1, 0);
        return row;
    }

    private void RefreshTexts()
    {
        var s = _state.Strings;
        Title = s.BoardVisionTitle;
        FlowDirection = _state.IsArabic ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _titleLabel.Text = s.BoardVisionTitle;
        _titleLabel.FontSize = LotusUi.Fs(_state, 22);

        _subtitleLabel.Text = s.BoardVisionSub;
        _subtitleLabel.FontSize = LotusUi.Fs(_state, 13.5);

        _targetCoordLabel.FontSize = LotusUi.Fs(_state, 34);
        _timerLabel.FontSize = LotusUi.Fs(_state, 15);
        _scoreLabel.FontSize = LotusUi.Fs(_state, 15);
        _bestLabel.FontSize = LotusUi.Fs(_state, 15);
        _feedbackLabel.FontSize = LotusUi.Fs(_state, 13.5);
        _startBtn.FontSize = LotusUi.Fs(_state, 15);
        _flipBtn.FontSize = LotusUi.Fs(_state, 14);

        _timerLabel.Text = $"{_secondsLeft:0.0}s";
        _scoreLabel.Text = _state.IsArabic ? $"النقاط: {_score}" : $"Score: {_score}";
        _bestLabel.Text = _state.IsArabic ? $"الأفضل: {_state.BestVisionScore}" : $"Best: {_state.BestVisionScore}";
        _startBtn.Text = _roundActive
            ? (_state.IsArabic ? "إعادة الجولة" : "Restart 30s")
            : (_state.IsArabic ? "ابدأ التحدي (30 ث)" : "Start 30s Sprint");
        _flipBtn.Text = _boardView.Orientation == Side.White
            ? (_state.IsArabic ? "منظور: الأبيض" : "View: White")
            : (_state.IsArabic ? "منظور: الأسود" : "View: Black");

        if (!_roundActive && _attempts == 0)
        {
            _feedbackLabel.Text = _state.IsArabic
                ? "اضغط «ابدأ التحدي» ثم انقر المربع الظاهر أدناه"
                : "Tap Start then hit each target square";
        }
    }

    private void StartRound()
    {
        StopTimer();
        _roundActive = true;
        _score = 0;
        _attempts = 0;
        _secondsLeft = 30.0;
        _boardView.Circles = Array.Empty<BoardCircle>();
        PickNextSquare();
        RefreshTexts();

        _timerCts = new CancellationTokenSource();
        CancellationToken ct = _timerCts.Token;
        _ = RunCountdownAsync(ct);
    }

    private void StopTimer()
    {
        try
        {
            _timerCts?.Cancel();
            _timerCts?.Dispose();
        }
        catch { }
        _timerCts = null;
        _roundActive = false;
    }

    private async Task RunCountdownAsync(CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(200));
        try
        {
            while (await timer.WaitForNextTickAsync(ct))
            {
                _secondsLeft = Math.Max(0, _secondsLeft - 0.2);
                MainThread.BeginInvokeOnMainThread(() =>
                {
                    if (ct.IsCancellationRequested) return;
                    _timerLabel.Text = $"{_secondsLeft:0.0}s";
                    if (_secondsLeft <= 0)
                        FinishRound();
                });
                if (_secondsLeft <= 0) break;
            }
        }
        catch (OperationCanceledException)
        {
        }
    }

    private void PickNextSquare()
    {
        Square next;
        do
        {
            int idx = Random.Shared.Next(0, 64);
            next = new Square(idx % 8, idx / 8);
        } while (next == _targetSquare);

        _targetSquare = next;
        _targetCoordLabel.Text = next.ToString();
        _feedbackLabel.Text = _state.IsArabic ? "المربع المطلوب:" : "Tap Square:";
    }

    private void OnBoardSquareTapped(object? sender, Square tapped)
    {
        if (!_roundActive) return;
        _attempts++;
        LotusPalette p = _state.Palette;

        if (tapped == _targetSquare)
        {
            _score++;
            _boardView.Circles = [new BoardCircle(tapped, p.Emerald)];
            _sound.Play(SoundType.Correct);
            PickNextSquare();
        }
        else
        {
            _boardView.Circles =
            [
                new BoardCircle(tapped, p.Coral),
                new BoardCircle(_targetSquare, p.Primary),
            ];
            _sound.Play(SoundType.Wrong);
            _feedbackLabel.Text = _state.IsArabic
                ? $"ضغطت {tapped} — المطلوب {_targetSquare}"
                : $"Tapped {tapped} — target is {_targetSquare}";
        }

        _scoreLabel.Text = _state.IsArabic ? $"النقاط: {_score}" : $"Score: {_score}";
    }

    private void FinishRound()
    {
        StopTimer();
        bool isNewBest = _state.RecordVisionScore(_score);
        double acc = _attempts == 0 ? 0 : Math.Round(100.0 * _score / _attempts);
        _feedbackLabel.Text = isNewBest
            ? (_state.IsArabic ? $"رقم قياسي جديد! {_score} مربع ({acc:0}% دقة)" : $"New Record! {_score} squares ({acc:0}% accuracy)")
            : (_state.IsArabic ? $"انتهى الوقت: {_score} مربع ({acc:0}% دقة)" : $"Time's up: {_score} squares ({acc:0}% accuracy)");
        _bestLabel.Text = _state.IsArabic ? $"الأفضل: {_state.BestVisionScore}" : $"Best: {_state.BestVisionScore}";
        _startBtn.Text = _state.IsArabic ? "جولة جديدة (30 ث)" : "Play Again (30s)";
        if (_state.VoiceCoachEnabled)
            _ = _voice.SpeakAsync(_feedbackLabel.Text, _state.IsArabic);
    }
}
