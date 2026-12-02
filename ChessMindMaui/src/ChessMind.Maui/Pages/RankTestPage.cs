using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Interactive spaced-repetition exam supporting Opening Rank Tests and Foundations Section Cups.
/// </summary>
public sealed class RankTestPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voiceCoach;
    private readonly IReadOnlyList<DrillChallengeCard> _deck;
    private readonly bool _isCupMode;
    private readonly List<int> _buckets; // 0 = Mistake, 1 = Unsure, 2 = Done

    private int _index;
    private int _cleanCount;
    private bool _attemptedThisCard;
    private bool _finished;
    private bool _showHint;

    private readonly ChessBoardView _boardView = new() { HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center };
    private readonly Label _titleLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _progressLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly ProgressBar _progressBar = new() { HeightRequest = 7 };
    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _hintBtn = new();
    private readonly Border _nextBtn = new() { IsVisible = false };
    private readonly Border _finishCard = new() { IsVisible = false };

    private RankTestPage(
        AppStateService state,
        MauiSoundService sound,
        MauiVoiceCoachService? voiceCoach,
        IReadOnlyList<DrillChallengeCard> deck,
        bool isCupMode,
        string pageTitle)
    {
        _state = state;
        _sound = sound;
        _voiceCoach = voiceCoach;
        _deck = deck;
        _isCupMode = isCupMode;
        _buckets = Enumerable.Repeat(1, Math.Max(1, deck.Count)).ToList();

        var p = state.Palette;
        bool isAr = state.IsArabic;

        BackgroundColor = p.Bg;
        Title = pageTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;

        _boardView.BoardTheme = state.BoardTheme;
        _boardView.PieceStyle = state.PieceStyle;
        _boardView.ShowCoordinates = state.ShowCoordinates;
        _boardView.ReduceMotion = state.ReduceMotion;
        _boardView.MovePlayed += OnBoardMove;

        _titleLbl.FontSize = LotusUi.Fs(state, 15.5);
        _titleLbl.TextColor = p.Text;
        _progressLbl.FontSize = LotusUi.Fs(state, 13.5);
        _progressLbl.TextColor = p.Primary;
        _progressBar.ProgressColor = p.Primary;
        _progressBar.BackgroundColor = p.SurfaceElevated;

        ConfigureActionBtn(_hintBtn, state.Strings.Hint, p.SurfaceElevated, p.Primary, p.Primary.WithAlpha(0.45f), () =>
        {
            _showHint = true;
            _attemptedThisCard = true;
            ShowCurrentCard();
        });
        ConfigureActionBtn(_nextBtn, state.Strings.Next, p.Primary, p.OnPrimary, p.Primary, AdvanceCard);

        var headerCard = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = new Thickness(14, 12),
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
                            _titleLbl,
                            _progressLbl,
                        },
                    },
                    _progressBar,
                },
            },
        };
        if (headerCard.Content is VerticalStackLayout v && v.Children[0] is Grid hg && hg.Children.Count > 1)
            Grid.SetColumn((BindableObject)hg.Children[1], 1);

        var actionsRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 10,
            Children = { _hintBtn, _nextBtn },
        };
        Grid.SetColumn(_nextBtn, 1);

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 12,
            Children =
            {
                headerCard,
                _coachHost,
                actionsRow,
                _finishCard,
            },
        };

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

        Content = LotusUi.BuildResponsiveBoardShell(
            boardFrame,
            new Microsoft.Maui.Controls.ScrollView { Content = sidePanel },
            _boardView);

        ShowCurrentCard();
    }

    public static RankTestPage ForOpeningRankTest(AppStateService state, MauiSoundService sound, MauiVoiceCoachService? voiceCoach = null)
    {
        var deck = MasteryScheduler.BuildRankTestDeck(OpeningsData.All, state.MasteredOpeningLineIds, maxPositions: 10);
        return new RankTestPage(state, sound, voiceCoach, deck, isCupMode: false, state.Strings.RankTestTitle);
    }

    public static RankTestPage ForSectionCup(AppStateService state, MauiSoundService sound, MauiVoiceCoachService? voiceCoach = null)
    {
        var deck = MasteryScheduler.BuildSectionCupDeck(FoundationsData.All, maxPositions: 8);
        return new RankTestPage(state, sound, voiceCoach, deck, isCupMode: true, state.Strings.SectionCupTitle);
    }

    private void ConfigureActionBtn(Border btn, string text, Color bg, Color fg, Color stroke, Action onTap)
    {
        btn.BackgroundColor = bg;
        btn.Stroke = stroke;
        btn.StrokeThickness = 1;
        btn.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        btn.HeightRequest = 46;
        btn.Padding = new Thickness(12, 0);
        btn.Content = new Label
        {
            Text = text,
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            TextColor = fg,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
        };
        MotionKit.AttachSpringPress(btn, _state, onTap);
    }

    private void ShowCurrentCard()
    {
        if (_deck.Count == 0 || _index >= _deck.Count)
        {
            ShowCompletedState();
            return;
        }

        DrillChallengeCard card = _deck[_index];
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        _titleLbl.Text = card.Title(isAr);
        _progressLbl.Text = $"{_index + 1} / {_deck.Count}";
        _progressBar.Progress = (double)(_index + 1) / _deck.Count;

        ChessPosition pos = ChessPosition.FromFen(card.Fen);
        _boardView.Orientation = card.PlayerSide;
        _boardView.Position = pos;
        _boardView.InteractiveSide = card.PlayerSide;
        _boardView.LastMove = null;

        ChessMove expected = ChessMove.ParseUci(card.ExpectedUci);
        _boardView.Arrows = _showHint ? [new BoardArrow(expected.From, expected.To, Colors.LimeGreen)] : Array.Empty<BoardArrow>();
        _nextBtn.IsVisible = false;

        string sideStr = pos.SideToMove == Side.White
            ? (isAr ? "الأبيض يلعب" : "White to move")
            : (isAr ? "الأسود يلعب" : "Black to move");

        string body = _showHint
            ? card.Hint(isAr)
            : (isAr ? $"اعثر على أفضل نقلة تثبّت مستواك ({sideStr})." : $"Find the sharpest move in this position ({sideStr}).");

        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? "تحدي الاختبار" : "Assessment Challenge",
            body,
            badgeText: _buckets[_index] == 0 ? _state.Strings.BucketMistake : _state.Strings.BucketUnsure,
            accent: p.Primary,
            state: _state,
            voiceCoach: _voiceCoach);
    }

    private void OnBoardMove(object? sender, ChessMove move)
    {
        if (_finished || _index >= _deck.Count) return;

        DrillChallengeCard card = _deck[_index];
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        if (string.Equals(move.Uci, card.ExpectedUci, StringComparison.OrdinalIgnoreCase))
        {
            _sound.Play(SoundType.Correct);
            _buckets[_index] = 2;
            if (!_attemptedThisCard) _cleanCount++;

            ChessPosition nextPos = _boardView.Position.Play(move);
            _boardView.Position = nextPos;
            _boardView.LastMove = move;
            _boardView.InteractiveSide = null;
            _boardView.Arrows = [new BoardArrow(move.From, move.To, p.Emerald)];
            _nextBtn.IsVisible = true;

            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? "إجابة متقنة!" : "Done — Mastered!",
                card.Hint(isAr),
                badgeText: _state.Strings.BucketMastered,
                accent: p.Emerald,
                state: _state,
                voiceCoach: _voiceCoach);
            _ = MotionKit.PulseRewardAsync(_coachHost, _state);
        }
        else
        {
            _sound.Play(SoundType.Wrong);
            _attemptedThisCard = true;
            _buckets[_index] = 0;

            ChessMove expected = ChessMove.ParseUci(card.ExpectedUci);
            _boardView.Arrows = [new BoardArrow(expected.From, expected.To, Colors.LimeGreen)];

            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? "نقلة غير دقيقة — السهم الأخضر يوضح الحل" : "Slipped! Follow the green arrow",
                card.Hint(isAr),
                badgeText: _state.Strings.BucketMistake,
                accent: p.Coral,
                state: _state,
                voiceCoach: _voiceCoach);
        }
    }

    private void AdvanceCard()
    {
        _attemptedThisCard = false;
        _showHint = false;
        _index++;
        if (_index >= _deck.Count) ShowCompletedState();
        else ShowCurrentCard();
    }

    private void ShowCompletedState()
    {
        _finished = true;
        _boardView.InteractiveSide = null;
        _hintBtn.IsVisible = false;
        _nextBtn.IsVisible = false;

        var p = _state.Palette;
        bool isAr = _state.IsArabic;
        int pct = _deck.Count > 0 ? (int)Math.Round((_cleanCount * 100.0) / _deck.Count) : 100;
        bool passed = pct >= 60;

        if (_isCupMode)
            _state.MarkCupCompleted("foundations_cup_1");
        else if (passed)
            _state.RecordRankTestPassed(LotusRankCatalog.ForMasteredLines(_state.MasteredOpeningLineIds.Count).Index);

        _finishCard.IsVisible = true;
        _finishCard.BackgroundColor = p.Surface;
        _finishCard.Stroke = (passed ? p.Emerald : p.Amber).WithAlpha(0.75f);
        _finishCard.StrokeThickness = 1.5;
        _finishCard.StrokeShape = new RoundRectangle { CornerRadius = 18 };
        _finishCard.Padding = 16;

        var contentStack = new VerticalStackLayout { Spacing = 10 };
        contentStack.Add(new Label
        {
            Text = isAr ? $"انتهى الاختبار — النتيجة {pct}% ({_cleanCount}/{_deck.Count})" : $"Completed — Score {pct}% ({_cleanCount}/{_deck.Count})",
            FontSize = LotusUi.Fs(_state, 16.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = passed ? p.Emerald : p.Amber,
        });
        contentStack.Add(LotusUi.GradientButton(_state.Strings.Done, p, () => Navigation.PopAsync(), height: 46, fontSize: LotusUi.Fs(_state, 14.5)));
        _finishCard.Content = contentStack;

        _ = MotionKit.PulseRewardAsync(_finishCard, _state);
    }
}
