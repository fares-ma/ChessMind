using System.Globalization;
using Microsoft.Maui.Media;

namespace ChessMind.Maui.Services;

/// <summary>
/// Optional audio coach using native platform Text-to-Speech (iOS AVSpeechSynthesizer,
/// Android TextToSpeech, Windows SpeechSynthesizer) with instant cancellation.
/// </summary>
public sealed class MauiVoiceCoachService
{
    private CancellationTokenSource? _cts;
    private Locale? _arLocale;
    private Locale? _enLocale;
    private bool _localesLoaded;

    public async Task SpeakAsync(string text, bool isArabic)
    {
        if (string.IsNullOrWhiteSpace(text)) return;

        Stop();
        _cts = new CancellationTokenSource();
        CancellationToken ct = _cts.Token;

        try
        {
            if (!_localesLoaded)
            {
                _localesLoaded = true;
                IEnumerable<Locale> locales = await TextToSpeech.Default.GetLocalesAsync();
                foreach (Locale l in locales)
                {
                    if (_arLocale is null && l.Language.StartsWith("ar", StringComparison.OrdinalIgnoreCase))
                        _arLocale = l;
                    if (_enLocale is null && l.Language.StartsWith("en", StringComparison.OrdinalIgnoreCase))
                        _enLocale = l;
                }
            }

            var options = new SpeechOptions
            {
                Locale = isArabic ? (_arLocale ?? _enLocale) : _enLocale,
                Volume = 0.95f,
                Pitch = 1.0f,
            };

            await TextToSpeech.Default.SpeakAsync(text, options, ct);
        }
        catch (OperationCanceledException) { }
        catch
        {
            // Ignore devices without a speech synthesizer installed
        }
    }

    public void Stop()
    {
        _cts?.Cancel();
        _cts?.Dispose();
        _cts = null;
    }
}
