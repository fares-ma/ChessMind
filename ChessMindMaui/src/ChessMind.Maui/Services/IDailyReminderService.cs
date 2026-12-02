namespace ChessMind.Maui.Services;

public interface IDailyReminderService
{
    Task<bool> EnableDailyReminderAsync(int hour, int minute, bool isArabic);
    Task DisableDailyReminderAsync();
    Task<bool> SendTestNotificationAsync(bool isArabic);
}

public sealed class NoopDailyReminderService : IDailyReminderService
{
    public Task<bool> EnableDailyReminderAsync(int hour, int minute, bool isArabic) =>
        Task.FromResult(true);

    public Task DisableDailyReminderAsync() =>
        Task.CompletedTask;

    public Task<bool> SendTestNotificationAsync(bool isArabic) =>
        Task.FromResult(false);
}
