using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class EndgamePlayPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly ChessAiEngine _engine;
    private readonly LichessCloudService? _cloud;
    private readonly MauiVoiceCoachService? _voiceCoach;

    private EndgameDrill _drill;
    private ChessPosition _pos = ChessPosition.Initial();
    private ChessMove? _lastMove;
    private ChessMove? _hintMove;
    private TablebaseResult? _tablebase;
    private bool _thinking;
    private bool _showTip;
    private string? _resultBanner;
    private bool _succeeded;
    private int _sessionToken;
    private bool _subscribed;

    private readonly ChessBoardView _boardView;
    private readonly Border _infoCard;
    private readonly Label _objectiveLabel;
    private readonly Label _syzygyLabel = new() { FontAttributes = FontAttributes.Bold, IsVisible = false };
    private readonly Label _tipLabel;
    private readonly Border _resultBox;
    private readonly Label _resultLabel;
    private readonly Button _tipBtn;
    private readonly Button _hintBtn;
    private readonly Button _actionBtn;

    public EndgamePlayPage(
        AppStateService state,
        MauiSoundService sound,
        ChessAiEngine engine,
        EndgameDrill drill,
        LichessCloudService? cloud = null,
        MauiVoiceCoachService? voiceCoach = null)
    {
        _state = state;
        _sound = sound;
        _engine = engine;
        _cloud = cloud;
        _voiceCoach = voiceCoach;
        _drill = drill;

        SafeAreaEdges = SafeAreaEdges.All;

        _boardView = new ChessBoardView
        {
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
            ReduceMotion = state.ReduceMotion,
        };
        _boardView.MovePlayed += OnUserMove;

        _objectiveLabel = new Label { FontSize = LotusUi.Fs(state, 13.5), FontAttributes = FontAttributes.Bold };
        _syzygyLabel.FontSize = LotusUi.Fs(state, 13.5);
        _tipLabel = new Label { FontSize = LotusUi.Fs(state, 14.5), FontAttributes = FontAttributes.Bold, IsVisible = false };
        _resultLabel = new Label { FontSize = LotusUi.Fs(state, 13), FontAttributes = FontAttributes.Bold };
        _resultBox = new Border
        {
            StrokeThickness = 0,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(10, 7),
            IsVisible = false,
            Content = _resultLabel,
        };
        _infoCard = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(12, 10),
            Content = new VerticalStackLayout
            {
                Spacing = 6,
                Children = { _objectiveLabel, _syzygyLabel, _tipLabel, _resultBox },
            },
        };

        _tipBtn = new Button { FontSize = LotusUi.Fs(state, 14.5), CornerRadius = 12, Padding = new Thickness(10, 10) };
        _tipBtn.Clicked += (_, _) =>
        {
            _showTip = !_showTip;
            RefreshUi();
        };

        _hintBtn = new Button { FontSize = LotusUi.Fs(state, 14.5), CornerRadius = 12, Padding = new Thickness(10, 10) };
        _hintBtn.Clicked += async (_, _) => await RequestHintAsync();

        _actionBtn = new Button { FontSize = LotusUi.Fs(state, 14.5), CornerRadius = 12, Padding = new Thickness(10, 10) };
        _actionBtn.Clicked += (_, _) =>
        {
            if (_succeeded)
            {
                int idx = -1;
                for (int i = 0; i < EndgamesData.All.Count; i++)
                {
                    if (EndgamesData.All[i].Id == _drill.Id) { idx = i; break; }
                }
                var next = EndgamesData.All[(idx + 1) % EndgamesData.All.Count];
                LoadDrill(next);
            }
            else
            {
                LoadDrill(_drill);
            }
        };

        BuildLayout();
        Subscribe();
        LoadDrill(drill);
    }

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnSettingsChanged;
        _subscribed = true;
    }

    private void OnSettingsChanged() => MainThread.BeginInvokeOnMainThread(RefreshUi);

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _sessionToken++;
        if (_subscribed)
        {
            _state.SettingsChanged -= OnSettingsChanged;
            _subscribed = false;
        }
    }

    private void BuildLayout()
    {
        var boardHost = new Grid { VerticalOptions = LayoutOptions.Center, HorizontalOptions = LayoutOptions.Center };
        boardHost.Add(_boardView);

        var btnGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };
        btnGrid.Add(_tipBtn, 0, 0);
        btnGrid.Add(_hintBtn, 1, 0);
        btnGrid.Add(_actionBtn, 2, 0);

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 12,
            VerticalOptions = LayoutOptions.Center,
            Children = { _infoCard, btnGrid },
        };

        Content = LotusUi.BuildResponsiveBoardShell(boardHost, new Microsoft.Maui.Controls.ScrollView { Content = sidePanel }, _boardView);
    }

    private void LoadDrill(EndgameDrill drill)
    {
        _sessionToken++;
        _drill = drill;
        _pos = ChessPosition.FromFen(drill.Fen);
        _lastMove = null;
        _hintMove = null;
        _tablebase = null;
        _thinking = false;
        _resultBanner = null;
        _succeeded = false;
        _boardView.ClearSelection();

        RefreshUi();
        _ = QuerySyzygyAsync(_sessionToken);

        if (_pos.SideToMove != _drill.PlayerSide)
        {
            _ = PlayEngineReplyAsync();
        }
    }

    private async Task QuerySyzygyAsync(int token)
    {
        if (_cloud is null) return;
        string fen = _pos.ToFen();
        if (LichessCloudService.CountFenPieces(fen) > 7) return;
        TablebaseResult? res = await _cloud.GetTablebaseAsync(fen);
        if (token != _sessionToken || res is null) return;
        MainThread.BeginInvokeOnMainThread(() =>
        {
            _tablebase = res;
            RefreshUi();
        });
    }

    private async void OnUserMove(object? sender, ChessMove move)
    {
        try
        {
            if (_thinking || _resultBanner is not null) return;
            if (_pos.SideToMove != _drill.PlayerSide || !_pos.IsLegal(move)) return;

            var norm = _pos.NormalizeMove(move);
            _pos = _pos.PlayUnchecked(norm);
            _lastMove = norm;
            _hintMove = null;
            _tablebase = null;

            _sound.Play(_pos.IsCheck ? SoundType.Check : SoundType.Move);
            RefreshUi();

            if (CheckCompletion()) return;
            await PlayEngineReplyAsync();
            _ = QuerySyzygyAsync(_sessionToken);
        }
        catch { }
    }

    private async Task PlayEngineReplyAsync()
    {
        int token = _sessionToken;
        _thinking = true;
        RefreshUi();

        try
        {
            var bot = BotCatalog.All[5]; // Yasmin (Master) 1900 Elo
            string? uci = await _engine.ChooseBotMoveAsync(_pos.ToFen(), bot);
            if (token != _sessionToken) return;

            if (!string.IsNullOrWhiteSpace(uci) && ChessMove.TryParseUci(uci, out var move) && _pos.IsLegal(move))
            {
                _pos = _pos.PlayUnchecked(move);
                _lastMove = move;
                _sound.Play(_pos.IsCheck ? SoundType.Check : SoundType.Move);
                CheckCompletion();
            }
        }
        finally
        {
            if (token == _sessionToken)
            {
                _thinking = false;
                RefreshUi();
            }
        }
    }

    private bool CheckCompletion()
    {
        var outcome = _pos.Outcome;
        if (outcome is null) return false;

        var s = _state.Strings;
        bool success = _drill.Goal == EndgameGoal.Win
            ? outcome.Winner == _drill.PlayerSide
            : (outcome.Winner is null || outcome.Winner == _drill.PlayerSide);

        _succeeded = success;
        _resultBanner = _drill.Goal == EndgameGoal.Win
            ? (success ? s.DrillSuccessWin : s.DrillFailed)
            : (success ? s.DrillSuccessDraw : s.DrillFailed);

        if (success)
        {
            _state.MarkEndgameMastered(_drill.Id);
            _sound.Play(SoundType.Correct);
        }
        else
        {
            _sound.Play(SoundType.Wrong);
        }

        RefreshUi();
        return true;
    }

    private async Task RequestHintAsync()
    {
        if (_thinking || _resultBanner is not null) return;
        int token = _sessionToken;
        if (_tablebase is { Moves.Count: > 0 } tb && ChessMove.TryParseUci(tb.Moves[0].Uci, out var tbMove) && _pos.IsLegal(tbMove))
        {
            _hintMove = tbMove;
            RefreshUi();
            return;
        }
        var eval = await _engine.EvaluateAsync(_pos.ToFen(), maxDepth: 4, timeBudgetMs: 420);
        if (token != _sessionToken) return;

        if (!string.IsNullOrWhiteSpace(eval.BestMoveUci) && ChessMove.TryParseUci(eval.BestMoveUci, out var m))
        {
            _hintMove = m;
            RefreshUi();
        }
    }

    private void RefreshUi()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = _drill.Title(isAr);
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _infoCard.BackgroundColor = p.Surface;
        _infoCard.Stroke = p.Border;

        _objectiveLabel.Text = $"{s.Objective}: {_drill.GoalText(isAr)}";
        _objectiveLabel.TextColor = p.Text;
        _objectiveLabel.FontSize = LotusUi.Fs(_state, 14);

        if (_tablebase is { } tb)
        {
            string bestSan = tb.Moves.Count > 0 ? tb.Moves[0].San : "—";
            string dtzTxt = tb.Dtz is { } d ? $" • DTZ {Math.Abs(d)}" : "";
            _syzygyLabel.Text = $"{s.SyzygyExactLabel}: {tb.Category}{dtzTxt} ({bestSan})";
            _syzygyLabel.TextColor = p.Sky;
            _syzygyLabel.FontSize = LotusUi.Fs(_state, 13.5);
            _syzygyLabel.IsVisible = true;
        }
        else
        {
            _syzygyLabel.IsVisible = false;
        }

        _tipLabel.IsVisible = _showTip;
        _tipLabel.Text = $"{s.CoachingTip}: {_drill.TipText(isAr)}";
        _tipLabel.TextColor = p.Amber;
        _tipLabel.FontSize = LotusUi.Fs(_state, 14);
        if (_showTip && _state.VoiceCoachEnabled && _voiceCoach is not null)
            _ = _voiceCoach.SpeakAsync(_drill.TipText(isAr), isAr);

        _resultBox.IsVisible = _resultBanner is not null;
        if (_resultBanner is not null)
        {
            var col = _succeeded ? p.Emerald : p.Coral;
            _resultBox.BackgroundColor = col.WithAlpha(0.16f);
            _resultLabel.Text = _resultBanner;
            _resultLabel.TextColor = col;
        }

        _tipBtn.Text = s.CoachingTip;
        _tipBtn.BackgroundColor = p.SurfaceElevated;
        _tipBtn.TextColor = p.Text;
        _tipBtn.BorderColor = p.Border;
        _tipBtn.BorderWidth = 1;

        _hintBtn.Text = s.Hint;
        _hintBtn.BackgroundColor = p.SurfaceElevated;
        _hintBtn.TextColor = p.Text;
        _hintBtn.BorderColor = p.Border;
        _hintBtn.BorderWidth = 1;

        _actionBtn.Text = _succeeded ? s.NextDrill : s.RestartDrill;
        _actionBtn.BackgroundColor = p.Primary;
        _actionBtn.TextColor = p.OnPrimary;

        _boardView.Position = _pos;
        _boardView.Orientation = _drill.PlayerSide;
        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ShowCoordinates = _state.ShowCoordinates;
        _boardView.ReduceMotion = _state.ReduceMotion;
        _boardView.LastMove = _lastMove;
        _boardView.InteractiveSide = (!_thinking && _resultBanner is null) ? _drill.PlayerSide : null;
        _boardView.Arrows = _hintMove is { } hm
            ? [new BoardArrow(hm.From, hm.To, p.Emerald)]
            : Array.Empty<BoardArrow>();
        _boardView.Invalidate();
    }
}
