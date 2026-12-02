using ChessMind.Core.Chess;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Coach-supervised interactive playout against a calibrated AI bot:
/// supports Free Coach, Play with Advantage, Equal Middlegame, and Survive-25 Draw modes,
/// detects mistakes live, and lets the user step through an interactive "Show Why" engine refutation.
/// </summary>
public sealed class PlayoutPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ChessAiEngine _engine;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voiceCoach;
    private readonly ChessMindApiClient? _api;
    private string _startFen;
    private Side _playerSide;
    private readonly BotLevel _bot;

    private PlayoutChallengeMode _mode;
    private int _playerMovesPlayed;
    private int _surviveTarget;

    private ChessPosition _pos;
    private ChessPosition? _preMistakePos;
    private ChessPosition? _mistakeAfterPos;
    private EngineEvaluation _latestEval = new(Centipawns: 0);
    private CancellationTokenSource? _evalCts;
    private bool _awaitingMistakeDecision;
    private bool _isBusy;

    // Show Why interactive refutation stepper state
    private IReadOnlyList<RefutationStep> _whySteps = Array.Empty<RefutationStep>();
    private int _whyIndex;

    private readonly ChessBoardView _boardView = new();
    private readonly ContentView _materialStripHost = new();
    private readonly BoxView _evalWhiteFill = new();
    private readonly Label _evalLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly HorizontalStackLayout _modeChipsHost = new() { Spacing = 6 };
    private readonly Border _whyStepperBar = new() { IsVisible = false };
    private readonly Label _whyStepLbl = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
    private readonly Border _showWhyBtn = new() { IsVisible = false };
    private readonly Border _retryBtn = new() { IsVisible = false };
    private readonly Border _continueBtn = new() { IsVisible = false };
    private readonly Border _hintBtn = new();
    private readonly Border _resetBtn = new();
    private readonly Label _statusLabel = new();

    public PlayoutPage(
        AppStateService state,
        ChessAiEngine engine,
        MauiSoundService sound,
        string startFen,
        Side playerSide,
        string title,
        string? botId = null,
        MauiVoiceCoachService? voiceCoach = null,
        PlayoutChallengeMode initialMode = PlayoutChallengeMode.FreeCoach,
        ChessMindApiClient? api = null)
    {
        _state = state;
        _engine = engine;
        _sound = sound;
        _voiceCoach = voiceCoach;
        _api = api;
        _startFen = startFen;
        _playerSide = playerSide;
        _mode = initialMode;
        _pos = ChessPosition.FromFen(startFen);

        string targetBotId = botId ?? state.TrainingPlan.RecommendedBotId;
        _bot = BotCatalog.All.FirstOrDefault(b => b.Id == targetBotId) ?? BotCatalog.All[2];

        var p = state.Palette;
        bool isAr = state.IsArabic;
        BackgroundColor = p.Bg;
        Title = title;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;
        _evalLabel.FontSize = LotusUi.Fs(state, 14.5);
        _statusLabel.FontSize = LotusUi.Fs(state, 14.5);

        _boardView.Position = _pos;
        _boardView.Orientation = _playerSide;
        _boardView.BoardTheme = state.BoardTheme;
        _boardView.PieceStyle = state.PieceStyle;
        _boardView.ShowCoordinates = state.ShowCoordinates;
        _boardView.ReduceMotion = state.ReduceMotion;
        _boardView.InteractiveSide = _pos.SideToMove == _playerSide ? _playerSide : null;
        _boardView.MovePlayed += OnPlayerMove;

        var boardFrame = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 6,
            HorizontalOptions = LayoutOptions.Center,
            Content = _boardView,
        };

        var evalTrack = new Grid
        {
            HeightRequest = 10,
            BackgroundColor = Color.FromArgb("#1E293B"),
            Children = { _evalWhiteFill },
        };
        _evalWhiteFill.BackgroundColor = Colors.White;
        _evalWhiteFill.HorizontalOptions = LayoutOptions.Start;
        _evalWhiteFill.WidthRequest = 150;

        var evalBarCard = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(12, 8),
            Content = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
                ColumnSpacing = 12,
                Children =
                {
                    _evalLabel,
                    new Border
                    {
                        StrokeThickness = 0,
                        StrokeShape = new RoundRectangle { CornerRadius = 5 },
                        VerticalOptions = LayoutOptions.Center,
                        Content = evalTrack,
                    },
                },
            },
        };
        if (evalBarCard.Content is Grid g && g.Children.Count > 1)
            Grid.SetColumn((BindableObject)g.Children[1], 1);

        var boardPane = new VerticalStackLayout
        {
            Spacing = 10,
            HorizontalOptions = LayoutOptions.Center,
            Children = { evalBarCard, boardFrame, _materialStripHost },
        };

        BuildModeChips(p, isAr);
        BuildWhyStepperBar(p, isAr);

        var mistakeActions = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };
        ConfigureBtn(_showWhyBtn, state.Strings.ShowWhyCta, p.Amber.WithAlpha(0.18f), p.Amber, p.Amber.WithAlpha(0.6f), () => _ = LaunchShowWhyAsync());
        ConfigureBtn(_retryBtn, isAr ? "تراجع وحاول" : "Undo & Retry", p.Primary, p.OnPrimary, p.Primary, UndoMistakeMove);
        ConfigureBtn(_continueBtn, isAr ? "تجاوز الخطأ" : "Continue", p.SurfaceElevated, p.TextMuted, p.Border, ContinueAfterMistakeAsync);
        mistakeActions.Add(_showWhyBtn, 0, 0);
        mistakeActions.Add(_retryBtn, 1, 0);
        mistakeActions.Add(_continueBtn, 2, 0);

        var utilityRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        ConfigureBtn(_hintBtn, isAr ? "تلميح المدرب" : "Coach Hint", p.SurfaceElevated, p.Primary, p.Primary.WithAlpha(0.45f), ShowCoachHint);
        ConfigureBtn(_resetBtn, isAr ? "إعادة من البداية" : "Restart Position", p.SurfaceElevated, p.Text, p.Border, ResetPosition);
        utilityRow.Add(_hintBtn, 0, 0);
        utilityRow.Add(_resetBtn, 1, 0);

        var botCard = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(12, 10),
            Content = new HorizontalStackLayout
            {
                Spacing = 10,
                Children =
                {
                    LotusUi.Icon("ic_playout.png", 24),
                    new VerticalStackLayout
                    {
                        Spacing = 1,
                        Children =
                        {
                            new Label
                            {
                                Text = isAr ? $"المنافس المعاير: {_bot.NameAr} (~{_bot.Elo})" : $"Calibrated Opponent: {_bot.NameEn} (~{_bot.Elo})",
                                FontSize = LotusUi.Fs(state, 14),
                                FontAttributes = FontAttributes.Bold,
                                TextColor = p.Text,
                            },
                            _statusLabel,
                        },
                    },
                },
            },
        };
        _statusLabel.TextColor = p.TextMuted;

        var modeScroll = new Microsoft.Maui.Controls.ScrollView
        {
            Orientation = ScrollOrientation.Horizontal,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
            Content = _modeChipsHost,
        };

        var sideScroll = new Microsoft.Maui.Controls.ScrollView
        {
            Content = new VerticalStackLayout
            {
                Spacing = 11,
                Children =
                {
                    modeScroll,
                    botCard,
                    _coachHost,
                    _whyStepperBar,
                    mistakeActions,
                    utilityRow,
                },
            },
        };

        Content = LotusUi.BuildResponsiveBoardShell(boardPane, sideScroll, _boardView);
        UpdateInitialCoachPrompt();
    }

    private void BuildModeChips(LotusPalette p, bool isAr)
    {
        _modeChipsHost.Clear();
        foreach (PlayoutChallengePreset preset in PlayoutAdvisor.Presets)
        {
            bool active = preset.Mode == _mode;
            var chip = new Border
            {
                BackgroundColor = active ? p.Primary : p.Surface,
                Stroke = active ? p.Primary : p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 18 },
                Padding = new Thickness(11, 7),
                Content = new Label
                {
                    Text = preset.Title(isAr),
                    FontSize = LotusUi.Fs(_state, 12.5),
                    FontAttributes = active ? FontAttributes.Bold : FontAttributes.None,
                    TextColor = active ? p.OnPrimary : p.TextMuted,
                },
            };
            MotionKit.AttachSpringPress(chip, _state, () => ApplyModePreset(preset));
            _modeChipsHost.Add(chip);
        }
    }

    private void ApplyModePreset(PlayoutChallengePreset preset)
    {
        _mode = preset.Mode;
        _surviveTarget = preset.SurviveMovesTarget;
        if (preset.Mode != PlayoutChallengeMode.FreeCoach)
        {
            _startFen = preset.Fen;
            _playerSide = preset.PlayerSide;
            _boardView.Orientation = _playerSide;
        }
        BuildModeChips(_state.Palette, _state.IsArabic);
        ResetPosition();
    }

    private void BuildWhyStepperBar(LotusPalette p, bool isAr)
    {
        _whyStepperBar.BackgroundColor = p.SurfaceElevated;
        _whyStepperBar.Stroke = p.Coral.WithAlpha(0.6f);
        _whyStepperBar.StrokeThickness = 1;
        _whyStepperBar.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        _whyStepperBar.Padding = new Thickness(10, 8);

        var prevBtn = new Button { Text = "‹", WidthRequest = 38, CornerRadius = 8, BackgroundColor = p.Surface, TextColor = p.Text };
        var nextBtn = new Button { Text = "›", WidthRequest = 38, CornerRadius = 8, BackgroundColor = p.Surface, TextColor = p.Text };
        var closeBtn = new Button { Text = _state.Strings.HideWhyCta, FontSize = LotusUi.Fs(_state, 12), CornerRadius = 8, BackgroundColor = p.Coral.WithAlpha(0.18f), TextColor = p.Coral };

        prevBtn.Clicked += (_, _) => StepWhy(-1);
        nextBtn.Clicked += (_, _) => StepWhy(+1);
        closeBtn.Clicked += (_, _) => CloseWhyStepper();

        var grid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 8,
            Children = { prevBtn, nextBtn, _whyStepLbl, closeBtn },
        };
        Grid.SetColumn(nextBtn, 1);
        Grid.SetColumn(_whyStepLbl, 2);
        Grid.SetColumn(closeBtn, 3);
        _whyStepLbl.TextColor = p.Text;
        _whyStepLbl.FontSize = LotusUi.Fs(_state, 13);
        _whyStepperBar.Content = grid;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        _ = EvaluateCurrentAndMaybeBotAsync();
    }

    protected override void OnDisappearing()
    {
        _evalCts?.Cancel();
        _voiceCoach?.Stop();
        base.OnDisappearing();
    }

    private void ConfigureBtn(Border btn, string text, Color bg, Color fg, Color stroke, Action onTap)
    {
        btn.BackgroundColor = bg;
        btn.Stroke = stroke;
        btn.StrokeThickness = 1;
        btn.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        btn.HeightRequest = 44;
        btn.Padding = new Thickness(8, 0);
        btn.Content = new Label
        {
            Text = text,
            FontSize = LotusUi.Fs(_state, 12.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = fg,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
            MaxLines = 2,
        };
        MotionKit.AttachSpringPress(btn, _state, onTap);
    }

    private void UpdateInitialCoachPrompt()
    {
        var p = _state.Palette;
        bool isAr = _state.IsArabic;
        PlayoutChallengePreset activePreset = PlayoutAdvisor.Presets.FirstOrDefault(x => x.Mode == _mode) ?? PlayoutAdvisor.Presets[0];
        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            activePreset.Title(isAr),
            activePreset.Goal(isAr),
            badgeText: _state.Strings.EngineBadge,
            accent: p.Emerald,
            state: _state,
            voiceCoach: _voiceCoach);
        UpdateEvalDisplay(_latestEval);
    }

    private async Task EvaluateCurrentAndMaybeBotAsync()
    {
        _evalCts?.Cancel();
        _evalCts = new CancellationTokenSource();
        CancellationToken ct = _evalCts.Token;

        try
        {
            _latestEval = await _engine.EvaluateAsync(_pos.ToFen(), maxDepth: 3, timeBudgetMs: 260, ct);
            if (ct.IsCancellationRequested) return;
            MainThread.BeginInvokeOnMainThread(() => UpdateEvalDisplay(_latestEval));

            if (_pos.SideToMove != _playerSide && !_pos.IsGameOver)
                await RunBotTurnAsync(ct);
        }
        catch (OperationCanceledException) { }
    }

    private async void OnPlayerMove(object? sender, ChessMove move)
    {
        if (_isBusy || _awaitingMistakeDecision || _pos.SideToMove != _playerSide || !_pos.IsLegal(move))
            return;

        _evalCts?.Cancel();
        _evalCts = new CancellationTokenSource();
        CancellationToken ct = _evalCts.Token;

        _isBusy = true;
        _boardView.InteractiveSide = null;

        ChessPosition before = _pos;
        EngineEvaluation evalBefore = _latestEval;
        string san = before.ToSan(move);
        ChessPosition after = before.PlayUnchecked(move);

        _pos = after;
        _playerMovesPlayed++;
        _boardView.Position = after;
        _boardView.LastMove = move;
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _boardView.Badges = Array.Empty<BoardBadge>();
        _boardView.Circles = Array.Empty<BoardCircle>();

        PlayMoveSound(before, move, after);

        try
        {
            if (after.IsGameOver)
            {
                _sound.Play(SoundType.GameEnd);
                ShowGameOver();
                _isBusy = false;
                return;
            }

            if (_mode == PlayoutChallengeMode.SurviveDraw25 && _surviveTarget > 0 && _playerMovesPlayed >= _surviveTarget)
            {
                _sound.Play(SoundType.Correct);
                _state.MarkDailyPlayDone();
                _statusLabel.Text = _state.IsArabic ? "نجحت في الصمود لـ 25 نقلة!" : "Survived 25 moves — Challenge Mastered!";
                _coachHost.Content = LotusUi.BuildCoachBubble(
                    _state.Palette,
                    _state.IsArabic ? "صمود بطولي!" : "Defensive Mastery!",
                    _statusLabel.Text,
                    accent: _state.Palette.Emerald,
                    state: _state,
                    voiceCoach: _voiceCoach);
                _ = MotionKit.PulseRewardAsync(_coachHost, _state);
                _isBusy = false;
                return;
            }

            _statusLabel.Text = _state.IsArabic ? "المدرب يفحص نقلتك..." : "Coach checking your move...";
            EngineEvaluation evalAfter = await _engine.EvaluateAsync(after.ToFen(), maxDepth: 3, timeBudgetMs: 260, ct);
            if (ct.IsCancellationRequested) return;

            int sign = _playerSide == Side.White ? 1 : -1;
            int beforeCp = evalBefore.EffectiveCentipawns() * sign;
            int afterCp = evalAfter.EffectiveCentipawns() * sign;
            int loss = Math.Max(0, beforeCp - afterCp);
            bool playedBest = string.Equals(move.Uci, evalBefore.BestMoveUci, StringComparison.OrdinalIgnoreCase);

            var p = _state.Palette;
            bool isAr = _state.IsArabic;

            if (!playedBest && loss >= 120)
            {
                MoveClassification cls = loss >= 260 ? MoveClassification.Blunder : MoveClassification.Mistake;
                AnalyzedMove analyzed = new(
                    Ply: before.FullMoveNumber * 2,
                    San: san,
                    Uci: move.Uci,
                    Move: move,
                    FenBefore: before.ToFen(),
                    FenAfter: after.ToFen(),
                    MoverSide: _playerSide,
                    EvalBefore: evalBefore,
                    EvalAfter: evalAfter,
                    BestMoveUci: evalBefore.BestMoveUci,
                    CentipawnLoss: loss,
                    Classification: cls);

                MoveCoachExplanation expl = ChessCoachExplainer.ExplainAnalyzedMove(analyzed);
                _preMistakePos = before;
                _mistakeAfterPos = after;
                _awaitingMistakeDecision = true;
                _sound.Play(SoundType.Wrong);

                List<BoardArrow> visualArrows = [];
                foreach (CoachBoardArrow arrow in expl.Arrows)
                    visualArrows.Add(new BoardArrow(arrow.From, arrow.To, arrow.IsWarning ? p.Coral : p.Emerald));

                _boardView.Arrows = visualArrows;
                _boardView.Circles = expl.Highlights.Select(h => new BoardCircle(h.Square, h.IsDanger ? p.Coral : p.Emerald)).ToArray();
                _boardView.Badges = [new BoardBadge(move.To, cls.Symbol(), p.Coral)];

                _coachHost.Content = LotusUi.BuildCoachBubble(
                    p,
                    isAr ? expl.HeadlineAr : expl.HeadlineEn,
                    isAr ? expl.SummaryAr : expl.SummaryEn,
                    badgeText: $"-{(loss / 100.0):0.0}",
                    accent: p.Coral,
                    state: _state,
                    voiceCoach: _voiceCoach);

                _showWhyBtn.IsVisible = true;
                _retryBtn.IsVisible = true;
                _continueBtn.IsVisible = true;
                _statusLabel.Text = _state.Strings.PlayoutWrongMove;
                UpdateEvalDisplay(evalAfter);
                _isBusy = false;
                return;
            }

            _latestEval = evalAfter;
            UpdateEvalDisplay(evalAfter);
            string surviveSuffix = _mode == PlayoutChallengeMode.SurviveDraw25 ? $" ({_playerMovesPlayed}/{_surviveTarget})" : "";
            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                (playedBest
                    ? (isAr ? $"نقلة دقيقة: {san} ★" : $"Sharp move: {san} ★")
                    : (isAr ? $"نقلة سليمة: {san}" : $"Solid move: {san}")) + surviveSuffix,
                isAr ? "تحافظ على استقرار الموقف — دور المنافس الآن." : "Keeps the position balanced — opponent thinking...",
                accent: p.Emerald,
                state: _state,
                voiceCoach: _voiceCoach);

            await RunBotTurnAsync(ct);
        }
        catch (OperationCanceledException) { }
        finally
        {
            _isBusy = false;
        }
    }

    private async Task LaunchShowWhyAsync()
    {
        if (_mistakeAfterPos is null) return;
        _whySteps = await PlayoutAdvisor.ComputeRefutationLineAsync(_engine, _mistakeAfterPos, maxPlies: 4);
        if (_whySteps.Count == 0) return;

        _whyIndex = 0;
        _whyStepperBar.IsVisible = true;
        RenderWhyStep();
    }

    private void StepWhy(int delta)
    {
        if (_whySteps.Count == 0) return;
        _whyIndex = Math.Clamp(_whyIndex + delta, 0, _whySteps.Count - 1);
        RenderWhyStep();
    }

    private void RenderWhyStep()
    {
        RefutationStep step = _whySteps[_whyIndex];
        bool isAr = _state.IsArabic;
        _boardView.Position = ChessPosition.FromFen(step.FenAfter);
        _boardView.LastMove = step.Move;
        _boardView.Arrows = [new BoardArrow(step.Move.From, step.Move.To, _state.Palette.Coral)];
        _whyStepLbl.Text = isAr
            ? $"عقاب {step.San} ({_whyIndex + 1}/{_whySteps.Count})"
            : $"Refutation {step.San} ({_whyIndex + 1}/{_whySteps.Count})";
    }

    private void CloseWhyStepper()
    {
        _whyStepperBar.IsVisible = false;
        if (_mistakeAfterPos is not null)
            _boardView.Position = _mistakeAfterPos;
    }

    private async Task RunBotTurnAsync(CancellationToken ct)
    {
        if (_pos.IsGameOver)
        {
            ShowGameOver();
            return;
        }

        _statusLabel.Text = _state.Strings.Thinking;
        string modeSlug = _mode switch
        {
            PlayoutChallengeMode.PlayWithAdvantage => "advantage",
            PlayoutChallengeMode.EqualPosition => "equal",
            PlayoutChallengeMode.SurviveDraw25 => "survive_25",
            _ => "free",
        };
        string? replyUci;
        EngineEvaluation? serverEval = null;
        if (_api is { IsConfigured: true })
        {
            var playoutRes = await _api.GetPlayoutMoveWithFallbackAsync(_pos.ToFen(), _bot, _engine, mode: modeSlug, explain: true, ct: ct);
            replyUci = playoutRes.MoveUci;
            serverEval = playoutRes.Eval;
        }
        else
        {
            replyUci = await _engine.ChooseBotMoveAsync(_pos.ToFen(), _bot, ct);
        }
        if (ct.IsCancellationRequested || string.IsNullOrWhiteSpace(replyUci)) return;
        if (!ChessMove.TryParseUci(replyUci, out ChessMove reply) || !_pos.IsLegal(reply)) return;

        ChessPosition beforeBot = _pos;
        ChessPosition afterBot = beforeBot.PlayUnchecked(reply);
        _pos = afterBot;

        EngineEvaluation newEval = serverEval ?? await _engine.EvaluateAsync(afterBot.ToFen(), maxDepth: 3, timeBudgetMs: 220, ct);
        if (ct.IsCancellationRequested) return;
        _latestEval = newEval;

        MainThread.BeginInvokeOnMainThread(() =>
        {
            _boardView.Position = afterBot;
            _boardView.LastMove = reply;
            PlayMoveSound(beforeBot, reply, afterBot);
            UpdateEvalDisplay(newEval);

            if (afterBot.IsGameOver)
            {
                _sound.Play(SoundType.GameEnd);
                ShowGameOver();
            }
            else
            {
                _boardView.InteractiveSide = _playerSide;
                _statusLabel.Text = _state.Strings.YourTurn;
            }
        });
    }

    private void UndoMistakeMove()
    {
        if (_preMistakePos is null) return;
        _pos = _preMistakePos;
        _preMistakePos = null;
        _mistakeAfterPos = null;
        _awaitingMistakeDecision = false;
        _whyStepperBar.IsVisible = false;
        _showWhyBtn.IsVisible = false;
        _retryBtn.IsVisible = false;
        _continueBtn.IsVisible = false;
        _boardView.Position = _pos;
        _boardView.LastMove = null;
        _boardView.Badges = Array.Empty<BoardBadge>();
        _boardView.Circles = Array.Empty<BoardCircle>();
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _boardView.InteractiveSide = _playerSide;
        _statusLabel.Text = _state.Strings.YourTurn;
    }

    private async void ContinueAfterMistakeAsync()
    {
        try
        {
            _awaitingMistakeDecision = false;
            _whyStepperBar.IsVisible = false;
            _showWhyBtn.IsVisible = false;
            _retryBtn.IsVisible = false;
            _continueBtn.IsVisible = false;
            _pos = _mistakeAfterPos ?? _pos;
            _mistakeAfterPos = null;
            _boardView.Position = _pos;
            _boardView.Arrows = Array.Empty<BoardArrow>();
            _boardView.Circles = Array.Empty<BoardCircle>();
            _evalCts?.Cancel();
            _evalCts = new CancellationTokenSource();
            await RunBotTurnAsync(_evalCts.Token);
        }
        catch (OperationCanceledException) { }
        catch { }
    }

    private void ShowCoachHint()
    {
        if (_pos.SideToMove != _playerSide || string.IsNullOrWhiteSpace(_latestEval.BestMoveUci)) return;
        if (!ChessMove.TryParseUci(_latestEval.BestMoveUci, out ChessMove best)) return;

        var p = _state.Palette;
        bool isAr = _state.IsArabic;
        _boardView.Arrows = [new BoardArrow(best.From, best.To, p.Primary)];
        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? $"تلميح: نقلة من {best.From.Algebraic}" : $"Hint: Look at {best.From.Algebraic}",
            isAr ? "السهم الذهبي يوضح الفكرة النشطة في هذا الموقف." : "The golden arrow points toward the strongest plan.",
            accent: p.Primary,
            state: _state,
            voiceCoach: _voiceCoach);
    }

    private void ResetPosition()
    {
        _evalCts?.Cancel();
        _awaitingMistakeDecision = false;
        _preMistakePos = null;
        _mistakeAfterPos = null;
        _playerMovesPlayed = 0;
        _whyStepperBar.IsVisible = false;
        _showWhyBtn.IsVisible = false;
        _retryBtn.IsVisible = false;
        _continueBtn.IsVisible = false;
        _pos = ChessPosition.FromFen(_startFen);
        _boardView.Position = _pos;
        _boardView.LastMove = null;
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _boardView.Circles = Array.Empty<BoardCircle>();
        _boardView.Badges = Array.Empty<BoardBadge>();
        _boardView.InteractiveSide = _pos.SideToMove == _playerSide ? _playerSide : null;
        UpdateInitialCoachPrompt();
        _ = EvaluateCurrentAndMaybeBotAsync();
    }

    private void UpdateEvalDisplay(EngineEvaluation eval)
    {
        _materialStripHost.Content = LotusUi.BuildMaterialStrip(_pos, _boardView.Orientation, _state.Palette, _state);
        double winProb = eval.WhiteWinProbability();
        _evalWhiteFill.WidthRequest = Math.Clamp(winProb * 210, 12, 210);
        if (eval.MateIn is { } m)
        {
            _evalLabel.Text = m > 0 ? $"#M{m}" : $"-#M{Math.Abs(m)}";
            _evalLabel.TextColor = m > 0 ? _state.Palette.Emerald : _state.Palette.Coral;
        }
        else
        {
            double cp = (eval.Centipawns ?? 0) / 100.0;
            _evalLabel.Text = cp >= 0 ? $"+{cp:0.0}" : $"{cp:0.0}";
            _evalLabel.TextColor = _state.Palette.Text;
        }
    }

    private void PlayMoveSound(ChessPosition before, ChessMove move, ChessPosition after)
    {
        if (after.IsCheck) _sound.Play(SoundType.Check);
        else if (before.PieceAt(move.From)?.Role == PieceRole.King && Math.Abs(move.To.File - move.From.File) == 2) _sound.Play(SoundType.Castle);
        else if (before.PieceAt(move.To) is not null) _sound.Play(SoundType.Capture);
        else _sound.Play(SoundType.Move);
    }

    private void ShowGameOver()
    {
        bool isAr = _state.IsArabic;
        var p = _state.Palette;
        _boardView.InteractiveSide = null;
        bool won = _pos.IsCheckmate && _pos.SideToMove != _playerSide;
        bool drew = !_pos.IsCheckmate && _mode == PlayoutChallengeMode.SurviveDraw25;
        if (won || drew) _state.MarkDailyPlayDone();

        string msg = _pos.IsCheckmate
            ? (_pos.SideToMove == _playerSide ? (isAr ? "انتهى الدور بكش مات!" : "Checkmate!") : (isAr ? "كش مات — فوز رائع!" : "Checkmate — You win!"))
            : (isAr ? "انتهى الدور بالتعادل." : "Game ended in a draw.");
        _statusLabel.Text = msg;
        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? "نهاية التدريب" : "Playout Finished",
            msg,
            accent: (won || drew) ? p.Emerald : p.Primary,
            state: _state,
            voiceCoach: _voiceCoach);
    }
}
