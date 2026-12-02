using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

public sealed class OpeningsPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly OnlineGameImporter _importer;
    private readonly ChessAiEngine _engine;
    private readonly LichessCloudService _cloud;
    private readonly ExternalAiCoachService _aiCoach;
    private readonly AiKeyVaultService _vault;
    private readonly MauiVoiceCoachService _voice;
    private readonly ChessMindApiClient? _api;

    private Side _selectedSide = Side.White;
    private bool _crushingOnly;
    private string _searchQuery = string.Empty;
    private int _renderedSettingsVer = -1;
    private int _renderedStatsVer = -1;
    private bool _subscribed;

    // Persistent views (Quiet Luxury calm hierarchy, zero page tear-down)
    private readonly Border _headerHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _heroHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _toolsHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _searchHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _segmentHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly VerticalStackLayout _coursesList = new() { Spacing = 10 };

    private Border _whiteTab = new();
    private Border _blackTab = new();
    private Border _crushingChip = new();

    public OpeningsPage(
        AppStateService state,
        MauiSoundService sound,
        OnlineGameImporter importer,
        ChessAiEngine engine,
        LichessCloudService cloud,
        ExternalAiCoachService aiCoach,
        AiKeyVaultService vault,
        MauiVoiceCoachService voice,
        ChessMindApiClient? apiClient = null)
    {
        _state = state;
        _sound = sound;
        _importer = importer;
        _engine = engine;
        _cloud = cloud;
        _aiCoach = aiCoach;
        _vault = vault;
        _voice = voice;
        _api = apiClient;

        Shell.SetNavBarIsVisible(this, false);
        SafeAreaEdges = SafeAreaEdges.All;

        var root = new VerticalStackLayout { Spacing = 16 };
        root.Add(_headerHost);
        root.Add(_heroHost);
        root.Add(_toolsHost);
        root.Add(_searchHost);
        root.Add(_segmentHost);
        root.Add(_coursesList);

        Content = new Microsoft.Maui.Controls.ScrollView
        {
            Content = LotusUi.ConstrainColumn(root),
            VerticalScrollBarVisibility = ScrollBarVisibility.Default,
        };

        Subscribe();
        RefreshIfDirty(force: true);
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        Subscribe();
        RefreshIfDirty(force: false);
    }

    private void Subscribe()
    {
        if (_subscribed) return;
        _state.SettingsChanged += OnStateChanged;
        _state.StatsChanged += OnStateChanged;
        _subscribed = true;
    }

    private void OnStateChanged() => MainThread.BeginInvokeOnMainThread(() => RefreshIfDirty(force: false));

    private void RefreshIfDirty(bool force)
    {
        if (!force &&
            _renderedSettingsVer == _state.SettingsVersion &&
            _renderedStatsVer == _state.StatsVersion)
        {
            return;
        }

        _renderedSettingsVer = _state.SettingsVersion;
        _renderedStatsVer = _state.StatsVersion;

        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.NavOpenings;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        BuildHeader(p, s, isAr);
        BuildHeroAndTools(p, s, isAr);
        BuildSearchAndTabs(p, s, isAr);
        RebuildCourseCards();
    }

    private void BuildHeader(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        var grid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 10,
        };

        grid.Add(new Border
        {
            WidthRequest = 44,
            HeightRequest = 44,
            BackgroundColor = p.Surface,
            Stroke = p.Primary.WithAlpha(0.45f),
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = 6,
            Content = LotusUi.Icon("ic_brand_mark.png", 30),
        }, 0, 0);

        var rank = LotusRankCatalog.ForMasteredLines(_state.MasteredOpeningLineIds.Count);
        var titleCol = new VerticalStackLayout { Spacing = 2, VerticalOptions = LayoutOptions.Center };
        titleCol.Add(new Label
        {
            Text = s.AppTitle,
            FontSize = LotusUi.Fs(_state, 20),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
        });
        titleCol.Add(new Label
        {
            Text = $"{rank.Name(isAr)} • {_state.OpeningXp} XP",
            FontSize = LotusUi.Fs(_state, 13.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = rank.Accent,
        });
        grid.Add(titleCol, 1, 0);

        grid.Add(LotusUi.Pill($"{_state.DailyStreak}", p.Primary, "ic_flame.png", LotusUi.Fs(_state, 13.5)), 2, 0);

        string userLabel = string.IsNullOrEmpty(_state.ActiveOnlineUsername)
            ? (isAr ? "ربط" : "Link")
            : _state.ActiveOnlineUsername;
        var acctPill = LotusUi.Pill(userLabel, string.IsNullOrEmpty(_state.ActiveOnlineUsername) ? p.TextMuted : p.Emerald, "ic_account.png", LotusUi.Fs(_state, 13));
        MotionKit.AttachSpringPress(acctPill, _state, () => Navigation.PushModalAsync(new OnboardingPage(_state, _importer, isModalMode: true)));
        grid.Add(acctPill, 3, 0);

        _headerHost.Content = grid;
    }

    private void BuildHeroAndTools(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        int completed = Math.Clamp(_state.DailyCompletedCount, 0, 3);
        bool allDone = completed >= 3;
        var plan = _state.TrainingPlan;
        var proj = _state.EloProjection;

        var card = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = allDone ? p.Emerald.WithAlpha(0.55f) : p.Primary.WithAlpha(0.45f),
            StrokeThickness = 1.25,
            StrokeShape = new RoundRectangle { CornerRadius = 20 },
            Padding = 16,
        };

        var stack = new VerticalStackLayout { Spacing = 11 };

        var topRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        topRow.Add(new VerticalStackLayout
        {
            Spacing = 2,
            Children =
            {
                new Label
                {
                    Text = isAr ? plan.NextActionTitleAr : plan.NextActionTitleEn,
                    FontSize = LotusUi.Fs(_state, 17.5),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Text,
                },
                new Label
                {
                    Text = isAr ? plan.CoachSummaryAr : plan.CoachSummaryEn,
                    FontSize = LotusUi.Fs(_state, 13.5),
                    LineHeight = 1.32,
                    TextColor = p.TextMuted,
                    LineBreakMode = LineBreakMode.WordWrap,
                },
            },
        }, 0, 0);
        topRow.Add(LotusUi.Pill($"{completed}/3", allDone ? p.Emerald : p.Primary, allDone ? "ic_check.png" : "ic_target.png", LotusUi.Fs(_state, 13)), 1, 0);
        stack.Add(topRow);

        var pillRow = new HorizontalStackLayout { Spacing = 8 };
        pillRow.Children.Add(LotusUi.Pill($"~{plan.EffectiveElo} -> {proj.TargetElo} ({proj.EstimatedWeeks}w)", p.Sky, fontSize: LotusUi.Fs(_state, 12.5)));
        if (_state.OnlineAnalytics.WeakestOpening is { } weakOp)
        {
            pillRow.Children.Add(LotusUi.Pill($"{weakOp.Name}: {weakOp.WinRate:F0}%", weakOp.WinRate < 50 ? p.Coral : p.Emerald, fontSize: LotusUi.Fs(_state, 12.5)));
        }
        stack.Add(pillRow);

        stack.Add(new ProgressBar
        {
            Progress = completed / 3.0,
            ProgressColor = allDone ? p.Emerald : p.Primary,
            BackgroundColor = p.SurfaceElevated,
            HeightRequest = 7,
        });

        string ctaText = !_state.DailyOpeningDone
            ? s.StartWorkout
            : (!_state.DailyPuzzleDone
                ? (isAr ? "الانتقال إلى الألغاز" : "Solve Daily Puzzle")
                : (!_state.DailyPlayDone ? (isAr ? "العب ضد المحرك" : "Play vs Engine") : s.PlayAgain));

        stack.Add(LotusUi.GradientButton(ctaText, p, async () =>
        {
            if (!_state.DailyOpeningDone)
            {
                var dueCourse = FindNextCourseToDrill();
                await Navigation.PushAsync(OpeningDrillPage.ForCourse(_state, _sound, dueCourse, engine: _engine, voiceCoach: _voice));
            }
            else if (!_state.DailyPuzzleDone)
            {
                _state.RequestOpenTrainSection(0);
                await Shell.Current.GoToAsync("//puzzles");
            }
            else
            {
                await Shell.Current.GoToAsync("//play");
            }
        }, height: 46, fontSize: LotusUi.Fs(_state, 14.5)));

        card.Content = stack;
        _heroHost.Content = card;

        // Grouped iOS inset rows for Smart Pro Tools
        int dueMistakes = _state.DueMistakeCardsCount;
        int totalEco = EcoDatabase.FastTotalCount + _state.CustomEcoLines.Count;
        var rows = new List<View>
        {
            LotusUi.GroupedRow(
                "ic_book.png",
                s.OpeningTreeTitle,
                s.OpeningTreeSub,
                p.Sky,
                p,
                _state,
                () => Navigation.PushAsync(new OpeningTreePage(_state, _engine, _sound, _voice)),
                badge: isAr ? "شجرة" : "Tree",
                badgeColor: p.Sky),
            LotusUi.GroupedRow(
                "ic_book.png",
                s.EcoEncyclopediaTitle,
                s.EcoEncyclopediaSub,
                p.Emerald,
                p,
                _state,
                () => Navigation.PushAsync(new EcoExplorerPage(_state, _sound, _engine, _voice, _api)),
                badge: $"{totalEco} ECO",
                badgeColor: p.Emerald),
            LotusUi.GroupedRow(
                "ic_compass.png",
                s.RoadmapTitle,
                s.RoadmapSub,
                p.Primary,
                p,
                _state,
                () => Navigation.PushAsync(new LearningRoadmapPage(_state, _engine, _sound)),
                badge: isAr ? "6 مراحل" : "6 Stages",
                badgeColor: p.Primary),
            LotusUi.GroupedRow(
                "ic_flashcard.png",
                s.FlashPositionsTitle,
                s.FlashPositionsSub,
                p.Purple,
                p,
                _state,
                () => Navigation.PushAsync(new FlashPositionsPage(_state, _sound, _voice)),
                badge: isAr ? "فلاش" : "Flash",
                badgeColor: p.Purple),
            LotusUi.GroupedRow(
                "ic_flashcard.png",
                s.MistakeFlashcardsTitle,
                s.MistakeFlashcardsSub,
                dueMistakes > 0 ? p.Coral : p.Emerald,
                p,
                _state,
                () => Navigation.PushAsync(new MistakeFlashcardsPage(_state, _sound, _voice)),
                badge: dueMistakes > 0 ? $"{dueMistakes}" : (isAr ? "جاهز" : "Clear"),
                badgeColor: dueMistakes > 0 ? p.Coral : p.Emerald),
            LotusUi.GroupedRow(
                "ic_why.png",
                s.PositionAnalyzerTitle,
                s.PositionAnalyzerSub,
                p.Sky,
                p,
                _state,
                () => Navigation.PushAsync(new PositionAnalyzerPage(_state, _engine, _cloud, _aiCoach, _vault, _sound, voiceCoach: _voice, apiClient: _api)),
                badge: isAr ? "تحليل + AI" : "Eval + AI",
                badgeColor: p.Sky),
            LotusUi.GroupedRow(
                "ic_bolt.png",
                s.BoardVisionTitle,
                s.BoardVisionSub,
                p.Primary,
                p,
                _state,
                () => Navigation.PushAsync(new BoardVisionPage(_state, _sound, _voice)),
                badge: _state.BestVisionScore > 0 ? $"{_state.BestVisionScore}" : (isAr ? "30ث" : "30s"),
                badgeColor: p.Primary),
            LotusUi.GroupedRow(
                "ic_trophy.png",
                s.RankTestTitle,
                s.RankTestSub,
                p.Amber,
                p,
                _state,
                () => Navigation.PushAsync(RankTestPage.ForOpeningRankTest(_state, _sound, _voice)),
                badge: $"{_state.PassedRankTests}",
                badgeColor: p.Amber),
        };

        _toolsHost.Content = LotusUi.GroupedSection(s.QuickToolsHeader, rows, p, _state);
    }

    private OpeningCourse FindNextCourseToDrill()
    {
        if (_state.OnlineAnalytics.WeakestOpening?.RecommendedCourseId is { } weakId)
        {
            var matched = OpeningsData.All.FirstOrDefault(c => c.Id == weakId);
            if (matched is not null) return matched;
        }
        foreach (var c in OpeningsData.All)
        {
            if (c.Lines.Any(l => _state.IsOpeningLineDueForReview(l.Id)))
                return c;
        }
        return OpeningsData.All.FirstOrDefault(c =>
                   c.PlayerSide == _selectedSide &&
                   c.Lines.Any(l => !_state.MasteredOpeningLineIds.Contains(l.Id)))
               ?? OpeningsData.All[0];
    }

    private void BuildSearchAndTabs(LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        var searchEntry = new Entry
        {
            Text = _searchQuery,
            Placeholder = s.SearchOpeningsPlaceholder,
            PlaceholderColor = p.TextMuted,
            TextColor = p.Text,
            BackgroundColor = Colors.Transparent,
            FontSize = LotusUi.Fs(_state, 14.5),
            ClearButtonVisibility = ClearButtonVisibility.WhileEditing,
        };
        searchEntry.TextChanged += (_, e) =>
        {
            string next = e.NewTextValue ?? string.Empty;
            if (_searchQuery == next) return;
            _searchQuery = next;
            RebuildCourseCards();
        };
        _searchHost.Content = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(12, 2),
            Content = searchEntry,
        };

        var segGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 6,
            Padding = 4,
        };

        _whiteTab = MakeSideChip(s.WhiteRepertoire, Side.White, p);
        _blackTab = MakeSideChip(s.BlackRepertoire, Side.Black, p);
        _crushingChip = MakeCrushingFilterChip(s.CrushingOnlyTab, p);
        segGrid.Add(_whiteTab, 0, 0);
        segGrid.Add(_blackTab, 1, 0);
        segGrid.Add(_crushingChip, 2, 0);

        _segmentHost.Content = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Content = segGrid,
        };
        UpdateSideChipStyles(p);
    }

    private Border MakeCrushingFilterChip(string label, LotusPalette p)
    {
        var chip = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(10, 8),
            Content = new Label
            {
                Text = label,
                FontSize = LotusUi.Fs(_state, 13),
                VerticalOptions = LayoutOptions.Center,
            },
        };
        MotionKit.AttachSpringPress(chip, _state, () =>
        {
            _crushingOnly = !_crushingOnly;
            UpdateSideChipStyles(_state.Palette);
            RebuildCourseCards();
        });
        return chip;
    }

    private Border MakeSideChip(string label, Side side, LotusPalette p)
    {
        var chip = new Border
        {
            StrokeThickness = 0,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(10, 9),
            Content = new HorizontalStackLayout
            {
                Spacing = 8,
                HorizontalOptions = LayoutOptions.Center,
                Children =
                {
                    new BoxView
                    {
                        WidthRequest = 14,
                        HeightRequest = 14,
                        CornerRadius = 4,
                        Color = side == Side.White ? Color.FromArgb("#F6F4F1") : Color.FromArgb("#1E293B"),
                        VerticalOptions = LayoutOptions.Center,
                    },
                    new Label { Text = label, FontSize = LotusUi.Fs(_state, 13.5), VerticalOptions = LayoutOptions.Center },
                },
            },
        };
        MotionKit.AttachSpringPress(chip, _state, () =>
        {
            if (_selectedSide == side) return;
            _selectedSide = side;
            UpdateSideChipStyles(_state.Palette);
            RebuildCourseCards();
        });
        return chip;
    }

    private void UpdateSideChipStyles(LotusPalette p)
    {
        StyleSideChip(_whiteTab, _selectedSide == Side.White, p);
        StyleSideChip(_blackTab, _selectedSide == Side.Black, p);
        _crushingChip.BackgroundColor = _crushingOnly ? p.Coral.WithAlpha(0.18f) : Colors.Transparent;
        _crushingChip.Stroke = _crushingOnly ? p.Coral.WithAlpha(0.6f) : p.Border;
        if (_crushingChip.Content is Label cl)
        {
            cl.TextColor = _crushingOnly ? p.Coral : p.TextMuted;
            cl.FontAttributes = _crushingOnly ? FontAttributes.Bold : FontAttributes.None;
        }
    }

    private static void StyleSideChip(Border chip, bool active, LotusPalette p)
    {
        chip.BackgroundColor = active ? p.Primary : Colors.Transparent;
        if (chip.Content is HorizontalStackLayout hs && hs.Children.Count > 1 && hs.Children[1] is Label lbl)
        {
            lbl.TextColor = active ? p.OnPrimary : p.TextMuted;
            lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
        }
    }

    private void RebuildCourseCards()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;
        string q = _searchQuery.Trim().ToLowerInvariant();

        _coursesList.Clear();

        var filtered = OpeningsData.All
            .Where(c => c.PlayerSide == _selectedSide)
            .Where(c => !_crushingOnly || c.Lines.Any(l => l.IsCrushingLine))
            .Where(c => string.IsNullOrEmpty(q) ||
                        c.NameEn.ToLowerInvariant().Contains(q) ||
                        c.NameAr.ToLowerInvariant().Contains(q) ||
                        c.Eco.ToLowerInvariant().Contains(q))
            .ToList();

        foreach (var course in filtered)
        {
            _coursesList.Add(BuildCourseCard(course, p, s, isAr));
        }
    }

    private View BuildCourseCard(OpeningCourse course, LotusPalette p, Localization.AppStrings s, bool isAr)
    {
        int totalLines = course.Lines.Count;
        int mastered = course.Lines.Count(l => _state.MasteredOpeningLineIds.Contains(l.Id));
        int crushingCount = course.Lines.Count(l => l.IsCrushingLine);
        int dueCount = course.Lines.Count(l => _state.IsOpeningLineDueForReview(l.Id));
        double avgMastery = totalLines > 0
            ? course.Lines.Average(l => _state.GetLineMasteryPoints(l.Id))
            : 0.0;
        double progress = totalLines > 0 ? Math.Max((double)mastered / totalLines, avgMastery / 10.0) : 0;

        string rankLabel;
        Color rankColor;
        if (mastered == 0)
        {
            rankLabel = s.MasteryRankStarter;
            rankColor = p.TextMuted;
        }
        else if (mastered < totalLines)
        {
            rankLabel = mastered * 2 >= totalLines ? s.MasteryRankMaster : s.MasteryRankClub;
            rankColor = mastered * 2 >= totalLines ? p.Amber : p.Sky;
        }
        else
        {
            rankLabel = s.MasteryRankLegend;
            rankColor = p.Emerald;
        }

        var matchingStat = _state.OnlineAnalytics.OpeningStats.FirstOrDefault(o =>
            o.PlayerSide == course.PlayerSide &&
            (string.Equals(o.RecommendedCourseId, course.Id, StringComparison.Ordinal) ||
             (!string.IsNullOrEmpty(o.Eco) && o.Eco.StartsWith(course.Eco[..2], StringComparison.OrdinalIgnoreCase))));

        var cardStack = new VerticalStackLayout { Spacing = 9 };

        var badgesRow = new FlexLayout
        {
            Wrap = Microsoft.Maui.Layouts.FlexWrap.Wrap,
            AlignItems = Microsoft.Maui.Layouts.FlexAlignItems.Center,
        };
        badgesRow.Children.Add(WithRightMargin(LotusUi.Pill(course.Eco, p.Primary, fontSize: LotusUi.Fs(_state, 12.5))));
        badgesRow.Children.Add(WithRightMargin(LotusUi.Pill(rankLabel, rankColor, mastered == totalLines ? "ic_crown.png" : null, fontSize: LotusUi.Fs(_state, 12.5))));
        if (crushingCount > 0)
        {
            badgesRow.Children.Add(WithRightMargin(LotusUi.Pill($"{crushingCount} {s.CrushingLinesBadge}", p.Coral, fontSize: LotusUi.Fs(_state, 12))));
        }
        if (avgMastery > 0)
        {
            badgesRow.Children.Add(WithRightMargin(LotusUi.Pill($"{avgMastery:F1}/10", p.Sky, fontSize: LotusUi.Fs(_state, 12))));
        }
        if (dueCount > 0)
        {
            badgesRow.Children.Add(WithRightMargin(LotusUi.Pill($"{dueCount} {s.DueForReview}", p.Amber, fontSize: LotusUi.Fs(_state, 12))));
        }
        if (matchingStat is not null && matchingStat.Games > 0)
        {
            string impactSign = matchingStat.EloImpactScore >= 0 ? "+" : "";
            badgesRow.Children.Add(WithRightMargin(LotusUi.Pill(
                $"{matchingStat.WinRate:F0}% WR ({impactSign}{matchingStat.EloImpactScore:F0})",
                matchingStat.WinRate >= 50 ? p.Emerald : p.Coral,
                fontSize: LotusUi.Fs(_state, 12))));
        }
        cardStack.Add(badgesRow);

        cardStack.Add(new Label
        {
            Text = course.Name(isAr),
            FontSize = LotusUi.Fs(_state, 16.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
        });
        cardStack.Add(new Label
        {
            Text = course.Tagline(isAr),
            FontSize = LotusUi.Fs(_state, 13.5),
            TextColor = p.TextMuted,
            MaxLines = 2,
            LineBreakMode = LineBreakMode.TailTruncation,
        });

        var progRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 10,
        };
        progRow.Add(new ProgressBar
        {
            Progress = Math.Clamp(progress, 0, 1),
            ProgressColor = mastered == totalLines ? p.Emerald : p.Primary,
            BackgroundColor = p.SurfaceElevated,
            HeightRequest = 7,
            VerticalOptions = LayoutOptions.Center,
        }, 0, 0);
        progRow.Add(new Label
        {
            Text = $"{mastered}/{totalLines} {s.LinesLabel}",
            FontSize = LotusUi.Fs(_state, 13.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = mastered == totalLines ? p.Emerald : p.TextMuted,
            VerticalOptions = LayoutOptions.Center,
        }, 1, 0);
        cardStack.Add(progRow);

        var border = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = mastered == totalLines ? p.Emerald.WithAlpha(0.55f) : p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 14,
            Content = cardStack,
        };
        int startLineIdx = _crushingOnly
            ? Math.Max(0, course.Lines.ToList().FindIndex(l => l.IsCrushingLine))
            : 0;
        MotionKit.AttachSpringPress(border, _state, () => Navigation.PushAsync(OpeningDrillPage.ForCourse(_state, _sound, course, startLineIdx, _engine, _voice)));
        return border;
    }

    private static View WithRightMargin(View view)
    {
        view.Margin = new Thickness(0, 0, 6, 4);
        return view;
    }
}
