using ChessMind.Core.Chess;
using ChessMind.Maui.Models;
using Microsoft.Maui.Graphics;
using GraphicsFont = Microsoft.Maui.Graphics.Font;
using GraphicsHAlign = Microsoft.Maui.Graphics.HorizontalAlignment;
using GraphicsVAlign = Microsoft.Maui.Graphics.VerticalAlignment;

namespace ChessMind.Maui.Controls;

public readonly record struct BoardArrow(Square From, Square To, Color Color);

public readonly record struct BoardCircle(Square Square, Color Color);

public readonly record struct BoardBadge(Square Square, string Symbol, Color Color);

internal static class BoardGeometry
{
    public static RectF GetBoardRect(RectF dirtyRect)
    {
        float side = Math.Min(dirtyRect.Width, dirtyRect.Height);
        if (side <= 0f) return RectF.Zero;

        float x = dirtyRect.X + ((dirtyRect.Width - side) * 0.5f);
        float y = dirtyRect.Y + ((dirtyRect.Height - side) * 0.5f);
        return new RectF(x, y, side, side);
    }

    public static RectF SquareToRect(RectF boardRect, Square sq, Side orientation)
    {
        float cell = boardRect.Width / 8f;
        int col = orientation == Side.White ? sq.File : 7 - sq.File;
        int row = orientation == Side.White ? 7 - sq.Rank : sq.Rank;
        return new RectF(boardRect.X + (col * cell), boardRect.Y + (row * cell), cell, cell);
    }

    public static Square? PointToSquare(RectF boardRect, PointF point, Side orientation)
    {
        if (boardRect.Width <= 0f || !boardRect.Contains(point))
            return null;

        float cell = boardRect.Width / 8f;
        int col = Math.Clamp((int)((point.X - boardRect.X) / cell), 0, 7);
        int row = Math.Clamp((int)((point.Y - boardRect.Y) / cell), 0, 7);

        int file = orientation == Side.White ? col : 7 - col;
        int rank = orientation == Side.White ? 7 - row : row;
        return new Square(file, rank);
    }
}

/// <summary>
/// Layer 0: Board squares, highlights, coordinates, and legal move indicators.
/// Intentionally excludes piece drawing so it never repaints during 60fps piece dragging.
/// </summary>
internal sealed class BoardSurfaceDrawable : IDrawable
{
    public ChessPosition Position { get; set; } = ChessPosition.Initial();
    public Side Orientation { get; set; } = Side.White;
    public BoardThemeOption BoardTheme { get; set; } = BoardThemeOption.RoyalObsidian;
    public bool ShowCoordinates { get; set; } = true;
    public ChessMove? LastMove { get; set; }
    public Square? SelectedSquare { get; set; }
    public IReadOnlyList<ChessMove> LegalTargetsForSelected { get; set; } = Array.Empty<ChessMove>();

    public void Draw(ICanvas canvas, RectF dirtyRect)
    {
        var boardRect = BoardGeometry.GetBoardRect(dirtyRect);
        if (boardRect.Width <= 0f) return;

        float cell = boardRect.Width / 8f;
        var palette = BoardTheme.GetPalette();

        DrawSquares(canvas, boardRect, cell, palette);
        DrawLastMoveHighlight(canvas, boardRect, palette);
        DrawSelectedSquareHighlight(canvas, boardRect, palette);
        DrawKingInCheckHighlight(canvas, boardRect, cell);

        if (ShowCoordinates)
            DrawCoordinates(canvas, boardRect, cell, palette);

        DrawLegalTargetIndicators(canvas, boardRect, cell);
    }

    private void DrawSquares(ICanvas canvas, RectF boardRect, float cell, BoardPalette palette)
    {
        for (int row = 0; row < 8; row++)
        {
            int rank = Orientation == Side.White ? 7 - row : row;
            for (int col = 0; col < 8; col++)
            {
                int file = Orientation == Side.White ? col : 7 - col;
                var sq = new Square(file, rank);
                var rect = new RectF(boardRect.X + (col * cell), boardRect.Y + (row * cell), cell + 0.4f, cell + 0.4f);
                canvas.FillColor = sq.IsLight ? palette.Light : palette.Dark;
                canvas.FillRectangle(rect);
            }
        }
    }

    private void DrawLastMoveHighlight(ICanvas canvas, RectF boardRect, BoardPalette palette)
    {
        if (LastMove is not { } lm) return;

        canvas.FillColor = palette.LastMove;
        if (lm.From.IsValid)
            canvas.FillRectangle(BoardGeometry.SquareToRect(boardRect, lm.From, Orientation));
        if (lm.To.IsValid)
            canvas.FillRectangle(BoardGeometry.SquareToRect(boardRect, lm.To, Orientation));
    }

    private void DrawSelectedSquareHighlight(ICanvas canvas, RectF boardRect, BoardPalette palette)
    {
        if (SelectedSquare is not { } sel || !sel.IsValid) return;

        canvas.FillColor = palette.Selected;
        canvas.FillRectangle(BoardGeometry.SquareToRect(boardRect, sel, Orientation));
    }

    private void DrawKingInCheckHighlight(ICanvas canvas, RectF boardRect, float cell)
    {
        if (!Position.IsCheck) return;
        if (Position.KingSquare(Position.SideToMove) is not { } kingSq) return;

        var rect = BoardGeometry.SquareToRect(boardRect, kingSq, Orientation);
        canvas.FillColor = Color.FromArgb("#55FF3546");
        canvas.FillRectangle(rect);

        canvas.FillColor = Color.FromArgb("#A8FF3546");
        canvas.FillCircle(rect.Center.X, rect.Center.Y, cell * 0.43f);
    }

    private void DrawCoordinates(ICanvas canvas, RectF boardRect, float cell, BoardPalette palette)
    {
        float fontSize = Math.Clamp(cell * 0.21f, 8f, 12.5f);
        float pad = cell * 0.08f;

        canvas.Font = GraphicsFont.DefaultBold;
        canvas.FontSize = fontSize;

        int bottomRank = Orientation == Side.White ? 0 : 7;
        for (int col = 0; col < 8; col++)
        {
            int file = Orientation == Side.White ? col : 7 - col;
            var sq = new Square(file, bottomRank);
            var rect = new RectF(boardRect.X + (col * cell), boardRect.Y + (7 * cell), cell, cell);
            canvas.FontColor = sq.IsLight ? palette.CoordLight : palette.CoordDark;

            canvas.DrawString(
                ((char)('a' + file)).ToString(),
                rect.X + pad,
                rect.Y + pad,
                rect.Width - (pad * 2f),
                rect.Height - (pad * 2f),
                GraphicsHAlign.Right,
                GraphicsVAlign.Bottom);
        }

        int leftFile = Orientation == Side.White ? 0 : 7;
        for (int row = 0; row < 8; row++)
        {
            int rank = Orientation == Side.White ? 7 - row : row;
            var sq = new Square(leftFile, rank);
            var rect = new RectF(boardRect.X, boardRect.Y + (row * cell), cell, cell);
            canvas.FontColor = sq.IsLight ? palette.CoordLight : palette.CoordDark;

            canvas.DrawString(
                ((char)('1' + rank)).ToString(),
                rect.X + pad,
                rect.Y + pad,
                rect.Width - (pad * 2f),
                rect.Height - (pad * 2f),
                GraphicsHAlign.Left,
                GraphicsVAlign.Top);
        }
    }

    private void DrawLegalTargetIndicators(ICanvas canvas, RectF boardRect, float cell)
    {
        if (LegalTargetsForSelected.Count == 0) return;

        bool selectedIsPawn = SelectedSquare is { } sel &&
                              Position.PieceAt(sel)?.Role == PieceRole.Pawn;

        ulong seenMask = 0;
        for (int i = 0; i < LegalTargetsForSelected.Count; i++)
        {
            var toSq = LegalTargetsForSelected[i].To;
            if (!toSq.IsValid) continue;
            ulong bit = 1UL << toSq.Index;
            if ((seenMask & bit) != 0) continue;
            seenMask |= bit;

            var rect = BoardGeometry.SquareToRect(boardRect, toSq, Orientation);
            bool isCapture = Position.PieceAt(toSq) is not null ||
                             (selectedIsPawn && Position.EnPassantSquare == toSq);

            var indicatorColor = toSq.IsLight
                ? Color.FromArgb("#3D000000")
                : Color.FromArgb("#4AFFFFFF");

            if (isCapture)
            {
                canvas.StrokeColor = indicatorColor;
                canvas.StrokeSize = Math.Max(2.2f, cell * 0.085f);
                canvas.DrawCircle(rect.Center.X, rect.Center.Y, cell * 0.43f);
            }
            else
            {
                canvas.FillColor = indicatorColor;
                canvas.FillCircle(rect.Center.X, rect.Center.Y, cell * 0.165f);
            }
        }
    }
}

/// <summary>
/// Layer 2: Floating arrows, highlight rings, and Lotus move classification badges above pieces.
/// </summary>
internal sealed class BoardOverlayDrawable : IDrawable
{
    public Side Orientation { get; set; } = Side.White;
    public IReadOnlyList<BoardArrow> Arrows { get; set; } = Array.Empty<BoardArrow>();
    public IReadOnlyList<BoardCircle> Circles { get; set; } = Array.Empty<BoardCircle>();
    public IReadOnlyList<BoardBadge> Badges { get; set; } = Array.Empty<BoardBadge>();

    public void Draw(ICanvas canvas, RectF dirtyRect)
    {
        var boardRect = BoardGeometry.GetBoardRect(dirtyRect);
        if (boardRect.Width <= 0f) return;

        float cell = boardRect.Width / 8f;
        DrawCircles(canvas, boardRect, cell);
        DrawArrows(canvas, boardRect, cell);
        DrawBadges(canvas, boardRect, cell);
    }

    private void DrawCircles(ICanvas canvas, RectF boardRect, float cell)
    {
        if (Circles.Count == 0) return;

        float strokeSize = Math.Max(2.4f, cell * 0.085f);
        for (int i = 0; i < Circles.Count; i++)
        {
            var circle = Circles[i];
            if (!circle.Square.IsValid) continue;

            var rect = BoardGeometry.SquareToRect(boardRect, circle.Square, Orientation);
            canvas.StrokeColor = circle.Color.WithAlpha(0.88f);
            canvas.StrokeSize = strokeSize;
            canvas.DrawCircle(rect.Center.X, rect.Center.Y, cell * 0.43f);
        }
    }

    private void DrawArrows(ICanvas canvas, RectF boardRect, float cell)
    {
        if (Arrows.Count == 0) return;

        for (int i = 0; i < Arrows.Count; i++)
        {
            var arrow = Arrows[i];
            if (!arrow.From.IsValid || !arrow.To.IsValid || arrow.From == arrow.To)
                continue;

            var fromCenter = BoardGeometry.SquareToRect(boardRect, arrow.From, Orientation).Center;
            var toCenter = BoardGeometry.SquareToRect(boardRect, arrow.To, Orientation).Center;

            float dx = toCenter.X - fromCenter.X;
            float dy = toCenter.Y - fromCenter.Y;
            float length = MathF.Sqrt((dx * dx) + (dy * dy));
            if (length < 1f) continue;

            float ux = dx / length;
            float uy = dy / length;
            float px = -uy;
            float py = ux;

            float startTrim = cell * 0.14f;
            float endTrim = cell * 0.06f;
            float headLen = Math.Min(cell * 0.38f, length * 0.45f);
            float headHalfW = cell * 0.22f;
            float shaftHalfW = cell * 0.078f;

            float startX = fromCenter.X + (ux * startTrim);
            float startY = fromCenter.Y + (uy * startTrim);
            float tipX = toCenter.X - (ux * endTrim);
            float tipY = toCenter.Y - (uy * endTrim);
            float neckX = tipX - (ux * headLen);
            float neckY = tipY - (uy * headLen);

            var path = new PathF();
            path.MoveTo(startX + (px * shaftHalfW), startY + (py * shaftHalfW));
            path.LineTo(neckX + (px * shaftHalfW), neckY + (py * shaftHalfW));
            path.LineTo(neckX + (px * headHalfW), neckY + (py * headHalfW));
            path.LineTo(tipX, tipY);
            path.LineTo(neckX - (px * headHalfW), neckY - (py * headHalfW));
            path.LineTo(neckX - (px * shaftHalfW), neckY - (py * shaftHalfW));
            path.LineTo(startX - (px * shaftHalfW), startY - (py * shaftHalfW));
            path.Close();

            canvas.FillColor = arrow.Color.WithAlpha(0.80f);
            canvas.FillPath(path);
        }
    }

    private void DrawBadges(ICanvas canvas, RectF boardRect, float cell)
    {
        if (Badges.Count == 0) return;

        float radius = Math.Clamp(cell * 0.23f, 7.5f, 14.5f);
        canvas.Font = GraphicsFont.DefaultBold;
        canvas.FontSize = Math.Clamp(radius * 1.04f, 8.5f, 13f);

        for (int i = 0; i < Badges.Count; i++)
        {
            var badge = Badges[i];
            if (!badge.Square.IsValid || string.IsNullOrEmpty(badge.Symbol))
                continue;

            var sqRect = BoardGeometry.SquareToRect(boardRect, badge.Square, Orientation);
            float cx = Math.Min(boardRect.Right - radius - 1f, sqRect.Right - (radius * 0.72f));
            float cy = Math.Max(boardRect.Top + radius + 1f, sqRect.Top + (radius * 0.72f));

            canvas.FillColor = badge.Color;
            canvas.FillCircle(cx, cy, radius);

            canvas.StrokeColor = Colors.White.WithAlpha(0.92f);
            canvas.StrokeSize = 1.4f;
            canvas.DrawCircle(cx, cy, radius);

            canvas.FontColor = Colors.White;
            canvas.DrawString(
                badge.Symbol,
                cx - radius,
                cy - radius,
                radius * 2f,
                radius * 2f,
                GraphicsHAlign.Center,
                GraphicsVAlign.Center);
        }
    }
}
