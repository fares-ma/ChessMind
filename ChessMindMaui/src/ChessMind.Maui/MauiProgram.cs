using ChessMind.Core.Engine;
using ChessMind.Core.Services;
using ChessMind.Maui.Pages;
using ChessMind.Maui.Services;
using Microsoft.Extensions.Logging;

namespace ChessMind.Maui;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder
            .UseMauiApp<App>()
            .ConfigureFonts(fonts =>
            {
                fonts.AddFont("Cairo-Regular.ttf", "CairoRegular");
                fonts.AddFont("Cairo-SemiBold.ttf", "CairoSemibold");
                fonts.AddFont("Cairo-Bold.ttf", "CairoBold");
                fonts.AddFont("OpenSans-Regular.ttf", "OpenSansRegular");
                fonts.AddFont("OpenSans-Semibold.ttf", "OpenSansSemibold");
            });

#if DEBUG
        builder.Logging.AddDebug();
#endif

        // Core services
        builder.Services.AddSingleton<ChessAiEngine>();
        builder.Services.AddSingleton<OnlineGameImporter>();
        builder.Services.AddSingleton<LichessCloudService>();
        builder.Services.AddSingleton<ChessMindApiClient>();
        builder.Services.AddSingleton<TourneyRadarService>();
        builder.Services.AddSingleton<ExternalAiCoachService>();

        // App state, vault, sound & voice
        builder.Services.AddSingleton<AppStateService>();
        builder.Services.AddSingleton<AiKeyVaultService>();
        builder.Services.AddSingleton<MauiSoundService>();
        builder.Services.AddSingleton<MauiVoiceCoachService>();
#if ANDROID
        builder.Services.AddSingleton<IDailyReminderService, Platforms.Android.AndroidDailyReminderService>();
#elif IOS
        builder.Services.AddSingleton<IDailyReminderService, Platforms.iOS.IosDailyReminderService>();
#else
        builder.Services.AddSingleton<IDailyReminderService, NoopDailyReminderService>();
#endif

        // Pages & Shell
        builder.Services.AddTransient<OnboardingPage>();
        builder.Services.AddSingleton<OpeningsPage>();
        builder.Services.AddSingleton<TrainPage>();
        builder.Services.AddSingleton<GamesPage>();
        builder.Services.AddSingleton<PlayPage>();
        builder.Services.AddSingleton<ProfilePage>();
        builder.Services.AddSingleton<AppShell>();
        builder.Services.AddSingleton<App>();

        return builder.Build();
    }
}
