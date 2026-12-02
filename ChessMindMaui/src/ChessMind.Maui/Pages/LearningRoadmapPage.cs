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
/// Visual 6-stage Zero-to-Mastery chess path showing real progress, active recommendation,
/// and direct launch into each training module.
/// </summary>
public sealed class LearningRoadmapPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ChessAiEngine _engine;
    private readonly MauiSoundService _sound;

    public LearningRoadmapPage(AppStateService state, ChessAiEngine engine, MauiSoundService sound)
    {
        _state = state;
        _engine = engine;
        _sound = sound;

        var p = state.Palette;
        var s = state.Strings;
        bool isAr = state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.RoadmapTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;

        var stack = new VerticalStackLayout { Spacing = 14 };
        stack.Add(LotusUi.BuildCoachBubble(
            p,
            $"{s.RoadmapTitle} • ~{state.TrainingPlan.EffectiveElo} Elo",
            s.RoadmapSub,
            badgeText: isAr ? state.TrainingPlan.LevelTitleAr : state.TrainingPlan.LevelTitleEn,
            accent: p.Primary,
            state: state));

        int currentStageIdx = ResolveCurrentStageIndex(state);

        for (int i = 0; i < LearningRoadmapData.Stages.Count; i++)
        {
            LearningStage stage = LearningRoadmapData.Stages[i];
            bool completed = i < currentStageIdx;
            bool isCurrent = i == currentStageIdx;
            Color tone = completed ? p.Emerald : (isCurrent ? p.Primary : p.Border);

            var card = new Border
            {
                BackgroundColor = isCurrent ? p.Primary.WithAlpha(0.10f) : p.Surface,
                Stroke = tone,
                StrokeThickness = isCurrent ? 2.0 : 1.0,
                StrokeShape = new RoundRectangle { CornerRadius = 18 },
                Padding = 16,
                Content = new VerticalStackLayout
                {
                    Spacing = 8,
                    Children =
                    {
                        new Grid
                        {
                            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                            ColumnSpacing = 8,
                            Children =
                            {
                                new Label
                                {
                                    Text = isAr ? stage.TitleAr : stage.TitleEn,
                                    FontSize = LotusUi.Fs(state, 16.5),
                                    FontAttributes = FontAttributes.Bold,
                                    TextColor = p.Text,
                                    LineBreakMode = LineBreakMode.WordWrap,
                                },
                                LotusUi.Pill(
                                    completed
                                        ? (isAr ? "مكتملة ✓" : "Completed ✓")
                                        : stage.TargetEloBand,
                                    completed ? p.Emerald : (isCurrent ? p.Primary : p.TextMuted),
                                    fontSize: LotusUi.Fs(state, 12.5)),
                            },
                        },
                        new Label
                        {
                            Text = isAr ? stage.SubtitleAr : stage.SubtitleEn,
                            FontSize = LotusUi.Fs(state, 14),
                            LineHeight = 1.35,
                            TextColor = p.TextMuted,
                        },
                        new Label
                        {
                            Text = isAr ? stage.GoalsAr : stage.GoalsEn,
                            FontSize = LotusUi.Fs(state, 13.5),
                            FontAttributes = FontAttributes.Bold,
                            TextColor = completed ? p.Emerald : p.Primary,
                        },
                    },
                },
            };
            if (card.Content is VerticalStackLayout v && v.Children[0] is Grid g && g.Children.Count > 1)
                Grid.SetColumn((BindableObject)g.Children[1], 1);

            string actionKey = stage.ActionKey;
            var tap = new TapGestureRecognizer();
            tap.Tapped += async (_, _) => await LaunchStageAsync(actionKey);
            card.GestureRecognizers.Add(tap);
            stack.Add(card);
        }

        Content = new ScrollView { Content = LotusUi.ConstrainColumn(stack) };
    }

    private static int ResolveCurrentStageIndex(AppStateService state)
    {
        int elo = state.TrainingPlan.EffectiveElo;
        if (elo < 750 && state.CompletedFoundationIds.Count < 4) return 0;
        if (elo < 950 || state.DueMistakeCardsCount >= 5) return 1;
        if (elo < 1250 && state.SolvedPuzzleIds.Count < 25) return 2;
        if (elo < 1550 && state.MasteredOpeningLineIds.Count < 10) return 3;
        if (elo < 1850) return 4;
        return 5;
    }

    private async Task LaunchStageAsync(string actionKey)
    {
        switch (actionKey)
        {
            case "foundations":
                await Navigation.PopAsync();
                _state.RequestOpenTrainSection(2);
                if (Shell.Current is not null) await Shell.Current.GoToAsync("//puzzles");
                break;
            case "flashcards":
                await Navigation.PushAsync(new MistakeFlashcardsPage(_state, _sound));
                break;
            case "puzzles":
                await Navigation.PopAsync();
                _state.RequestOpenTrainSection(0);
                if (Shell.Current is not null) await Shell.Current.GoToAsync("//puzzles");
                break;
            case "openings":
                await Navigation.PopAsync();
                if (Shell.Current is not null) await Shell.Current.GoToAsync("//openings");
                break;
            case "games":
                await Navigation.PopAsync();
                if (Shell.Current is not null) await Shell.Current.GoToAsync("//games");
                break;
            default:
                await Navigation.PopAsync();
                _state.RequestOpenTrainSection(1);
                if (Shell.Current is not null) await Shell.Current.GoToAsync("//puzzles");
                break;
        }
    }
}
