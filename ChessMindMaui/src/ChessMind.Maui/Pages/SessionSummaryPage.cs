using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Celebratory end-of-session summary screen (accuracy, XP reward, streak highlight) styled
/// in Apple Quiet Luxury with GPU-composited MotionKit animations and optional TTS feedback.
/// </summary>
public sealed class SessionSummaryPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voice;
    private readonly string _headline;
    private readonly Border _cardBorder;
    private readonly Border _xpBadge;
    private bool _animated;

    public SessionSummaryPage(
        AppStateService state,
        MauiSoundService sound,
        string headline,
        string subtitle,
        int correctCount,
        int totalCount,
        int xpEarned,
        string? detailBadge = null,
        MauiVoiceCoachService? voice = null)
    {
        _state = state;
        _sound = sound;
        _voice = voice;
        _headline = headline;

        LotusPalette p = state.Palette;
        Localization.AppStrings s = state.Strings;
        bool isAr = state.IsArabic;

        Shell.SetNavBarIsVisible(this, false);
        SafeAreaEdges = SafeAreaEdges.All;
        BackgroundColor = p.Bg;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        int safeTotal = Math.Max(1, totalCount);
        int accuracyPct = Math.Clamp((int)Math.Round(100.0 * correctCount / safeTotal), 0, 100);

        _xpBadge = new Border
        {
            BackgroundColor = p.Emerald.WithAlpha(0.16f),
            Stroke = p.Emerald.WithAlpha(0.5f),
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 20 },
            Padding = new Thickness(18, 9),
            HorizontalOptions = LayoutOptions.Center,
            Content = new Label
            {
                Text = $"+{xpEarned} XP",
                FontSize = LotusUi.Fs(state, 18),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Emerald,
            },
        };

        var metricsGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 10,
        };
        metricsGrid.Add(BuildMetricTile(
            isAr ? "الدقة" : "Accuracy",
            $"{accuracyPct}%",
            accuracyPct >= 80 ? p.Emerald : p.Primary,
            p,
            state), 0, 0);
        metricsGrid.Add(BuildMetricTile(
            isAr ? "الإجابات" : "Solved",
            $"{correctCount}/{safeTotal}",
            p.Sky,
            p,
            state), 1, 0);
        metricsGrid.Add(BuildMetricTile(
            s.DayStreak,
            $"{state.DailyStreak}d",
            p.Amber,
            p,
            state), 2, 0);

        var cardStack = new VerticalStackLayout
        {
            Spacing = 16,
            Children =
            {
                new Label
                {
                    Text = "🏆",
                    FontSize = LotusUi.Fs(state, 42),
                    HorizontalOptions = LayoutOptions.Center,
                },
                new Label
                {
                    Text = s.SessionSummaryTitle,
                    FontSize = LotusUi.Fs(state, 13),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Primary,
                    HorizontalOptions = LayoutOptions.Center,
                },
                new Label
                {
                    Text = headline,
                    FontSize = LotusUi.Fs(state, 22),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Text,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
                new Label
                {
                    Text = subtitle,
                    FontSize = LotusUi.Fs(state, 14),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
                _xpBadge,
                metricsGrid,
            },
        };

        if (!string.IsNullOrWhiteSpace(detailBadge))
        {
            cardStack.Add(new Border
            {
                BackgroundColor = p.Primary.WithAlpha(0.12f),
                Stroke = p.Primary.WithAlpha(0.35f),
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(12, 8),
                HorizontalOptions = LayoutOptions.Center,
                Content = new Label
                {
                    Text = detailBadge,
                    FontSize = LotusUi.Fs(state, 13),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Primary,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            });
        }

        var doneBtn = new Button
        {
            Text = s.Done,
            FontSize = LotusUi.Fs(state, 15.5),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.Primary,
            TextColor = p.OnPrimary,
            CornerRadius = 14,
            HeightRequest = 50,
        };
        doneBtn.Clicked += async (_, _) =>
        {
            try
            {
                await Navigation.PopAsync();
            }
            catch { }
        };
        cardStack.Add(doneBtn);

        _cardBorder = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 24 },
            Padding = new Thickness(22, 24),
            MaximumWidthRequest = 480,
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
            Content = cardStack,
        };

        Content = new Grid
        {
            Padding = new Thickness(20),
            Children = { _cardBorder },
        };
    }

    private static Border BuildMetricTile(string label, string value, Color accent, LotusPalette p, AppStateService state) => new()
    {
        BackgroundColor = p.Bg.WithAlpha(0.55f),
        Stroke = p.Border,
        StrokeThickness = 1,
        StrokeShape = new RoundRectangle { CornerRadius = 14 },
        Padding = new Thickness(8, 12),
        Content = new VerticalStackLayout
        {
            Spacing = 4,
            Children =
            {
                new Label
                {
                    Text = value,
                    FontSize = LotusUi.Fs(state, 18),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = accent,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
                new Label
                {
                    Text = label,
                    FontSize = LotusUi.Fs(state, 12),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            },
        },
    };

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        if (_animated) return;
        _animated = true;
        try
        {
            _sound.Play(SoundType.Correct);
            await MotionKit.FadeSlideInAsync(_cardBorder, _state, 240);
            await MotionKit.PulseRewardAsync(_xpBadge, _state);
            if (_state.VoiceCoachEnabled && _voice is not null)
                await _voice.SpeakAsync(_headline, _state.IsArabic);
        }
        catch { }
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _voice?.Stop();
    }
}
