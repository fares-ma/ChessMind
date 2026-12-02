using ChessMind.Maui.Services;

namespace ChessMind.Maui;

public sealed partial class AppShell : Shell
{
    private readonly AppStateService _state;

    public AppShell(AppStateService state)
    {
        _state = state;
        InitializeComponent();

        Routing.RegisterRoute(nameof(Pages.GameAnalysisPage), typeof(Pages.GameAnalysisPage));

        _state.SettingsChanged += OnSettingsChanged;
        ApplyThemeAndLocalization();
    }

    private void OnSettingsChanged() => MainThread.BeginInvokeOnMainThread(ApplyThemeAndLocalization);

    private void ApplyThemeAndLocalization()
    {
        var p = _state.Palette;
        var s = _state.Strings;
        bool isAr = _state.IsArabic;

        FlowDirection = isAr ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        Title = s.AppTitle;

        OpeningsTab.Title = s.NavOpenings;
        PuzzlesTab.Title = s.NavPuzzles;
        GamesTab.Title = s.NavGames;
        PlayTab.Title = s.NavPlay;
        ProfileTab.Title = s.NavProfile;

        SetTabBarBackgroundColor(this, p.Surface);
        SetTabBarForegroundColor(this, p.Primary);
        SetTabBarTitleColor(this, p.Primary);
        SetTabBarUnselectedColor(this, p.TextMuted);
        SetBackgroundColor(this, p.Bg);
        SetForegroundColor(this, p.Text);
        SetTitleColor(this, p.Text);
    }
}
