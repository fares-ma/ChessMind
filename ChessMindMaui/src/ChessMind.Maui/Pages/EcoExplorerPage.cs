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
/// Full searchable encyclopedia of 78 ECO opening lines across 5 categories plus
/// interactive Custom Opening Repertoire builder and preview/drill workflow.
/// </summary>
public sealed class EcoExplorerPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly MauiSoundService _sound;
    private readonly ChessAiEngine _engine;
    private readonly MauiVoiceCoachService _voice;
    private readonly ChessMindApiClient? _api;
    private CancellationTokenSource? _searchCts;
    private List<EcoOpeningLine> _remoteMatches = [];

    private string _query = string.Empty;
    private string _categoryFilter = "all";
    private Side? _sideFilter;

    private readonly SearchBar _searchBar = new();
    private readonly HorizontalStackLayout _categoryRow = new() { Spacing = 8 };
    private readonly HorizontalStackLayout _sideRow = new() { Spacing = 8 };
    private readonly VerticalStackLayout _listHost = new() { Spacing = 10 };
    private readonly Label _countLbl = new() { FontAttributes = FontAttributes.Bold };

    public EcoExplorerPage(
        AppStateService state,
        MauiSoundService sound,
        ChessAiEngine engine,
        MauiVoiceCoachService voice,
        ChessMindApiClient? api = null)
    {
        _state = state;
        _sound = sound;
        _engine = engine;
        _voice = voice;
        _api = api;

        SafeAreaEdges = SafeAreaEdges.All;
        RebuildAll();
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        RebuildList();
    }

    private void RebuildAll()
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.EcoEncyclopediaTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _searchBar.Placeholder = s.SearchOpeningsPlaceholder;
        _searchBar.TextColor = p.Text;
        _searchBar.PlaceholderColor = p.TextMuted;
        _searchBar.BackgroundColor = p.Surface;
        _searchBar.FontSize = LotusUi.Fs(_state, 14);
        _searchBar.TextChanged += (_, e) =>
        {
            _query = e.NewTextValue ?? string.Empty;
            RebuildList();
        };

        var createBtn = LotusUi.GradientButton(s.CreateCustomLineCta, p, async () =>
        {
            await Navigation.PushAsync(new CustomOpeningCreatorPage(_state, _sound));
        }, height: 44, fontSize: LotusUi.Fs(_state, 14));

        var treeBtn = new Button
        {
            Text = $"🌳 {s.OpeningTreeTitle}",
            FontSize = LotusUi.Fs(_state, 14),
            FontAttributes = FontAttributes.Bold,
            BackgroundColor = p.SurfaceElevated,
            TextColor = p.Primary,
            BorderColor = p.Primary.WithAlpha(0.55f),
            BorderWidth = 1,
            CornerRadius = 12,
            HeightRequest = 44,
        };
        treeBtn.Clicked += async (_, _) =>
        {
            try
            {
                await Navigation.PushAsync(new OpeningTreePage(_state, _engine, _sound, _voice));
            }
            catch { }
        };

        var topActions = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
        };
        topActions.Add(createBtn, 0, 0);
        topActions.Add(treeBtn, 1, 0);

        _countLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _countLbl.TextColor = p.TextMuted;

        var contentStack = new VerticalStackLayout
        {
            Spacing = 12,
            Padding = new Thickness(16, 12, 16, 28),
            MaximumWidthRequest = 860,
            HorizontalOptions = LayoutOptions.Center,
            Children =
            {
                topActions,
                _searchBar,
                new ScrollView { Orientation = ScrollOrientation.Horizontal, HorizontalScrollBarVisibility = ScrollBarVisibility.Never, Content = _categoryRow },
                _sideRow,
                _countLbl,
                _listHost,
            },
        };

        Content = new ScrollView { Content = contentStack };
        RebuildFilters();
        RebuildList();
    }

    private void RebuildFilters()
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;

        _categoryRow.Clear();
        string[] cats = ["all", "custom", .. EcoOpeningsData.Categories];
        foreach (string cat in cats)
        {
            bool active = _categoryFilter == cat;
            var chip = MakeChip(s.CategoryLabel(cat), active, p, () =>
            {
                _categoryFilter = cat;
                RebuildFilters();
                RebuildList();
            });
            _categoryRow.Add(chip);
        }

        _sideRow.Clear();
        _sideRow.Add(MakeChip(isAr ? "كل الألوان" : "All Sides", _sideFilter is null, p, () =>
        {
            _sideFilter = null;
            RebuildFilters();
            RebuildList();
        }));
        _sideRow.Add(MakeChip(s.White, _sideFilter == Side.White, p, () =>
        {
            _sideFilter = Side.White;
            RebuildFilters();
            RebuildList();
        }));
        _sideRow.Add(MakeChip(s.Black, _sideFilter == Side.Black, p, () =>
        {
            _sideFilter = Side.Black;
            RebuildFilters();
            RebuildList();
        }));
    }

    private Border MakeChip(string text, bool active, LotusPalette p, Action onTap)
    {
        var chip = new Border
        {
            BackgroundColor = active ? p.Primary.WithAlpha(0.20f) : p.Surface,
            Stroke = active ? p.Primary : p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 18 },
            Padding = new Thickness(12, 7),
            Content = new Label
            {
                Text = text,
                FontSize = LotusUi.Fs(_state, 13),
                FontAttributes = active ? FontAttributes.Bold : FontAttributes.None,
                TextColor = active ? p.Primary : p.TextMuted,
            },
        };
        MotionKit.AttachSpringPress(chip, _state, onTap);
        return chip;
    }

    private void RebuildList()
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;

        if (!EcoDatabase.IsLoaded)
        {
            _countLbl.Text = isAr ? "جاري تحميل موسوعة الافتتاحيات..." : "Loading ECO encyclopedia...";
            _listHost.Clear();
            _ = Task.Run(() => _ = EcoDatabase.Instance).ContinueWith(_ =>
                MainThread.BeginInvokeOnMainThread(RebuildList));
            return;
        }

        List<EcoOpeningLine> items = EcoDatabase.Instance.Search(
            _query,
            _categoryFilter,
            _sideFilter,
            _state.CustomEcoLines,
            limit: 80).ToList();

        if (_remoteMatches.Count > 0 && !string.IsNullOrWhiteSpace(_query) && _categoryFilter != "custom")
        {
            var seenSeqs = new HashSet<string>(items.Select(i => string.Join(" ", i.MovesUci)), StringComparer.OrdinalIgnoreCase);
            foreach (var rm in _remoteMatches)
            {
                if (_sideFilter is { } sf && rm.PlayerSide != sf) continue;
                string seq = string.Join(" ", rm.MovesUci);
                if (seq.Length > 0 && seenSeqs.Add(seq))
                    items.Add(rm);
            }
        }

        int totalDb = EcoDatabase.Instance.TotalCount + _state.CustomEcoLines.Count;
        _countLbl.Text = isAr
            ? $"عرض {items.Count} من أصل {totalDb:N0} خطاً افتتاحياً"
            : $"Showing {items.Count} of {totalDb:N0} opening lines";

        TriggerRemoteOpeningSearchIfNeeded();

        _listHost.Clear();
        if (items.Count == 0)
        {
            _listHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 16,
                Content = new Label
                {
                    Text = isAr ? "لا توجد خطوط مطابقة للبحث." : "No matching opening lines found.",
                    FontSize = LotusUi.Fs(_state, 14),
                    TextColor = p.TextMuted,
                    HorizontalTextAlignment = TextAlignment.Center,
                },
            });
            return;
        }

        foreach (EcoOpeningLine item in items)
        {
            Color sideColor = item.PlayerSide == Side.White ? Color.FromArgb("#F6F4F1") : Color.FromArgb("#1E293B");
            string sanLine = string.Join(" ", item.MovesSan.Take(8));

            var row = new Grid
            {
                ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
                ColumnSpacing = 12,
            };
            row.Add(new Border
            {
                WidthRequest = 48,
                HeightRequest = 40,
                BackgroundColor = item.IsCustom ? p.Primary.WithAlpha(0.16f) : p.SurfaceElevated,
                Stroke = item.IsCustom ? p.Primary : p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 10 },
                Content = new VerticalStackLayout
                {
                    VerticalOptions = LayoutOptions.Center,
                    HorizontalOptions = LayoutOptions.Center,
                    Spacing = 2,
                    Children =
                    {
                        new BoxView { WidthRequest = 14, HeightRequest = 5, CornerRadius = 2, Color = sideColor, HorizontalOptions = LayoutOptions.Center },
                        new Label
                        {
                            Text = item.Eco,
                            FontSize = LotusUi.Fs(_state, 11.5),
                            FontAttributes = FontAttributes.Bold,
                            TextColor = item.IsCustom ? p.Primary : p.Text,
                            HorizontalTextAlignment = TextAlignment.Center,
                        },
                    },
                },
            }, 0, 0);

            row.Add(new VerticalStackLayout
            {
                Spacing = 2,
                VerticalOptions = LayoutOptions.Center,
                Children =
                {
                    new Label
                    {
                        Text = item.Name(isAr),
                        FontSize = LotusUi.Fs(_state, 14.5),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = p.Text,
                        LineBreakMode = LineBreakMode.TailTruncation,
                    },
                    new Label
                    {
                        Text = sanLine,
                        FontSize = LotusUi.Fs(_state, 12.5),
                        TextColor = p.Sky,
                        LineBreakMode = LineBreakMode.TailTruncation,
                    },
                    new Label
                    {
                        Text = item.Idea(isAr),
                        FontSize = LotusUi.Fs(_state, 12.5),
                        TextColor = p.TextMuted,
                        MaxLines = 2,
                        LineBreakMode = LineBreakMode.TailTruncation,
                    },
                },
            }, 1, 0);

            row.Add(LotusUi.Icon(isAr ? "ic_chevron_left.png" : "ic_chevron_right.png", 18), 2, 0);

            var card = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = item.IsCustom ? p.Primary.WithAlpha(0.45f) : p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(12, 10),
                Content = row,
            };
            EcoOpeningLine captured = item;
            MotionKit.AttachSpringPress(card, _state, async () =>
            {
                await Navigation.PushAsync(new EcoLineDetailPage(_state, _sound, _engine, _voice, captured));
            });
            _listHost.Add(card);
        }
    }

    private string _lastRemoteQuery = string.Empty;

    private void TriggerRemoteOpeningSearchIfNeeded()
    {
        string q = _query.Trim();
        if (_api is not { IsConfigured: true } || q.Length < 2 || _categoryFilter == "custom")
            return;
        if (string.Equals(q, _lastRemoteQuery, StringComparison.OrdinalIgnoreCase))
            return;

        _lastRemoteQuery = q;
        _searchCts?.Cancel();
        _searchCts?.Dispose();
        _searchCts = new CancellationTokenSource();
        CancellationToken ct = _searchCts.Token;

        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(260, ct).ConfigureAwait(false);
                var remote = await _api.SearchOpeningsWithFallbackAsync(q, eloBand: "all", limit: 30, ct).ConfigureAwait(false);
                if (ct.IsCancellationRequested || remote.Count == 0) return;

                var converted = new List<EcoOpeningLine>(remote.Count);
                int idx = 0;
                foreach (var it in remote)
                {
                    if (it.MovesUci.Count == 0) continue;
                    string eco = string.IsNullOrWhiteSpace(it.Eco) ? "A00" : it.Eco;
                    string cat = eco[0] switch
                    {
                        'C' => "open",
                        'B' => "semi_open",
                        'D' => "closed",
                        'E' => "indian",
                        _ => "flank",
                    };
                    converted.Add(new EcoOpeningLine(
                        Id: $"srv_{eco.ToLowerInvariant()}_{idx++}",
                        Eco: eco,
                        NameAr: string.IsNullOrWhiteSpace(it.NameAr) ? it.NameEn : it.NameAr,
                        NameEn: it.NameEn,
                        PlayerSide: (it.MovesUci.Count % 2 == 0) ? Side.Black : Side.White,
                        Category: cat,
                        MovesUci: it.MovesUci,
                        MovesSan: it.MovesUci,
                        IdeaAr: $"خادم ChessMind ({it.TotalGames:N0} مباراة • متوسط {it.AvgElo} Elo)",
                        IdeaEn: $"ChessMind Server ({it.TotalGames:N0} games • avg {it.AvgElo} Elo)",
                        KeyTrapAr: "راجع أفضل الردود الإحصائية من قاعدة المباريات الكبرى.",
                        KeyTrapEn: "Study top statistical continuations from the opening database.",
                        Difficulty: 2,
                        IsCustom: false));
                }

                if (converted.Count > 0 && !ct.IsCancellationRequested)
                {
                    MainThread.BeginInvokeOnMainThread(() =>
                    {
                        if (!string.Equals(_query.Trim(), q, StringComparison.OrdinalIgnoreCase)) return;
                        _remoteMatches = converted;
                        RebuildList();
                    });
                }
            }
            catch { }
        }, ct);
    }

    protected override void OnDisappearing()
    {
        base.OnDisappearing();
        _searchCts?.Cancel();
        _voice?.Stop();
    }

    private sealed class EcoLineDetailPage : ContentPage
    {
        private readonly AppStateService _state;
        private readonly EcoOpeningLine _line;
        private readonly MauiVoiceCoachService? _voice;
        private readonly ChessBoardView _boardView = new();
        private readonly Label _plyLbl = new() { FontAttributes = FontAttributes.Bold, VerticalOptions = LayoutOptions.Center };
        private int _ply;

        public EcoLineDetailPage(
            AppStateService state,
            MauiSoundService sound,
            ChessAiEngine engine,
            MauiVoiceCoachService voice,
            EcoOpeningLine line)
        {
            _state = state;
            _line = line;
            _voice = voice;

            LotusPalette p = state.Palette;
            Localization.AppStrings s = state.Strings;
            bool isAr = state.IsArabic;

            BackgroundColor = p.Bg;
            Title = $"{line.Eco} • {line.Name(isAr)}";
            FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
            SafeAreaEdges = SafeAreaEdges.All;

            _ply = line.MovesUci.Count;
            _boardView.Orientation = line.PlayerSide;
            _boardView.BoardTheme = state.BoardTheme;
            _boardView.PieceStyle = state.PieceStyle;
            _boardView.ShowCoordinates = state.ShowCoordinates;
            _boardView.ReduceMotion = state.ReduceMotion;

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

            _plyLbl.FontSize = LotusUi.Fs(state, 13.5);
            _plyLbl.TextColor = p.Text;
            var navRow = new HorizontalStackLayout
            {
                Spacing = 10,
                HorizontalOptions = LayoutOptions.Center,
                Children =
                {
                    StepBtn("«", () => SetPly(0), p),
                    StepBtn("‹", () => SetPly(_ply - 1), p),
                    _plyLbl,
                    StepBtn("›", () => SetPly(_ply + 1), p),
                    StepBtn("»", () => SetPly(line.MovesUci.Count), p),
                },
            };

            var boardPane = new VerticalStackLayout { Spacing = 10, HorizontalOptions = LayoutOptions.Center, Children = { boardFrame, navRow } };

            var sidePanel = new VerticalStackLayout
            {
                Spacing = 12,
                Children =
                {
                    new Border
                    {
                        BackgroundColor = p.Surface,
                        Stroke = p.Border,
                        StrokeThickness = 1,
                        StrokeShape = new RoundRectangle { CornerRadius = 14 },
                        Padding = 12,
                        Content = new Label
                        {
                            Text = string.Join("  ", line.MovesSan),
                            FontSize = LotusUi.Fs(state, 14),
                            FontAttributes = FontAttributes.Bold,
                            TextColor = p.Sky,
                        },
                    },
                    LotusUi.BuildCoachBubble(p, isAr ? "الفكرة الاستراتيجية" : "Strategic Idea", line.Idea(isAr), badgeText: line.Eco, accent: p.Primary, state: state, voiceCoach: voice),
                },
            };

            if (!string.IsNullOrWhiteSpace(line.KeyTrap(isAr)))
            {
                sidePanel.Add(LotusUi.BuildCoachBubble(p, isAr ? "الفخ والانتباه الحرج" : "Critical Trap", line.KeyTrap(isAr), accent: p.Amber, state: state, voiceCoach: voice));
            }

            var noteLbl = new Label
            {
                FontSize = LotusUi.Fs(state, 13),
                TextColor = p.Text,
            };
            var noteCard = new Border
            {
                BackgroundColor = p.Primary.WithAlpha(0.10f),
                Stroke = p.Primary.WithAlpha(0.35f),
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 12 },
                Padding = new Thickness(12, 9),
                Content = noteLbl,
            };
            void RefreshNoteView()
            {
                string n = state.GetLineNote(line.Id);
                noteCard.IsVisible = !string.IsNullOrWhiteSpace(n);
                noteLbl.Text = $"📝 {n}";
            }
            RefreshNoteView();

            var noteBtn = new Button
            {
                Text = $"📝 {s.PersonalNoteCta}",
                FontSize = LotusUi.Fs(state, 13.5),
                BackgroundColor = p.SurfaceElevated,
                TextColor = p.Primary,
                BorderColor = p.Primary.WithAlpha(0.45f),
                BorderWidth = 1,
                CornerRadius = 12,
                HeightRequest = 42,
            };
            noteBtn.Clicked += async (_, _) =>
            {
                try
                {
                    string existing = state.GetLineNote(line.Id);
                    string? edited = await DisplayPromptAsync(
                        s.PersonalNoteCta,
                        s.PersonalNotePlaceholder,
                        accept: s.Confirm,
                        cancel: s.Cancel,
                        initialValue: existing);
                    if (edited is not null)
                    {
                        state.SetLineNote(line.Id, edited);
                        RefreshNoteView();
                    }
                }
                catch { }
            };

            sidePanel.Add(noteCard);
            sidePanel.Add(noteBtn);

            sidePanel.Add(LotusUi.GradientButton(isAr ? "تدرّب على هذا الخط" : "Drill This Line", p, async () =>
            {
                await Navigation.PushAsync(OpeningDrillPage.ForEcoLine(state, sound, line, engine, voice));
            }, height: 48, fontSize: LotusUi.Fs(state, 14.5)));

            sidePanel.Add(LotusUi.GradientButton(s.PlayoutCta, p, async () =>
            {
                ChessPosition endPos = ComputePositionAtPly(line.MovesUci.Count);
                await Navigation.PushAsync(new PlayoutPage(state, engine, sound, endPos.ToFen(), line.PlayerSide, line.Name(isAr), voiceCoach: voice));
            }, height: 44, fontSize: LotusUi.Fs(state, 14)));

            if (line.IsCustom)
            {
                var delBtn = new Button
                {
                    Text = isAr ? "حذف الخط المخصّص" : "Delete Custom Line",
                    FontSize = LotusUi.Fs(state, 13.5),
                    BackgroundColor = p.Coral.WithAlpha(0.14f),
                    TextColor = p.Coral,
                    BorderColor = p.Coral.WithAlpha(0.55f),
                    BorderWidth = 1,
                    CornerRadius = 12,
                };
                delBtn.Clicked += async (_, _) =>
                {
                    state.DeleteCustomEcoLine(line.Id);
                    await Navigation.PopAsync();
                };
                sidePanel.Add(delBtn);
            }

            Content = LotusUi.BuildResponsiveBoardShell(boardPane, new ScrollView { Content = sidePanel }, _boardView);
            SetPly(_ply);
        }

        private Border StepBtn(string text, Action onTap, LotusPalette p)
        {
            var b = new Border
            {
                WidthRequest = 42,
                HeightRequest = 38,
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 10 },
                Content = new Label
                {
                    Text = text,
                    FontSize = LotusUi.Fs(_state, 16),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = p.Text,
                    HorizontalTextAlignment = TextAlignment.Center,
                    VerticalTextAlignment = TextAlignment.Center,
                },
            };
            MotionKit.AttachSpringPress(b, _state, onTap);
            return b;
        }

        protected override void OnDisappearing()
        {
            base.OnDisappearing();
            _voice?.Stop();
        }

        private ChessPosition ComputePositionAtPly(int targetPly)
        {
            ChessPosition pos = ChessPosition.Initial();
            int limit = Math.Clamp(targetPly, 0, _line.MovesUci.Count);
            for (int i = 0; i < limit; i++)
            {
                if (ChessMove.TryParseUci(_line.MovesUci[i], out ChessMove mv) && pos.IsLegal(mv))
                    pos = pos.PlayUnchecked(mv);
            }
            return pos;
        }

        private void SetPly(int targetPly)
        {
            _ply = Math.Clamp(targetPly, 0, _line.MovesUci.Count);
            ChessPosition pos = ChessPosition.Initial();
            ChessMove? last = null;
            for (int i = 0; i < _ply; i++)
            {
                if (ChessMove.TryParseUci(_line.MovesUci[i], out ChessMove mv) && pos.IsLegal(mv))
                {
                    pos = pos.PlayUnchecked(mv);
                    last = mv;
                }
            }
            _boardView.Position = pos;
            _boardView.LastMove = last;
            _plyLbl.Text = $"{_ply} / {_line.MovesUci.Count}";
        }
    }

    private sealed class CustomOpeningCreatorPage : ContentPage
    {
        private readonly AppStateService _state;
        private readonly MauiSoundService _sound;
        private readonly ChessBoardView _boardView = new() { AllowBothSides = true, HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center };
        private readonly List<(string Uci, string San, ChessPosition PosAfter)> _moves = [];
        private readonly Label _movesLbl = new();
        private readonly Entry _nameEntry = new();
        private readonly Entry _ideaEntry = new();
        private Side _playerSide = Side.White;
        private readonly Button _sideBtn = new();

        public CustomOpeningCreatorPage(AppStateService state, MauiSoundService sound)
        {
            _state = state;
            _sound = sound;

            LotusPalette p = state.Palette;
            Localization.AppStrings s = state.Strings;
            bool isAr = state.IsArabic;

            BackgroundColor = p.Bg;
            Title = s.CreateCustomLineCta;
            FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
            SafeAreaEdges = SafeAreaEdges.All;

            _boardView.BoardTheme = state.BoardTheme;
            _boardView.PieceStyle = state.PieceStyle;
            _boardView.ShowCoordinates = state.ShowCoordinates;
            _boardView.ReduceMotion = state.ReduceMotion;
            _boardView.Position = ChessPosition.Initial();
            _boardView.MovePlayed += OnRecordMove;

            _movesLbl.FontSize = LotusUi.Fs(state, 13.5);
            _movesLbl.TextColor = p.Sky;
            _nameEntry.Placeholder = isAr ? "اسم الخط (مثال: تفريعي في الإيطالي)" : "Line Name (e.g., My Italian Gambit)";
            _nameEntry.TextColor = p.Text;
            _nameEntry.PlaceholderColor = p.TextMuted;
            _nameEntry.FontSize = LotusUi.Fs(state, 14);
            _ideaEntry.Placeholder = isAr ? "الفكرة أو الهدف (اختياري)" : "Strategic idea (optional)";
            _ideaEntry.TextColor = p.Text;
            _ideaEntry.PlaceholderColor = p.TextMuted;
            _ideaEntry.FontSize = LotusUi.Fs(state, 13.5);

            _sideBtn.FontSize = LotusUi.Fs(state, 13.5);
            _sideBtn.CornerRadius = 10;
            _sideBtn.BackgroundColor = p.SurfaceElevated;
            _sideBtn.TextColor = p.Text;
            _sideBtn.Clicked += (_, _) =>
            {
                _playerSide = _playerSide.Opposite();
                _boardView.Orientation = _playerSide;
                RefreshUi();
            };

            var undoBtn = new Button
            {
                Text = s.Undo,
                FontSize = LotusUi.Fs(state, 13.5),
                CornerRadius = 10,
                BackgroundColor = p.SurfaceElevated,
                TextColor = p.Text,
            };
            undoBtn.Clicked += (_, _) =>
            {
                if (_moves.Count == 0) return;
                _moves.RemoveAt(_moves.Count - 1);
                RefreshUi();
            };

            var btnsRow = new Grid { ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)], ColumnSpacing = 8 };
            btnsRow.Add(_sideBtn, 0, 0);
            btnsRow.Add(undoBtn, 1, 0);

            var saveBtn = LotusUi.GradientButton(s.Done, p, async () =>
            {
                if (_moves.Count == 0)
                {
                    await DisplayAlertAsync(s.CreateCustomLineCta, isAr ? "العب نقلة واحدة على الأقل على الرقعة أولاً." : "Play at least one move on the board first.", s.Done);
                    return;
                }

                string nm = string.IsNullOrWhiteSpace(_nameEntry.Text)
                    ? (isAr ? $"خط مخصّص ({DateTime.Now:HH:mm})" : $"Custom Line ({DateTime.Now:HH:mm})")
                    : _nameEntry.Text.Trim();
                string idea = string.IsNullOrWhiteSpace(_ideaEntry.Text)
                    ? (isAr ? "خط افتتاحي مخصّص في ترسانتك الشخصية." : "Personal custom opening repertoire line.")
                    : _ideaEntry.Text.Trim();

                var custom = new EcoOpeningLine(
                    Id: $"custom_{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}",
                    Eco: "CUST",
                    NameAr: nm,
                    NameEn: nm,
                    PlayerSide: _playerSide,
                    Category: "custom",
                    MovesUci: _moves.Select(m => m.Uci).ToArray(),
                    MovesSan: _moves.Select(m => m.San).ToArray(),
                    IdeaAr: idea,
                    IdeaEn: idea,
                    KeyTrapAr: string.Empty,
                    KeyTrapEn: string.Empty,
                    Difficulty: 2,
                    IsCustom: true);

                _state.AddCustomEcoLine(custom);
                await Navigation.PopAsync();
            }, height: 48, fontSize: LotusUi.Fs(state, 14.5));

            var sideStack = new VerticalStackLayout
            {
                Spacing = 12,
                Children =
                {
                    new Label
                    {
                        Text = isAr ? "حرّك القطع على الرقعة لتسجيل تفريعك الخاص:" : "Play moves on the board to record your custom repertoire line:",
                        FontSize = LotusUi.Fs(state, 14),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = p.Text,
                    },
                    _movesLbl,
                    btnsRow,
                    _nameEntry,
                    _ideaEntry,
                    saveBtn,
                },
            };

            Content = LotusUi.BuildResponsiveBoardShell(_boardView, new ScrollView { Content = sideStack }, _boardView);
            RefreshUi();
        }

        private void OnRecordMove(object? sender, ChessMove move)
        {
            ChessPosition cur = _moves.Count == 0 ? ChessPosition.Initial() : _moves[^1].PosAfter;
            if (!cur.IsLegal(move)) return;

            string san = cur.ToSan(move);
            ChessPosition next = cur.PlayUnchecked(move);
            _moves.Add((move.Uci, san, next));
            _sound.Play(next.IsInCheck(next.SideToMove) ? SoundType.Check : SoundType.Move);
            RefreshUi();
        }

        private void RefreshUi()
        {
            bool isAr = _state.IsArabic;
            _boardView.Position = _moves.Count == 0 ? ChessPosition.Initial() : _moves[^1].PosAfter;
            _sideBtn.Text = _playerSide == Side.White
                ? (isAr ? "تدرّب بـ: الأبيض" : "Side: White")
                : (isAr ? "تدرّب بـ: الأسود" : "Side: Black");
            _movesLbl.Text = _moves.Count == 0
                ? (isAr ? "النقلات المسجّلة: (لا يوجد بعد)" : "Recorded moves: (none yet)")
                : string.Join("  ", _moves.Select((m, idx) => idx % 2 == 0 ? $"{(idx / 2) + 1}.{m.San}" : m.San));
        }
    }
}
