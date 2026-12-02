using ChessMind.Core.Chess;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Lotus-style 3-bucket Spaced Repetition trainer ("Mistake" -> "Unsure" -> "Mastered")
/// automatically fed from analyzed games.
/// </summary>
public sealed class MistakeFlashcardsPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voice;

    private MistakeBucket _activeBucket = MistakeBucket.Mistake;
    private int _cardIndex;
    private bool _cardCompleted;
    private bool _revealedOrMissedThisCard;
    private List<PersonalMistakeCard> _bucketCards = [];

    private readonly ChessBoardView _boardView = new();
    private readonly Border _boardFrame = new();
    private readonly Grid _bucketRow = new()
    {
        ColumnDefinitions =
        [
            new ColumnDefinition(GridLength.Star),
            new ColumnDefinition(GridLength.Star),
            new ColumnDefinition(GridLength.Star),
        ],
        ColumnSpacing = 8,
    };

    private readonly Border _bucket0Chip = new();
    private readonly Border _bucket1Chip = new();
    private readonly Border _bucket2Chip = new();
    private readonly Label _titleLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _metaLbl = new();
    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _emptyHost = new() { IsVisible = false };
    private readonly Grid _mainShell;
    private readonly Border _hintBtn = new();
    private readonly Border _revealBtn = new();
    private readonly Border _nextBtn = new();

    public MistakeFlashcardsPage(AppStateService state, MauiSoundService sound, MauiVoiceCoachService? voiceCoach = null)
    {
        _state = state;
        _sound = sound;
        _voice = voiceCoach;

        var p = state.Palette;
        bool isAr = state.IsArabic;
        BackgroundColor = p.Bg;
        Title = state.Strings.MistakeFlashcardsTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;

        _titleLbl.FontSize = LotusUi.Fs(state, 17);
        _metaLbl.FontSize = LotusUi.Fs(state, 14.5);

        _boardView.BoardTheme = state.BoardTheme;
        _boardView.PieceStyle = state.PieceStyle;
        _boardView.ShowCoordinates = state.ShowCoordinates;
        _boardView.ReduceMotion = state.ReduceMotion;
        _boardView.MovePlayed += OnMoveSubmitted;

        _boardFrame = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 6,
            HorizontalOptions = LayoutOptions.Center,
            Content = _boardView,
        };

        var boardPane = new VerticalStackLayout
        {
            Spacing = 10,
            HorizontalOptions = LayoutOptions.Center,
            Children = { _bucketRow, _boardFrame },
        };

        BuildBucketChips();

        var actionsRow = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };
        ConfigureActionButton(_hintBtn, isAr ? "تلميح" : "Hint", p.SurfaceElevated, p.Text, p.Border, ShowHint);
        ConfigureActionButton(_revealBtn, isAr ? "إظهار الحل" : "Show Answer", p.SurfaceElevated, p.Amber, p.Amber.WithAlpha(0.5f), RevealSolution);
        ConfigureActionButton(_nextBtn, isAr ? "التالي" : "Next", p.Primary, p.OnPrimary, p.Primary, NextCard);
        actionsRow.Add(_hintBtn, 0, 0);
        actionsRow.Add(_revealBtn, 1, 0);
        actionsRow.Add(_nextBtn, 2, 0);

        var sideContent = new VerticalStackLayout
        {
            Spacing = 12,
            Children =
            {
                new Label
                {
                    Text = state.Strings.MistakeFlashcardsSub,
                    FontSize = LotusUi.Fs(state, 14.5),
                    TextColor = p.TextMuted,
                    LineBreakMode = LineBreakMode.WordWrap,
                },
                new Border
                {
                    BackgroundColor = p.Surface,
                    Stroke = p.Border,
                    StrokeThickness = 1,
                    StrokeShape = new RoundRectangle { CornerRadius = 16 },
                    Padding = 14,
                    Content = new VerticalStackLayout
                    {
                        Spacing = 4,
                        Children = { _titleLbl, _metaLbl },
                    },
                },
                _coachHost,
                actionsRow,
            },
        };

        var sideScroll = new ScrollView { Content = sideContent };
        _mainShell = LotusUi.BuildResponsiveBoardShell(boardPane, sideScroll, _boardView);

        BuildEmptyState();

        Content = new Grid
        {
            Children = { _mainShell, _emptyHost },
        };

        // Pick first bucket with cards
        if (state.MistakeCards.Count > 0)
        {
            if (state.MistakeCards.Any(c => c.Bucket == MistakeBucket.Mistake)) _activeBucket = MistakeBucket.Mistake;
            else if (state.MistakeCards.Any(c => c.Bucket == MistakeBucket.Unsure)) _activeBucket = MistakeBucket.Unsure;
            else _activeBucket = MistakeBucket.Mastered;
        }

        ReloadBucket();
    }

    private void BuildBucketChips()
    {
        SetupChip(_bucket0Chip, MistakeBucket.Mistake);
        SetupChip(_bucket1Chip, MistakeBucket.Unsure);
        SetupChip(_bucket2Chip, MistakeBucket.Mastered);
        _bucketRow.Add(_bucket0Chip, 0, 0);
        _bucketRow.Add(_bucket1Chip, 1, 0);
        _bucketRow.Add(_bucket2Chip, 2, 0);
    }

    private void SetupChip(Border chip, MistakeBucket bucket)
    {
        chip.StrokeThickness = 1;
        chip.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        chip.Padding = new Thickness(8, 8);
        chip.Content = new Label
        {
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) =>
        {
            _activeBucket = bucket;
            _cardIndex = 0;
            ReloadBucket();
        };
        chip.GestureRecognizers.Add(tap);
    }

    private void ConfigureActionButton(Border btn, string text, Color bg, Color fg, Color border, Action onTap)
    {
        btn.BackgroundColor = bg;
        btn.Stroke = border;
        btn.StrokeThickness = 1;
        btn.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        btn.HeightRequest = 44;
        btn.Padding = new Thickness(10, 0);
        btn.Content = new Label
        {
            Text = text,
            FontSize = LotusUi.Fs(_state, 13),
            FontAttributes = FontAttributes.Bold,
            TextColor = fg,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        btn.GestureRecognizers.Add(tap);
    }

    private void BuildEmptyState()
    {
        var p = _state.Palette;
        bool isAr = _state.IsArabic;
        _emptyHost.Margin = 20;
        _emptyHost.StrokeThickness = 1.5;
        _emptyHost.Stroke = p.Primary.WithAlpha(0.45f);
        _emptyHost.BackgroundColor = p.Surface;
        _emptyHost.StrokeShape = new RoundRectangle { CornerRadius = 20 };
        _emptyHost.Padding = 22;
        _emptyHost.VerticalOptions = LayoutOptions.Center;
        _emptyHost.HorizontalOptions = LayoutOptions.Center;
        _emptyHost.MaximumWidthRequest = 480;
        _emptyHost.Content = new VerticalStackLayout
        {
            Spacing = 14,
            Children =
            {
                LotusUi.Icon("ic_flashcard.png", 44),
                new Label
                {
                    Text = isAr ? "لا توجد بطاقات أخطاء بعد!" : "No Mistake Cards Yet!",
                    FontSize = LotusUi.Fs(_state, 20),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Text,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
                new Label
                {
                    Text = isAr
                        ? "افتح أي مباراة من تبويب «المباريات» واضغط «تحليل المباراة»، وسيقوم المدرب بحفظ أخطائك المؤثرة هنا تلقائياً لتدريبها."
                        : "Open any game in the Games tab and tap Analyze — any mistakes or blunders will automatically appear here for spaced repetition!",
                    FontSize = LotusUi.Fs(_state, 13.5),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                    LineBreakMode = LineBreakMode.WordWrap,
                },
                LotusUi.GradientButton(
                    isAr ? "الذهاب إلى المباريات للتحليل" : "Go to Games to Analyze",
                    p,
                    async () =>
                    {
                        await Navigation.PopAsync();
                        if (Shell.Current is not null)
                            await Shell.Current.GoToAsync("//games");
                    }),
            },
        };
    }

    private void ReloadBucket()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        int c0 = _state.MistakeCards.Count(c => c.Bucket == MistakeBucket.Mistake);
        int c1 = _state.MistakeCards.Count(c => c.Bucket == MistakeBucket.Unsure);
        int c2 = _state.MistakeCards.Count(c => c.Bucket == MistakeBucket.Mastered);

        StyleBucketChip(_bucket0Chip, _activeBucket == MistakeBucket.Mistake, $"{s.BucketMistake} ({c0})", p.Coral, p);
        StyleBucketChip(_bucket1Chip, _activeBucket == MistakeBucket.Unsure, $"{s.BucketUnsure} ({c1})", p.Amber, p);
        StyleBucketChip(_bucket2Chip, _activeBucket == MistakeBucket.Mastered, $"{s.BucketMastered} ({c2})", p.Emerald, p);

        bool anyCards = _state.MistakeCards.Count > 0;
        _emptyHost.IsVisible = !anyCards;
        _mainShell.IsVisible = anyCards;
        if (!anyCards) return;

        _bucketCards = _state.MistakeCards.Where(c => c.Bucket == _activeBucket).ToList();
        if (_bucketCards.Count == 0)
        {
            _boardView.InteractiveSide = null;
            _boardView.Arrows = Array.Empty<BoardArrow>();
            _boardView.Badges = Array.Empty<BoardBadge>();
            _titleLbl.Text = isAr ? "هذا القسم نظيف تماماً!" : "This bucket is clear!";
            _metaLbl.Text = isAr
                ? "اختر تبويباً آخر أعلاه أو حلّل مباراة جديدة لإضافة بطاقات."
                : "Select another bucket above or analyze another game to harvest more cards.";
            _coachHost.Content = LotusUi.BuildCoachBubble(p,
                isAr ? "تقدّم ممتاز" : "Clean Slate",
                isAr ? "لا توجد أخطاء متبقية في هذا المستوى حالياً." : "Zero cards remaining in this tier.",
                accent: p.Emerald,
                state: _state,
                voiceCoach: _voice);
            return;
        }

        if (_cardIndex >= _bucketCards.Count) _cardIndex = 0;
        ShowCurrentCard();
    }

    private void StyleBucketChip(Border chip, bool active, string text, Color tone, LotusPalette p)
    {
        chip.BackgroundColor = active ? tone.WithAlpha(0.18f) : p.Surface;
        chip.Stroke = active ? tone : p.Border;
        if (chip.Content is Label lbl)
        {
            lbl.Text = text;
            lbl.TextColor = active ? tone : p.TextMuted;
        }
    }

    private void ShowCurrentCard()
    {
        PersonalMistakeCard card = _bucketCards[_cardIndex];
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        _cardCompleted = false;
        _revealedOrMissedThisCard = false;

        ChessPosition pos = ChessPosition.FromFen(card.Fen);
        _boardView.Position = pos;
        _boardView.Orientation = pos.SideToMove;
        _boardView.InteractiveSide = pos.SideToMove;
        _boardView.LastMove = null;
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _boardView.Circles = Array.Empty<BoardCircle>();
        _boardView.Badges = Array.Empty<BoardBadge>();

        _titleLbl.Text = $"{card.SourceTitle} ({_cardIndex + 1}/{_bucketCards.Count})";
        _metaLbl.Text = isAr
            ? $"لعبت سابقاً {card.PlayedSan} (خسارة {(card.CentipawnLoss / 100.0):0.0} بيدق). اعثر على النقلة الأفضل الآن!"
            : $"Previously played {card.PlayedSan} (-{(card.CentipawnLoss / 100.0):0.0}). Find the better move!";

        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? "تحدي التصحيح" : "Find the Stronger Move",
            isAr
                ? $"الدور على {(pos.SideToMove == Side.White ? "الأبيض" : "الأسود")} — ما النقلة التي كانت تتفادى الخطأ؟"
                : $"{(pos.SideToMove == Side.White ? "White" : "Black")} to move — find the clean improvement over {card.PlayedSan}.",
            badgeText: card.Bucket switch
            {
                MistakeBucket.Mistake => _state.Strings.BucketMistake,
                MistakeBucket.Unsure => _state.Strings.BucketUnsure,
                _ => _state.Strings.BucketMastered
            },
            accent: p.Primary,
            state: _state,
            voiceCoach: _voice);
        _ = MotionKit.FadeSlideInAsync(_coachHost, _state, 180);
    }

    private void OnMoveSubmitted(object? sender, ChessMove move)
    {
        if (_cardCompleted || _bucketCards.Count == 0) return;

        PersonalMistakeCard card = _bucketCards[_cardIndex];
        ChessPosition pos = ChessPosition.FromFen(card.Fen);
        if (!pos.IsLegal(move)) return;

        ChessPosition after = pos.PlayUnchecked(move);
        bool isCorrect = string.Equals(move.Uci, card.BestMoveUci, StringComparison.OrdinalIgnoreCase) || after.IsCheckmate;
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        if (isCorrect)
        {
            _cardCompleted = true;
            _sound.Play(SoundType.Correct);
            _boardView.Position = after;
            _boardView.LastMove = move;
            _boardView.InteractiveSide = null;
            _boardView.Arrows = [new BoardArrow(move.From, move.To, p.Emerald)];
            _boardView.Badges = [new BoardBadge(move.To, "★", p.Emerald)];

            _state.RecordMistakeCardAttempt(card.Id, solvedCleanly: !_revealedOrMissedThisCard);

            string expl = isAr ? card.ExplanationAr : card.ExplanationEn;
            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? $"أحسنت! {card.BestSan} هي النقلة الدقيقة" : $"Nailed it! {card.BestSan} is best",
                expl,
                badgeText: _revealedOrMissedThisCard
                    ? (isAr ? "سيتكرر قريباً" : "Repeat Soon")
                    : (isAr ? "ارتقى المستوى!" : "Promoted!"),
                accent: p.Emerald,
                state: _state,
                voiceCoach: _voice);
        }
        else
        {
            _sound.Play(SoundType.Wrong);
            if (!_revealedOrMissedThisCard)
            {
                _revealedOrMissedThisCard = true;
                _state.RecordMistakeCardAttempt(card.Id, solvedCleanly: false);
            }

            if (ChessMove.TryParseUci(card.BestMoveUci, out ChessMove best))
            {
                _boardView.Arrows = [new BoardArrow(best.From, best.To, p.Emerald)];
            }
            _boardView.Badges = [new BoardBadge(move.To, "?", p.Coral)];

            _coachHost.Content = LotusUi.BuildCoachBubble(
                p,
                isAr ? "ليست الأفضل — حاول مجدداً" : "Not quite — try again",
                isAr
                    ? "النقلة المشار إليها بالسهم الأخضر تحمي قطعك أو تصنع التهديد الأقوى."
                    : "Check the green coach arrow and play the stronger continuation.",
                badgeText: isAr ? "إعادة للتثبيت" : "Reset to Mistake",
                accent: p.Coral,
                state: _state,
                voiceCoach: _voice);
        }
    }

    private void ShowHint()
    {
        if (_bucketCards.Count == 0) return;
        PersonalMistakeCard card = _bucketCards[_cardIndex];
        if (!ChessMove.TryParseUci(card.BestMoveUci, out ChessMove best)) return;

        var p = _state.Palette;
        bool isAr = _state.IsArabic;
        _boardView.Circles = [new BoardCircle(best.From, p.Primary)];
        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? $"تلميح: حرّك القطعة من {best.From.Algebraic}" : $"Hint: Move the piece on {best.From.Algebraic}",
            isAr ? "الدائرة الذهبية تحدّد القطعة الفاعلة في الموقف." : "The golden ring highlights the active piece.",
            accent: p.Primary,
            state: _state,
            voiceCoach: _voice);
    }

    private void RevealSolution()
    {
        if (_bucketCards.Count == 0) return;
        PersonalMistakeCard card = _bucketCards[_cardIndex];
        if (!ChessMove.TryParseUci(card.BestMoveUci, out ChessMove best)) return;

        _revealedOrMissedThisCard = true;
        _cardCompleted = true;
        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        ChessPosition pos = ChessPosition.FromFen(card.Fen);
        if (pos.IsLegal(best))
            _boardView.Position = pos.PlayUnchecked(best);
        _boardView.LastMove = best;
        _boardView.InteractiveSide = null;
        _boardView.Arrows = [new BoardArrow(best.From, best.To, p.Emerald)];

        _state.RecordMistakeCardAttempt(card.Id, solvedCleanly: false);

        _coachHost.Content = LotusUi.BuildCoachBubble(
            p,
            isAr ? $"الحل الصحيح: {card.BestSan}" : $"Best Move: {card.BestSan}",
            isAr ? card.ExplanationAr : card.ExplanationEn,
            accent: p.Amber,
            state: _state,
            voiceCoach: _voice);
    }

    private void NextCard()
    {
        if (_bucketCards.Count == 0)
        {
            ReloadBucket();
            return;
        }
        _cardIndex = (_cardIndex + 1) % _bucketCards.Count;
        ReloadBucket();
    }
}
