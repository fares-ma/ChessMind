using ChessMind.Core.Chess;
using ChessMind.Maui.Models;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Controls.Shapes;

namespace ChessMind.Maui.Controls;

/// <summary>
/// Lightweight 4x4 mini chessboard preview used inside the Profile/Settings theme &amp; piece picker.
/// </summary>
public sealed class MiniBoardPreviewView : ContentView
{
    private readonly Grid _grid;
    private readonly BoxView[] _cells = new BoxView[16];
    private readonly Image _p0;
    private readonly Image _p1;
    private readonly Image _p2;
    private readonly Image _p3;

    public MiniBoardPreviewView(BoardThemeOption boardTheme, PieceStyleOption pieceStyle, double size = 86)
    {
        WidthRequest = size;
        HeightRequest = size;

        _grid = new Grid
        {
            FlowDirection = FlowDirection.LeftToRight,
            RowSpacing = 0,
            ColumnSpacing = 0,
        };
        for (int i = 0; i < 4; i++)
        {
            _grid.RowDefinitions.Add(new RowDefinition(GridLength.Star));
            _grid.ColumnDefinitions.Add(new ColumnDefinition(GridLength.Star));
        }

        for (int r = 0; r < 4; r++)
        {
            for (int c = 0; c < 4; c++)
            {
                var box = new BoxView();
                _cells[(r * 4) + c] = box;
                _grid.Add(box, c, r);
            }
        }

        _p0 = new Image { Aspect = Aspect.AspectFit, Margin = 2 };
        _p1 = new Image { Aspect = Aspect.AspectFit, Margin = 2 };
        _p2 = new Image { Aspect = Aspect.AspectFit, Margin = 2 };
        _p3 = new Image { Aspect = Aspect.AspectFit, Margin = 2 };

        _grid.Add(_p0, 1, 0); // Black King
        _grid.Add(_p1, 2, 1); // Black Knight
        _grid.Add(_p2, 1, 2); // White Queen
        _grid.Add(_p3, 2, 3); // White King

        Content = new Border
        {
            StrokeThickness = 1,
            Stroke = Color.FromArgb("#30FFFFFF"),
            StrokeShape = new RoundRectangle { CornerRadius = 8 },
            Padding = 0,
            Content = _grid,
        };

        Update(boardTheme, pieceStyle);
    }

    public void Update(BoardThemeOption boardTheme, PieceStyleOption pieceStyle)
    {
        var pal = boardTheme.GetPalette();
        for (int r = 0; r < 4; r++)
        {
            for (int c = 0; c < 4; c++)
            {
                bool isLight = (r + c) % 2 == 0;
                _cells[(r * 4) + c].Color = isLight ? pal.Light : pal.Dark;
            }
        }

        _p0.Source = ChessBoardView.GetPieceImageSource(new Piece(Side.Black, PieceRole.King), pieceStyle);
        _p1.Source = ChessBoardView.GetPieceImageSource(new Piece(Side.Black, PieceRole.Knight), pieceStyle);
        _p2.Source = ChessBoardView.GetPieceImageSource(new Piece(Side.White, PieceRole.Queen), pieceStyle);
        _p3.Source = ChessBoardView.GetPieceImageSource(new Piece(Side.White, PieceRole.King), pieceStyle);
    }
}
