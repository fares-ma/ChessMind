using ChessMind.Maui.Models;
using ChessMind.Maui.Pages;
using ChessMind.Maui.Services;
using Microsoft.Maui.Networking;

namespace ChessMind.Maui;

public sealed partial class App : Application
{
    private readonly AppStateService _state;
    private readonly IServiceProvider _services;
    private Window? _mainWindow;

    public App(AppStateService state, IServiceProvider services)
    {
        _state = state;
        _services = services;
        InitializeComponent();

        _state.SettingsChanged += () => MainThread.BeginInvokeOnMainThread(SyncTheme);
        _state.OnboardingCompleted += () => MainThread.BeginInvokeOnMainThread(SwitchToMainShell);
        SyncTheme();

        _ = Task.Run(() =>
        {
            try
            {
                // Prewarm embedded compressed databases off the UI thread so first tab open never stalls.
                _ = ChessMind.Core.Data.EndgamesData.All;
                _ = ChessMind.Core.Data.EcoDatabase.Instance;
                _ = ChessMind.Core.Data.PuzzlesDatabase.Instance;
                _ = ChessMind.Core.Data.SampleGamesData.All;
                _ = ChessMind.Core.Data.LotusCoursesDatabase.Instance;
            }
            catch { }
        });

        _ = Task.Run(async () =>
        {
            try
            {
                var api = _services.GetService<ChessMind.Core.Services.ChessMindApiClient>();
                var vault = _services.GetService<AiKeyVaultService>();
                if (api is not null && vault is not null)
                {
                    string key = await vault.GetServerApiKeyAsync();
                    api.Configure(_state.ServerBaseUrl, key);
                    if (api.IsConfigured && (_state.SyncDirty || string.IsNullOrEmpty(_state.LastSyncUtc)))
                    {
                        await _state.SyncNowAsync(api, vault);
                    }
                }
            }
            catch { }
        });

        try
        {
            Connectivity.Current.ConnectivityChanged += OnConnectivityChanged;
        }
        catch { }

        if (_state.ExternalUciEnabled && !string.IsNullOrWhiteSpace(_state.ExternalUciPath) && File.Exists(_state.ExternalUciPath))
        {
            _ = Task.Run(async () =>
            {
                try
                {
                    var engine = _services.GetService<ChessMind.Core.Engine.ChessAiEngine>();
                    if (engine is null) return;
                    var uci = new ChessMind.Core.Engine.UciProcessEngine(_state.ExternalUciPath, _state.ExternalUciThreads);
                    if (await uci.StartAndHandshakeAsync())
                        engine.AttachExternalUciBackend(uci);
                    else
                        await uci.DisposeAsync();
                }
                catch { }
            });
        }
    }

    private void OnConnectivityChanged(object? sender, ConnectivityChangedEventArgs e)
    {
        if (e.NetworkAccess != NetworkAccess.Internet || !_state.SyncDirty)
            return;

        _ = Task.Run(async () =>
        {
            try
            {
                var api = _services.GetService<ChessMind.Core.Services.ChessMindApiClient>();
                var vault = _services.GetService<AiKeyVaultService>();
                if (api is not null && vault is not null)
                    await _state.SyncNowAsync(api, vault);
            }
            catch { }
        });
    }

    private void SyncTheme()
    {
        UserAppTheme = _state.ThemePreference switch
        {
            AppThemePreference.Dark => AppTheme.Dark,
            AppThemePreference.Light => AppTheme.Light,
            _ => AppTheme.Unspecified,
        };
    }

    protected override Window CreateWindow(IActivationState? activationState)
    {
        Page rootPage = _state.HasCompletedOnboarding
            ? _services.GetRequiredService<AppShell>()
            : _services.GetRequiredService<OnboardingPage>();

        _mainWindow = new Window(rootPage);
        return _mainWindow;
    }

    private void SwitchToMainShell()
    {
        if (_mainWindow is null) return;
        var shell = _services.GetRequiredService<AppShell>();
        if (_state.PreferredFocus == UserFocusOption.Endgames)
            _state.RequestOpenTrainSection(1);
        else if (_state.PreferredFocus == UserFocusOption.Foundations)
            _state.RequestOpenTrainSection(2);

        _mainWindow.Page = shell;

        if (_state.PreferredFocus is UserFocusOption.Endgames or UserFocusOption.Foundations)
            _ = shell.GoToAsync("//puzzles");
    }
}
