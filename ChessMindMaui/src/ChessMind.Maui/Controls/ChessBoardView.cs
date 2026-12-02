using ChessMind.Core.Chess;
using ChessMind.Maui.Models;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;
using Microsoft.Maui.Graphics;
using Microsoft.Maui.Layouts;

namespace ChessMind.Maui.Controls;

/// <summary>
/// Hardware-accelerated 3-layer chessboard control:
/// Layer 0: BoardSurfaceDrawable (squares + highlights + legal dots)
/// Layer 1: Pooled Image sprites for crisp SVG/PNG pieces (0 canvas tessellation + 60fps GPU drag)
/// Layer 2: BoardOverlayDrawable (arrows + circles + Lotus move badges) + touch handler
/// </summary>
public sealed class ChessBoardView : ContentView
{
    private const float DragThresholdDip = 6f;

    private static readonly Dictionary<(bool UseChessnut, Side Side, PieceRole Role), ImageSource> PieceSourceCache = new();

    public static ImageSource GetPieceImageSource(Piece piece, PieceStyleOption style)
    {
        bool useChessnut = style is PieceStyleOption.Chessnut or PieceStyleOption.NeoModern;
        var key = (useChessnut, piece.Side, piece.Role);
        if (!PieceSourceCache.TryGetValue(key, out var src))
        {
            string setPrefix = useChessnut ? "piece_chessnut" : "piece_staunton";
            char sideCh = piece.Side == Side.White ? 'w' : 'b';
            char roleCh = piece.Role switch
            {
                PieceRole.King => 'k',
                PieceRole.Queen => 'q',
                PieceRole.Rook => 'r',
                PieceRole.Bishop => 'b',
                PieceRole.Knight => 'n',
                PieceRole.Pawn => 'p',
                _ => 'p',
            };
            src = ImageSource.FromFile($"{setPrefix}_{sideCh}{roleCh}.png");
            PieceSourceCache[key] = src;
        }
        return src;
    }

    public static readonly BindableProperty PositionProperty = BindableProperty.Create(
        nameof(Position),
        typeof(ChessPosition),
        typeof(ChessBoardView),
        defaultValue: null,
        defaultValueCreator: _ => ChessPosition.Initial(),
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._surface.Position = newValue as ChessPosition ?? ChessPosition.Initial();
            view.ClearSelectionInternal();
            view.SyncPieces(animateLastMove: true);
            view._surfaceView.Invalidate();
        });

    public static readonly BindableProperty OrientationProperty = BindableProperty.Create(
        nameof(Orientation),
        typeof(Side),
        typeof(ChessBoardView),
        Side.White,
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            var ori = (Side)newValue;
            view._surface.Orientation = ori;
            view._overlay.Orientation = ori;
            view.LayoutPieceSlots();
            view.SyncPieces(animateLastMove: false);
            view._surfaceView.Invalidate();
            view._overlayView.Invalidate();
        });

    public static readonly BindableProperty BoardThemeProperty = BindableProperty.Create(
        nameof(BoardTheme),
        typeof(BoardThemeOption),
        typeof(ChessBoardView),
        BoardThemeOption.RoyalObsidian,
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._surface.BoardTheme = (BoardThemeOption)newValue;
            view._surfaceView.Invalidate();
        });

    public static readonly BindableProperty PieceStyleProperty = BindableProperty.Create(
        nameof(PieceStyle),
        typeof(PieceStyleOption),
        typeof(ChessBoardView),
        PieceStyleOption.ClassicStaunton,
        propertyChanged: (bindable, _, _) =>
        {
            var view = (ChessBoardView)bindable;
            view.SyncPieces(animateLastMove: false, forceRefreshSources: true);
        });

    public static readonly BindableProperty ShowCoordinatesProperty = BindableProperty.Create(
        nameof(ShowCoordinates),
        typeof(bool),
        typeof(ChessBoardView),
        true,
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._surface.ShowCoordinates = (bool)newValue;
            view._surfaceView.Invalidate();
        });

    public static readonly BindableProperty InteractiveSideProperty = BindableProperty.Create(
        nameof(InteractiveSide),
        typeof(Side?),
        typeof(ChessBoardView),
        Side.White,
        propertyChanged: (bindable, _, _) =>
        {
            var view = (ChessBoardView)bindable;
            view.ClearSelectionInternal();
            view._surfaceView.Invalidate();
        });

    public static readonly BindableProperty AllowBothSidesProperty = BindableProperty.Create(
        nameof(AllowBothSides),
        typeof(bool),
        typeof(ChessBoardView),
        false);

    public static readonly BindableProperty AllowKinglessTutorialMovesProperty = BindableProperty.Create(
        nameof(AllowKinglessTutorialMoves),
        typeof(bool),
        typeof(ChessBoardView),
        false);

    public bool AllowKinglessTutorialMoves
    {
        get => (bool)GetValue(AllowKinglessTutorialMovesProperty);
        set => SetValue(AllowKinglessTutorialMovesProperty, value);
    }

    public static readonly BindableProperty ReduceMotionProperty = BindableProperty.Create(
        nameof(ReduceMotion),
        typeof(bool),
        typeof(ChessBoardView),
        false);

    public bool ReduceMotion
    {
        get => (bool)GetValue(ReduceMotionProperty);
        set => SetValue(ReduceMotionProperty, value);
    }

    public static readonly BindableProperty HidePiecesProperty = BindableProperty.Create(
        nameof(HidePieces),
        typeof(bool),
        typeof(ChessBoardView),
        false,
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._piecesLayer.IsVisible = !(bool)newValue;
        });

    public bool HidePieces
    {
        get => (bool)GetValue(HidePiecesProperty);
        set => SetValue(HidePiecesProperty, value);
    }

    public event EventHandler<Square>? SquareTapped;

    public static readonly BindableProperty LastMoveProperty = BindableProperty.Create(
        nameof(LastMove),
        typeof(ChessMove?),
        typeof(ChessBoardView),
        null,
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._surface.LastMove = (ChessMove?)newValue;
            view._surfaceView.Invalidate();
            view.AnimateLastMoveIfNeeded();
        });

    public static readonly BindableProperty ArrowsProperty = BindableProperty.Create(
        nameof(Arrows),
        typeof(IReadOnlyList<BoardArrow>),
        typeof(ChessBoardView),
        Array.Empty<BoardArrow>(),
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._overlay.Arrows = newValue as IReadOnlyList<BoardArrow> ?? Array.Empty<BoardArrow>();
            view._overlayView.Invalidate();
        });

    public static readonly BindableProperty CirclesProperty = BindableProperty.Create(
        nameof(Circles),
        typeof(IReadOnlyList<BoardCircle>),
        typeof(ChessBoardView),
        Array.Empty<BoardCircle>(),
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._overlay.Circles = newValue as IReadOnlyList<BoardCircle> ?? Array.Empty<BoardCircle>();
            view._overlayView.Invalidate();
        });

    public static readonly BindableProperty BadgesProperty = BindableProperty.Create(
        nameof(Badges),
        typeof(IReadOnlyList<BoardBadge>),
        typeof(ChessBoardView),
        Array.Empty<BoardBadge>(),
        propertyChanged: (bindable, _, newValue) =>
        {
            var view = (ChessBoardView)bindable;
            view._overlay.Badges = newValue as IReadOnlyList<BoardBadge> ?? Array.Empty<BoardBadge>();
            view._overlayView.Invalidate();
        });

    private readonly BoardSurfaceDrawable _surface = new();
    private readonly BoardOverlayDrawable _overlay = new();
    private readonly GraphicsView _surfaceView;
    private readonly AbsoluteLayout _piecesLayer;
    private readonly GraphicsView _overlayView;
    private readonly Grid _boardStack;
    private readonly Border _frameBorder;

    private readonly Image[] _squareImages = new Image[64];
    private readonly Piece?[] _renderedPieces = new Piece?[64];
    private PieceStyleOption _renderedStyle = PieceStyleOption.ClassicStaunton;
    private readonly Image _dragImage;

    private double _allocatedSide;
    private ChessMove? _lastAnimatedMove;
    private bool _suppressNextMoveAnimation;

    private Square? _dragCandidateSquare;
    private PointF _pointerDownPoint;
    private bool _hasDragged;
    private bool _deselectOnTapRelease;
    private Square? _pendingTapTarget;

    public ChessBoardView()
    {
        FlowDirection = FlowDirection.LeftToRight;

        _surfaceView = new GraphicsView
        {
            Drawable = _surface,
            InputTransparent = true,
        };

        _piecesLayer = new AbsoluteLayout
        {
            InputTransparent = true,
        };

        for (int i = 0; i < 64; i++)
        {
            var img = new Image
            {
                Aspect = Aspect.AspectFit,
                IsVisible = false,
                InputTransparent = true,
            };
            _squareImages[i] = img;
            _piecesLayer.Add(img);
        }

        _dragImage = new Image
        {
            Aspect = Aspect.AspectFit,
            IsVisible = false,
            InputTransparent = true,
            Scale = 1.18,
        };
        _piecesLayer.Add(_dragImage);

        _overlayView = new GraphicsView
        {
            Drawable = _overlay,
            BackgroundColor = Colors.Transparent,
        };
        _overlayView.StartInteraction += OnStartInteraction;
        _overlayView.DragInteraction += OnDragInteraction;
        _overlayView.EndInteraction += OnEndInteraction;
        _overlayView.CancelInteraction += OnCancelInteraction;

        _boardStack = new Grid
        {
            FlowDirection = FlowDirection.LeftToRight,
        };
        _boardStack.Add(_surfaceView);
        _boardStack.Add(_piecesLayer);
        _boardStack.Add(_overlayView);

        _frameBorder = new Border
        {
            StrokeThickness = 1,
            Stroke = Color.FromArgb("#28FFFFFF"),
            StrokeShape = new RoundRectangle { CornerRadius = 10 },
            Padding = 0,
            HorizontalOptions = LayoutOptions.Center,
            VerticalOptions = LayoutOptions.Center,
            Content = _boardStack,
        };

        Content = _frameBorder;
        SyncPieces(animateLastMove: false);
    }

    public ChessPosition Position
    {
        get => (ChessPosition)GetValue(PositionProperty);
        set => SetValue(PositionProperty, value);
    }

    public Side Orientation
    {
        get => (Side)GetValue(OrientationProperty);
        set => SetValue(OrientationProperty, value);
    }

    public BoardThemeOption BoardTheme
    {
        get => (BoardThemeOption)GetValue(BoardThemeProperty);
        set => SetValue(BoardThemeProperty, value);
    }

    public PieceStyleOption PieceStyle
    {
        get => (PieceStyleOption)GetValue(PieceStyleProperty);
        set => SetValue(PieceStyleProperty, value);
    }

    public bool ShowCoordinates
    {
        get => (bool)GetValue(ShowCoordinatesProperty);
        set => SetValue(ShowCoordinatesProperty, value);
    }

    public Side? InteractiveSide
    {
        get => (Side?)GetValue(InteractiveSideProperty);
        set => SetValue(InteractiveSideProperty, value);
    }

    public bool AllowBothSides
    {
        get => (bool)GetValue(AllowBothSidesProperty);
        set => SetValue(AllowBothSidesProperty, value);
    }

    public ChessMove? LastMove
    {
        get => (ChessMove?)GetValue(LastMoveProperty);
        set => SetValue(LastMoveProperty, value);
    }

    public IReadOnlyList<BoardArrow> Arrows
    {
        get => (IReadOnlyList<BoardArrow>)GetValue(ArrowsProperty);
        set => SetValue(ArrowsProperty, value);
    }

    public IReadOnlyList<BoardCircle> Circles
    {
        get => (IReadOnlyList<BoardCircle>)GetValue(CirclesProperty);
        set => SetValue(CirclesProperty, value);
    }

    public IReadOnlyList<BoardBadge> Badges
    {
        get => (IReadOnlyList<BoardBadge>)GetValue(BadgesProperty);
        set => SetValue(BadgesProperty, value);
    }

    public event EventHandler<ChessMove>? MovePlayed;

    public void Invalidate()
    {
        _surfaceView.Invalidate();
        _overlayView.Invalidate();
    }

    public void ClearSelection()
    {
        ClearSelectionInternal();
        _surfaceView.Invalidate();
    }

    protected override Size MeasureOverride(double widthConstraint, double heightConstraint)
    {
        double w = WidthRequest >= 0 ? Math.Min(WidthRequest, widthConstraint) : widthConstraint;
        double h = HeightRequest >= 0 ? Math.Min(HeightRequest, heightConstraint) : heightConstraint;

        double side;
        if (!double.IsInfinity(w) && !double.IsInfinity(h))
            side = Math.Min(w, h);
        else if (!double.IsInfinity(w))
            side = w;
        else if (!double.IsInfinity(h))
            side = h;
        else
            side = 320d;

        side = Math.Max(0d, side);
        base.MeasureOverride(side, side);
        return new Size(side, side);
    }

    protected override void OnSizeAllocated(double width, double height)
    {
        base.OnSizeAllocated(width, height);
        if (width <= 0d || height <= 0d) return;

        double side = Math.Min(width, height);
        if (Math.Abs(_allocatedSide - side) > 0.5d)
        {
            _allocatedSide = side;
            _frameBorder.WidthRequest = side;
            _frameBorder.HeightRequest = side;
            _boardStack.WidthRequest = side;
            _boardStack.HeightRequest = side;
            LayoutPieceSlots();
        }
    }

    private void LayoutPieceSlots()
    {
        if (_allocatedSide <= 0d) return;

        double cell = _allocatedSide / 8.0;
        double pad = cell * 0.055;
        double pieceSize = Math.Max(8d, cell - (pad * 2d));
        Side ori = Orientation;

        for (int i = 0; i < 64; i++)
        {
            var sq = Square.FromIndex(i);
            int col = ori == Side.White ? sq.File : 7 - sq.File;
            int row = ori == Side.White ? 7 - sq.Rank : sq.Rank;
            AbsoluteLayout.SetLayoutBounds(
                _squareImages[i],
                new Rect((col * cell) + pad, (row * cell) + pad, pieceSize, pieceSize));
        }

        AbsoluteLayout.SetLayoutBounds(_dragImage, new Rect(0, 0, cell, cell));
    }

    private void SyncPieces(bool animateLastMove, bool forceRefreshSources = false)
    {
        var pos = Position;
        var style = PieceStyle;
        bool styleChanged = forceRefreshSources || _renderedStyle != style;
        _renderedStyle = style;

        for (int i = 0; i < 64; i++)
        {
            var sq = Square.FromIndex(i);
            var piece = pos.PieceAt(sq);
            var prev = _renderedPieces[i];
            var img = _squareImages[i];

            if (piece is null)
            {
                if (prev is not null || img.IsVisible)
                {
                    img.IsVisible = false;
                    img.Source = null;
                    _renderedPieces[i] = null;
                }
            }
            else if (styleChanged || prev != piece)
            {
                img.Source = GetPieceImageSource(piece.Value, style);
                img.TranslationX = 0;
                img.TranslationY = 0;
                img.IsVisible = !(_hasDragged && _dragCandidateSquare == sq);
                _renderedPieces[i] = piece;
            }
        }

        if (animateLastMove)
            AnimateLastMoveIfNeeded();
    }

    private void AnimateLastMoveIfNeeded()
    {
        if (_suppressNextMoveAnimation)
        {
            _suppressNextMoveAnimation = false;
            _lastAnimatedMove = LastMove;
            return;
        }

        if (LastMove is not { } lm || _lastAnimatedMove == lm || _allocatedSide <= 0d)
        {
            _lastAnimatedMove = LastMove;
            return;
        }

        _lastAnimatedMove = lm;
        if (!lm.To.IsValid || !lm.From.IsValid || Position.PieceAt(lm.To) is null)
            return;

        double cell = _allocatedSide / 8.0;
        Side ori = Orientation;
        int fromCol = ori == Side.White ? lm.From.File : 7 - lm.From.File;
        int fromRow = ori == Side.White ? 7 - lm.From.Rank : lm.From.Rank;
        int toCol = ori == Side.White ? lm.To.File : 7 - lm.To.File;
        int toRow = ori == Side.White ? 7 - lm.To.Rank : lm.To.Rank;

        var img = _squareImages[lm.To.Index];
        img.AbortAnimation("TranslateTo");
        img.AbortAnimation("ScaleTo");
        if (ReduceMotion)
        {
            img.TranslationX = 0;
            img.TranslationY = 0;
            img.Scale = 1.0;
            return;
        }

        img.TranslationX = (fromCol - toCol) * cell;
        img.TranslationY = (fromRow - toRow) * cell;
        img.Scale = 1.08;
        _ = img.TranslateToAsync(0, 0, 175, Easing.CubicOut);
        _ = img.ScaleToAsync(1.0, 195, Easing.SpringOut);
    }

    private bool CanUserMoveNow() =>
        AllowBothSides || (InteractiveSide is { } side && side == Position.SideToMove);

    private RectF CurrentBoardRect() =>
        BoardGeometry.GetBoardRect(
            new RectF(0f, 0f, (float)_boardStack.Width, (float)_boardStack.Height));

    private void ClearSelectionInternal()
    {
        _surface.SelectedSquare = null;
        _surface.LegalTargetsForSelected = Array.Empty<ChessMove>();
        HideDraggedSprite();
        _dragCandidateSquare = null;
        _hasDragged = false;
        _deselectOnTapRelease = false;
        _pendingTapTarget = null;
    }

    private void HideDraggedSprite()
    {
        _dragImage.IsVisible = false;
        if (_dragCandidateSquare is { } orig && orig.IsValid && _renderedPieces[orig.Index] is not null)
        {
            _squareImages[orig.Index].IsVisible = true;
        }
    }

    private void OnStartInteraction(object? sender, TouchEventArgs e)
    {
        if (e.Touches.Length == 0)
            return;

        var pt = e.Touches[0];
        var boardRect = CurrentBoardRect();
        if (BoardGeometry.PointToSquare(boardRect, pt, Orientation) is not { } touchedSq)
        {
            if (CanUserMoveNow()) ClearSelection();
            return;
        }

        SquareTapped?.Invoke(this, touchedSq);

        if (!CanUserMoveNow())
            return;

        _pointerDownPoint = pt;
        _hasDragged = false;
        _pendingTapTarget = null;
        _deselectOnTapRelease = false;
        _dragCandidateSquare = null;

        var piece = Position.PieceAt(touchedSq);
        if (piece is { } p && p.Side == Position.SideToMove)
        {
            if (_surface.SelectedSquare == touchedSq)
            {
                _deselectOnTapRelease = true;
            }
            else
            {
                _surface.SelectedSquare = touchedSq;
                _surface.LegalTargetsForSelected = AllowKinglessTutorialMoves
                    ? Position.GetTutorialMovesFrom(touchedSq)
                    : Position.GetLegalMovesFrom(touchedSq);
            }

            _dragCandidateSquare = touchedSq;
            _surfaceView.Invalidate();
            return;
        }

        if (_surface.SelectedSquare is not null &&
            HasLegalMoveTo(_surface.LegalTargetsForSelected, touchedSq))
        {
            _pendingTapTarget = touchedSq;
            return;
        }

        ClearSelection();
    }

    private void OnDragInteraction(object? sender, TouchEventArgs e)
    {
        if (!CanUserMoveNow() || e.Touches.Length == 0 || _dragCandidateSquare is not { } originSq)
            return;

        var pt = e.Touches[0];
        if (!_hasDragged)
        {
            float dx = pt.X - _pointerDownPoint.X;
            float dy = pt.Y - _pointerDownPoint.Y;
            if ((dx * dx) + (dy * dy) < DragThresholdDip * DragThresholdDip)
                return;

            if (Position.PieceAt(originSq) is not { } piece)
                return;

            _hasDragged = true;
            _deselectOnTapRelease = false;
            _squareImages[originSq.Index].IsVisible = false;
            _dragImage.Source = GetPieceImageSource(piece, PieceStyle);
            _dragImage.IsVisible = true;
        }

        double cell = _allocatedSide > 0 ? _allocatedSide / 8.0 : _boardStack.Width / 8.0;
        _dragImage.TranslationX = pt.X - (cell * 0.5);
        _dragImage.TranslationY = pt.Y - (cell * 0.5);
    }

    private void OnEndInteraction(object? sender, TouchEventArgs e)
    {
        var boardRect = CurrentBoardRect();
        PointF? releasePoint = e.Touches.Length > 0
            ? e.Touches[0]
            : (_hasDragged ? new PointF((float)(_dragImage.TranslationX + (_allocatedSide / 16.0)), (float)(_dragImage.TranslationY + (_allocatedSide / 16.0))) : null);
        Square? releaseSq = releasePoint is { } pt
            ? BoardGeometry.PointToSquare(boardRect, pt, Orientation)
            : null;

        if (_hasDragged && _dragCandidateSquare is { } fromSq)
        {
            HideDraggedSprite();
            _dragCandidateSquare = null;
            _hasDragged = false;

            if (releaseSq is { } toSq && toSq != fromSq &&
                HasLegalMoveTo(_surface.LegalTargetsForSelected, toSq))
            {
                _suppressNextMoveAnimation = true;
                ClearSelection();
                _ = TryCommitMoveAsync(fromSq, toSq);
                return;
            }

            _surfaceView.Invalidate();
            return;
        }

        if (_pendingTapTarget is { } tapTo && _surface.SelectedSquare is { } tapFrom)
        {
            _pendingTapTarget = null;
            _dragCandidateSquare = null;

            if (releaseSq is null || releaseSq == tapTo)
            {
                ClearSelection();
                _ = TryCommitMoveAsync(tapFrom, tapTo);
                return;
            }
        }

        if (_deselectOnTapRelease)
        {
            ClearSelection();
            return;
        }

        _dragCandidateSquare = null;
        _hasDragged = false;
        _pendingTapTarget = null;
        _deselectOnTapRelease = false;
    }

    private void OnCancelInteraction(object? sender, EventArgs e)
    {
        HideDraggedSprite();
        _dragCandidateSquare = null;
        _hasDragged = false;
        _deselectOnTapRelease = false;
        _pendingTapTarget = null;
    }

    private static bool HasLegalMoveTo(IReadOnlyList<ChessMove> moves, Square destination)
    {
        for (int i = 0; i < moves.Count; i++)
        {
            if (moves[i].To == destination)
                return true;
        }
        return false;
    }

    private async Task TryCommitMoveAsync(Square from, Square to)
    {
        var legalMoves = AllowKinglessTutorialMoves
            ? Position.GetTutorialMovesFrom(from)
            : Position.GetLegalMovesFrom(from);
        var matching = new List<ChessMove>(4);
        for (int i = 0; i < legalMoves.Count; i++)
        {
            if (legalMoves[i].To == to)
                matching.Add(legalMoves[i]);
        }

        if (matching.Count == 0)
            return;

        if (matching.Count == 1)
        {
            MovePlayed?.Invoke(this, matching[0]);
            return;
        }

        var page = Application.Current?.Windows.FirstOrDefault()?.Page;
        if (page is null)
        {
            var fallback = matching.FirstOrDefault(m => m.Promotion == PieceRole.Queen);
            MovePlayed?.Invoke(this, fallback == default ? matching[0] : fallback);
            return;
        }

        string? choice = await page.DisplayActionSheetAsync(
            "Promote Pawn",
            "Cancel",
            null,
            "Queen (Q)",
            "Rook (R)",
            "Bishop (B)",
            "Knight (N)");

        PieceRole? chosenRole = choice switch
        {
            "Queen (Q)" => PieceRole.Queen,
            "Rook (R)" => PieceRole.Rook,
            "Bishop (B)" => PieceRole.Bishop,
            "Knight (N)" => PieceRole.Knight,
            _ => null,
        };

        if (chosenRole is null)
            return;

        var selectedMove = matching.FirstOrDefault(m => m.Promotion == chosenRole.Value);
        if (selectedMove == default)
            selectedMove = matching[0];

        MovePlayed?.Invoke(this, selectedMove);
    }
}
