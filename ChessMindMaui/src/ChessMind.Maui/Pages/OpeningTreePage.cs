using ChessMind.Core.Chess;
using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Controls;
using ChessMind.Maui.Models;
using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Pages;

/// <summary>
/// Interactive ECO + Repertoire + Personal Online Stats Opening Tree Explorer.
/// Tap branches or play directly on the board to drill into sub-variations, view win/draw/loss %,
/// and launch Coach Playout from any reached position.
/// </summary>
public sealed class OpeningTreePage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ChessAiEngine _engine;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService _voice;

    private readonly List<string> _playedUci = [];
    private readonly List<string> _playedSan = [];
    private ChessPosition _pos = ChessPosition.Initial();
    private ChessMove? _lastMove;
    private bool _subscribed;

    private readonly ChessBoardView _boardView = new()
    {
        AllowBothSides = true,
        HorizontalOptions = LayoutOptions.Center,
        VerticalOptions = LayoutOptions.Center,
    };
    private readonly Border _boardFrame = new() { StrokeThickness = 1, StrokeShape = new RoundRectangle { CornerRadius = 16 }, Padding = 6, HorizontalOptions = LayoutOptions.Center };
    private readonly ContentView _materialStripHost = new();
    private readonly Label _matchedOpeningLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _breadcrumbsLbl = new();
    private readonly VerticalStackLayout _branchesHost = new() { Spacing = 8 };
    private readonly Button _undoBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 9) };
    private readonly Button _resetBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 9) };
    private readonly Button _playoutBtn = new() { CornerRadius = 12, Padding = new Thickness(12, 9) };

    public OpeningTreePage(
        AppStateService state,
        ChessAiEngine engine,
        MauiSoundService sound,
        MauiVoiceCoachService voice)
    {
        _state = state;
        _engine = engine;
        _sound = sound;
        _voice = voice;

        SafeAreaEdges = SafeAreaEdges.All;
        _boardFrame.Content = _boardView;
        _boardView.MovePlayed += OnBoardMovePlayed;

        _undoBtn.Clicked += (_, _) => UndoMove();
        _resetBtn.Clicked += (_, _) => ResetTree();
        _playoutBtn.Clicked += async (_, _) =>
        {
            try
            {
                await Navigation.PushAsync(new PlayoutPage(
                    _state,
                    _engine,
                    _sound,
                    _pos.ToFen(),
                    _pos.SideToMove,
                    _matchedOpeningLbl.Text,
                    voiceCoach: _voice));
            }
            catch { }
        };

        ToolbarItems.Add(new ToolbarItem
        {
            Text = state.Strings.Flip,
            Command = new Command(() =>
            {
                _boardView.Orientation = _boardView.Orientation.Opposite();
                RefreshTree();
            }),
        });

        var boardPane = new VerticalStackLayout
        {
            Spacing = 10,
            HorizontalOptions = LayoutOptions.Center,
            Children = { _boardFrame, _materialStripHost },
        };

        var headerCard = new Border
        {
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = new Thickness(14, 11),
            Content = new VerticalStackLayout
            {
                Spacing = 4,
                Children = { _matchedOpeningLbl, _breadcrumbsLbl },
            },
        };
        headerCard.SetBinding(Border.BackgroundColorProperty, new Binding(nameof(BackgroundColor), source: _boardFrame));
        headerCard.SetBinding(Border.StrokeProperty, new Binding(nameof(Border.Stroke), source: _boardFrame));

        var actionsGrid = new Grid
        {
            ColumnDefinitions =
            [
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
                new ColumnDefinition(GridLength.Star),
            ],
            ColumnSpacing = 8,
        };
        actionsGrid.Add(_undoBtn, 0, 0);
        actionsGrid.Add(_resetBtn, 1, 0);
        actionsGrid.Add(_playoutBtn, 2, 0);

        var sidePanel = new VerticalStackLayout
        {
            Spacing = 12,
            Children = { headerCard, actionsGrid, _branchesHost },
        };

        Content = LotusUi.BuildResponsiveBoardShell(boardPane, new ScrollView { Content = sidePanel }, _boardView);
        ApplyTheme();
        RefreshTree();
    }

    private void ApplyTheme()
    {
        LotusPalette p = _state.Palette;
        Localization.AppStrings s = _state.Strings;
        bool isAr = _state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.OpeningTreeTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        _boardFrame.BackgroundColor = p.Surface;
        _boardFrame.Stroke = p.Border;

        _boardView.BoardTheme = _state.BoardTheme;
        _boardView.PieceStyle = _state.PieceStyle;
        _boardView.ShowCoordinates = _state.ShowCoordinates;
        _boardView.ReduceMotion = _state.ReduceMotion;

        _matchedOpeningLbl.FontSize = LotusUi.Fs(_state, 15.5);
        _matchedOpeningLbl.TextColor = p.Primary;
        _breadcrumbsLbl.FontSize = LotusUi.Fs(_state, 13.5);
        _breadcrumbsLbl.TextColor = p.TextMuted;

        _undoBtn.Text = isAr ? "تراجع" : "Undo";
        _undoBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _undoBtn.BackgroundColor = p.SurfaceElevated;
        _undoBtn.TextColor = p.Text;
        _undoBtn.BorderColor = p.Border;
        _undoBtn.BorderWidth = 1;

        _resetBtn.Text = s.RestartDrill;
        _resetBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _resetBtn.BackgroundColor = p.SurfaceElevated;
        _resetBtn.TextColor = p.Text;
        _resetBtn.BorderColor = p.Border;
        _resetBtn.BorderWidth = 1;

        _playoutBtn.Text = s.PlayoutCta;
        _playoutBtn.FontSize = LotusUi.Fs(_state, 13.5);
        _playoutBtn.FontAttributes = FontAttributes.Bold;
        _playoutBtn.BackgroundColor = p.Primary;
        _playoutBtn.TextColor = p.OnPrimary;
    }

    private void OnBoardMovePlayed(object? sender, ChessMove move)
    {
        try
        {
            if (!_pos.IsLegal(move)) return;
            ApplyMove(move);
        }
        catch { }
    }

    private void ApplyMove(ChessMove move)
    {
        ChessMove norm = _pos.NormalizeMove(move);
        string san = _pos.ToSan(norm);
        bool isCap = _pos.PieceAt(norm.To) is not null;
        _pos = _pos.PlayUnchecked(norm);
        _lastMove = norm;
        _playedUci.Add(norm.Uci);
        _playedSan.Add(san);
        _sound.Play(_pos.IsCheck ? SoundType.Check : (isCap ? SoundType.Capture : SoundType.Move));
        RefreshTree();
    }

    private void UndoMove()
    {
        if (_playedUci.Count == 0) return;
        _playedUci.RemoveAt(_playedUci.Count - 1);
        _playedSan.RemoveAt(_playedSan.Count - 1);
        RebuildPositionFromHistory();
        RefreshTree();
    }

    private void ResetTree()
    {
        _playedUci.Clear();
        _playedSan.Clear();
        RebuildPositionFromHistory();
        RefreshTree();
    }

    private void RebuildPositionFromHistory()
    {
        _pos = ChessPosition.Initial();
        _lastMove = null;
        foreach (string uci in _playedUci)
        {
            if (ChessMove.TryParseUci(uci, out ChessMove mv) && _pos.IsLegal(mv))
            {
                _lastMove = mv;
                _pos = _pos.PlayUnchecked(mv);
            }
        }
    }

    private void RefreshTree()
    {
        LotusPalette p = _state.Palette;
        bool isAr = _state.IsArabic;

        _boardView.Position = _pos;
        _boardView.LastMove = _lastMove;
        _materialStripHost.Content = LotusUi.BuildMaterialStrip(_pos, _boardView.Orientation, p, _state);

        OpeningTreeSnapshot snap = OpeningTreeService.InspectPosition(
            _playedUci,
            _state.CustomEcoLines,
            _state.MasteredOpeningLineIds,
            _state.CachedOnlineGames,
            _state.ActiveOnlineUsername);

        string matchedName = isAr
            ? (snap.MatchedNameAr ?? "وضع البداية / استكشاف حر")
            : (snap.MatchedNameEn ?? "Starting Position / Free Explore");
        _matchedOpeningLbl.Text = string.IsNullOrEmpty(snap.MatchedEco)
            ? matchedName
            : $"{snap.MatchedEco} • {matchedName}";

        if (_playedSan.Count == 0)
        {
            _breadcrumbsLbl.Text = isAr ? "العب نقلة على الرقعة أو اختر فرعاً من الشجرة بالأسفل." : "Play on the board or tap a continuation below.";
        }
        else
        {
            List<string> formatted = [];
            for (int i = 0; i < _playedSan.Count; i++)
                formatted.Add(i % 2 == 0 ? $"{(i / 2) + 1}.{_playedSan[i]}" : _playedSan[i]);
            _breadcrumbsLbl.Text = string.Join(" ", formatted);
        }

        List<BoardArrow> arrows = [];
        for (int i = 0; i < Math.Min(3, snap.Branches.Count); i++)
        {
            if (ChessMove.TryParseUci(snap.Branches[i].Uci, out ChessMove bm))
                arrows.Add(new BoardArrow(bm.From, bm.To, i == 0 ? p.Emerald : p.Sky));
        }
        _boardView.Arrows = arrows;

        _branchesHost.Clear();
        if (snap.Branches.Count == 0)
        {
            _branchesHost.Add(new Border
            {
                BackgroundColor = p.Surface,
                Stroke = p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = 14,
                Content = new Label
                {
                    Text = isAr
                        ? "نهاية تفريعات الشجرة المسجلة هنا — يمكنك إكمال اللعب أو التراجع لنقلة سابقة."
                        : "End of cataloged opening theory here — play out vs Coach or step back.",
                    FontSize = LotusUi.Fs(_state, 13.5),
                    TextColor = p.TextMuted,
                },
            });
            return;
        }

        foreach (OpeningTreeBranch b in snap.Branches.Take(16))
        {
            string title = isAr ? b.OpeningNameAr : b.OpeningNameEn;
            string statsLine = b.UserGames > 0
                ? (isAr
                    ? $"{b.SubtreeLineCount} خطوط • مبارياتك: {b.UserGames} ({b.UserWinRatePct:F0}% فوز)"
                    : $"{b.SubtreeLineCount} lines • Your games: {b.UserGames} ({b.UserWinRatePct:F0}% WR)")
                : (b.GlobalGames > 0
                    ? (isAr
                        ? $"{b.GlobalGames:N0} دور • متوسط {b.GlobalAvgElo} • {b.GlobalWhitePct:F0}% / {b.GlobalDrawPct:F0}% / {b.GlobalBlackPct:F0}%"
                        : $"{b.GlobalGames:N0} games • ~{b.GlobalAvgElo} Elo • {b.GlobalWhitePct:F0}% / {b.GlobalDrawPct:F0}% / {b.GlobalBlackPct:F0}%")
                    : (isAr
                        ? $"{b.SubtreeLineCount} تفريعاً في الموسوعة"
                        : $"{b.SubtreeLineCount} cataloged continuations"));

            Color badgeBg = b.IsMastered ? p.Emerald : (b.IsInRepertoire ? p.Primary : p.Sky);
            string badgeTxt = b.IsMastered ? "★" : (b.IsInRepertoire ? "ECO+" : b.EcoCode);

            var row = new Grid
            {
                ColumnDefinitions =
                [
                    new ColumnDefinition(GridLength.Auto),
                    new ColumnDefinition(GridLength.Star),
                    new ColumnDefinition(GridLength.Auto),
                ],
                ColumnSpacing = 10,
            };

            row.Add(new Border
            {
                BackgroundColor = badgeBg.WithAlpha(0.18f),
                Stroke = badgeBg.WithAlpha(0.55f),
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 10 },
                Padding = new Thickness(10, 6),
                VerticalOptions = LayoutOptions.Center,
                Content = new Label
                {
                    Text = b.San,
                    FontSize = LotusUi.Fs(_state, 15),
                    FontAttributes = FontAttributes.Bold,
                    TextColor = badgeBg,
                },
            }, 0, 0);

            var centerStack = new VerticalStackLayout
            {
                Spacing = 3,
                VerticalOptions = LayoutOptions.Center,
                Children =
                {
                    new Label
                    {
                        Text = title,
                        FontSize = LotusUi.Fs(_state, 14),
                        FontAttributes = FontAttributes.Bold,
                        TextColor = p.Text,
                        LineBreakMode = LineBreakMode.TailTruncation,
                    },
                    new Label
                    {
                        Text = statsLine,
                        FontSize = LotusUi.Fs(_state, 12.5),
                        TextColor = b.UserGames > 0 ? (b.UserWinRatePct >= 50 ? p.Emerald : p.Coral) : p.TextMuted,
                        LineBreakMode = LineBreakMode.TailTruncation,
                    },
                },
            };

            if (b.GlobalGames > 0)
            {
                var wdlBar = new Grid
                {
                    HeightRequest = 5,
                    FlowDirection = FlowDirection.LeftToRight,
                    ColumnDefinitions =
                    [
                        new ColumnDefinition(new GridLength(Math.Max(1.0, b.GlobalWhitePct), GridUnitType.Star)),
                        new ColumnDefinition(new GridLength(Math.Max(1.0, b.GlobalDrawPct), GridUnitType.Star)),
                        new ColumnDefinition(new GridLength(Math.Max(1.0, b.GlobalBlackPct), GridUnitType.Star)),
                    ],
                };
                wdlBar.Add(new BoxView { Color = Color.FromArgb("#EFECE6") }, 0, 0);
                wdlBar.Add(new BoxView { Color = Color.FromArgb("#8E97A6") }, 1, 0);
                wdlBar.Add(new BoxView { Color = Color.FromArgb("#232936") }, 2, 0);
                centerStack.Add(new Border
                {
                    StrokeThickness = 0,
                    StrokeShape = new RoundRectangle { CornerRadius = 3 },
                    Content = wdlBar,
                });
            }

            row.Add(centerStack, 1, 0);

            if (!string.IsNullOrWhiteSpace(badgeTxt))
                row.Add(LotusUi.Pill(badgeTxt, badgeBg, fontSize: LotusUi.Fs(_state, 11.5)), 2, 0);

            var card = new Border
            {
                BackgroundColor = p.Surface,
                Stroke = b.IsInRepertoire ? p.Primary.WithAlpha(0.45f) : p.Border,
                StrokeThickness = 1,
                StrokeShape = new RoundRectangle { CornerRadius = 14 },
                Padding = new Thickness(12, 10),
                Content = row,
            };

            OpeningTreeBranch captured = b;
            MotionKit.AttachSpringPress(card, _state, () =>
            {
                if (ChessMove.TryParseUci(captured.Uci, out ChessMove mv) && _pos.IsLegal(mv))
                    ApplyMove(mv);
            });
            _branchesHost.Add(card);
        }
    }

    private void OnSettingsChanged()
    {
        MainThread.BeginInvokeOnMainThread(() =>
        {
            ApplyTheme();
            RefreshTree();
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
