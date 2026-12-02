using ChessMind.Core.Chess;
using ChessMind.Core.Services;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;
using Microsoft.Maui.Devices;
using Microsoft.Maui.Graphics;

namespace ChessMind.Maui.Controls;

internal static class LotusUi
{
    public static double Fs(AppStateService state, double baseSize)
    {
        double scale = state.TextSize.ScaleFactor();
        double arabicBump = state.IsArabic ? 1.0 : 0.0;
        double tabletBump = DeviceInfo.Current.Idiom == DeviceIdiom.Tablet ? 1.5 : 0.0;
        return Math.Round((baseSize * scale) + arabicBump + tabletBump, 1);
    }

    public static Image Icon(string pngName, double size = 22) => new()
    {
        Source = pngName,
        WidthRequest = size,
        HeightRequest = size,
        Aspect = Aspect.AspectFit,
        VerticalOptions = LayoutOptions.Center,
        HorizontalOptions = LayoutOptions.Center,
    };

    public static Border GradientButton(
        string text,
        LotusPalette p,
        Func<Task> onTapAsync,
        double height = 50,
        double fontSize = 15.5)
    {
        var lbl = new Label
        {
            Text = text,
            FontSize = fontSize,
            FontAttributes = FontAttributes.Bold,
            TextColor = p.OnPrimary,
            HorizontalTextAlignment = TextAlignment.Center,
            VerticalTextAlignment = TextAlignment.Center,
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
        };

        var border = new Border
        {
            HeightRequest = height,
            StrokeThickness = 0,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Background = new LinearGradientBrush(
                new GradientStopCollection
                {
                    new GradientStop(p.PrimaryStart, 0f),
                    new GradientStop(p.PrimaryEnd, 1f),
                },
                new Point(0, 0),
                new Point(1, 0)),
            Padding = new Thickness(18, 0),
            Content = lbl,
        };

        MotionKit.AttachSpringPress(border, null, onTapAsync);
        return border;
    }

    public static View GroupedSection(
        string? header,
        IReadOnlyList<View> rows,
        LotusPalette p,
        AppStateService? state = null)
    {
        var stack = new VerticalStackLayout { Spacing = 0 };
        for (int i = 0; i < rows.Count; i++)
        {
            if (i > 0)
            {
                stack.Add(new BoxView
                {
                    HeightRequest = 1,
                    Color = p.Border.WithAlpha(0.75f),
                    Margin = new Thickness(52, 0, 0, 0),
                });
            }
            stack.Add(rows[i]);
        }

        var container = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = 0,
            Content = stack,
        };

        if (string.IsNullOrWhiteSpace(header))
            return container;

        return new VerticalStackLayout
        {
            Spacing = 7,
            Children =
            {
                new Label
                {
                    Text = header,
                    FontSize = state is not null ? Fs(state, 13.5) : 14,
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.TextMuted,
                    Margin = new Thickness(4, 0),
                },
                container,
            },
        };
    }

    public static View GroupedRow(
        string iconPng,
        string title,
        string? subtitle,
        Color iconTint,
        LotusPalette p,
        AppStateService state,
        Func<Task> onTapAsync,
        string? badge = null,
        Color? badgeColor = null)
    {
        var rowGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 12,
            Padding = new Thickness(14, 13),
            MinimumHeightRequest = 56,
            BackgroundColor = Colors.Transparent,
        };

        rowGrid.Add(new Border
        {
            WidthRequest = 34,
            HeightRequest = 34,
            StrokeThickness = 0,
            BackgroundColor = iconTint.WithAlpha(0.14f),
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            VerticalOptions = LayoutOptions.Center,
            Content = Icon(iconPng, 20),
        }, 0, 0);

        var textCol = new VerticalStackLayout { Spacing = 2, VerticalOptions = LayoutOptions.Center };
        textCol.Add(new Label
        {
            Text = title,
            FontSize = Fs(state, 15),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            LineBreakMode = LineBreakMode.TailTruncation,
        });
        if (!string.IsNullOrWhiteSpace(subtitle))
        {
            textCol.Add(new Label
            {
                Text = subtitle,
                FontSize = Fs(state, 13),
                TextColor = p.TextMuted,
                LineBreakMode = LineBreakMode.TailTruncation,
            });
        }
        rowGrid.Add(textCol, 1, 0);

        if (!string.IsNullOrWhiteSpace(badge))
        {
            rowGrid.Add(Pill(badge, badgeColor ?? iconTint, fontSize: Fs(state, 12.5)), 2, 0);
        }

        rowGrid.Add(new Label
        {
            Text = state.IsArabic ? "‹" : "›",
            FontSize = 20,
            TextColor = p.TextMuted.WithAlpha(0.75f),
            VerticalOptions = LayoutOptions.Center,
        }, 3, 0);

        MotionKit.AttachSpringPress(rowGrid, state, onTapAsync);
        return rowGrid;
    }

    public static Border Pill(string text, Color accent, string? iconPng = null, double fontSize = 13.5)
    {
        var row = new HorizontalStackLayout
        {
            Spacing = 6,
            VerticalOptions = LayoutOptions.Center,
        };
        if (!string.IsNullOrEmpty(iconPng))
        {
            row.Add(Icon(iconPng, 15));
        }
        row.Add(new Label
        {
            Text = text,
            FontSize = fontSize,
            FontAttributes = FontAttributes.Bold,
            TextColor = accent,
            VerticalOptions = LayoutOptions.Center,
        });

        return new Border
        {
            BackgroundColor = accent.WithAlpha(0.14f),
            Stroke = accent.WithAlpha(0.35f),
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 999 },
            Padding = new Thickness(12, 5),
            VerticalOptions = LayoutOptions.Center,
            Content = row,
        };
    }

    public static View ConstrainColumn(View content)
    {
        return new Grid
        {
            Padding = new Thickness(18, 14, 18, 32),
            Children =
            {
                new Border
                {
                    StrokeThickness = 0,
                    BackgroundColor = Colors.Transparent,
                    MaximumWidthRequest = 900,
                    HorizontalOptions = LayoutOptions.Center,
                    Content = content,
                },
            },
        };
    }

    /// <summary>
    /// Smoothly adapts board + side pane between 2-column Tablet landscape/portrait (width >= 720)
    /// and 2-row Phone portrait without recreating child views.
    /// </summary>
    public static Grid BuildResponsiveBoardShell(
        View boardPane,
        View sidePane,
        ChessBoardView boardView,
        double sideExtraWidth = 28)
    {
        var shell = new Grid
        {
            Padding = new Thickness(16, 10, 16, 20),
            RowSpacing = 12,
            ColumnSpacing = 18,
        };
        shell.Add(boardPane);
        shell.Add(sidePane);

        bool? lastWide = null;
        double lastBoardSize = 0;

        void ApplyLayout(double w, double h)
        {
            if (w <= 0) return;

            BoardLayoutMetrics metrics = ResponsiveLayoutCalculator.ComputeBoardLayout(w, h, sideExtraWidth);
            bool isWide = metrics.IsSplitSideBySide;
            double targetSize = metrics.BoardSize;

            if (Math.Abs(targetSize - lastBoardSize) >= 6)
            {
                boardView.WidthRequest = targetSize;
                boardView.HeightRequest = targetSize;
                lastBoardSize = targetSize;
            }

            if (lastWide == isWide) return;
            lastWide = isWide;

            if (isWide)
            {
                shell.RowDefinitions = [new RowDefinition(GridLength.Star)];
                shell.ColumnDefinitions =
                [
                    new ColumnDefinition(new GridLength(1.12, GridUnitType.Star)),
                    new ColumnDefinition(new GridLength(0.88, GridUnitType.Star)),
                ];
                Grid.SetRow(boardPane, 0);
                Grid.SetColumn(boardPane, 0);
                boardPane.VerticalOptions = LayoutOptions.Center;
                Grid.SetRow(sidePane, 0);
                Grid.SetColumn(sidePane, 1);
            }
            else
            {
                shell.ColumnDefinitions = [new ColumnDefinition(GridLength.Star)];
                shell.RowDefinitions =
                [
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Star),
                ];
                Grid.SetRow(boardPane, 0);
                Grid.SetColumn(boardPane, 0);
                boardPane.VerticalOptions = LayoutOptions.Start;
                Grid.SetRow(sidePane, 1);
                Grid.SetColumn(sidePane, 0);
            }
        }

        shell.SizeChanged += (_, _) => ApplyLayout(shell.Width, shell.Height);
        return shell;
    }

    public static Border BuildCoachBubble(
        LotusPalette p,
        string headline,
        string body,
        string? badgeText = null,
        Color? accent = null,
        AppStateService? state = null,
        MauiVoiceCoachService? voiceCoach = null)
    {
        Color tone = accent ?? p.Primary;
        double headFs = state is not null ? Fs(state, 15.5) : 16.0;
        double bodyFs = state is not null ? Fs(state, 14.0) : 14.8;

        var headerRow = new Grid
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

        headerRow.Add(Icon("ic_coach.png", 24), 0, 0);
        headerRow.Add(new Label
        {
            Text = headline,
            FontSize = headFs,
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            VerticalOptions = LayoutOptions.Center,
            LineBreakMode = LineBreakMode.WordWrap,
        }, 1, 0);

        if (!string.IsNullOrWhiteSpace(badgeText))
        {
            headerRow.Add(Pill(badgeText, tone, fontSize: 13.5), 2, 0);
        }

        if (voiceCoach is not null)
        {
            var speakBtn = new Border
            {
                WidthRequest = 34,
                HeightRequest = 34,
                BackgroundColor = p.SurfaceElevated,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 10 },
                VerticalOptions = LayoutOptions.Center,
                Content = Icon("ic_speaker.png", 18),
            };
            MotionKit.AttachSpringPress(speakBtn, state, () => voiceCoach.SpeakAsync($"{headline}. {body}", state?.IsArabic ?? true));
            headerRow.Add(speakBtn, 3, 0);
        }

        return new Border
        {
            BackgroundColor = p.Surface,
            Stroke = tone.WithAlpha(0.55f),
            StrokeThickness = 1.25,
            StrokeShape = new RoundRectangle { CornerRadius = 16 },
            Padding = new Thickness(15, 13),
            Content = new VerticalStackLayout
            {
                Spacing = 7,
                Children =
                {
                    headerRow,
                    new Label
                    {
                        Text = body,
                        FontSize = bodyFs,
                        LineHeight = 1.35,
                        TextColor = p.TextMuted,
                        LineBreakMode = LineBreakMode.WordWrap,
                    },
                },
            },
        };
    }

    public static Border BuildPlayerCard(AppStateService state, LotusPalette p, Action? onConnectTap = null)
    {
        bool isAr = state.IsArabic;
        var profile = state.OnlineProfile;
        var analytics = state.OnlineAnalytics;
        var plan = state.TrainingPlan;
        var rank = LotusRankCatalog.ForMasteredLines(state.MasteredOpeningLineIds.Count);

        bool hasAccount = profile is not null && !string.IsNullOrEmpty(profile.Username);
        string handle = hasAccount
            ? profile!.Username
            : (isAr ? "فارس — لاعب محلّي" : "Fares — Local Player");
        string platformText = hasAccount
            ? profile!.Platform
            : (state.ProficiencyScore is not null ? (isAr ? "تم تحديد المستوى" : "Calibrated") : (isAr ? "وضع محلي" : "Offline Mode"));
        string tierTitle = isAr ? plan.LevelTitleAr : plan.LevelTitleEn;

        var rarity = state.RarityInfo;
        Color rarityAccent = Color.FromArgb(rarity.AccentHex);
        var card = new Border
        {
            StrokeThickness = 1.6,
            Stroke = rarityAccent.WithAlpha(0.75f),
            StrokeShape = new RoundRectangle { CornerRadius = 22 },
            Padding = 18,
            Background = new LinearGradientBrush(
                new GradientStopCollection
                {
                    new GradientStop(rarityAccent.WithAlpha(0.22f), 0f),
                    new GradientStop(p.SurfaceElevated, 0.48f),
                    new GradientStop(p.Surface, 1f),
                },
                new Point(0, 0),
                new Point(1, 1)),
        };

        var root = new VerticalStackLayout { Spacing = 14 };

        var topRow = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
            ],
            ColumnSpacing = 12,
        };
        topRow.Add(new Border
        {
            WidthRequest = 52,
            HeightRequest = 52,
            StrokeThickness = 1.2,
            Stroke = rarityAccent.WithAlpha(0.6f),
            BackgroundColor = p.Bg.WithAlpha(0.85f),
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 6,
            Content = Icon("ic_brand_mark.png", 38),
        }, 0, 0);

        var nameStack = new VerticalStackLayout { Spacing = 3, VerticalOptions = LayoutOptions.Center };
        nameStack.Add(new Label
        {
            Text = handle,
            FontSize = Fs(state, 18.5),
            FontAttributes = FontAttributes.Bold,
            TextColor = p.Text,
            LineBreakMode = LineBreakMode.TailTruncation,
        });
        nameStack.Add(new Label
        {
            Text = $"{platformText} • {tierTitle} (~{plan.EffectiveElo}) • {rank.Name(isAr)}",
            FontSize = Fs(state, 13.5),
            TextColor = p.TextMuted,
            LineBreakMode = LineBreakMode.WordWrap,
        });
        topRow.Add(nameStack, 1, 0);

        var badgesCol = new VerticalStackLayout { Spacing = 5, HorizontalOptions = LayoutOptions.End, VerticalOptions = LayoutOptions.Center };
        badgesCol.Add(Pill($"{state.DailyStreak} {state.Strings.DayStreak}", p.Primary, "ic_flame.png", Fs(state, 12.5)));
        badgesCol.Add(Pill(rarity.Name(isAr), rarityAccent, fontSize: Fs(state, 11.5)));
        topRow.Add(badgesCol, 2, 0);
        root.Add(topRow);

        var statsGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };

        if (hasAccount)
        {
            statsGrid.Add(MiniMetric(isAr ? "رابيد" : "Rapid", profile!.RapidRating?.ToString() ?? "—", p.Emerald, p, state), 0, 0);
            statsGrid.Add(MiniMetric(isAr ? "بليتز" : "Blitz", profile.BlitzRating?.ToString() ?? "—", p.Amber, p, state), 1, 0);
            statsGrid.Add(MiniMetric(isAr ? "بوليت" : "Bullet", profile.BulletRating?.ToString() ?? "—", p.Sky, p, state), 2, 0);
        }
        else
        {
            statsGrid.Add(MiniMetric(isAr ? "التصنيف المقدر" : "Est. Elo", plan.EffectiveElo.ToString(), p.Primary, p, state), 0, 0);
            statsGrid.Add(MiniMetric(isAr ? "ألغاز" : "Puzzle Elo", state.PuzzleElo.ToString(), p.Amber, p, state), 1, 0);
            statsGrid.Add(MiniMetric(isAr ? "أخطاء للتثبيت" : "Mistakes", state.DueMistakeCardsCount.ToString(), p.Coral, p, state), 2, 0);
        }
        root.Add(statsGrid);

        string coachMsg = isAr ? plan.CoachSummaryAr : plan.CoachSummaryEn;
        root.Add(new Border
        {
            BackgroundColor = p.Bg.WithAlpha(0.55f),
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(12, 10),
            Content = new Label
            {
                Text = coachMsg,
                FontSize = Fs(state, 13.8),
                LineHeight = 1.32,
                TextColor = p.TextMuted,
                LineBreakMode = LineBreakMode.WordWrap,
            },
        });

        if (hasAccount && analytics.OpeningStats.Count > 0)
        {
            int gTotal = analytics.RecentWins + analytics.RecentDraws + analytics.RecentLosses;
            double wr = gTotal > 0 ? (analytics.RecentWins * 100.0) / gTotal : 0;
            var topOp = analytics.OpeningStats[0];
            root.Add(new Border
            {
                BackgroundColor = p.Bg.WithAlpha(0.55f),
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(12, 9),
                Content = new Label
                {
                    Text = isAr
                        ? $"آخر {gTotal} مباراة: فوز {wr:F0}% • أبرز افتتاح: {topOp.Name}"
                        : $"Last {gTotal} games: {wr:F0}% wins • Top opening: {topOp.Name}",
                    FontSize = Fs(state, 13.5),
                    TextColor = p.Text,
                },
            });
        }
        else if (onConnectTap is not null && !hasAccount)
        {
            var connectBtn = new Border
            {
                BackgroundColor = p.Primary.WithAlpha(0.14f),
                Stroke = p.Primary.WithAlpha(0.45f),
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(14, 11),
                Content = new Label
                {
                    Text = state.Strings.ConnectAccountCta,
                    FontSize = Fs(state, 14),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Primary,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            };
            var tap = new TapGestureRecognizer();
            tap.Tapped += (_, _) => onConnectTap();
            connectBtn.GestureRecognizers.Add(tap);
            root.Add(connectBtn);
        }

        card.Content = root;
        return card;
    }

    private static Border MiniMetric(string label, string value, Color accent, LotusPalette p, AppStateService state) => new()
    {
        BackgroundColor = p.Bg.WithAlpha(0.55f),
        Stroke = p.Border,
        StrokeThickness = 1,
        StrokeShape = new RoundRectangle { CornerRadius = 12 },
        Padding = new Thickness(8, 10),
        Content = new VerticalStackLayout
        {
            Spacing = 3,
            Children =
            {
                new Label
                {
                    Text = value,
                    FontSize = Fs(state, 17.5),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = accent,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
                new Label
                {
                    Text = label,
                    FontSize = Fs(state, 13),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            },
        },
    };

    public static View BuildMaterialStrip(ChessPosition pos, Side perspectiveSide, LotusPalette p, AppStateService state)
    {
        MaterialSummary m = MaterialBalanceHelper.Compute(pos);
        bool isAr = state.IsArabic;
        int perspDiff = perspectiveSide == Side.White ? m.DiffForWhite : -m.DiffForWhite;
        string bottomGlyphs = perspectiveSide == Side.White ? m.WhiteCapturedGlyphs : m.BlackCapturedGlyphs;
        string topGlyphs = perspectiveSide == Side.White ? m.BlackCapturedGlyphs : m.WhiteCapturedGlyphs;

        var grid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Auto),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };

        var bottomStack = new HorizontalStackLayout { Spacing = 6, VerticalOptions = LayoutOptions.Center };
        if (!string.IsNullOrEmpty(bottomGlyphs))
        {
            bottomStack.Add(new Label
            {
                Text = bottomGlyphs,
                FontSize = Fs(state, 14),
                TextColor = p.Text,
                VerticalOptions = LayoutOptions.Center,
            });
        }
        if (perspDiff > 0)
        {
            bottomStack.Add(Pill($"+{perspDiff}", p.Emerald, fontSize: Fs(state, 11.5)));
        }

        var topStack = new HorizontalStackLayout
        {
            Spacing = 6,
            HorizontalOptions = LayoutOptions.End,
            VerticalOptions = LayoutOptions.Center,
        };
        if (perspDiff < 0)
        {
            topStack.Add(Pill($"+{-perspDiff}", p.Coral, fontSize: Fs(state, 11.5)));
        }
        if (!string.IsNullOrEmpty(topGlyphs))
        {
            topStack.Add(new Label
            {
                Text = topGlyphs,
                FontSize = Fs(state, 14),
                TextColor = p.TextMuted,
                VerticalOptions = LayoutOptions.Center,
            });
        }

        string centerText = m.CapturedByWhite.Count == 0 && m.CapturedByBlack.Count == 0
            ? (isAr ? "⚖ توازن مادي" : "⚖ Even Material")
            : (perspDiff == 0 ? "⚖ =" : (perspDiff > 0 ? $"▲ +{perspDiff}" : $"▼ -{-perspDiff}"));
        Color centerColor = perspDiff > 0 ? p.Emerald : (perspDiff < 0 ? p.Coral : p.TextMuted);

        grid.Add(bottomStack, 0, 0);
        grid.Add(new Label
        {
            Text = centerText,
            FontSize = Fs(state, 12),
            FontAttributes = FontAttributes.Bold,
            TextColor = centerColor,
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
        }, 1, 0);
        grid.Add(topStack, 2, 0);

        return new Border
        {
            BackgroundColor = p.SurfaceElevated,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(10, 6),
            Content = grid,
        };
    }
}
