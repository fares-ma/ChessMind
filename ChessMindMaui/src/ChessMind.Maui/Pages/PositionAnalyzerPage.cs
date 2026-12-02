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
/// Interactive Position &amp; FEN Sandbox: play legal moves freely for either side,
/// see instant Depth-6 Bitboard Engine eval + green best-move arrow + Lichess Cloud stats,
/// launch Coach Playout or ask the BYOK External AI Coach directly.
/// </summary>
public sealed class PositionAnalyzerPage : ContentPage
{
    private readonly AppStateService _state;
    private readonly ChessAiEngine _engine;
    private readonly LichessCloudService _cloud;
    private readonly ExternalAiCoachService _aiCoach;
    private readonly AiKeyVaultService _vault;
    private readonly MauiSoundService _sound;
    private readonly MauiVoiceCoachService? _voice;
    private readonly ChessMindApiClient? _api;

    private ChessPosition _pos = ChessPosition.Initial();
    private readonly Stack<(ChessPosition Pos, ChessMove? LastMove)> _history = new();
    private readonly List<string> _uciPath = [];
    private bool _trackingFromStart = true;
    private EngineEvaluation _latestEval = new(Centipawns: 20, Depth: 0);
    private CancellationTokenSource? _cts;

    private readonly ChessEvalBarView _evalBar = new() { WidthRequest = 24, VerticalOptions = LayoutOptions.Center };
    private readonly ChessBoardView _boardView = new() { AllowBothSides = true, VerticalOptions = LayoutOptions.Center };
    private readonly ContentView _materialStripHost = new();
    private readonly Entry _fenEntry = new();
    private readonly Label _evalBadgeLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Label _pvLbl = new();
    private readonly Border _coachHost = new() { StrokeThickness = 0, BackgroundColor = Colors.Transparent };
    private readonly Border _explorerCard = new() { IsVisible = false };
    private readonly Label _explorerLbl = new();
    private readonly Label _topLinesLbl = new() { FontAttributes = FontAttributes.Bold };
    private readonly Border _clubTabBtn = new();
    private readonly Border _mastersTabBtn = new();
    private bool _useMastersDb;

    public PositionAnalyzerPage(
        AppStateService state,
        ChessAiEngine engine,
        LichessCloudService cloud,
        ExternalAiCoachService aiCoach,
        AiKeyVaultService vault,
        MauiSoundService sound,
        string? initialFen = null,
        MauiVoiceCoachService? voiceCoach = null,
        ChessMindApiClient? apiClient = null)
    {
        _state = state;
        _engine = engine;
        _cloud = cloud;
        _aiCoach = aiCoach;
        _vault = vault;
        _sound = sound;
        _voice = voiceCoach;
        _api = apiClient;

        if (!string.IsNullOrWhiteSpace(initialFen))
        {
            try { _pos = ChessPosition.FromFen(initialFen); }
            catch { _pos = ChessPosition.Initial(); }
        }

        var p = state.Palette;
        var s = state.Strings;
        bool isAr = state.IsArabic;

        BackgroundColor = p.Bg;
        Title = s.PositionAnalyzerTitle;
        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        SafeAreaEdges = SafeAreaEdges.All;

        ToolbarItems.Add(new ToolbarItem
        {
            Text = s.Flip,
            Command = new Command(() => _boardView.Orientation = _boardView.Orientation.Opposite()),
        });

        _boardView.BoardTheme = state.BoardTheme;
        _boardView.PieceStyle = state.PieceStyle;
        _boardView.ShowCoordinates = state.ShowCoordinates;
        _boardView.ReduceMotion = state.ReduceMotion;
        _boardView.Position = _pos;
        _boardView.MovePlayed += OnBoardMovePlayed;

        var boardRow = new Grid
        {
            FlowDirection = FlowDirection.LeftToRight,
            ColumnDefinitions = [new ColumnDefinition(GridLength.Auto), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 8,
            HorizontalOptions = LayoutOptions.Center,
        };
        boardRow.Add(_evalBar, 0, 0);
        boardRow.Add(_boardView, 1, 0);
        _boardView.SizeChanged += (_, _) => _evalBar.HeightRequest = _boardView.HeightRequest;

        // Preset buttons
        var presetRow = new FlexLayout { Wrap = Microsoft.Maui.Layouts.FlexWrap.Wrap, Direction = Microsoft.Maui.Layouts.FlexDirection.Row };
        AddPreset(presetRow, isAr ? "البداية" : "Start", ChessPosition.InitialFen, p);
        AddPreset(presetRow, isAr ? "هجوم إيطالي" : "Italian Attack", "r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2P2N2/PP1P1PPP/RNBQ1RK1 b kq - 2 5", p);
        AddPreset(presetRow, isAr ? "شوكة وتكتيك" : "Tactical Fork", "r3k2r/pppq1ppp/2npbn2/4p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w kq - 2 7", p);
        AddPreset(presetRow, isAr ? "نهاية بيادق" : "Pawn Endgame", "4k3/8/4K3/4P3/8/8/8/8 w - - 0 1", p);

        var boardPane = new VerticalStackLayout
        {
            Spacing = 10,
            HorizontalOptions = LayoutOptions.Center,
            Children = { boardRow, _materialStripHost, presetRow },
        };

        // Right column: Eval metrics, FEN loader, Coach Bubble, Explorer, Actions
        _evalBadgeLbl.FontSize = LotusUi.Fs(state, 16);
        _evalBadgeLbl.TextColor = p.Primary;
        _pvLbl.FontSize = LotusUi.Fs(state, 13.5);
        _pvLbl.TextColor = p.TextMuted;
        _topLinesLbl.FontSize = LotusUi.Fs(state, 13);
        _topLinesLbl.TextColor = p.Sky;

        var evalCard = new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 14 },
            Padding = 12,
            Content = new VerticalStackLayout { Spacing = 5, Children = { _evalBadgeLbl, _topLinesLbl, _pvLbl } },
        };

        _fenEntry.Text = _pos.ToFen();
        _fenEntry.TextColor = p.Text;
        _fenEntry.FontSize = LotusUi.Fs(state, 13);
        _fenEntry.Placeholder = "FEN...";
        var loadFenBtn = SmallBtn(isAr ? "تحميل FEN" : "Load FEN", p.SurfaceElevated, p.Primary, p.Primary.WithAlpha(0.5f), () =>
        {
            try
            {
                LoadPosition(ChessPosition.FromFen(_fenEntry.Text ?? ChessPosition.InitialFen), clearHistory: true);
            }
            catch
            {
                _ = DisplayAlertAsync(s.PositionAnalyzerTitle, isAr ? "صيغة FEN غير صالحة." : "Invalid FEN string.", s.Done);
            }
        });
        var fenRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        fenRow.Add(new Border
        {
            BackgroundColor = p.Surface,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(10, 4),
            Content = _fenEntry,
        }, 0, 0);
        fenRow.Add(loadFenBtn, 1, 0);

        _explorerCard.BackgroundColor = p.Surface;
        _explorerCard.Stroke = p.Border;
        _explorerCard.StrokeThickness = 1;
        _explorerCard.StrokeShape = new RoundRectangle { CornerRadius = 12 };
        _explorerCard.Padding = new Thickness(12, 10);
        _explorerLbl.FontSize = LotusUi.Fs(state, 13);
        _explorerLbl.TextColor = p.TextMuted;

        ConfigureDbTab(_clubTabBtn, s.ClubDbTab, isSelected: !_useMastersDb, () =>
        {
            if (!_useMastersDb) return;
            _useMastersDb = false;
            UpdateDbTabsVisual();
            _ = EvaluateCurrentAsync();
        });
        ConfigureDbTab(_mastersTabBtn, s.MastersDbTab, isSelected: _useMastersDb, () =>
        {
            if (_useMastersDb) return;
            _useMastersDb = true;
            UpdateDbTabsVisual();
            _ = EvaluateCurrentAsync();
        });
        var dbTabs = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star)],
            ColumnSpacing = 6,
        };
        dbTabs.Add(_clubTabBtn, 0, 0);
        dbTabs.Add(_mastersTabBtn, 1, 0);
        _explorerCard.Content = new VerticalStackLayout { Spacing = 8, Children = { dbTabs, _explorerLbl } };

        var actionsRow = new Grid
        {
            ColumnDefinitions = [new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Star), new ColumnDefinition(GridLength.Auto)],
            ColumnSpacing = 8,
        };
        actionsRow.Add(LotusUi.GradientButton(s.AskAiCoachCta, p, OpenAiSheetAsync, height: 46, fontSize: LotusUi.Fs(state, 14)), 0, 0);
        actionsRow.Add(SmallBtn(s.PlayoutCta, p.Emerald.WithAlpha(0.16f), p.Emerald, p.Emerald.WithAlpha(0.55f), () =>
        {
            _ = Navigation.PushAsync(new PlayoutPage(_state, _engine, _sound, _pos.ToFen(), _pos.SideToMove, s.PlayoutTitle, voiceCoach: _voice, api: _api));
        }), 1, 0);
        actionsRow.Add(SmallBtn(isAr ? "تراجع" : "Undo", p.SurfaceElevated, p.Text, p.Border, UndoMove), 2, 0);

        var sideScroll = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Spacing = 12,
                Children = { evalCard, fenRow, _coachHost, _explorerCard, actionsRow },
            },
        };

        Content = LotusUi.BuildResponsiveBoardShell(boardPane, sideScroll, _boardView, sideExtraWidth: 36);
        _ = EvaluateCurrentAsync();
    }

    protected override void OnDisappearing()
    {
        _cts?.Cancel();
        base.OnDisappearing();
    }

    private void AddPreset(FlexLayout wrap, string label, string fen, LotusPalette p)
    {
        var chip = new Border
        {
            BackgroundColor = p.SurfaceElevated,
            Stroke = p.Border,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = new Thickness(12, 8),
            Margin = new Thickness(0, 0, 8, 8),
            Content = new Label { Text = label, FontSize = LotusUi.Fs(_state, 13), FontAttributes = FontAttributes.Bold, TextColor = p.Text },
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => LoadPosition(ChessPosition.FromFen(fen), clearHistory: true);
        chip.GestureRecognizers.Add(tap);
        wrap.Add(chip);
    }

    private Border SmallBtn(string text, Color bg, Color fg, Color stroke, Action onTap)
    {
        var b = new Border
        {
            BackgroundColor = bg,
            Stroke = stroke,
            StrokeThickness = 1,
            StrokeShape = new RoundRectangle { CornerRadius = 12 },
            Padding = new Thickness(14, 0),
            HeightRequest = 46,
            Content = new Label
            {
                Text = text,
                FontSize = LotusUi.Fs(_state, 13.5),
                FontAttributes = FontAttributes.Bold,
                TextColor = fg,
                VerticalTextAlignment = TextAlignment.Center,
                HorizontalTextAlignment = TextAlignment.Center,
            },
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        b.GestureRecognizers.Add(tap);
        return b;
    }

    private void OnBoardMovePlayed(object? sender, ChessMove move)
    {
        if (!_pos.IsLegal(move)) return;
        _history.Push((_pos, _boardView.LastMove));
        ChessMove norm = _pos.NormalizeMove(move);
        ChessPosition next = _pos.PlayUnchecked(norm);
        if (_trackingFromStart) _uciPath.Add(norm.Uci);
        _sound.Play(next.IsCheck ? SoundType.Check : (_pos.PieceAt(norm.To) is not null ? SoundType.Capture : SoundType.Move));
        _pos = next;
        _boardView.Position = _pos;
        _boardView.LastMove = norm;
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _fenEntry.Text = _pos.ToFen();
        _ = EvaluateCurrentAsync();
    }

    private void UndoMove()
    {
        if (_history.Count == 0) return;
        var (prev, last) = _history.Pop();
        if (_trackingFromStart && _uciPath.Count > 0) _uciPath.RemoveAt(_uciPath.Count - 1);
        _pos = prev;
        _boardView.Position = _pos;
        _boardView.LastMove = last;
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _fenEntry.Text = _pos.ToFen();
        _ = EvaluateCurrentAsync();
    }

    private void LoadPosition(ChessPosition next, bool clearHistory)
    {
        if (clearHistory)
        {
            _history.Clear();
            _uciPath.Clear();
            _trackingFromStart = next.ToFen() == ChessPosition.InitialFen;
        }
        _pos = next;
        _boardView.Position = next;
        _boardView.LastMove = null;
        _boardView.Arrows = Array.Empty<BoardArrow>();
        _fenEntry.Text = next.ToFen();
        _materialStripHost.Content = LotusUi.BuildMaterialStrip(_pos, _boardView.Orientation, _state.Palette, _state);
        _ = EvaluateCurrentAsync();
    }

    private async Task EvaluateCurrentAsync()
    {
        _materialStripHost.Content = LotusUi.BuildMaterialStrip(_pos, _boardView.Orientation, _state.Palette, _state);
        _cts?.Cancel();
        _cts?.Dispose();
        _cts = new CancellationTokenSource();
        CancellationToken ct = _cts.Token;

        string fen = _pos.ToFen();
        bool isAr = _state.IsArabic;
        var p = _state.Palette;

        _evalBadgeLbl.Text = isAr ? "جاري حساب المحرك السريع..." : "Analyzing with Bitboard Engine...";

        try
        {
            Task<EngineEvaluation> localTask = _api is { IsConfigured: true }
                ? _api.AnalyzePositionWithFallbackAsync(fen, _engine, serverDepth: 12, localDepth: 6, movetimeMs: 900, ct)
                : _engine.EvaluateAsync(fen, maxDepth: 6, timeBudgetMs: 420, ct);
            Task<IReadOnlyList<CandidateMoveLine>> multiPvTask = _engine.GetTopMovesAsync(fen, maxLines: 3, maxDepth: 4, timeBudgetMs: 360, ct);
            Task<OpeningExplorerResult?> expTask = _pos.FullMoveNumber <= 12
                ? (_useMastersDb
                    ? _cloud.GetMastersExplorerAsync(fen, ct)
                    : _cloud.GetOpeningExplorerAsync(fen, _state.TrainingPlan.EffectiveElo, ct))
                : Task.FromResult<OpeningExplorerResult?>(null);
            Task<TablebaseResult?> tbTask = LichessCloudService.CountFenPieces(fen) <= 7
                ? (_api is { IsConfigured: true }
                    ? _api.ProbeSyzygyWithFallbackAsync(fen, _cloud, ct)
                    : _cloud.GetTablebaseAsync(fen, ct))
                : Task.FromResult<TablebaseResult?>(null);

            await Task.WhenAll(localTask, multiPvTask, expTask, tbTask).ConfigureAwait(false);
            if (ct.IsCancellationRequested) return;

            EngineEvaluation eval = localTask.Result;
            IReadOnlyList<CandidateMoveLine> topLines = multiPvTask.Result;
            OpeningExplorerResult? exp = expTask.Result;
            TablebaseResult? tb = tbTask.Result;
            _latestEval = eval;

            MainThread.BeginInvokeOnMainThread(() =>
            {
                if (ct.IsCancellationRequested) return;
                _evalBar.Centipawns = eval.Centipawns;
                _evalBar.MateIn = eval.MateIn;

                string evalStr = eval.MateIn is { } m
                    ? (m > 0 ? $"#M{m}" : $"-#M{Math.Abs(m)}")
                    : $"{(eval.Centipawns ?? 0) / 100.0:+0.0;-0.0;0.0}";

                string bestSan = !string.IsNullOrWhiteSpace(eval.BestMoveUci) &&
                                 ChessMove.TryParseUci(eval.BestMoveUci, out ChessMove bm) &&
                                 _pos.IsLegal(bm)
                    ? _pos.ToSan(bm)
                    : (eval.BestMoveUci ?? "—");

                _evalBadgeLbl.Text = isAr
                    ? $"التقييم: {evalStr} (عمق {eval.Depth}) • الأفضل: {bestSan}"
                    : $"Eval: {evalStr} (Depth {eval.Depth}) • Best: {bestSan}";

                _topLinesLbl.Text = topLines.Count > 0
                    ? $"{_state.Strings.TopLinesHeader}: " + string.Join("  •  ", topLines.Select((line, idx) =>
                    {
                        string sc = line.MateIn is { } lm ? $"#M{lm}" : $"{(line.Centipawns ?? 0) / 100.0:+0.0;-0.0;0.0}";
                        return $"#{idx + 1} {line.San} ({sc})";
                    }))
                    : string.Empty;

                _pvLbl.Text = eval.PrincipalVariation.Count > 0
                    ? $"PV: {string.Join(" ", eval.PrincipalVariation.Take(5))}"
                    : string.Empty;

                var arrows = new List<BoardArrow>();
                Color[] lineColors = [p.Emerald, p.Sky, p.Primary];
                for (int i = 0; i < Math.Min(3, topLines.Count); i++)
                {
                    if (ChessMove.TryParseUci(topLines[i].Uci, out ChessMove cm))
                        arrows.Add(new BoardArrow(cm.From, cm.To, lineColors[i]));
                }
                if (arrows.Count == 0 && ChessMove.TryParseUci(eval.BestMoveUci ?? string.Empty, out ChessMove arrowMove))
                    arrows.Add(new BoardArrow(arrowMove.From, arrowMove.To, p.Emerald));
                _boardView.Arrows = arrows;

                string turnText = _pos.SideToMove == Side.White
                    ? (isAr ? "الدور للأبيض" : "White to move")
                    : (isAr ? "الدور للأسود" : "Black to move");

                _coachHost.Content = LotusUi.BuildCoachBubble(
                    p,
                    $"{turnText} • {bestSan}",
                    isAr
                        ? $"يقترح المحرك {bestSan} ({_engine.LastSearchNodes:N0} عقدة في {_engine.LastSearchElapsedMs} ms). اضغط «اسأل المدرب AI» لشرح الخطة بالكامل."
                        : $"Bitboard engine suggests {bestSan} ({_engine.LastSearchNodes:N0} nodes in {_engine.LastSearchElapsedMs} ms). Tap Ask AI Coach for deeper strategic guidance.",
                    badgeText: evalStr,
                    accent: p.Primary,
                    state: _state,
                    voiceCoach: _voice);

                if (tb is not null)
                {
                    string topTb = string.Join(" • ", tb.Moves.Take(3).Select(x => $"{x.San} ({x.Category})"));
                    string dtzTxt = tb.Dtz is { } d ? $" DTZ {Math.Abs(d)}" : "";
                    _explorerLbl.Text = $"{_state.Strings.SyzygyExactLabel}: {tb.Category}{dtzTxt} — {topTb}";
                    _explorerCard.IsVisible = true;
                }
                else if (exp is { TotalGames: > 0 })
                {
                    string topMoves = string.Join(" • ", exp.TopMoves.Take(3).Select(x => $"{x.San} ({x.WhitePct}%/{x.DrawPct}%/{x.BlackPct}%)"));
                    _explorerLbl.Text = $"{exp.OpeningName ?? "Explorer"} ({exp.TotalGames:N0}): {topMoves}";
                    _explorerCard.IsVisible = true;
                }
                else
                {
                    OpeningPositionStats? offStats = _trackingFromStart
                        ? OpeningStatsDatabase.Instance.StatsForPrefix(_uciPath)
                        : null;
                    if (offStats is { TotalGames: > 0 })
                    {
                        string topMoves = string.Join(" • ", offStats.Moves.Take(3).Select(x => $"{x.San} ({x.WhitePct:F0}%/{x.DrawPct:F0}%/{x.BlackPct:F0}%)"));
                        EcoOpeningLine? hit = _trackingFromStart ? EcoDatabase.Instance.IdentifyOpening(_uciPath, _state.CustomEcoLines) : null;
                        string prefix = hit is not null ? $"{hit.Eco} {hit.Name(isAr)}" : (isAr ? "قاعدة أوفلاين" : "Offline DB");
                        _explorerLbl.Text = $"{prefix} ({offStats.TotalGames:N0}): {topMoves}";
                        _explorerCard.IsVisible = true;
                    }
                    else
                    {
                        IReadOnlyList<BookMoveOption> bookMoves = OpeningBook.GetBookMoves(fen);
                        if (bookMoves.Count > 0)
                        {
                            string topBook = string.Join(" • ", bookMoves.Take(3).Select(b =>
                                ChessMove.TryParseUci(b.Uci, out ChessMove bm) && _pos.IsLegal(bm) ? _pos.ToSan(bm) : b.Uci));
                            _explorerLbl.Text = isAr ? $"كتاب الافتتاحيات: {topBook}" : $"Opening Book: {topBook}";
                            _explorerCard.IsVisible = true;
                        }
                        else
                        {
                            _explorerCard.IsVisible = false;
                        }
                    }
                }
            });
        }
        catch (OperationCanceledException) { }
    }

    private void ConfigureDbTab(Border tab, string text, bool isSelected, Action onTap)
    {
        var p = _state.Palette;
        tab.StrokeThickness = 1;
        tab.StrokeShape = new RoundRectangle { CornerRadius = 10 };
        tab.Padding = new Thickness(8, 6);
        tab.BackgroundColor = isSelected ? p.Primary.WithAlpha(0.18f) : p.SurfaceElevated;
        tab.Stroke = isSelected ? p.Primary : p.Border;
        tab.Content = new Label
        {
            Text = text,
            FontSize = LotusUi.Fs(_state, 12.5),
            FontAttributes = isSelected ? FontAttributes.Bold : FontAttributes.None,
            TextColor = isSelected ? p.Primary : p.TextMuted,
            HorizontalTextAlignment = TextAlignment.Center,
        };
        var tap = new TapGestureRecognizer();
        tap.Tapped += (_, _) => onTap();
        tab.GestureRecognizers.Add(tap);
    }

    private void UpdateDbTabsVisual()
    {
        var p = _state.Palette;
        ApplyTabStyle(_clubTabBtn, !_useMastersDb, p);
        ApplyTabStyle(_mastersTabBtn, _useMastersDb, p);
    }

    private static void ApplyTabStyle(Border tab, bool active, LotusPalette p)
    {
        tab.BackgroundColor = active ? p.Primary.WithAlpha(0.18f) : p.SurfaceElevated;
        tab.Stroke = active ? p.Primary : p.Border;
        if (tab.Content is Label lbl)
        {
            lbl.FontAttributes = active ? FontAttributes.Bold : FontAttributes.None;
            lbl.TextColor = active ? p.Primary : p.TextMuted;
        }
    }

    private async Task OpenAiSheetAsync()
    {
        bool isAr = _state.IsArabic;
        string evalStr = _latestEval.MateIn is { } m
            ? $"Mate in {m}"
            : $"{(_latestEval.Centipawns ?? 0) / 100.0:+0.0;-0.0;0.0}";
        string bestSan = !string.IsNullOrWhiteSpace(_latestEval.BestMoveUci) &&
                         ChessMove.TryParseUci(_latestEval.BestMoveUci, out ChessMove bm) &&
                         _pos.IsLegal(bm)
            ? _pos.ToSan(bm)
            : (_latestEval.BestMoveUci ?? "?");

        var ctx = new AiCoachPositionContext(
            Fen: _pos.ToFen(),
            BestMoveSan: bestSan,
            EvaluationText: evalStr,
            PvMoves: _latestEval.PrincipalVariation,
            OfflineSummary: _pvLbl.Text,
            IsArabic: isAr);

        await Navigation.PushAsync(new AiCoachSheetPage(
            _state,
            _aiCoach,
            _vault,
            ctx,
            isAr ? $"تحليل الوضعية • {bestSan}" : $"Position Advice • {bestSan}",
            _voice));
    }
}
