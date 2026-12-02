using ChessMind.Maui.Services;
using Microsoft.Maui.Controls;

namespace ChessMind.Maui.Controls;

/// <summary>
/// Lightweight iOS-caliber native animation helpers running purely on GPU-composited
/// Translation, Scale, and Opacity properties with automatic ReduceMotion respect.
/// </summary>
internal static class MotionKit
{
    public static void AttachSpringPress(View target, AppStateService? state, Action onTap) =>
        AttachSpringPress(target, state, () => { onTap(); return Task.CompletedTask; });

    public static void AttachSpringPress(View target, AppStateService? state, Func<Task> onTapAsync)
    {
        var tap = new TapGestureRecognizer();
        bool busy = false;
        tap.Tapped += async (_, _) =>
        {
            if (busy) return;
            busy = true;
            try
            {
                if (state?.ReduceMotion != true)
                {
                    await target.ScaleToAsync(0.965, 70, Easing.CubicOut);
                    _ = target.ScaleToAsync(1.0, 210, Easing.SpringOut);
                }
                await onTapAsync();
            }
            finally
            {
                busy = false;
            }
        };
        target.GestureRecognizers.Add(tap);
    }

    public static async Task FadeSlideInAsync(View view, AppStateService? state, uint durationMs = 220)
    {
        if (state?.ReduceMotion == true)
        {
            view.Opacity = 1;
            view.TranslationY = 0;
            return;
        }

        view.Opacity = 0;
        view.TranslationY = 10;
        await Task.WhenAll(
            view.FadeToAsync(1, durationMs, Easing.CubicOut),
            view.TranslateToAsync(0, 0, durationMs, Easing.CubicOut));
    }

    public static async Task PulseRewardAsync(View view, AppStateService? state)
    {
        if (state?.ReduceMotion == true) return;
        await view.ScaleToAsync(1.035, 110, Easing.CubicOut);
        await view.ScaleToAsync(1.0, 200, Easing.SpringOut);
    }
}
