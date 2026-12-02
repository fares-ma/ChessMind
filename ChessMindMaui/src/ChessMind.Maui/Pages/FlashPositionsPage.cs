using ChessMind.Core.Chess;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Rapid-recall flashcard trainer powered by FlashPositionsDeckBuilder (mastered lines + custom ECO lines).
/// </summary>
public sealed class FlashPositionsPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voice;

    private IReadOnlyList<FlashPositionCard> _deck = [];
    private int _index;
    private int _cleanSolved;
    private bool _hadMissOnCard;
    private bool _hintShown;
    private bool _cardSolved;
    private bool _deckFinished;
    private bool _subscribed;
    private ChessPosition _pos = ChessPosition.Initial();
    private ChessMove? _lastMove;

    private readonly Border _boardFrame = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 16 }, Padding = 6, HorizontalOptions = LayoutOptions.Center };
    private readonly Border _headerCard = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 14 }, Padding = new Thickness(14, 12) };
    private readonly ChessBoardView _boardView = new() { HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center };
    private readonly Label _titleLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _progressLabel = new() { FontAttributes = FontAttributes.Bold };
    private readonly ProgressBar _progressBar = new() { HeightRequest = 6 };
    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Button _hintBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 10) };
    private readonly Button _skipBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 10) };
    private readonly Button _restartBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 10) };

    public FlashPositionsPage(
        AppStateService state,
        MauiSoundService sound,
        MauiVoiceCoachService? voice = null)
    {
        _state = state;
        _sound = sound;
        _voice = voice;

        SafeAreaEdges = SafeAreaEdges.All;
        _boardFrame.Content = _boardView;
        _headerCard.Content = new VerticalStackLayout
        {
            Spacing = 6,
            Children = { _titleLabel, _progressLabel, _progressBar },
        };
        ApplyTheme();

        _boardView.MovePlayed += OnUserMove;
        _hintBtn.Clicked += (_, _) =>
        {
            _hintShown = true;
            _hadMissOnCard = true;
            RenderCurrentCard(null);
        };
        _skipBtn.Clicked += async (_, _) => await AdvanceOrFinishAsync();
        _restartBtn.Clicked += (_, _) => StartDeck();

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
        btnsGrid.Add(_skipBtn, 1, 0);
        btnsGrid.Add(_restartBtn, 2, 0);

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 12,
            Children = { _headerCard, _coachHost, btnsGrid },
        };

        Content = LotusUi.BuildResponsiveBoardShell(_boardFrame, new ScrollView { Content = sidePanel }, _boardView);
        StartDeck();
    }

    private void ApplyTheme()
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.FlashPositionsTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _boardFrame.BackgroundColor = p.Surface;
        _boardFrame.Stroke = p.Border;
        _headerCard.BackgroundColor = p.Surface;
        _headerCard.Stroke = p.Border;

        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ShowCoordinates = _state.ShowCoordinates;
        _boardView.ReduceMotion = _state.ReduceMotion;
        _boardView.HidePieces = _state.BlindfoldTrainingEnabled;

        _titleLabel.FontSize = LotusUi.Fs(_state, 15.5);
        _titleLabel.TextColor = p.Text;
        _progressLabel.FontSize = LotusUi.Fs(_state, 13);
        _progressLabel.TextColor = p.Primary;
        _progressBar.ProgressColor = p.Primary;
        _progressBar.BackgroundColor = p.SurfaceElevated;

        _hintBtn.Text = s.HintLabel;
        _hintBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _hintBtn.BackgroundColor = p.SurfaceElevated;
        _hintBtn.TextColor = p.Text;
        _hintBtn.BorderColor = p.Border;
        _hintBtn.BorderWidth = 1;

        _skipBtn.Text = isAr ? "التالي" : "Next";
        _skipBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _skipBtn.FontAttributes = FontAttributes.Bold;
        _skipBtn.BackgroundColor = p.Primary;
        _skipBtn.TextColor = p.OnPrimary;

        _restartBtn.Text = s.RestartDrill;
        _restartBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _restartBtn.BackgroundColor = p.SurfaceElevated;
        _restartBtn.TextColor = p.Text;
        _restartBtn.BorderColor = p.Border;
        _restartBtn.BorderWidth = 1;
    }

    private void StartDeck()
    {
        _deck = FlashPositionsDeckBuilder.BuildDeck(
            _state.MasteredOpeningLineIds,
            _state.CustomEcoLines,
            maxCards: 12);
        _index = 0;
        _cleanSolved = 0;
        _deckFinished = false;
        LoadCard(0);
    }

    private void LoadCard(int idx)
    {
        if (_deck.Count == 0)
        {
            RenderEmptyState();
            return;
        }

        _index = Math.Clamp(idx, 0, _deck.Count - 1);
        FlashPositionCard card = _deck[_index];
        _pos = ChessPosition.FromFen(card.Fen);
        _lastMove = null;
        _hadMissOnCard = false;
        _hintShown = false;
        _cardSolved = false;
        _boardView.Orientation = card.PlayerSide;
        RenderCurrentCard(null);
    }

    private void RenderEmptyState()
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;

        _titleLabel.Text = s.FlashPositionsTitle;
        _progressLabel.Text = "0 / 0";
        _progressBar.Progress = 0;
        _boardView.InteractiveSide = null;
        _hintBtn.IsEnabled = false;
        _skipBtn.IsEnabled = false;
        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            s.FlashPositionsTitle,
            isAr ? "أتقن بعض الافتتاحيات أو أضف خطاً مخصصاً لبناء بطاقات الفلاش الخاصة بك." : "Master a few lines or add custom ECO lines to populate your flash deck.",
            accent: p.Primary,
            state: _state);
    }

    private void RenderCurrentCard(bool? lastWrong)
    {
        if (_deck.Count == 0) return;

        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;
        FlashPositionCard card = _deck[_index];

        _titleLabel.Text = isAr ? card.SourceTitleAr : card.SourceTitleEn;
        _progressLabel.Text = isAr
            ? $"البطاقة {_index + 1} من {_deck.Count}  •  دقة نظيفة: {_cleanSolved}"
            : $"Card {_index + 1} of {_deck.Count}  •  Clean: {_cleanSolved}";
        _progressBar.Progress = (double)(_index + (_cardSolved ? 1 : 0)) / Math.Max(1, _deck.Count);

        var arrows = new List<BoardArrow>();
        if (_hintShown && ChessMove.TryParseUci(card.ExpectedUci, out ChessMove hm))
            arrows.Add(new BoardArrow(hm.From, hm.To, p.Emerald));

        _boardView.Position = _pos;
        _boardView.LastMove = _lastMove;
        _boardView.InteractiveSide = !_cardSolved && !_deckFinished ? card.PlayerSide : null;
        _boardView.Arrows = arrows;
        _boardView.Badges = lastWrong == true && _lastMove is { } wm
            ? [new BoardBadge(wm.To, "?", p.Coral)]
            : (_cardSolved && _lastMove is { } gm ? [new BoardBadge(gm.To, "★", p.Emerald)] : Array.Empty<BoardBadge>());

        _hintBtn.IsEnabled = !_cardSolved && !_deckFinished;
        _skipBtn.IsEnabled = true;
        _skipBtn.Text = _index + 1 >= _deck.Count ? s.Done : (isAr ? "التالي" : "Next");

        string headline = _cardSolved
            ? (isAr ? $"ممتاز! {card.ExpectedSan}" : $"Nailed it! {card.ExpectedSan}")
            : (lastWrong == true
                ? (isAr ? "ليست النقلة السريعة المطلوبة — جرّب ثانية" : "Not the recall move — try again")
                : (isAr ? "تذكّر نقلة الترسانة بأسرع وقت" : "Play your repertoire move from memory"));
        string body = isAr ? card.HintAr : card.HintEn;
        Color accent = lastWrong == true ? p.Coral : (_cardSolved ? p.Emerald : p.Primary);

        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            headline,
            body,
            badgeText: $"{_index + 1}/{_deck.Count}",
            accent: accent,
            state: _state,
            voiceCoach: _voice);
        _ = MotionKit.FadeSlideInAsync(_coachHost, _state, 160);
    }

    private async void OnUserMove(object? sender, ChessMove move)
    {
        try
        {
            if (_deck.Count == 0 || _cardSolved || _deckFinished) return;
            FlashPositionCard card = _deck[_index];
            if (!_pos.IsLegal(move)) return;

            if (!string.Equals(move.Uci, card.ExpectedUci, StringComparison.OrdinalIgnoreCase))
            {
                _hadMissOnCard = true;
                _lastMove = move;
                _sound.Play(SoundType.Wrong);
                RenderCurrentCard(lastWrong: true);
                return;
            }

            _pos = _pos.PlayUnchecked(move);
            _lastMove = move;
            _cardSolved = true;
            if (!_hadMissOnCard) _cleanSolved++;
            _sound.Play(SoundType.Correct);
            RenderCurrentCard(lastWrong: false);

            await Task.Delay(520);
            await AdvanceOrFinishAsync();
        }
        catch { }
    }

    private async Task AdvanceOrFinishAsync()
    {
        if (_deck.Count == 0)
        {
            await Navigation.PopAsync();
            return;
        }

        if (_index + 1 < _deck.Count)
        {
            LoadCard(_index + 1);
            return;
        }

        if (_deckFinished)
        {
            await Navigation.PopAsync();
            return;
        }

        _deckFinished = true;
        int xp = Math.Max(10, _cleanSolved * 5);
        _state.AwardTrainingXp(xp, markOpeningDaily: true);

        bool isAr = _state.IsArabic;
        string headline = isAr ? "أنهيت جلسة الفلاش السريع!" : "Flash Recall Session Complete!";
        string subtitle = isAr
            ? "استدعاء الافتتاحيات تحت الضغط يرسّخ الذاكرة طويلة المدى."
            : "Rapid pattern recall locks opening ideas into long-term memory.";
        await Navigation.PushAsync(new SessionSummaryPage(
            _state,
            _sound,
            headline,
            subtitle,
            _cleanSolved,
            _deck.Count,
            xp,
            detailBadge: isAr ? "فلاش الترسانة السريع" : "Repertoire Flash Recall",
            voice: _voice));
    }

    private void OnSettingsChanged()
    {
        MainThread.BeginInvokeOnMainThread(() =>
        {
            ApplyTheme();
            RenderCurrentCard(null);
        });
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (!_subscribed)
        {
            _state.SettingsChanged += OnSettingsChanged;
            _subscribed = true;
        }
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _voice?.Stop();
        if (_subscribed)
        {
            _state.SettingsChanged -= OnSettingsChanged;
            _subscribed = false;
        }
    }
}
