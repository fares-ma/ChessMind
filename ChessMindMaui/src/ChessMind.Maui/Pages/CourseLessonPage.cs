using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Interactive step-by-step curriculum player for the 14-chapter / 42-section / 162-lesson / 5,297-snippet
/// Lotus-depth learning path, supporting all 7 snippet types (lesson, key_position, playable_exercise,
/// puzzle, move_to_play, move_to_square, move_four_times), 148 MCQ quizzes, colored arrows/circles,
/// kingless tutorial FENs, Blindfold mode, and TTS.
/// </summary>
public sealed class CourseLessonPage : ContentPage
{
    private sealed record UnifiedStep(
        string RawType,
        string Fen,
        string TextAr,
        string TextEn,
        IReadOnlyList<string> ExpectedMovesUci,
        IReadOnlyDictionary<string, string> Arrows,
        IReadOnlyDictionary<string, string> Circles,
        LotusCourseQuiz? Quiz,
        bool IsPlayableExercise,
        bool IsMoveToSquare,
        bool IsMoveFourTimes)
    {
        public string Text(bool isArabic) => isArabic && !string.IsNullOrWhiteSpace(TextAr) ? TextAr : TextEn;

        public bool IsInteractive =>
            Quiz is not null ||
            ExpectedMovesUci.Count > 0 ||
            IsPlayableExercise ||
            IsMoveToSquare ||
            IsMoveFourTimes ||
            string.Equals(RawType, "move_to_play", StringComparison.OrdinalIgnoreCase);
    }

    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voice;
    private readonly ChessAiEngine _engine;
    private readonly ChessMindApiClient? _api;

    private readonly string _lessonId;
    private readonly string _chapterId;
    private readonly string _chapterTitleAr;
    private readonly string _chapterTitleEn;
    private readonly string _lessonTitleAr;
    private readonly string _lessonTitleEn;
    private readonly int _xpReward;
    private readonly bool _isCheckpoint;
    private readonly IReadOnlyList<UnifiedStep> _steps;

    private int _stepIndex;
    private int _moveCursor;
    private ChessPosition _pos = ChessPosition.Initial();
    private ChessMove? _lastMove;
    private bool _stepSolved;
    private bool _hintShown;
    private bool _lessonCompleted;
    private int _token;

    // Interactive state for Lotus snippet modes
    private readonly HashSet<string> _fourMovesPlayed = new(StringComparer.Ordinal);
    private int? _selectedQuizIndex;
    private bool _quizWrongAttempt;
    private Square? _targetSquare;
    private int _playableMovesMade;
    private bool _engineThinking;

    private readonly ChessBoardView _boardView = new()
    {
        HorizontalOptions = LayoutOptions.Center,
        VerticalOptions = LayoutOptions.Center,
        AllowKinglessTutorialMoves = true,
    };
    private readonly Label _stepCounterLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly ProgressBar _progressBar = new() { HeightRequest = 6 };
    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly VerticalStackLayout _quizHost = new() { Spacing = 8, IsVisible = false };
    private readonly Button _hintBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 10) };
    private readonly Button _retryBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 10) };
    private readonly Button _nextBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 10) };

    public CourseLessonPage(
        AppStateService state,
        MauiSoundService sound,
        CourseChapter chapter,
        CourseLesson lesson,
        MauiVoiceCoachService? voiceCoach = null,
        ChessAiEngine? engine = null,
        ChessMindApiClient? api = null)
        : this(
            state,
            sound,
            lesson.Id,
            chapter.Id,
            chapter.TitleAr,
            chapter.TitleEn,
            lesson.TitleAr,
            lesson.TitleEn,
            lesson.XpReward,
            chapter.IsCheckpoint,
            ConvertLegacySteps(lesson.Steps),
            voiceCoach,
            engine,
            api)
    {
    }

    public CourseLessonPage(
        AppStateService state,
        MauiSoundService sound,
        LotusCourseChapter chapter,
        LotusCourseLesson lesson,
        MauiVoiceCoachService? voiceCoach = null,
        ChessAiEngine? engine = null,
        ChessMindApiClient? api = null,
        bool isCheckpoint = false)
        : this(
            state,
            sound,
            lesson.Id,
            chapter.ChapterId,
            chapter.TitleAr,
            chapter.TitleEn,
            lesson.TitleAr,
            lesson.TitleEn,
            lesson.XpReward,
            isCheckpoint,
            ConvertLotusSnippets(lesson.Snippets),
            voiceCoach,
            engine,
            api)
    {
    }

    private CourseLessonPage(
        AppStateService state,
        MauiSoundService sound,
        string lessonId,
        string chapterId,
        string chapterTitleAr,
        string chapterTitleEn,
        string lessonTitleAr,
        string lessonTitleEn,
        int xpReward,
        bool isCheckpoint,
        IReadOnlyList<UnifiedStep> steps,
        MauiVoiceCoachService? voiceCoach,
        ChessAiEngine? engine,
        ChessMindApiClient? api)
    {
        _state = state;
        _sound = sound;
        _voice = voiceCoach;
        _engine = engine ?? new ChessAiEngine();
        _api = api;

        _lessonId = lessonId;
        _chapterId = chapterId;
        _chapterTitleAr = chapterTitleAr;
        _chapterTitleEn = chapterTitleEn;
        _lessonTitleAr = lessonTitleAr;
        _lessonTitleEn = lessonTitleEn;
        _xpReward = xpReward;
        _isCheckpoint = isCheckpoint;
        _steps = steps;

        LotusPalette p = state.Palette;
        Localization.AppStrings s = state.Strings;
        bool isAr = state.IsArabic;

        BackgroundColor = p.Bg;
        Title = isAr ? lessonTitleAr : lessonTitleEn;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;

        ToolbarItems.Add(new ToolbarItem
        {
            Text = s.Flip,
            Command = new Command(() => _boardView.Orientation = _boardView.Orientation.Opposite()),
        });

        _boardView.BoardTheme = state.BoardTheme;
        _boardView.PieceStyle = state.PieceStyle;
        _boardView.ShowCoordinates = state.ShowCoordinates;
        _boardView.ReduceMotion = state.ReduceMotion;
        _boardView.HidePieces = state.BlindfoldTrainingEnabled;
        _boardView.MovePlayed += OnUserMove;

        _stepCounterLbl.FontSize = LotusUi.Fs(state, 13.5);
        _stepCounterLbl.TextColor = p.Primary;
        _progressBar.ProgressColor = p.Primary;
        _progressBar.BackgroundColor = p.SurfaceElevated;

        _hintBtn.Text = s.HintLabel;
        _hintBtn.FontSize = LotusUi.Fs(state, 13.5);
        _hintBtn.BackgroundColor = p.SurfaceElevated;
        _hintBtn.TextColor = p.Text;
        _hintBtn.BorderColor = p.Border;
        _hintBtn.BorderWidth = 1;
        _hintBtn.Clicked += (_, _) => ShowHint();

        _retryBtn.Text = s.RestartLine;
        _retryBtn.FontSize = LotusUi.Fs(state, 13.5);
        _retryBtn.BackgroundColor = p.SurfaceElevated;
        _retryBtn.TextColor = p.Text;
        _retryBtn.BorderColor = p.Border;
        _retryBtn.BorderWidth = 1;
        _retryBtn.Clicked += (_, _) => LoadStep(_stepIndex);

        _nextBtn.FontSize = LotusUi.Fs(state, 13.5);
        _nextBtn.FontAttributes = FontAttributes.Bold;
        _nextBtn.BackgroundColor = p.Primary;
        _nextBtn.TextColor = p.OnPrimary;
        _nextBtn.Clicked += async (_, _) => await OnNextClickedAsync();

        var btnsGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };
        btnsGrid.Add(_hintBtn, 0, 0);
        btnsGrid.Add(_retryBtn, 1, 0);
        btnsGrid.Add(_nextBtn, 2, 0);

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

        var headerCard = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(12, 10),
            Content = new VerticalStackLayout
            {
                Spacing = 6,
                Children =
                {
                    new Grid
                    {
                        ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                        Children =
                        {
                            new Label
                            {
                                Text = isAr ? chapterTitleAr : chapterTitleEn,
                                FontSize = LotusUi.Fs(state, 14),
                                FontAttributes = FontAttributes.Bold,
                                TextColor = p.Text,
                                LineBreakMode = LineBreakMode.WordWrap,
                                VerticalOptions = LayoutOptions.Center,
                            },
                        },
                    },
                    _stepCounterLbl,
                    _progressBar,
                },
            },
        };
        if (headerCard.Content is VerticalStackLayout hvs && hvs.Children[0] is Grid hg)
            hg.Add(LotusUi.Pill($"+{xpReward} XP", p.Emerald, fontSize: LotusUi.Fs(state, 11.5)), 1, 0);

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 12,
            Children = { headerCard, _coachHost, _quizHost, btnsGrid },
        };

        Content = LotusUi.BuildResponsiveBoardShell(boardFrame, new ScrollView { Content = sidePanel }, _boardView);
        int savedStep = _state.CourseLessonSteps.TryGetValue(lessonId, out int sIdx) ? sIdx : 0;
        LoadStep(Math.Clamp(savedStep, 0, Math.Max(0, _steps.Count - 1)));
    }

    private UnifiedStep CurrentStep => _steps[Math.Clamp(_stepIndex, 0, _steps.Count - 1)];

    private static IReadOnlyList<UnifiedStep> ConvertLegacySteps(IReadOnlyList<CourseLessonStep> legacy)
    {
        var list = new List<UnifiedStep>(legacy.Count);
        foreach (var st in legacy)
        {
            var arrows = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (string a in st.Arrows) arrows[a] = "green";
            var circles = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (string c in st.HighlightSquares) circles[c] = "yellow";
            list.Add(new UnifiedStep(
                RawType: st.ExpectedMovesUci.Count > 0 ? "puzzle" : "lesson",
                Fen: st.Fen,
                TextAr: st.ExplanationAr,
                TextEn: st.ExplanationEn,
                ExpectedMovesUci: st.ExpectedMovesUci,
                Arrows: arrows,
                Circles: circles,
                Quiz: null,
                IsPlayableExercise: false,
                IsMoveToSquare: false,
                IsMoveFourTimes: false));
        }
        return list;
    }

    private static IReadOnlyList<UnifiedStep> ConvertLotusSnippets(IReadOnlyList<LotusCourseSnippet> snippets)
    {
        var list = new List<UnifiedStep>(snippets.Count);
        foreach (var sn in snippets)
        {
            string rawType = sn.Type switch
            {
                LotusSnippetType.KeyPosition => "key_position",
                LotusSnippetType.PlayableExercise => "playable_exercise",
                LotusSnippetType.Puzzle => "puzzle",
                LotusSnippetType.MoveToPlay => "move_to_play",
                LotusSnippetType.MoveToSquare => "move_to_square",
                LotusSnippetType.MoveFourTimes => "move_four_times",
                _ => "lesson",
            };

            IReadOnlyList<string> expectedMoves = sn.MovesUci;
            if (sn.Type == LotusSnippetType.MoveToPlay && expectedMoves.Count == 0 && sn.Arrows.Count > 0)
            {
                expectedMoves = sn.Arrows.Keys.Where(k => k.Length == 4).ToList();
            }

            list.Add(new UnifiedStep(
                RawType: rawType,
                Fen: sn.Fen,
                TextAr: sn.CommentAr,
                TextEn: sn.CommentEn,
                ExpectedMovesUci: expectedMoves,
                Arrows: sn.Arrows,
                Circles: sn.Circles,
                Quiz: sn.Quiz,
                IsPlayableExercise: sn.Type == LotusSnippetType.PlayableExercise,
                IsMoveToSquare: sn.Type == LotusSnippetType.MoveToSquare,
                IsMoveFourTimes: sn.Type == LotusSnippetType.MoveFourTimes));
        }
        return list;
    }

    private void LoadStep(int index)
    {
        _token++;
        _stepIndex = Math.Clamp(index, 0, Math.Max(0, _steps.Count - 1));
        UnifiedStep step = CurrentStep;
        _pos = ChessPosition.FromFen(step.Fen);
        _moveCursor = 0;
        _lastMove = null;
        _hintShown = false;
        _fourMovesPlayed.Clear();
        _selectedQuizIndex = null;
        _quizWrongAttempt = false;
        _playableMovesMade = 0;
        _engineThinking = false;
        _targetSquare = ResolveTargetCircleSquare(step, _pos);
        _stepSolved = !step.IsInteractive;

        _state.RecordCourseStepProgress(_lessonId, _stepIndex);
        _boardView.Orientation = _pos.SideToMove;
        RenderStepVisuals(null);
    }

    private static Square? ResolveTargetCircleSquare(UnifiedStep step, ChessPosition pos)
    {
        if (!step.IsMoveToSquare || step.Circles.Count == 0) return null;
        Square? fallback = null;
        foreach (string sqKey in step.Circles.Keys)
        {
            if (!Square.TryParse(sqKey, out Square sq)) continue;
            fallback ??= sq;
            var piece = pos.PieceAt(sq);
            if (piece is null || piece.Value.Side != pos.SideToMove)
                return sq;
        }
        return fallback;
    }

    private Color MapOverlayColor(string name, LotusPalette p) => name.ToLowerInvariant() switch
    {
        "red" => p.Coral,
        "yellow" => p.Primary,
        _ => p.Emerald,
    };

    private void RenderStepVisuals(bool? lastMoveWrong)
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;
        UnifiedStep step = CurrentStep;

        _stepCounterLbl.Text = isAr
            ? $"الخطوة {_stepIndex + 1} من {_steps.Count}"
            : $"Step {_stepIndex + 1} of {_steps.Count}";
        _progressBar.Progress = (double)(_stepIndex + (_stepSolved ? 1 : 0)) / Math.Max(1, _steps.Count);

        var circles = new List<BoardCircle>();
        foreach (var kv in step.Circles)
        {
            if (Square.TryParse(kv.Key, out Square sq))
                circles.Add(new BoardCircle(sq, MapOverlayColor(kv.Value, p)));
        }

        var arrows = new List<BoardArrow>();
        foreach (var kv in step.Arrows)
        {
            if (ChessMove.TryParseUci(kv.Key, out ChessMove am))
                arrows.Add(new BoardArrow(am.From, am.To, MapOverlayColor(kv.Value, p)));
        }

        if (_hintShown && step.ExpectedMovesUci.Count > 0 && _moveCursor < step.ExpectedMovesUci.Count &&
            ChessMove.TryParseUci(step.ExpectedMovesUci[_moveCursor], out ChessMove hm))
        {
            arrows.Add(new BoardArrow(hm.From, hm.To, p.Emerald));
        }

        bool playerCanMove = !_engineThinking && !_stepSolved && step.Quiz is null && (
            step.IsMoveFourTimes ||
            step.IsMoveToSquare ||
            step.IsPlayableExercise ||
            (step.ExpectedMovesUci.Count > 0 && (_moveCursor % 2 == 0 || step.ExpectedMovesUci.Count == 1) && _moveCursor < step.ExpectedMovesUci.Count));

        _boardView.Position = _pos;
        _boardView.LastMove = _lastMove;
        _boardView.InteractiveSide = playerCanMove ? _pos.SideToMove : null;
        _boardView.Circles = circles;
        _boardView.Arrows = arrows;
        _boardView.Badges = lastMoveWrong == true && _lastMove is { } wm
            ? [new BoardBadge(wm.To, "?", p.Coral)]
            : (_stepSolved && _lastMove is { } gm ? [new BoardBadge(gm.To, "★", p.Emerald)] : Array.Empty<BoardBadge>());

        _hintBtn.IsVisible = step.IsInteractive && !_stepSolved && step.Quiz is null && !step.IsMoveFourTimes;
        bool isLast = _stepIndex + 1 >= _steps.Count;
        _nextBtn.Text = isLast && _stepSolved ? s.Done : s.NextLine;
        _nextBtn.IsEnabled = _stepSolved;
        _nextBtn.Opacity = _stepSolved ? 1.0 : 0.45;

        string headline = step.Quiz is not null
            ? (_stepSolved
                ? (isAr ? "إجابة صحيحة! ✓" : "Correct Answer! ✓")
                : (_quizWrongAttempt
                    ? (isAr ? "إجابة غير دقيقة — اختر خياراً آخر" : "Not quite — choose another option")
                    : (isAr ? "سؤال اختيار من متعدد" : "Quick Quiz")))
            : step.IsMoveFourTimes
                ? (_stepSolved
                    ? (isAr ? "أحسنت! 4/4 نقلات مكتملة" : "Completed! 4/4 moves")
                    : (isAr ? $"حرّك القطعة 4 مرات ({_fourMovesPlayed.Count}/4)" : $"Play 4 distinct moves ({_fourMovesPlayed.Count}/4)"))
                : step.IsMoveToSquare
                    ? (_stepSolved
                        ? (isAr ? "وصلت للمربع المستهدف! ★" : "Target square reached! ★")
                        : (isAr ? "صِلْ بالقطعة إلى المربع المظلل" : "Reach the highlighted square"))
                    : step.IsPlayableExercise
                        ? (_stepSolved
                            ? (isAr ? "تمرين تفاعلي جاهز للمتابعة" : "Playable Exercise Ready")
                            : (isAr ? "تمرين تفاعلي ضد المحرك" : "Playable Exercise vs Engine"))
                        : !step.IsInteractive
                            ? (isAr ? "مفهوم أساسي" : "Key Concept")
                            : (_stepSolved
                                ? (isAr ? "أحسنت! حركة ممتازة" : "Well done! Clean execution")
                                : (lastMoveWrong == true
                                    ? (isAr ? "ليست النقلة المقصودة — حاول مرة أخرى" : "Not the target move — try again")
                                    : (isAr ? "تطبيق تفاعلي" : "Your Turn")));

        string bodyText = step.Text(isAr);
        if (string.IsNullOrWhiteSpace(bodyText))
        {
            bodyText = step.IsPlayableExercise
                ? (isAr ? "العب نقلة أو أكثر لاختبار الموقف ضد المحرك، ثم تابع الدرس." : "Play one or more moves against the engine to practice this position, then continue.")
                : (isAr ? "تأمل الوضعية والأسهم الموضحة على الرقعة." : "Study the position and arrows highlighted on the board.");
        }

        Color accent = (lastMoveWrong == true || _quizWrongAttempt) ? p.Coral : (_stepSolved ? p.Emerald : p.Primary);
        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            headline,
            bodyText,
            badgeText: _isCheckpoint ? s.CheckpointBadge : (step.IsMoveFourTimes ? $"{_fourMovesPlayed.Count}/4" : null),
            accent: accent,
            state: _state,
            voiceCoach: _voice);

        RebuildQuizHost(step, p, isAr);
        _ = MotionKit.FadeSlideInAsync(_coachHost, _state, 160);
    }

    private void RebuildQuizHost(UnifiedStep step, LotusPalette p, bool isAr)
    {
        _quizHost.Clear();
        if (step.Quiz is not { } quiz)
        {
            _quizHost.IsVisible = false;
            return;
        }

        _quizHost.IsVisible = true;
        var opts = quiz.Options(isAr);
        for (int i = 0; i < opts.Count; i++)
        {
            int idx = i;
            bool isSelected = _selectedQuizIndex == idx;
            bool isCorrect = idx == quiz.CorrectOptionIndex;
            Color bg = p.Surface;
            Color stroke = p.Border;
            Color textColor = p.Text;
            if (isSelected)
            {
                bg = isCorrect ? p.Emerald.WithAlpha(0.18f) : p.Coral.WithAlpha(0.18f);
                stroke = isCorrect ? p.Emerald : p.Coral;
                textColor = isCorrect ? p.Emerald : p.Coral;
            }

            var optCard = new Border
            {
                BackgroundColor = bg,
                Stroke = stroke,
                StrokeThickness = isSelected ? 1.6 : 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(14, 12),
                Content = new Label
                {
                    Text = opts[i],
                    FontSize = LotusUi.Fs(_state, 14),
                    FontAttributes = isSelected ? FontAttributes.Bold : FontAttributes.None,
                    TextColor = textColor,
                    LineBreakMode = LineBreakMode.WordWrap,
                },
            };

            var tap = new TapGestureRecognizer();
            tap.Tapped += (_, _) => OnQuizOptionTapped(idx, quiz);
            optCard.GestureRecognizers.Add(tap);
            _quizHost.Add(optCard);
        }
    }

    private void OnQuizOptionTapped(int selectedIdx, LotusCourseQuiz quiz)
    {
        if (_stepSolved) return;
        if (selectedIdx < 0 || selectedIdx >= quiz.OptionsEn.Count) return;

        _selectedQuizIndex = selectedIdx;
        if (selectedIdx == quiz.CorrectOptionIndex)
        {
            _quizWrongAttempt = false;
            _sound.Play(SoundType.Correct);
            CompleteCurrentStep();
        }
        else
        {
            _quizWrongAttempt = true;
            _sound.Play(SoundType.Wrong);
            RenderStepVisuals(lastMoveWrong: true);
        }
    }

    private void ShowHint()
    {
        UnifiedStep step = CurrentStep;
        if (step.IsMoveToSquare && _targetSquare is { } target)
        {
            var validMoves = _pos.GetTutorialMoves();
            var direct = validMoves.FirstOrDefault(m => m.To == target);
            if (direct != default)
            {
                _boardView.Arrows = [new BoardArrow(direct.From, direct.To, _state.Palette.Emerald)];
                return;
            }
        }
        _hintShown = true;
        RenderStepVisuals(null);
    }

    private async void OnUserMove(object? sender, ChessMove move)
    {
        try
        {
            UnifiedStep step = CurrentStep;
            if (!step.IsInteractive || _engineThinking) return;

            bool isTutorial = _pos.KingSquare(_pos.SideToMove) is null;
            bool legal = isTutorial ? _pos.IsTutorialMoveLegal(move) : _pos.IsLegal(move);
            if (!legal) return;

            if (step.IsMoveFourTimes)
            {
                if (_stepSolved) return;
                if (_fourMovesPlayed.Add(move.Uci))
                {
                    _pos = _pos.PlayTutorialMove(move, keepSideIfOpponentHasNoPieces: true);
                    _lastMove = move;
                    _sound.Play(SoundType.Move);
                    if (_fourMovesPlayed.Count >= 4)
                    {
                        _sound.Play(SoundType.Correct);
                        CompleteCurrentStep();
                    }
                    else
                    {
                        RenderStepVisuals(lastMoveWrong: false);
                    }
                }
                return;
            }

            if (step.IsMoveToSquare)
            {
                if (_stepSolved) return;
                _pos = _pos.PlayTutorialMove(move, keepSideIfOpponentHasNoPieces: true);
                _lastMove = move;
                if (_targetSquare is { } tSq && move.To == tSq)
                {
                    _sound.Play(SoundType.Correct);
                    CompleteCurrentStep();
                }
                else
                {
                    _sound.Play(SoundType.Move);
                    RenderStepVisuals(lastMoveWrong: false);
                }
                return;
            }

            if (step.IsPlayableExercise)
            {
                _pos = _pos.PlayTutorialMove(move, keepSideIfOpponentHasNoPieces: false);
                _lastMove = move;
                _playableMovesMade++;
                _stepSolved = true;
                _sound.Play(_pos.IsInCheck(_pos.SideToMove) ? SoundType.Check : SoundType.Move);

                if (_pos.KingSquare(_pos.SideToMove) is not null && !_pos.IsGameOver)
                {
                    int token = _token;
                    _engineThinking = true;
                    RenderStepVisuals(lastMoveWrong: false);

                    string fen = _pos.ToFen();
                    string? botUci = _api is { IsConfigured: true }
                        ? await _api.ChooseBotMoveWithFallbackAsync(fen, 1200, BotCatalog.All[1], _engine)
                        : await _engine.ChooseBotMoveAsync(fen, BotCatalog.All[1]);
                    if (token != _token) return;
                    _engineThinking = false;
                    if (!string.IsNullOrWhiteSpace(botUci) && ChessMove.TryParseUci(botUci, out var reply) && _pos.IsLegal(reply))
                    {
                        _pos = _pos.PlayUnchecked(reply);
                        _lastMove = reply;
                        _sound.Play(SoundType.Move);
                    }
                }
                RenderStepVisuals(lastMoveWrong: false);
                return;
            }

            if (_stepSolved || _moveCursor >= step.ExpectedMovesUci.Count)
                return;

            string expectedUci = step.ExpectedMovesUci[_moveCursor];
            ChessPosition after = _pos.PlayTutorialMove(move, keepSideIfOpponentHasNoPieces: isTutorial);
            bool matches = string.Equals(move.Uci, expectedUci, StringComparison.OrdinalIgnoreCase) ||
                           (step.ExpectedMovesUci.Contains(move.Uci, StringComparer.OrdinalIgnoreCase) && _moveCursor == 0 && step.RawType == "move_to_play") ||
                           (!isTutorial && after.IsCheckmate);

            if (!matches)
            {
                _sound.Play(SoundType.Wrong);
                _lastMove = move;
                RenderStepVisuals(lastMoveWrong: true);
                return;
            }

            _pos = after;
            _lastMove = move;
            _moveCursor++;
            _hintShown = false;
            _sound.Play(!isTutorial && _pos.IsInCheck(_pos.SideToMove) ? SoundType.Check : SoundType.Correct);

            if (_moveCursor >= step.ExpectedMovesUci.Count || step.RawType == "move_to_play")
            {
                CompleteCurrentStep();
                return;
            }

            // Play opponent automatic response
            int replyToken = _token;
            _boardView.InteractiveSide = null;
            await Task.Delay(320);
            if (replyToken != _token) return;

            if (_moveCursor < step.ExpectedMovesUci.Count &&
                ChessMove.TryParseUci(step.ExpectedMovesUci[_moveCursor], out ChessMove oppMove) &&
                _pos.IsTutorialMoveLegal(oppMove))
            {
                _pos = _pos.PlayTutorialMove(oppMove, keepSideIfOpponentHasNoPieces: false);
                _lastMove = oppMove;
                _moveCursor++;
                _sound.Play(SoundType.Move);
            }

            if (_moveCursor >= step.ExpectedMovesUci.Count)
                CompleteCurrentStep();
            else
                RenderStepVisuals(lastMoveWrong: false);
        }
        catch { }
    }

    private void CompleteCurrentStep()
    {
        _stepSolved = true;
        if (_stepIndex + 1 >= _steps.Count && !_lessonCompleted)
        {
            _lessonCompleted = true;
            _state.CompleteCourseLesson(_lessonId, _chapterId, _isCheckpoint, _xpReward);
        }
        RenderStepVisuals(lastMoveWrong: false);
    }

    private async Task OnNextClickedAsync()
    {
        if (!_stepSolved) return;
        if (_stepIndex + 1 < _steps.Count)
        {
            LoadStep(_stepIndex + 1);
        }
        else
        {
            if (!_lessonCompleted)
            {
                _lessonCompleted = true;
                _state.CompleteCourseLesson(_lessonId, _chapterId, _isCheckpoint, _xpReward);
            }
            bool isAr = _state.IsArabic;
            int interactiveCount = Math.Max(1, _steps.Count(st => st.IsInteractive));
            var summary = new SessionSummaryPage(
                _state,
                _sound,
                isAr ? _lessonTitleAr : _lessonTitleEn,
                isAr ? _chapterTitleAr : _chapterTitleEn,
                interactiveCount,
                interactiveCount,
                _xpReward,
                detailBadge: _isCheckpoint ? _state.Strings.CheckpointBadge : null,
                voice: _voice);
            Navigation.InsertPageBefore(summary, this);
            await Navigation.PopAsync();
        }
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _token++;
        _voice?.Stop();
    }
}
