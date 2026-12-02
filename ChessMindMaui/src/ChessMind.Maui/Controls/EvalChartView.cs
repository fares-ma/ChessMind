using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Graphics;

namespace ChessMind.Maui.Controls;

public sealed class EvalChartView : ContentView
{
    public static readonly BindableProperty ReportProperty = BindableProperty.Create(
        nameof(Report),
        typeof(GameReviewReport),
        typeof(EvalChartView),
        null,
        propertyChanged: (bindable, _, _) => ((EvalChartView)bindable).Invalidate());

    public static readonly BindableProperty SelectedPlyProperty = BindableProperty.Create(
        nameof(SelectedPly),
        typeof(int),
        typeof(EvalChartView),
        0,
        propertyChanged: (bindable, _, _) => ((EvalChartView)bindable).Invalidate());

    private readonly GraphicsView _graphicsView;
    private int _lastEmittedPly = -1;

    public EvalChartView()
    {
        HeightRequest = 110;
        _graphicsView = new GraphicsView
        {
            Drawable = new EvalChartDrawable(this),
            HorizontalOptions = LayoutOptions.Fill,
            VerticalOptions = LayoutOptions.Fill,
        };

        _graphicsView.StartInteraction += OnTouch;
        _graphicsView.DragInteraction += OnDrag;

        Content = _graphicsView;
    }

    public GameReviewReport? Report
    {
        get => (GameReviewReport?)GetValue(ReportProperty);
        set => SetValue(ReportProperty, value);
    }

    public int SelectedPly
    {
        get => (int)GetValue(SelectedPlyProperty);
        set => SetValue(SelectedPlyProperty, value);
    }

    public event EventHandler<int>? PlySelected;

    public void Invalidate() => _graphicsView.Invalidate();

    private void OnTouch(object? sender, TouchEventArgs e)
    {
        if (e.Touches.Length == 0) return;
        EmitPlyFromPoint(e.Touches[0], forceEmit: true);
    }

    private void OnDrag(object? sender, TouchEventArgs e)
    {
        if (e.Touches.Length == 0) return;
        EmitPlyFromPoint(e.Touches[0], forceEmit: false);
    }

    private void EmitPlyFromPoint(PointF pt, bool forceEmit)
    {
        int totalPlies = Report?.Moves.Count ?? 0;
        if (totalPlies <= 0 || _graphicsView.Width <= 0d) return;

        const float padX = 4f;
        float plotW = Math.Max(1f, (float)_graphicsView.Width - (padX * 2f));
        float ratio = Math.Clamp((pt.X - padX) / plotW, 0f, 1f);
        int ply = (int)Math.Round(ratio * totalPlies);

        if (forceEmit || ply != _lastEmittedPly)
        {
            _lastEmittedPly = ply;
            SelectedPly = ply;
            PlySelected?.Invoke(this, ply);
        }
    }

    private sealed class EvalChartDrawable(EvalChartView owner) : IDrawable
    {
        private static readonly Color LineColor = Color.FromArgb("#52C41A");
        private static readonly Color CursorColor = Color.FromArgb("#FF6A00");
        private static readonly Color ZeroLineColor = Color.FromArgb("#8FA1B3").WithAlpha(0.40f);

        private static double ToPawns(EngineEvaluation eval) =>
            Math.Clamp(eval.EffectiveCentipawns() / 100.0, -6.0, 6.0);

        public void Draw(ICanvas canvas, RectF dirtyRect)
        {
            if (dirtyRect.Width <= 8f || dirtyRect.Height <= 8f)
                return;

            const float padX = 4f;
            const float padY = 6f;
            float plotW = dirtyRect.Width - (padX * 2f);
            float plotH = dirtyRect.Height - (padY * 2f);
            float zeroY = padY + (plotH * 0.5f);

            var report = owner.Report;
            if (report is null || report.Moves.Count == 0)
            {
                canvas.StrokeColor = ZeroLineColor;
                canvas.StrokeSize = 1f;
                canvas.DrawLine(padX, zeroY, padX + plotW, zeroY);
                return;
            }

            int totalPlies = report.Moves.Count;
            int pointCount = totalPlies + 1;
            var points = new PointF[pointCount];

            float XForPly(int ply) => padX + ((float)ply / totalPlies * plotW);
            float YForVal(double val) => padY + (float)((6.0 - val) / 12.0 * plotH);

            points[0] = new PointF(XForPly(0), YForVal(ToPawns(report.InitialEval)));
            for (int i = 0; i < totalPlies; i++)
            {
                var move = report.Moves[i];
                points[i + 1] = new PointF(XForPly(i + 1), YForVal(ToPawns(move.EvalAfter)));
            }

            // Build smooth curve without vertical overshoot
            var curvePath = new PathF();
            curvePath.MoveTo(points[0].X, points[0].Y);
            for (int i = 0; i < pointCount - 1; i++)
            {
                var p0 = points[i];
                var p1 = points[i + 1];
                float dx = (p1.X - p0.X) * 0.35f;
                curvePath.CurveTo(p0.X + dx, p0.Y, p1.X - dx, p1.Y, p1.X, p1.Y);
            }

            // Closed area relative to y = 0 centerline
            var areaPath = new PathF(curvePath);
            areaPath.LineTo(points[^1].X, zeroY);
            areaPath.LineTo(points[0].X, zeroY);
            areaPath.Close();

            // White semi-transparent fill above 0
            canvas.SaveState();
            canvas.ClipRectangle(padX, padY, plotW, zeroY - padY);
            canvas.FillColor = Colors.White.WithAlpha(0.24f);
            canvas.FillPath(areaPath);
            canvas.RestoreState();

            // Black semi-transparent fill below 0
            canvas.SaveState();
            canvas.ClipRectangle(padX, zeroY, plotW, (padY + plotH) - zeroY);
            canvas.FillColor = Colors.Black.WithAlpha(0.38f);
            canvas.FillPath(areaPath);
            canvas.RestoreState();

            // Zero centerline
            canvas.StrokeColor = ZeroLineColor;
            canvas.StrokeSize = 1f;
            canvas.DrawLine(padX, zeroY, padX + plotW, zeroY);

            // Evaluation curve
            canvas.StrokeColor = LineColor;
            canvas.StrokeSize = 2.2f;
            canvas.StrokeLineCap = LineCap.Round;
            canvas.StrokeLineJoin = LineJoin.Round;
            canvas.DrawPath(curvePath);

            // Selected ply amber cursor line & marker
            int selectedPly = Math.Clamp(owner.SelectedPly, 0, totalPlies);
            var selectedPt = points[selectedPly];

            canvas.StrokeColor = CursorColor;
            canvas.StrokeSize = 2f;
            canvas.DrawLine(selectedPt.X, padY, selectedPt.X, padY + plotH);

            canvas.FillColor = CursorColor;
            canvas.FillCircle(selectedPt.X, selectedPt.Y, 4f);
            canvas.StrokeColor = Colors.White;
            canvas.StrokeSize = 1.2f;
            canvas.DrawCircle(selectedPt.X, selectedPt.Y, 4f);
        }
    }
}
