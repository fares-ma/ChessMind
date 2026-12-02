using Microsoft.Maui.Controls;
using Microsoft.Maui.Graphics;
using GraphicsFont = Microsoft.Maui.Graphics.Font;
using GraphicsHAlign = Microsoft.Maui.Graphics.HorizontalAlignment;
using GraphicsVAlign = Microsoft.Maui.Graphics.VerticalAlignment;

namespace ChessMind.Maui.Controls;

public sealed class ChessEvalBarView : ContentView
{
    public static readonly BindableProperty CentipawnsProperty = BindableProperty.Create(
        nameof(Centipawns),
        typeof(int?),
        typeof(ChessEvalBarView),
        null,
        propertyChanged: (bindable, _, _) => ((ChessEvalBarView)bindable).Invalidate());

    public static readonly BindableProperty MateInProperty = BindableProperty.Create(
        nameof(MateIn),
        typeof(int?),
        typeof(ChessEvalBarView),
        null,
        propertyChanged: (bindable, _, _) => ((ChessEvalBarView)bindable).Invalidate());

    public static readonly BindableProperty OrientationWhiteBottomProperty = BindableProperty.Create(
        nameof(OrientationWhiteBottom),
        typeof(bool),
        typeof(ChessEvalBarView),
        true,
        propertyChanged: (bindable, _, _) => ((ChessEvalBarView)bindable).Invalidate());

    private readonly GraphicsView _graphicsView;
    private readonly EvalBarDrawable _drawable;
    private double _displayedShare = 0.5;

    public ChessEvalBarView()
    {
        WidthRequest = 24;
        _drawable = new EvalBarDrawable(this);
        _graphicsView = new GraphicsView
        {
            Drawable = _drawable,
            HorizontalOptions = LayoutOptions.Fill,
            VerticalOptions = LayoutOptions.Fill,
        };
        Content = _graphicsView;
    }

    public int? Centipawns
    {
        get => (int?)GetValue(CentipawnsProperty);
        set => SetValue(CentipawnsProperty, value);
    }

    public int? MateIn
    {
        get => (int?)GetValue(MateInProperty);
        set => SetValue(MateInProperty, value);
    }

    public bool OrientationWhiteBottom
    {
        get => (bool)GetValue(OrientationWhiteBottomProperty);
        set => SetValue(OrientationWhiteBottomProperty, value);
    }

    public void Invalidate()
    {
        double target = ComputeWhiteShare();
        if (Math.Abs(target - _displayedShare) < 0.005)
        {
            _displayedShare = target;
            _graphicsView.Invalidate();
            return;
        }

        double start = _displayedShare;
        this.AbortAnimation("EvalSlide");
        new Animation(v =>
        {
            _displayedShare = v;
            _graphicsView.Invalidate();
        }, start, target, Easing.CubicOut).Commit(this, "EvalSlide", length: 240);
    }

    private double ComputeWhiteShare()
    {
        if (MateIn is { } mate)
            return mate > 0 ? 1.0 : 0.0;

        int cp = Math.Clamp(Centipawns ?? 0, -1500, 1500);
        return 1.0 / (1.0 + Math.Exp(-0.00368208 * cp));
    }

    private string FormatLabel()
    {
        if (MateIn is { } mate)
            return $"M{Math.Abs(mate)}";

        double pawns = (Centipawns ?? 0) / 100.0;
        if (Math.Abs(pawns) < 0.05) return "0.0";
        return Math.Abs(pawns) >= 10.0
            ? $"{Math.Abs(pawns):F0}"
            : $"{Math.Abs(pawns):F1}";
    }

    private sealed class EvalBarDrawable(ChessEvalBarView owner) : IDrawable
    {
        private static readonly Color WhiteFill = Color.FromArgb("#F3F4F6");
        private static readonly Color BlackFill = Color.FromArgb("#1F2937");
        private static readonly Color DarkLabelColor = Color.FromArgb("#111827");
        private static readonly Color LightLabelColor = Color.FromArgb("#F9FAFB");

        public void Draw(ICanvas canvas, RectF dirtyRect)
        {
            if (dirtyRect.Width <= 0f || dirtyRect.Height <= 0f)
                return;

            float radius = Math.Min(8f, dirtyRect.Width * 0.35f);
            double whiteShare = owner._displayedShare;
            bool whiteFavored = owner.MateIn is { } mate
                ? mate > 0
                : (owner.Centipawns ?? 0) >= 0;

            bool whiteBottom = owner.OrientationWhiteBottom;
            Color topColor = whiteBottom ? BlackFill : WhiteFill;
            Color bottomColor = whiteBottom ? WhiteFill : BlackFill;
            double bottomShare = Math.Clamp(whiteBottom ? whiteShare : 1.0 - whiteShare, 0.0, 1.0);

            var clipPath = new PathF();
            clipPath.AppendRoundedRectangle(dirtyRect, radius);

            canvas.SaveState();
            canvas.ClipPath(clipPath);

            // Top side fill
            canvas.FillColor = topColor;
            canvas.FillRectangle(dirtyRect);

            // Bottom side fill
            float bottomHeight = (float)(dirtyRect.Height * bottomShare);
            if (bottomHeight > 0f)
            {
                canvas.FillColor = bottomColor;
                canvas.FillRectangle(
                    dirtyRect.X,
                    dirtyRect.Bottom - bottomHeight,
                    dirtyRect.Width,
                    bottomHeight);
            }

            // Label on the favored side's end
            bool labelAtBottom = whiteFavored == whiteBottom;
            float labelHeight = Math.Min(22f, dirtyRect.Height * 0.35f);
            float labelY = labelAtBottom
                ? dirtyRect.Bottom - labelHeight - 3f
                : dirtyRect.Top + 3f;

            canvas.Font = GraphicsFont.DefaultBold;
            canvas.FontSize = Math.Clamp(dirtyRect.Width * 0.38f, 7.5f, 10.5f);
            canvas.FontColor = whiteFavored ? DarkLabelColor : LightLabelColor;
            canvas.DrawString(
                owner.FormatLabel(),
                dirtyRect.X + 1f,
                labelY,
                dirtyRect.Width - 2f,
                labelHeight,
                GraphicsHAlign.Center,
                labelAtBottom ? GraphicsVAlign.Bottom : GraphicsVAlign.Top);

            canvas.RestoreState();

            // Subtle outer border
            canvas.StrokeColor = Colors.White.WithAlpha(0.16f);
            canvas.StrokeSize = 1f;
            canvas.DrawRoundedRectangle(
                dirtyRect.X + 0.5f,
                dirtyRect.Y + 0.5f,
                Math.Max(0f, dirtyRect.Width - 1f),
                Math.Max(0f, dirtyRect.Height - 1f),
                radius);
        }
    }
}
