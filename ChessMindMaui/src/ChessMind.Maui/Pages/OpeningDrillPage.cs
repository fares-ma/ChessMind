using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class OpeningDrillPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly ChessAiEngine? _engine;
    private readonly MauiVoiceCoachService? _voiceCoach;
    private readonly OpeningCourse _course;
    private readonly string _initialFen;
    private readonly string? _foundationId;

    private int _lineIndex;
    private ChessPosition _pos = ChessPosition.Initial();
    private int _stepIndex;
    private int _hintStep;
    private ChessMove? _lastMove;
    private string _lastSan = string.Empty;
    private string _explanationText = string.Empty;
    private bool _isWrong;
    private bool _madeMistakeInLine;
    private bool _isCompleted;
    private bool _evaluatingSwitch;
    private CustomMoveChoice? _pendingSwitchChoice;
    private int _sessionToken;
    private bool _subscribed;

    private readonly ChessBoardView _boardView;
    private readonly Label _statusLabel;
    private readonly Label _explanationLabel;
    private readonly Label _progressLabel;
    private readonly Border _crushingPill = new() { IsVisible = false };
    private readonly Label _crushingPillLbl = new();
    private readonly Label _masteryPillLbl = new();
    private readonly Border _speakBtn = new() { IsVisible = false };
    private readonly Border _explanationCard;
    private readonly Border _adoptSwitchCard = new() { IsVisible = false };
    private readonly Label _adoptSwitchLbl = new();
    private readonly Button _adoptSwitchBtn = new();
    private readonly HorizontalStackLayout _lineChipsStack;
    private readonly Button _hintBtn;
    private readonly Button _retryBtn;
    private readonly Button _nextBtn;
    private readonly Button _blindfoldBtn = new();
    private readonly Button _resetCustomBtn = new() { IsVisible = false };
    private readonly Button _noteBtn = new();
    private readonly Border _noteCard = new() { IsVisible = false };
    private readonly Label _noteLabel = new();
    private bool _blindfoldOn;
    private readonly Border _playoutBtn = new() { IsVisible = false };

    private OpeningDrillPage(
        AppStateService state,
        MauiSoundService sound,
        OpeningCourse course,
        string initialFen,
        string? foundationId,
        int initialLineIndex = 0,
        ChessAiEngine? engine = null,
        MauiVoiceCoachService? voiceCoach = null)
    {
        _state = state;
        _sound = sound;
        _engine = engine;
        _voiceCoach = voiceCoach;
        _course = course;
        _initialFen = initialFen;
        _foundationId = foundationId;
        _lineIndex = Math.Clamp(initialLineIndex, 0, course.Lines.Count - 1);

        SafeAreaEdges = SafeAreaEdges.All;

        _boardView = new ChessBoardView
        {
            Orientation = course.PlayerSide,
            ReduceMotion = state.ReduceMotion,
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
        };
        _boardView.MovePlayed += OnUserMovePlayed;

        _lineChipsStack = new HorizontalStackLayout { Spacing = 8, Padding = new Thickness(12, 4) };
        _statusLabel = new Label { FontSize = LotusUi.Fs(state, 14), FontAttributes = FontAttributes.Bold };
        _progressLabel = new Label { FontSize = LotusUi.Fs(state, 13.5), FontAttributes = FontAttributes.Bold };
        _explanationLabel = new Label { FontSize = LotusUi.Fs(state, 14), LineHeight = 1.32 };
        _explanationCard = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(12, 10),
        };

        _hintBtn = new Button { FontSize = LotusUi.Fs(state, 13.5), CornerRadius = 12, Padding = new Thickness(12, 10) };
        _hintBtn.Clicked += OnHintClicked;

        _retryBtn = new Button { FontSize = LotusUi.Fs(state, 13.5), CornerRadius = 12, Padding = new Thickness(12, 10) };
        _retryBtn.Clicked += (_, _) => LoadLine(_lineIndex);

        _nextBtn = new Button { FontSize = LotusUi.Fs(state, 13.5), CornerRadius = 12, Padding = new Thickness(12, 10) };
        _nextBtn.Clicked += async (_, _) =>
        {
            if (_foundationId is not null)
                await Navigation.PopAsync();
            else
                LoadLine((_lineIndex + 1) % _course.Lines.Count);
        };

        BuildLayout();
        Subscribe();
        ApplyTheme();
        LoadLine(_lineIndex);
    }

    public static OpeningDrillPage ForCourse(
        AppStateService state,
        MauiSoundService sound,
        OpeningCourse course,
        int initialLineIndex = 0,
        ChessAiEngine? engine = null,
        MauiVoiceCoachService? voiceCoach = null) =>
        new(state, sound, course, ChessPosition.InitialFen, null, initialLineIndex, engine, voiceCoach);

    public static OpeningDrillPage ForFoundation(
        AppStateService state,
        MauiSoundService sound,
        FoundationLesson lesson,
        MauiVoiceCoachService? voiceCoach = null)
    {
        var course = new OpeningCourse(
            lesson.Id,
            lesson.PlayerSide,
            1,
            lesson.BadgeEn,
            lesson.TitleAr,
            lesson.TitleEn,
            lesson.DescriptionAr,
            lesson.DescriptionEn,
            [new OpeningLine(lesson.Id, lesson.TitleAr, lesson.TitleEn, lesson.Steps)]);
        return new OpeningDrillPage(state, sound, course, lesson.InitialFen, lesson.Id, 0, voiceCoach: voiceCoach);
    }

    public static OpeningDrillPage ForEcoLine(
        AppStateService state,
        MauiSoundService sound,
        EcoOpeningLine eco,
        ChessAiEngine? engine = null,
        MauiVoiceCoachService? voiceCoach = null)
    {
        List<OpeningStep> steps = [];
        for (int i = 0; i < eco.MovesUci.Count; i++)
        {
            string san = i < eco.MovesSan.Count ? eco.MovesSan[i] : eco.MovesUci[i];
            bool isLast = i == eco.MovesUci.Count - 1;
            string ar = isLast && !string.IsNullOrWhiteSpace(eco.KeyTrapAr)
                ? $"{san} — {eco.IdeaAr}\n⚠️ {eco.KeyTrapAr}"
                : $"{san} — {eco.IdeaAr}";
            string en = isLast && !string.IsNullOrWhiteSpace(eco.KeyTrapEn)
                ? $"{san} — {eco.IdeaEn}\nTrap note: {eco.KeyTrapEn}"
                : $"{san} — {eco.IdeaEn}";
            steps.Add(new OpeningStep(eco.MovesUci[i], ar, en));
        }

        var course = new OpeningCourse(
            eco.Id,
            eco.PlayerSide,
            eco.Difficulty,
            eco.Eco,
            eco.NameAr,
            eco.NameEn,
            eco.IdeaAr,
            eco.IdeaEn,
            [new OpeningLine(eco.Id, eco.NameAr, eco.NameEn, steps, IsCrushingLine: !string.IsNullOrWhiteSpace(eco.KeyTrapEn))]);

        return new OpeningDrillPage(state, sound, course, ChessPosition.InitialFen, null, 0, engine, voiceCoach);
    }

    private OpeningLine CurrentLine => _course.Lines[_lineIndex];

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnSettingsChanged;
        _subscribed = true;
    }

    private void OnSettingsChanged() => MainThread.BeginInvokeOnMainThread(() =>
    {
        ApplyTheme();
        RefreshBoardAndUi();
    });

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _sessionToken++;
        _voiceCoach?.Stop();
        if (_subscribed)
        {
            _state.SettingsChanged -= OnSettingsChanged;
            _subscribed = false;
        }
    }

    private void BuildLayout()
    {
        var rootGrid = new Grid
        {
            RowDefinitions =
            [
                new RowDefinition(GridLength.Auto), // Line chips
                new RowDefinition(GridLength.Auto), // Explanation card
                new RowDefinition(GridLength.Star), // Board
                new RowDefinition(GridLength.Auto), // Bottom controls
            ],
            RowSpacing = 8,
            Padding = new Thickness(12, 8, 12, 12),
        };

        if (_foundationId is null)
        {
            rootGrid.Add(new Microsoft.Maui.Controls.ScrollView
            {
                Orientation = ScrollOrientation.Horizontal,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Never,
                Content = _lineChipsStack,
            }, 0, 0);
        }

        var cardHeader = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 8,
        };
        cardHeader.Add(_statusLabel, 0, 0);
        cardHeader.Add(_progressLabel, 1, 0);

        if (_voiceCoach is not null)
        {
            _speakBtn.WidthRequest = 32;
            _speakBtn.HeightRequest = 32;
            _speakBtn.StrokeThickness = 1;
            _speakBtn.StrokeShape = new RoundRectangle { CornerRadius = 9 };
            _speakBtn.Content = LotusUi.Icon("ic_speaker.png", 17);
            _speakBtn.IsVisible = true;
            MotionKit.AttachSpringPress(_speakBtn, _state, () => _voiceCoach.SpeakAsync(_explanationText, _state.IsArabic));
            cardHeader.Add(_speakBtn, 2, 0);
        }

        _crushingPillLbl.FontSize = LotusUi.Fs(_state, 11.5);
        _crushingPillLbl.FontAttributes = FontAttributes.Bold;
        _crushingPill.StrokeThickness = 1;
        _crushingPill.StrokeShape = new RoundRectangle { CornerRadius = 999 };
        _crushingPill.Padding = new Thickness(9, 3);
        _crushingPill.Content = _crushingPillLbl;

        _masteryPillLbl.FontSize = LotusUi.Fs(_state, 12);
        _masteryPillLbl.FontAttributes = FontAttributes.Bold;

        var metaStrip = new HorizontalStackLayout
        {
            Spacing = 8,
            Children = { _crushingPill, _masteryPillLbl },
        };

        _explanationCard.Content = new VerticalStackLayout
        {
            Spacing = 7,
            Children = { cardHeader, metaStrip, _explanationLabel },
        };

        _adoptSwitchLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _adoptSwitchBtn.FontSize = LotusUi.Fs(_state, 13);
        _adoptSwitchBtn.CornerRadius = 10;
        _adoptSwitchBtn.Padding = new Thickness(12, 8);
        _adoptSwitchBtn.Clicked += OnAdoptSwitchClicked;
        _adoptSwitchCard.StrokeThickness = 1;
        _adoptSwitchCard.StrokeShape = new RoundRectangle { CornerRadius = 14 };
        _adoptSwitchCard.Padding = new Thickness(12, 10);
        _adoptSwitchCard.Content = new VerticalStackLayout
        {
            Spacing = 8,
            Children = { _adoptSwitchLbl, _adoptSwitchBtn },
        };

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
        btnGrid.Add(_hintBtn, 0, 0);
        btnGrid.Add(_retryBtn, 1, 0);
        btnGrid.Add(_nextBtn, 2, 0);

        var p = _state.Palette;
        _playoutBtn.BackgroundColor = p.Emerald.WithAlpha(0.16f);
        _playoutBtn.Stroke = p.Emerald.WithAlpha(0.6f);
        _playoutBtn.StrokeThickness = 1;
        _playoutBtn.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        _playoutBtn.HeightRequest = 44;
        _playoutBtn.Padding = new Thickness(12, 0);
        _playoutBtn.IsVisible = _engine is not null;
        _playoutBtn.Content = new HorizontalStackLayout
        {
            HorizontalOptions = LayoutOptions.Center,
            Spacing = 8,
            Children =
            {
                LotusUi.Icon("ic_playout.png", 18),
                new Label
                {
                    Text = _state.Strings.PlayoutCta,
                    FontSize = LotusUi.Fs(_state, 13),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Emerald,
                    VerticalOptions = LayoutOptions.Center,
                },
            },
        };
        var playoutTap = new TapGestureRecognizer();
        playoutTap.Tapped += async (_, _) =>
        {
            if (_engine is null) return;
            await Navigation.PushAsync(new PlayoutPage(
                _state,
                _engine,
                _sound,
                _pos.ToFen(),
                _course.PlayerSide,
                CurrentLine.Name(_state.IsArabic),
                voiceCoach: _voiceCoach));
        };
        _playoutBtn.GestureRecognizers.Add(playoutTap);

        _blindfoldOn = _state.BlindfoldTrainingEnabled;
        _boardView.HidePieces = _blindfoldOn;

        _blindfoldBtn.FontSize = LotusUi.Fs(_state, 12.5);
        _blindfoldBtn.CornerRadius = 10;
        _blindfoldBtn.Padding = new Thickness(10, 8);
        _blindfoldBtn.Clicked += (_, _) =>
        {
            _blindfoldOn = !_blindfoldOn;
            _boardView.HidePieces = _blindfoldOn;
            _state.SetBlindfoldTraining(_blindfoldOn);
            UpdateDrillToolButtons();
        };

        _resetCustomBtn.FontSize = LotusUi.Fs(_state, 12.5);
        _resetCustomBtn.CornerRadius = 10;
        _resetCustomBtn.Padding = new Thickness(10, 8);
        _resetCustomBtn.Clicked += (_, _) =>
        {
            _state.ResetCustomMovesForCourse(_course.Id);
            UpdateDrillToolButtons();
            LoadLine(_lineIndex);
        };

        _noteBtn.FontSize = LotusUi.Fs(_state, 12.5);
        _noteBtn.CornerRadius = 10;
        _noteBtn.Padding = new Thickness(10, 8);
        _noteBtn.Clicked += async (_, _) =>
        {
            try
            {
                string existing = _state.GetLineNote(CurrentLine.Id);
                string? edited = await DisplayPromptAsync(
                    _state.Strings.PersonalNoteCta,
                    _state.Strings.PersonalNotePlaceholder,
                    accept: _state.Strings.Confirm,
                    cancel: _state.Strings.Cancel,
                    initialValue: existing);
                if (edited is not null)
                {
                    _state.SetLineNote(CurrentLine.Id, edited);
                    RefreshBoardAndUi();
                }
            }
            catch { }
        };

        _noteLabel.FontSize = LotusUi.Fs(_state, 12.5);
        _noteCard.StrokeThickness = 1;
        _noteCard.StrokeShape = new RoundRectangle { CornerRadius = 10 };
        _noteCard.Padding = new Thickness(10, 7);
        _noteCard.Content = _noteLabel;

        var drillToolsRow = new HorizontalStackLayout
        {
            Spacing = 8,
            Children = { _blindfoldBtn, _noteBtn, _resetCustomBtn },
        };

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 10,
            Children =
            {
                _explanationCard,
                _noteCard,
                _adoptSwitchCard,
                btnGrid,
                drillToolsRow,
                _playoutBtn,
            },
        };

        var shell = LotusUi.BuildResponsiveBoardShell(boardHost, new Microsoft.Maui.Controls.ScrollView { Content = sidePanel }, _boardView);
        if (_foundationId is null)
        {
            rootGrid.RowDefinitions = [new RowDefinition(GridLength.Auto), new RowDefinition(GridLength.Star)];
            rootGrid.Add(shell, 0, 1);
            Content = rootGrid;
        }
        else
        {
            Content = shell;
        }
    }

    private void ApplyTheme()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = _course.Name(isAr);
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _hintBtn.Text = s.HintLabel;
        _hintBtn.BackgroundColor = p.SurfaceElevated;
        _hintBtn.TextColor = p.Text;
        _hintBtn.BorderColor = p.Border;
        _hintBtn.BorderWidth = 1;

        _retryBtn.Text = s.RestartLine;
        _retryBtn.BackgroundColor = p.SurfaceElevated;
        _retryBtn.TextColor = p.Text;
        _retryBtn.BorderColor = p.Border;
        _retryBtn.BorderWidth = 1;

        _nextBtn.Text = _foundationId is not null ? s.Done : s.NextLine;
        _nextBtn.BackgroundColor = p.Primary;
        _nextBtn.TextColor = p.OnPrimary;

        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ShowCoordinates = _state.ShowCoordinates;
        _boardView.ReduceMotion = _state.ReduceMotion;

        _speakBtn.BackgroundColor = p.SurfaceElevated;
        _speakBtn.Stroke = p.Border;

        _adoptSwitchCard.BackgroundColor = p.Surface;
        _adoptSwitchCard.Stroke = p.Sky.WithAlpha(0.6f);
        _adoptSwitchLbl.TextColor = p.Text;
        _adoptSwitchBtn.Text = s.AdoptCustomMoveCta;
        _adoptSwitchBtn.BackgroundColor = p.Sky;
        _adoptSwitchBtn.TextColor = Colors.White;

        _noteBtn.Text = $"📝 {s.PersonalNoteCta}";
        _noteBtn.BackgroundColor = p.SurfaceElevated;
        _noteBtn.TextColor = p.Primary;
        _noteBtn.BorderColor = p.Primary.WithAlpha(0.45f);
        _noteBtn.BorderWidth = 1;

        _noteCard.BackgroundColor = p.Primary.WithAlpha(0.10f);
        _noteCard.Stroke = p.Primary.WithAlpha(0.35f);
        _noteLabel.TextColor = p.Text;

        UpdateDrillToolButtons();
        RebuildLineChips();
    }

    private void UpdateDrillToolButtons()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        _blindfoldBtn.Text = _blindfoldOn
            ? (_state.IsArabic ? "الأعمى: مفعّل" : "Blindfold: ON")
            : (_state.IsArabic ? "وضع أعمى" : "Blindfold");
        _blindfoldBtn.BackgroundColor = _blindfoldOn ? p.Primary.WithAlpha(0.22f) : p.SurfaceElevated;
        _blindfoldBtn.TextColor = _blindfoldOn ? p.Primary : p.Text;
        _blindfoldBtn.BorderColor = _blindfoldOn ? p.Primary : p.Border;
        _blindfoldBtn.BorderWidth = 1;

        bool hasCustom = _foundationId is null && _state.CustomRepertoireMoves.Values.Any(c => c.CourseId == _course.Id);
        _resetCustomBtn.IsVisible = hasCustom;
        _resetCustomBtn.Text = s.ResetCourseCustomCta;
        _resetCustomBtn.BackgroundColor = p.Coral.WithAlpha(0.14f);
        _resetCustomBtn.TextColor = p.Coral;
        _resetCustomBtn.BorderColor = p.Coral.WithAlpha(0.55f);
        _resetCustomBtn.BorderWidth = 1;
    }

    private void RebuildLineChips()
    {
        if (_foundationId is not null) return;
        var p = _state.Palette;
        bool isAr = _state.IsArabic;
        _lineChipsStack.Clear();

        for (int i = 0; i < _course.Lines.Count; i++)
        {
            int idx = i;
            var line = _course.Lines[i];
            bool active = i == _lineIndex;
            bool mastered = _state.MasteredOpeningLineIds.Contains(line.Id);
            string prefix = mastered ? "✓ " : "";

            var chip = new Border
            {
                BackgroundColor = active ? p.Primary.WithAlpha(0.18f) : p.Surface,
                Stroke = active ? p.Primary : (mastered ? p.Emerald.WithAlpha(0.5f) : p.Border),
                StrokeThickness = active ? 1.5 : 1,
                StrokeShape = new RoundRectangle { CornerRadius = 18 },
                Padding = new Thickness(12, 6),
                Content = new Label
                {
                    Text = $"{prefix}{i + 1}. {line.Name(isAr)}",
                    FontSize = LotusUi.Fs(_state, 14),
                    FontAttributes = active ? FontAttributes.Bold : FontAttributes.None,
                    TextColor = active ? p.Primary : (mastered ? p.Emerald : p.Text),
                },
            };

            var tap = new TapGestureRecognizer();
            tap.Tapped += (_, _) => LoadLine(idx);
            chip.GestureRecognizers.Add(tap);
            _lineChipsStack.Add(chip);
        }
    }

    private void LoadLine(int lineIdx)
    {
        _sessionToken++;
        _lineIndex = Math.Clamp(lineIdx, 0, _course.Lines.Count - 1);
        _pos = ChessPosition.FromFen(_initialFen);
        _stepIndex = 0;
        _hintStep = 0;
        _lastMove = null;
        _lastSan = string.Empty;
        _isWrong = false;
        _madeMistakeInLine = false;
        _isCompleted = false;
        _pendingSwitchChoice = null;
        _adoptSwitchCard.IsVisible = false;
        _explanationText = _course.Tagline(_state.IsArabic);
        _boardView.ClearSelection();

        RebuildLineChips();
        RefreshBoardAndUi();
        _ = AdvanceOpponentIfNeededAsync(_sessionToken);
    }

    private async Task AdvanceOpponentIfNeededAsync(int token)
    {
        while (token == _sessionToken &&
               _stepIndex < CurrentLine.Steps.Count &&
               _pos.SideToMove != _course.PlayerSide)
        {
            RefreshBoardAndUi();
            await Task.Delay(320);
            if (token != _sessionToken || _stepIndex >= CurrentLine.Steps.Count) return;

            var step = CurrentLine.Steps[_stepIndex];
            var move = ChessMove.ParseUci(step.Uci);
            if (!_pos.IsLegal(move)) return;

            ApplyMove(move, step);
        }
        if (token == _sessionToken)
        {
            RefreshBoardAndUi();
        }
    }

    private async void OnUserMovePlayed(object? sender, ChessMove move)
    {
        try
        {
            if (_isCompleted || _evaluatingSwitch || _stepIndex >= CurrentLine.Steps.Count || _pos.SideToMove != _course.PlayerSide)
                return;

            var expectedStep = CurrentLine.Steps[_stepIndex];
            var normalized = _pos.NormalizeMove(move);

            // Support user's previously adopted custom repertoire move if saved for this position.
            string fenKey = RepertoireService.NormalizeFenKey(_pos.ToFen());
            string targetUci = expectedStep.Uci;
            bool usingCustom = false;
            if (_foundationId is null &&
                _state.CustomRepertoireMoves.TryGetValue(fenKey, out CustomMoveChoice? savedChoice) &&
                string.Equals(savedChoice.CourseId, _course.Id, StringComparison.Ordinal))
            {
                targetUci = savedChoice.ChosenUci;
                usingCustom = true;
            }

            if (!string.Equals(normalized.Uci, targetUci, StringComparison.OrdinalIgnoreCase))
            {
                _sound.Play(SoundType.Wrong);
                _isWrong = true;
                _madeMistakeInLine = true;
                _boardView.Badges = [new BoardBadge(normalized.To, "✗", _state.Palette.Coral)];
                _boardView.Position = _pos;
                _boardView.ClearSelection();

                // Lotus Pro Switch Move evaluator: check if user's move is a sound alternative to adopt!
                if (_foundationId is null && _engine is not null && !usingCustom)
                {
                    _evaluatingSwitch = true;
                    int tok = _sessionToken;
                    try
                    {
                        ChessPosition evalPos = _pos;
                        SwitchMoveEvaluation eval = await RepertoireService.EvaluateSwitchCandidateAsync(_engine, evalPos, expectedStep.Uci, normalized.Uci);
                        if (tok == _sessionToken && eval.Verdict != SwitchMoveVerdict.Blunder)
                        {
                            _pendingSwitchChoice = new CustomMoveChoice(
                                fenKey,
                                normalized.Uci,
                                eval.PlayedSan,
                                expectedStep.Uci,
                                _course.Id,
                                DateTime.UtcNow.ToString("O"));
                            _adoptSwitchLbl.Text = eval.Message(_state.IsArabic);
                            _adoptSwitchCard.IsVisible = true;
                        }
                        else
                        {
                            _adoptSwitchCard.IsVisible = false;
                        }
                    }
                    catch { }
                    finally { _evaluatingSwitch = false; }
                }

                RefreshBoardAndUi();
                return;
            }

            _isWrong = false;
            _hintStep = 0;
            _adoptSwitchCard.IsVisible = false;
            _pendingSwitchChoice = null;
            ApplyMove(normalized, expectedStep);

            if (!_isCompleted)
                _ = AdvanceOpponentIfNeededAsync(_sessionToken);
            else
                RefreshBoardAndUi();
        }
        catch { }
    }

    private void OnAdoptSwitchClicked(object? sender, EventArgs e)
    {
        if (_pendingSwitchChoice is null) return;
        _state.SaveCustomMove(_pendingSwitchChoice);
        string chosenSan = _pendingSwitchChoice.ChosenSan;
        _pendingSwitchChoice = null;
        _adoptSwitchCard.IsVisible = false;
        _isWrong = false;
        _sound.Play(SoundType.Correct);
        _explanationText = _state.IsArabic
            ? $"تم اعتماد النقلة {chosenSan} في خطتك الخاصة! العبها الآن للمتابعة."
            : $"Adopted {chosenSan} into your custom repertoire! Play it to proceed.";
        RefreshBoardAndUi();
    }

    private void ApplyMove(ChessMove move, OpeningStep step)
    {
        bool isCapture = _pos.PieceAt(move.To) is not null;
        bool isCastle = _pos.PieceAt(move.From) is { Role: PieceRole.King } &&
                        Math.Abs(move.To.File - move.From.File) == 2;
        string san = _pos.ToSan(move);
        _pos = _pos.PlayUnchecked(move);
        _lastMove = move;
        _lastSan = san;
        _stepIndex++;
        _explanationText = step.Explanation(_state.IsArabic);
        if (_state.VoiceCoachEnabled && _voiceCoach is not null)
            _ = _voiceCoach.SpeakAsync(_explanationText, _state.IsArabic);

        if (_stepIndex >= CurrentLine.Steps.Count)
        {
            _isCompleted = true;
            _sound.Play(SoundType.Correct);
            if (_foundationId is not null)
            {
                _state.MarkFoundationCompleted(_foundationId);
            }
            else
            {
                bool clean = !_madeMistakeInLine && _hintStep == 0;
                _state.RecordLineMasteryAttempt(CurrentLine.Id, solvedCleanly: clean);
                int earnedXp = clean ? 25 : 15;
                _ = PushLineSummaryAsync(CurrentLine, _stepIndex, clean, earnedXp);
            }
            RebuildLineChips();
            _ = MotionKit.PulseRewardAsync(_explanationCard, _state);
        }
        else if (_pos.IsCheck) _sound.Play(SoundType.Check);
        else if (isCastle) _sound.Play(SoundType.Castle);
        else if (isCapture) _sound.Play(SoundType.Capture);
        else _sound.Play(SoundType.Move);
    }

    private async Task PushLineSummaryAsync(OpeningLine line, int totalMoves, bool clean, int xp)
    {
        int token = _sessionToken;
        await Task.Delay(550);
        if (token != _sessionToken) return;
        try
        {
            bool isAr = _state.IsArabic;
            int correct = clean ? totalMoves : Math.Max(1, totalMoves - 1);
            await Navigation.PushAsync(new SessionSummaryPage(
                _state,
                _sound,
                line.Name(isAr),
                _course.Name(isAr),
                correct,
                Math.Max(1, totalMoves),
                xp,
                detailBadge: clean ? (isAr ? "إتقان نظيف 100%" : "Clean Mastery 100%") : null,
                voice: _voiceCoach));
        }
        catch { }
    }

    private void OnHintClicked(object? sender, EventArgs e)
    {
        if (_isCompleted || _stepIndex >= CurrentLine.Steps.Count || _pos.SideToMove != _course.PlayerSide)
            return;
        _hintStep = Math.Clamp(_hintStep + 1, 1, 2);
        RefreshBoardAndUi();
    }

    private void RefreshBoardAndUi()
    {
        var p = _state.Palette;
        var s = _state.Strings;

        _boardView.Position = _pos;
        _boardView.LastMove = _lastMove;
        _boardView.InteractiveSide = (!_isCompleted && _pos.SideToMove == _course.PlayerSide)
            ? _course.PlayerSide
            : null;

        var arrows = new List<BoardArrow>();
        var circles = new List<BoardCircle>();
        var badges = new List<BoardBadge>();

        if (!_isCompleted && _hintStep > 0 && _stepIndex < CurrentLine.Steps.Count)
        {
            string fenKey = RepertoireService.NormalizeFenKey(_pos.ToFen());
            string uciToHint = _foundationId is null &&
                               _state.CustomRepertoireMoves.TryGetValue(fenKey, out CustomMoveChoice? savedChoice) &&
                               string.Equals(savedChoice.CourseId, _course.Id, StringComparison.Ordinal)
                ? savedChoice.ChosenUci
                : CurrentLine.Steps[_stepIndex].Uci;
            var expected = ChessMove.ParseUci(uciToHint);
            if (_hintStep == 1) circles.Add(new BoardCircle(expected.From, p.Amber));
            else arrows.Add(new BoardArrow(expected.From, expected.To, p.Emerald));
        }

        if (_isCompleted && _lastMove is { } lmDone) badges.Add(new BoardBadge(lmDone.To, "✓", p.Emerald));
        else if (_isWrong && _boardView.Badges.Count > 0) badges.AddRange(_boardView.Badges);

        _boardView.Arrows = arrows;
        _boardView.Circles = circles;
        _boardView.Badges = badges;

        _progressLabel.Text = $"{_stepIndex}/{CurrentLine.Steps.Count}";
        _progressLabel.TextColor = _isCompleted ? p.Emerald : p.TextMuted;

        if (_foundationId is null)
        {
            _crushingPill.IsVisible = CurrentLine.IsCrushingLine;
            if (CurrentLine.IsCrushingLine)
            {
                _crushingPill.BackgroundColor = p.Coral.WithAlpha(0.16f);
                _crushingPill.Stroke = p.Coral.WithAlpha(0.55f);
                _crushingPillLbl.Text = s.CrushingLinesBadge;
                _crushingPillLbl.TextColor = p.Coral;
            }
            _state.LineMastery.TryGetValue(CurrentLine.Id, out MasteryProgress? m);
            int pts = m?.Points ?? 0;
            string srsTxt = MasteryScheduler.NextIntervalLabel(m, _state.IsArabic);
            _masteryPillLbl.Text = $"{s.MasteryScoreLabel}: {pts}/10 • {srsTxt}";
            _masteryPillLbl.TextColor = pts >= 6 ? p.Emerald : p.Primary;
        }
        else
        {
            _crushingPill.IsVisible = false;
            _masteryPillLbl.Text = _course.Eco;
            _masteryPillLbl.TextColor = p.Primary;
        }

        if (_isCompleted)
        {
            _statusLabel.Text = $"✓ {s.LineCompleted}";
            _statusLabel.TextColor = p.Emerald;
            _explanationCard.BackgroundColor = p.Emerald.WithAlpha(0.12f);
            _explanationCard.Stroke = p.Emerald;
        }
        else if (_isWrong)
        {
            _statusLabel.Text = s.WrongMove;
            _statusLabel.TextColor = p.Coral;
            _explanationCard.BackgroundColor = p.Coral.WithAlpha(0.12f);
            _explanationCard.Stroke = p.Coral;
        }
        else if (_pos.SideToMove != _course.PlayerSide)
        {
            _statusLabel.Text = s.OpponentPlaying;
            _statusLabel.TextColor = p.Amber;
            _explanationCard.BackgroundColor = p.Surface;
            _explanationCard.Stroke = p.Border;
        }
        else
        {
            string movePrefix = string.IsNullOrEmpty(_lastSan) ? "" : $"{_lastSan} • ";
            _statusLabel.Text = $"{movePrefix}{s.YourMoveOpening}";
            _statusLabel.TextColor = p.Primary;
            _explanationCard.BackgroundColor = p.Surface;
            _explanationCard.Stroke = p.Border;
        }

        _explanationLabel.Text = _explanationText;
        _explanationLabel.TextColor = p.Text;

        string lineNote = _state.GetLineNote(CurrentLine.Id);
        _noteCard.IsVisible = !string.IsNullOrWhiteSpace(lineNote);
        if (_noteCard.IsVisible)
            _noteLabel.Text = $"📝 {lineNote}";
    }
}
