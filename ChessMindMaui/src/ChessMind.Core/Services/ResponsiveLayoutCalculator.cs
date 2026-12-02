namespace ChessMind.Core.Services;

public readonly record struct BoardLayoutMetrics(bool IsSplitSideBySide, double BoardSize);

/// <summary>
/// Pure geometry calculator determining whether interactive chess pages should present
/// a side-by-side Tablet Landscape split layout or a vertical stacked layout (Phones &amp; Portrait Tablets),
/// along with optimal chessboard size in device-independent points.
/// </summary>
public static class ResponsiveLayoutCalculator
{
    public static BoardLayoutMetrics ComputeBoardLayout(
        double width,
        double height,
        double sideExtraWidth = 28)
    {
        if (width <= 0)
            return new BoardLayoutMetrics(false, 300);

        // Split side-by-side only when wide enough AND landscape-oriented (width >= 720 and width >= height * 1.05).
        // On a 10-inch Portrait tablet (e.g. 800x1280), stacking the wide board cleanly on top with
        // controls underneath avoids squeezing two tall skinny columns side by side!
        bool isSplit = width >= 720 && (height <= 0 || width >= height * 1.05);

        double boardSize;
        if (isSplit)
        {
            double maxFromHeight = height > 180 ? height - 140 : width * 0.54;
            double maxFromWidth = ((width - 54) * 0.54) - (sideExtraWidth * 0.5);
            boardSize = Math.Clamp(Math.Min(maxFromHeight, maxFromWidth), 300, 620);
        }
        else
        {
            double maxFromWidth = width - sideExtraWidth - 28;
            double maxFromHeight = height > 320 ? height * 0.52 : maxFromWidth;
            boardSize = Math.Clamp(Math.Min(maxFromWidth, maxFromHeight), 250, 560);
        }

        return new BoardLayoutMetrics(isSplit, Math.Round(boardSize, 1));
    }
}
