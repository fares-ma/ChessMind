using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class OnboardingPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly OnlineGameImporter _importer;
    private readonly bool _isModalMode;

    private int _step; // 0: Welcome, 1: Choose Focus, 2: Connect Online Account, 3: Player Card Reveal, 4: Placement Test
    private UserFocusOption _selectedFocus;
    private bool _sourceLichess;
    private string _usernameText = string.Empty;
    private bool _isSyncing;
    private string? _errorText;

    // Placement test state
    private int _testIndex;
    private int _testScore;
    private bool _testAnswered;
    private bool _testUsedHint;

    // Persistent controls (never tear down page on step navigation)
    private readonly Border _step0View = new();
    private readonly Border _step1View = new();
    private readonly Border _step2View = new();
    private readonly Border _step3View = new();
    private readonly Border _stepTestView = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly BoxView[] _dots = new BoxView[4];
    private readonly Label _langLabel = new() { FontAttributes = FontAttributes.Bold };

    // Dynamic widgets inside steps
    private readonly Dictionary<UserFocusOption, Border> _focusCards = new();
    private Border _chessComChip = new();
    private Border _lichessChip = new();
    private Entry _usernameEntry = new();
    private ActivityIndicator _syncSpinner = new();
    private Label _syncStatusLabel = new();
    private Label _errorLabel = new();
    private Border _connectBtn = new();
    private Border _playerCardHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private Border _planRevealHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };

    // Placement test persistent widgets
    private readonly ChessBoardView _testBoard = new() { WidthRequest = 300, HeightRequest = 300, HorizontalOptions = LayoutOptions.Center };
    private readonly Label _testTitleLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _testPromptLbl = new();
    private readonly Border _testCoachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _testNextBtn = new();

    [Microsoft.Extensions.DependencyInjection.ActivatorUtilitiesConstructor]
    public OnboardingPage(AppStateService state, OnlineGameImporter importer)
        : this(state, importer, isModalMode: false, startAtPlacementTest: false)
    {
    }

    public OnboardingPage(AppStateService state, OnlineGameImporter importer, bool isModalMode, bool startAtPlacementTest = false)
    {
        _state = state;
        _importer = importer;
        _isModalMode = isModalMode;
        _selectedFocus = state.PreferredFocus;
        _sourceLichess = state.ActiveOnlinePlatform == "Lichess";
        _usernameText = state.ActiveOnlineUsername;

        SafeAreaEdges = SafeAreaEdges.All;
        BuildRoot();
        ApplyLocalizationAndTheme();
        ShowStep(startAtPlacementTest ? 4 : (isModalMode ? 2 : 0));
    }

    private void BuildRoot()
    {
        var topBar = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            ],
            Padding = new Thickness(16, 10, 16, 6),
        };

        var dotsRow = new HorizontalStackLayout { Spacing = 6, HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center };
        for (int i = 0; i < 4; i++)
        {
            var dot = new BoxView { HeightRequest = 6, WidthRequest = 18, CornerRadius = 3 };
            _dots[i] = dot;
            dotsRow.Add(dot);
        }

        var langBtn = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(12, 6),
            Content = _langLabel,
        };
        var langTap = new TapGestureRecognizer();
        langTap.Tapped += (_, _) =>
        {
            _state.ToggleLanguage();
            ApplyLocalizationAndTheme();
        };
        langBtn.GestureRecognizers.Add(langTap);

        if (_isModalMode)
        {
            var closeLbl = new Label { Text = "✕", FontSize = LotusUi.Fs(_state, 18), VerticalOptions = LayoutOptions.Center, Padding = new Thickness(6, 2) };
            var closeTap = new TapGestureRecognizer();
            closeTap.Tapped += async (_, _) => await Navigation.PopModalAsync();
            closeLbl.GestureRecognizers.Add(closeTap);
            topBar.Add(closeLbl, 0, 0);
        }
        topBar.Add(dotsRow, 1, 0);
        topBar.Add(langBtn, 2, 0);

        BuildStep0();
        BuildStep1();
        BuildStep2();
        BuildStep3();
        BuildPlacementTestView();

        var stepHost = new Grid();
        stepHost.Add(_step0View);
        stepHost.Add(_step1View);
        stepHost.Add(_step2View);
        stepHost.Add(_step3View);
        stepHost.Add(_stepTestView);

        var rootGrid = new Grid
        {
            RowDefinitions = [new RowDefinition(GridLength.Auto), new RowDefinition(GridLength.Star)],
        };
        rootGrid.Add(topBar, 0, 0);
        rootGrid.Add(new Microsoft.Maui.Controls.ScrollView { Content = LotusUi.ConstrainColumn(stepHost) }, 0, 1);
        Content = rootGrid;
    }

    private void BuildStep0()
    {
        _step0View.StrokeThickness = 0;
        _step0View.BackgroundColor = Colors.Transparent;
    }

    private void BuildStep1()
    {
        _step1View.StrokeThickness = 0;
        _step1View.BackgroundColor = Colors.Transparent;
    }

    private void BuildStep2()
    {
        _step2View.StrokeThickness = 0;
        _step2View.BackgroundColor = Colors.Transparent;
    }

    private void BuildStep3()
    {
        _step3View.StrokeThickness = 0;
        _step3View.BackgroundColor = Colors.Transparent;
    }

    private void BuildPlacementTestView()
    {
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        _testBoard.BoardTheme = _state.BoardTheme;
        _testBoard.PieceStyle = _state.PieceStyle;
        _testBoard.ReduceMotion = _state.ReduceMotion;
        _testTitleLbl.FontSize = LotusUi.Fs(_state, 17);
        _testPromptLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _testBoard.ShowCoordinates = _state.ShowCoordinates;
        _testBoard.ReduceMotion = _state.ReduceMotion;
        _testBoard.MovePlayed += OnTestMoveSubmitted;

        var hintBtn = OutlineButton(isAr ? "تلميح" : "Hint", p, () =>
        {
            var q = ProficiencyTestData.Questions[_testIndex];
            _testUsedHint = true;
            if (ChessMove.TryParseUci(q.AcceptedBestUcis[0], out ChessMove best))
                _testBoard.Circles = [new BoardCircle(best.From, p.Primary)];
            _testCoachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? "تلميح المدرب" : "Coach Hint",
                isAr ? q.ConceptHintAr : q.ConceptHintEn,
                accent: p.Primary);
        });

        _testNextBtn.BackgroundColor = p.Primary;
        _testNextBtn.Stroke = p.Primary;
        _testNextBtn.StrokeThickness = 1;
        _testNextBtn.StrokeShape = new RoundRectangle { CornerRadius = 14 };
        _testNextBtn.HeightRequest = 48;
        _testNextBtn.Padding = new Thickness(16, 0);
        _testNextBtn.Content = new Label
        {
            Text = isAr ? "تخطي / التالي" : "Next / Continue",
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.OnPrimary,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
        };
        var nextTap = new TapGestureRecognizer();
        nextTap.Tapped += (_, _) =>
        {
            if (_testIndex + 1 < ProficiencyTestData.Questions.Count)
            {
                _testIndex++;
                RefreshPlacementQuestionUi();
            }
            else
            {
                _state.SetProficiencyScore(_testScore);
                ShowStep(3);
            }
        };
        _testNextBtn.GestureRecognizers.Add(nextTap);

        var controls = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 10,
        };
        controls.Add(hintBtn, 0, 0);
        controls.Add(_testNextBtn, 1, 0);

        _testStepContent();
        void _testStepContent()
        {
            var stack = new VerticalStackLayout
            {
                Spacing = 12,
                Children =
                {
                    new Label { Text = _state.Strings.PlacementTestTitle, FontSize = LotusUi.Fs(_state, 21), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                    _testTitleLbl,
                    _testPromptLbl,
                    new Border
                    {
                        BackgroundColor = p.Surface,
                        Stroke = p.Border,
                        StrokeThickness = 1,
                        StrokeShape = new RoundRectangle { CornerRadius = 16 },
                        Padding = 6,
                        HorizontalOptions = LayoutOptions.Center,
                        Content = _testBoard,
                    },
                    _testCoachHost,
                    controls,
                    OutlineButton(_state.Strings.Back, p, () => ShowStep(2)),
                },
            };
            _stepTestView.Content = stack;
        }
    }

    private void RefreshPlacementQuestionUi()
    {
        if (_testIndex < 0 || _testIndex >= ProficiencyTestData.Questions.Count) return;

        var q = ProficiencyTestData.Questions[_testIndex];
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        _testAnswered = false;
        _testUsedHint = false;

        ChessPosition pos = ChessPosition.FromFen(q.Fen);
        _testBoard.BoardTheme = _state.BoardTheme;
        _testBoard.PieceStyle = _state.PieceStyle;
        _testBoard.ReduceMotion = _state.ReduceMotion;
        _testTitleLbl.FontSize = LotusUi.Fs(_state, 17);
        _testPromptLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _testBoard.Position = pos;
        _testBoard.Orientation = pos.SideToMove;
        _testBoard.InteractiveSide = pos.SideToMove;
        _testBoard.LastMove = null;
        _testBoard.Arrows = Array.Empty<BoardArrow>();
        _testBoard.Circles = Array.Empty<BoardCircle>();
        _testBoard.Badges = Array.Empty<BoardBadge>();

        _testTitleLbl.Text = isAr ? q.TitleAr : q.TitleEn;
        _testTitleLbl.TextColor = p.Primary;
        _testPromptLbl.Text = isAr ? q.PromptAr : q.PromptEn;
        _testPromptLbl.TextColor = p.TextMuted;

        if (_testNextBtn.Content is Label nl)
        {
            nl.Text = _testIndex + 1 == ProficiencyTestData.Questions.Count
                ? (isAr ? "إنهاء وإظهار مستواي" : "Finish & Calibrate Level")
                : (isAr ? "تخطي / التالي" : "Skip / Next");
        }

        _testCoachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? $"موقف تقييم (~{q.DifficultyElo} Elo)" : $"Calibration Position (~{q.DifficultyElo} Elo)",
            isAr ? "حرّك القطعة على الرقعة لاختيار أفضل نقلة تراها." : "Play the strongest move directly on the board.",
            badgeText: $"{_testScore}/{ProficiencyTestData.Questions.Count}",
            accent: p.Primary);
    }

    private void OnTestMoveSubmitted(object? sender, ChessMove move)
    {
        if (_testAnswered) return;

        var q = ProficiencyTestData.Questions[_testIndex];
        ChessPosition pos = ChessPosition.FromFen(q.Fen);
        if (!pos.IsLegal(move)) return;

        _testAnswered = true;
        ChessPosition after = pos.PlayUnchecked(move);
        bool correct = q.AcceptedBestUcis.Any(u => string.Equals(u, move.Uci, StringComparison.OrdinalIgnoreCase)) || after.IsCheckmate;
        if (correct && !_testUsedHint)
            _testScore++;

        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        _testBoard.Position = after;
        _testBoard.LastMove = move;
        _testBoard.InteractiveSide = null;
        if (correct)
        {
            _testBoard.Arrows = [new BoardArrow(move.From, move.To, p.Emerald)];
            _testBoard.Badges = [new BoardBadge(move.To, "★", p.Emerald)];
        }
        else if (ChessMove.TryParseUci(q.AcceptedBestUcis[0], out ChessMove best))
        {
            _testBoard.Arrows = [new BoardArrow(best.From, best.To, p.Emerald)];
            _testBoard.Badges = [new BoardBadge(move.To, "?", p.Coral)];
        }

        _testCoachHost.Content = LotusUi.BuildCoachBubble(
            p,
            correct ? (isAr ? "إجابة دقيقة!" : "Accurate!") : (isAr ? "نقلة غير دقيقة هنا" : "Not the best move"),
            isAr ? q.ExplanationAr : q.ExplanationEn,
            badgeText: $"{_testScore}/{ProficiencyTestData.Questions.Count}",
            accent: correct ? p.Emerald : p.Coral);

        if (_testNextBtn.Content is Label nl)
        {
            nl.Text = _testIndex + 1 == ProficiencyTestData.Questions.Count
                ? (isAr ? "عرض مستواي وخطتي" : "Reveal My Calibrated Plan")
                : (isAr ? "الموقف التالي" : "Next Position");
        }
    }

    private void ApplyLocalizationAndTheme()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        _langLabel.Text = isAr ? "EN" : "عربي";
        _langLabel.TextColor = p.Primary;
        _langLabel.FontSize = LotusUi.Fs(_state, 13);
        if (_langLabel.Parent is Border lb)
        {
            lb.BackgroundColor = p.Surface;
            lb.Stroke = p.Border;
        }

        // Step 0: Welcome
        var s0 = new VerticalStackLayout { Spacing = 18, Margin = new Thickness(0, 12, 0, 0) };
        s0.Add(new Border
        {
            WidthRequest = 94,
            HeightRequest = 94,
            HorizontalOptions = LayoutOptions.Center,
            StrokeThickness = 1.6,
            Stroke = p.Primary.WithAlpha(0.65f),
            BackgroundColor = p.Surface,
            StrokeShape = new RoundRectangle { CornerRadius = 26 },
            Padding = 12,
            Content = LotusUi.Icon("ic_brand_mark.png", 66),
        });
        s0.Add(new Label
        {
            Text = s.AppTitle,
            FontSize = LotusUi.Fs(_state, 28),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            HorizontalTextAlignment = TextAlignment.Center,
        });
        s0.Add(new Label
        {
            Text = isAr ? "الفارس الملكي لتدريب الشطرنج" : "Royal Personal Chess Coaching",
            FontSize = LotusUi.Fs(_state, 17),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Primary,
            HorizontalTextAlignment = TextAlignment.Center,
        });
        s0.Add(new Label
        {
            Text = s.BrandHeroSub,
            FontSize = LotusUi.Fs(_state, 14),
            TextColor = p.TextMuted,
            HorizontalTextAlignment = TextAlignment.Center,
            LineHeight = 1.35,
        });

        s0.Add(FeatureRow("ic_account.png",
            isAr ? "ربط حسابك على Chess.com و Lichess" : "Built around your online games",
            isAr ? "تحليل نسب الفوز في كل افتتاحية ومراجعة أخطائك الحقيقية." : "See win rates per opening and review your real mistakes.", p));
        s0.Add(FeatureRow("ic_book.png",
            isAr ? "تعلّم بالتكرار المتباعد" : "Interactive spaced repetition",
            isAr ? "ثبّت النقلات في ذاكرتك بشرح مبسّط دون حفظ عشوائي." : "Drill lines with coach explanations tailored to human play.", p));
        s0.Add(FeatureRow("ic_spark.png",
            isAr ? "مجاني بالكامل ويعمل أوفلاين" : "100% free — offline engine built in",
            isAr ? "تقييم فوري وتحدي ألغاز ونهايات ولعب ضد الذكاء الاصطناعي." : "Local C# evaluation, puzzles, endgames, and bots anywhere.", p));

        s0.Add(new Border
        {
            StrokeThickness = 0,
            Margin = new Thickness(0, 8, 0, 0),
            Content = LotusUi.GradientButton(s.GetStarted, p, () => { ShowStep(1); return Task.CompletedTask; }),
        });
        _step0View.Content = s0;

        // Step 1: Choose Focus
        var s1 = new VerticalStackLayout { Spacing = 14, Margin = new Thickness(0, 8, 0, 0) };
        s1.Add(new Label { Text = s.ChooseFocusTitle, FontSize = LotusUi.Fs(_state, 23), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
        s1.Add(new Label { Text = s.ChooseFocusSubtitle, FontSize = LotusUi.Fs(_state, 13.5), TextColor = p.TextMuted });

        _focusCards.Clear();
        s1.Add(BuildFocusCard(UserFocusOption.Openings, "ic_book.png", s.FocusOpeningsTitle, s.FocusOpeningsSub, s.FocusOpeningsBadge, p.Primary, p));
        s1.Add(BuildFocusCard(UserFocusOption.Endgames, "ic_crown.png", s.FocusEndgamesTitle, s.FocusEndgamesSub, s.FocusEndgamesBadge, p.Emerald, p));
        s1.Add(BuildFocusCard(UserFocusOption.Foundations, "ic_target.png", s.FocusFoundationsTitle, s.FocusFoundationsSub, s.FocusFoundationsBadge, p.Sky, p));

        var s1Nav = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 10,
            Margin = new Thickness(0, 8, 0, 0),
        };
        s1Nav.Add(OutlineButton(s.Back, p, () => ShowStep(0)), 0, 0);
        s1Nav.Add(LotusUi.GradientButton(s.Confirm, p, () => { ShowStep(2); return Task.CompletedTask; }), 1, 0);
        s1.Add(s1Nav);
        _step1View.Content = s1;
        RefreshFocusSelection();

        // Step 2: Connect Online Account
        var s2 = new VerticalStackLayout { Spacing = 14, Margin = new Thickness(0, 8, 0, 0) };
        s2.Add(new Label { Text = s.ConnectAccountTitle, FontSize = LotusUi.Fs(_state, 22), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
        s2.Add(new Label { Text = s.ConnectAccountSub, FontSize = LotusUi.Fs(_state, 13.5), TextColor = p.TextMuted, LineHeight = 1.3 });

        var segGrid = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
            Padding = 4,
        };
        _chessComChip = PlatformChip(s.ChessComLabel, !_sourceLichess, p, () =>
        {
            _sourceLichess = false;
            RefreshPlatformChips();
        });
        _lichessChip = PlatformChip(s.LichessLabel, _sourceLichess, p, () =>
        {
            _sourceLichess = true;
            RefreshPlatformChips();
        });
        segGrid.Add(_chessComChip, 0, 0);
        segGrid.Add(_lichessChip, 1, 0);
        s2.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Content = segGrid,
        });

        _usernameEntry = new Entry
        {
            Text = _usernameText,
            Placeholder = s.ProfileUrlPlaceholder,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            BackgroundColor = Colors.Transparent,
            FontSize = LotusUi.Fs(_state, 15),
            ReturnType = ReturnType.Go,
        };
        _usernameEntry.TextChanged += (_, e) => _usernameText = e.NewTextValue ?? string.Empty;
        _usernameEntry.Completed += async (_, _) => await SyncOnlineAsync();

        s2.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1.5,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(14, 6),
            Content = _usernameEntry,
        });

        _syncSpinner = new ActivityIndicator { IsVisible = _isSyncing, IsRunning = _isSyncing, Color = p.Primary, WidthRequest = 24, HeightRequest = 24 };
        _syncStatusLabel = new Label
        {
            Text = s.SyncingAccount,
            FontSize = LotusUi.Fs(_state, 13),
            TextColor = p.Primary,
            FontAttributes = FontAttributes.Bold,
            VerticalOptions = LayoutOptions.Center,
            IsVisible = _isSyncing,
        };
        s2.Add(new HorizontalStackLayout { Spacing = 10, Children = { _syncSpinner, _syncStatusLabel } });

        _errorLabel = new Label
        {
            Text = _errorText ?? string.Empty,
            FontSize = LotusUi.Fs(_state, 13),
            TextColor = p.Coral,
            IsVisible = !string.IsNullOrEmpty(_errorText),
        };
        s2.Add(_errorLabel);

        _connectBtn = LotusUi.GradientButton(s.ConnectAndAnalyze, p, SyncOnlineAsync);
        s2.Add(_connectBtn);

        var placementBtn = OutlineButton(s.TakePlacementTestCta, p, () =>
        {
            _testIndex = 0;
            _testScore = 0;
            ShowStep(4);
        });
        placementBtn.Stroke = p.Emerald.WithAlpha(0.6f);
        s2.Add(placementBtn);

        var skipBtn = new Border
        {
            StrokeThickness = 1,
            Stroke = p.Border,
            BackgroundColor = p.Surface,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            HeightRequest = 46,
            Padding = new Thickness(14, 0),
            Content = new Label
            {
                Text = _isModalMode ? s.Cancel : s.SkipNoAccount,
                FontSize = LotusUi.Fs(_state, 14),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.TextMuted,
                HorizontalTextAlignment = TextAlignment.Center,
                VerticalTextAlignment = TextAlignment.Center,
            },
        };
        var skipTap = new TapGestureRecognizer();
        skipTap.Tapped += async (_, _) =>
        {
            if (_isModalMode)
            {
                await Navigation.PopModalAsync();
            }
            else
            {
                ShowStep(3);
            }
        };
        skipBtn.GestureRecognizers.Add(skipTap);
        s2.Add(skipBtn);

        _step2View.Content = s2;

        // Step 3: Player Card & Personalized Training Plan Reveal
        var s3 = new VerticalStackLayout { Spacing = 14, Margin = new Thickness(0, 10, 0, 0) };
        s3.Add(new Label { Text = s.YourPlayerCardTitle, FontSize = LotusUi.Fs(_state, 23), FontAttributes = FontAttributes.Bold, TextColor = p.Text });
        _playerCardHost.Content = LotusUi.BuildPlayerCard(_state, p);
        s3.Add(_playerCardHost);
        s3.Add(new Label { Text = s.YourTrainingPlanTitle, FontSize = LotusUi.Fs(_state, 17), FontAttributes = FontAttributes.Bold, TextColor = p.Primary });
        s3.Add(_planRevealHost);
        s3.Add(LotusUi.GradientButton(_isModalMode ? s.Done : s.EnterTrainer, p, FinishOnboardingAsync));
        _step3View.Content = s3;

        RefreshPlacementQuestionUi();
        RefreshStepDots();
        View active = _step switch
        {
            1 => _step1View,
            2 => _step2View,
            3 => _step3View,
            4 => _stepTestView,
            _ => _step0View,
        };
        _ = MotionKit.FadeSlideInAsync(active, _state, 200);
    }

    private void ShowStep(int step)
    {
        _step = Math.Clamp(step, 0, 4);
        _step0View.IsVisible = _step == 0;
        _step1View.IsVisible = _step == 1;
        _step2View.IsVisible = _step == 2;
        _step3View.IsVisible = _step == 3;
        _stepTestView.IsVisible = _step == 4;

        if (_step == 3)
        {
            var p = _state.Palette;
            bool isAr = _state.IsArabic;
            var plan = _state.TrainingPlan;
            _playerCardHost.Content = LotusUi.BuildPlayerCard(_state, p);
            _planRevealHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? plan.NextActionTitleAr : plan.NextActionTitleEn,
                isAr ? plan.CoachSummaryAr : plan.CoachSummaryEn,
                badgeText: isAr
                    ? $"{plan.DailyPuzzleGoal} ألغاز / {plan.TargetDailyMinutes}د"
                    : $"{plan.DailyPuzzleGoal} puzzles / {plan.TargetDailyMinutes}m",
                accent: p.Emerald);
        }
        else if (_step == 4)
        {
            RefreshPlacementQuestionUi();
        }
        RefreshStepDots();
        View active = _step switch
        {
            1 => _step1View,
            2 => _step2View,
            3 => _step3View,
            4 => _stepTestView,
            _ => _step0View,
        };
        _ = MotionKit.FadeSlideInAsync(active, _state, 200);
    }

    private void RefreshStepDots()
    {
        var p = _state.Palette;
        int visualStep = _step == 4 ? 2 : _step;
        for (int i = 0; i < _dots.Length; i++)
        {
            _dots[i].Color = i == visualStep ? p.Primary : p.Border;
            _dots[i].WidthRequest = i == visualStep ? 26 : 12;
        }
    }

    private Border BuildFocusCard(
        UserFocusOption option,
        string iconPng,
        string title,
        string subtitle,
        string badge,
        Color accent,
        LotusPalette p)
    {
        var card = new Border
        {
            BackgroundColor = p.Surface,
            StrokeThickness = 1.5,
            StrokeShape = new RoundRectangle { CornerRadius = 18 },
            Padding = 14,
            Content = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
                ColumnSpacing = 14,
                Children =
                {
                    new Border
                    {
                        WidthRequest = 48,
                        HeightRequest = 48,
                        BackgroundColor = accent.WithAlpha(0.15f),
                        StrokeThickness = 0,
                        StrokeShape = new RoundRectangle { CornerRadius = 14 },
                        Content = LotusUi.Icon(iconPng, 26),
                    },
                },
            },
        };

        var col = new VerticalStackLayout { Spacing = 4 };
        col.Add(new HorizontalStackLayout
        {
            Spacing = 8,
            Children =
            {
                new Label { Text = title, FontSize = LotusUi.Fs(_state, 16), FontAttributes = FontAttributes.Bold, TextColor = p.Text, VerticalOptions = LayoutOptions.Center },
                LotusUi.Pill(badge, accent),
            },
        });
        col.Add(new Label { Text = subtitle, FontSize = LotusUi.Fs(_state, 13), TextColor = p.TextMuted });
        ((Grid)card.Content!).Add(col, 1, 0);

        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) =>
        {
            _selectedFocus = option;
            RefreshFocusSelection();
        };
        card.GestureRecognizers.Add(tap);
        _focusCards[option] = card;
        return card;
    }

    private void RefreshFocusSelection()
    {
        var p = _state.Palette;
        foreach (var kv in _focusCards)
        {
            bool active = kv.Key == _selectedFocus;
            kv.Value.Stroke = active ? p.Primary : p.Border;
            kv.Value.StrokeThickness = active ? 2.2 : 1.0;
            kv.Value.BackgroundColor = active ? p.Primary.WithAlpha(0.10f) : p.Surface;
        }
    }

    private void RefreshPlatformChips()
    {
        var p = _state.Palette;
        StylePlatformChip(_chessComChip, !_sourceLichess, p);
        StylePlatformChip(_lichessChip, _sourceLichess, p);
    }

    private static void StylePlatformChip(Border chip, bool active, LotusPalette p)
    {
        chip.BackgroundColor = active ? p.Primary : Colors.Transparent;
        if (chip.Content is Label lbl)
        {
            lbl.TextColor = active ? p.OnPrimary : p.TextMuted;
            lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
        }
    }

    private Border PlatformChip(string text, bool active, LotusPalette p, Action onTap)
    {
        var border = new Border
        {
            BackgroundColor = active ? p.Primary : Colors.Transparent,
            StrokeThickness = 0,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(10, 10),
            Content = new Label
            {
                Text = text,
                FontSize = LotusUi.Fs(_state, 14),
                FontAttributes = active ? FontAttributes.Bold : FontAttributes.None,
                TextColor = active ? p.OnPrimary : p.TextMuted,
                HorizontalTextAlignment = TextAlignment.Center,
            },
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        border.GestureRecognizers.Add(tap);
        return border;
    }

    private Border FeatureRow(string iconPng, string title, string sub, LotusPalette p)
    {
        var row = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 12,
        };
        row.Add(new Border
        {
            WidthRequest = 42,
            HeightRequest = 42,
            StrokeThickness = 0,
            BackgroundColor = p.SurfaceElevated,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Content = LotusUi.Icon(iconPng, 22),
        }, 0, 0);
        row.Add(new VerticalStackLayout
        {
            Spacing = 2,
            VerticalOptions = LayoutOptions.Center,
            Children =
            {
                new Label { Text = title, FontSize = LotusUi.Fs(_state, 14.5), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
                new Label { Text = sub, FontSize = LotusUi.Fs(_state, 14.5), TextColor = p.TextMuted },
            },
        }, 1, 0);

        return new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 12,
            Content = row,
        };
    }

    private Border OutlineButton(string text, LotusPalette p, Action onTap)
    {
        var b = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            HeightRequest = 48,
            Padding = new Thickness(16, 0),
            Content = new Label
            {
                Text = text,
                FontSize = LotusUi.Fs(_state, 14),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Text,
                VerticalTextAlignment = TextAlignment.Center,
                HorizontalTextAlignment = TextAlignment.Center,
            },
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        b.GestureRecognizers.Add(tap);
        return b;
    }

    private async Task SyncOnlineAsync()
    {
        if (_isSyncing) return;
        string user = _usernameText.Trim();
        if (string.IsNullOrEmpty(user))
        {
            _errorText = _state.Strings.UsernamePlaceholder;
            _errorLabel.Text = _errorText;
            _errorLabel.IsVisible = true;
            return;
        }

        _isSyncing = true;
        _errorText = null;
        _errorLabel.IsVisible = false;
        _syncSpinner.IsVisible = true;
        _syncSpinner.IsRunning = true;
        _syncStatusLabel.IsVisible = true;
        _connectBtn.IsEnabled = false;

        string platform = _sourceLichess ? "Lichess" : "Chess.com";
        var (ok, errKey) = await _state.SyncOnlineAccountAsync(_importer, platform, user);

        _isSyncing = false;
        _syncSpinner.IsVisible = false;
        _syncSpinner.IsRunning = false;
        _syncStatusLabel.IsVisible = false;
        _connectBtn.IsEnabled = true;

        if (!ok)
        {
            _errorText = errKey == "not_found" ? _state.Strings.AccountNotFound : _state.Strings.AccountNotFound;
            _errorLabel.Text = _errorText;
            _errorLabel.IsVisible = true;
            return;
        }

        if (_isModalMode)
        {
            ShowStep(3);
        }
        else
        {
            ShowStep(3);
        }
    }

    private async Task FinishOnboardingAsync()
    {
        if (_isModalMode)
        {
            await Navigation.PopModalAsync();
            return;
        }

        _state.CompleteOnboarding(_selectedFocus);
        if (Shell.Current is not null)
        {
            string targetRoute = _selectedFocus switch
            {
                UserFocusOption.Endgames => "//puzzles",
                UserFocusOption.Foundations => "//puzzles",
                _ => "//openings",
            };
            if (_selectedFocus == UserFocusOption.Endgames) _state.RequestOpenTrainSection(1);
            else if (_selectedFocus == UserFocusOption.Foundations) _state.RequestOpenTrainSection(2);
            await Shell.Current.GoToAsync(targetRoute);
        }
    }
}
