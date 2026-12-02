using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Dual-layer Coach sheet: displays instant deterministic offline motif insight
/// plus optional conversational BYOK AI Coach grounded strictly in engine data.
/// </summary>
public sealed class AiCoachSheetPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ExternalAiCoachService _aiCoach;
    private readonly AiKeyVaultService _vault;
    private readonly AiCoachPositionContext _context;
    private readonly MauiVoiceCoachService? _voiceCoach;

    private readonly VerticalStackLayout _chatHistory = new() { Spacing = 10 };
    private readonly Entry _questionEntry = new();
    private readonly ActivityIndicator _spinner = new() { IsVisible = false, IsRunning = false, WidthRequest = 24, HeightRequest = 24 };
    private readonly Label _statusLbl = new();
    private readonly Border _sendBtn = new();
    private readonly Border _noKeyBanner = new() { IsVisible = false };
    private readonly VerticalStackLayout _aiArea = new() { Spacing = 10 };
    private CancellationTokenSource? _cts;

    public AiCoachSheetPage(
        AppStateService state,
        ExternalAiCoachService aiCoach,
        AiKeyVaultService vault,
        AiCoachPositionContext context,
        string offlineHeadline,
        MauiVoiceCoachService? voiceCoach = null)
    {
        _state = state;
        _aiCoach = aiCoach;
        _vault = vault;
        _context = context;
        _voiceCoach = voiceCoach;

        var p = state.Palette;
        var s = state.Strings;
        bool isAr = state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.AiCoachSheetTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;

        var root = new VerticalStackLayout { Spacing = 14 };

        // 1. Offline Instant Deterministic Coach Card
        root.Add(LotusUi.BuildCoachBubble(
            p,
            offlineHeadline,
            string.IsNullOrWhiteSpace(context.OfflineSummary)
                ? (isAr ? "تحليل فوري مبني على حسابات المحرك وخصائص الوضعية." : "Instant breakdown grounded in local engine evaluation.")
                : context.OfflineSummary!,
            badgeText: context.EvaluationText,
            accent: p.Primary,
            state: state,
            voiceCoach: _voiceCoach));

        // Grounded Position Facts Strip
        root.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(12, 10),
            Content = new Label
            {
                Text = isAr
                    ? $"أفضل نقلة حسب المحرك: {context.BestMoveSan ?? "—"}   •   التقييم: {context.EvaluationText ?? "0.0"}"
                    : $"Engine Best: {context.BestMoveSan ?? "—"}   •   Eval: {context.EvaluationText ?? "0.0"}",
                FontSize = LotusUi.Fs(state, 13.5),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Emerald,
            },
        });

        // 2. No-Key Banner
        BuildNoKeyBanner(p, isAr);
        root.Add(_noKeyBanner);

        // 3. Conversational BYOK Area
        BuildAiArea(p, isAr);
        root.Add(_aiArea);

        Content = new ScrollView { Content = LotusUi.ConstrainColumn(root) };
        RefreshKeyBannerState();
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        RefreshKeyBannerState();
    }

    protected override void OnDisappearing()
    {
        _cts?.Cancel();
        base.OnDisappearing();
    }

    private void RefreshKeyBannerState()
    {
        bool configured = _state.HasAiKey && _state.AiProvider != ExternalAiProvider.None;
        _noKeyBanner.IsVisible = !configured;
        _aiArea.IsVisible = configured;
    }

    private void BuildNoKeyBanner(LotusPalette p, bool isAr)
    {
        _noKeyBanner.BackgroundColor = p.Surface;
        _noKeyBanner.Stroke = p.Primary.WithAlpha(0.55f);
        _noKeyBanner.StrokeThickness = 1.25;
        _noKeyBanner.StrokeShape = new RoundRectangle { CornerRadius = 16 };
        _noKeyBanner.Padding = 16;
        _noKeyBanner.Content = new VerticalStackLayout
        {
            Spacing = 10,
            Children =
            {
                new Label
                {
                    Text = isAr ? "أضف مفتاح AI اختياري (Gemini / OpenAI / Claude / Groq)" : "Optional: Connect Your Own AI Key (BYOK)",
                    FontSize = LotusUi.Fs(_state, 16),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Text,
                },
                new Label
                {
                    Text = _state.Strings.ExternalAiSectionSub,
                    FontSize = LotusUi.Fs(_state, 13.5),
                    LineHeight = 1.35,
                    TextColor = p.TextMuted,
                },
                LotusUi.GradientButton(
                    isAr ? "الذهاب للإعدادات لإضافة المفتاح" : "Open Profile Settings to Add Key",
                    p,
                    async () =>
                    {
                        await Navigation.PopAsync();
                        if (Shell.Current is not null)
                            await Shell.Current.GoToAsync("//profile");
                    },
                    height: 48,
                    fontSize: LotusUi.Fs(_state, 14.5)),
            },
        };
    }

    private void BuildAiArea(LotusPalette p, bool isAr)
    {
        string[] presets = isAr
            ? ["لماذا هذه النقلة أفضل؟", "ما خطتي في النقلات القادمة؟", "ما هو أخطر تهديد للخصم؟"]
            : ["Why is this move stronger?", "What is my middlegame plan?", "What is the opponent threatening?"];

        var chipsWrap = new FlexLayout { Wrap = Microsoft.Maui.Layouts.FlexWrap.Wrap, Direction = Microsoft.Maui.Layouts.FlexDirection.Row };
        foreach (string q in presets)
        {
            var chip = new Border
            {
                BackgroundColor = p.SurfaceElevated,
                Stroke = p.Primary.WithAlpha(0.45f),
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 999 },
                Padding = new Thickness(12, 8),
                Margin = new Thickness(0, 0, 8, 8),
                Content = new Label
                {
                    Text = q,
                    FontSize = LotusUi.Fs(_state, 13),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Primary,
                },
            };
            var tap = new TapGestureRecognizer();
            tap.Tapped += async (_, _) => await AskAsync(q);
            chip.GestureRecognizers.Add(tap);
            chipsWrap.Add(chip);
        }

        _questionEntry.Placeholder = isAr ? "اكتب سؤالك للمدرب حول هذا الموقف..." : "Ask the AI coach about this position...";
        _questionEntry.PlaceholderColor = p.TextMuted;
        _questionEntry.TextColor = p.Text;
        _questionEntry.FontSize = LotusUi.Fs(_state, 14.5);
        _questionEntry.ReturnType = ReturnType.Send;
        _questionEntry.Completed += async (_, _) => await AskAsync(_questionEntry.Text ?? string.Empty);

        _sendBtn.BackgroundColor = p.Primary;
        _sendBtn.StrokeThickness = 0;
        _sendBtn.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        _sendBtn.Padding = new Thickness(16, 0);
        _sendBtn.HeightRequest = 48;
        _sendBtn.Content = new Label
        {
            Text = isAr ? "إرسال" : "Ask",
            FontSize = LotusUi.Fs(_state, 14.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.OnPrimary,
            VerticalTextAlignment = TextAlignment.Center,
            HorizontalTextAlignment = TextAlignment.Center,
        };
        var sendTap = new TapGestureRecognizer();
        sendTap.Tapped += async (_, _) => await AskAsync(_questionEntry.Text ?? string.Empty);
        _sendBtn.GestureRecognizers.Add(sendTap);

        var inputRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        inputRow.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(12, 4),
            Content = _questionEntry,
        }, 0, 0);
        inputRow.Add(_sendBtn, 1, 0);

        _statusLbl.FontSize = LotusUi.Fs(_state, 13);
        _statusLbl.TextColor = p.TextMuted;
        _spinner.Color = p.Primary;

        _aiArea.Add(new Label
        {
            Text = isAr ? $"متصل بـ {_state.AiProvider}" : $"Connected to {_state.AiProvider}",
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Emerald,
        });
        _aiArea.Add(chipsWrap);
        _aiArea.Add(_chatHistory);
        _aiArea.Add(new HorizontalStackLayout { Spacing = 8, Children = { _spinner, _statusLbl } });
        _aiArea.Add(inputRow);
    }

    private async Task AskAsync(string question)
    {
        string cleanQ = question.Trim();
        if (string.IsNullOrEmpty(cleanQ)) return;

        _cts?.Cancel();
        _cts = new CancellationTokenSource();
        CancellationToken ct = _cts.Token;

        var p = _state.Palette;
        bool isAr = _state.IsArabic;

        _questionEntry.Text = string.Empty;
        _chatHistory.Add(new Border
        {
            BackgroundColor = p.SurfaceElevated,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(14, 10),
            Content = new Label
            {
                Text = cleanQ,
                FontSize = LotusUi.Fs(_state, 14),
                FontAttributes = FontAttributes.Bold,
                TextColor = p.Text,
            },
        });

        _spinner.IsVisible = true;
        _spinner.IsRunning = true;
        _statusLbl.Text = isAr ? "المدرب الذكي يقرأ حسابات المحرك..." : "Coach composing grounded explanation...";

        try
        {
            string key = await _vault.GetApiKeyAsync();
            var cfg = new ExternalAiConfig(
                _state.AiProvider,
                key,
                string.IsNullOrWhiteSpace(_state.AiModel) ? null : _state.AiModel,
                string.IsNullOrWhiteSpace(_state.AiCustomEndpoint) ? null : _state.AiCustomEndpoint);

            ExternalAiReply reply = await _aiCoach.AskCoachAsync(cfg, _context, cleanQ, ct);
            if (ct.IsCancellationRequested) return;

            MainThread.BeginInvokeOnMainThread(() =>
            {
                _spinner.IsVisible = false;
                _spinner.IsRunning = false;
                _statusLbl.Text = string.Empty;

                if (reply.Success)
                {
                    _chatHistory.Add(LotusUi.BuildCoachBubble(
                        p,
                        $"{_state.AiProvider} Coach",
                        reply.Text,
                        accent: p.Emerald,
                        state: _state));
                }
                else
                {
                    _chatHistory.Add(LotusUi.BuildCoachBubble(
                        p,
                        isAr ? "تعذر الحصول على رد" : "Request Failed",
                        reply.ErrorMessage ?? "Error",
                        accent: p.Coral,
                        state: _state));
                }
            });
        }
        catch (OperationCanceledException) { }
    }
}
