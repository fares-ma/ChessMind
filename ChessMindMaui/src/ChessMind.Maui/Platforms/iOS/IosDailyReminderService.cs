using ChessMind.Maui.Services;
using Foundation;
using UserNotifications;

namespace ChessMind.Maui.Platforms.iOS;

public sealed class IosDailyReminderService : IDailyReminderService
{
    private const string DailyRequestId = "fares_chess_daily_reminder";
    private const string TestRequestId = "fares_chess_test_reminder";

    public async Task<bool> EnableDailyReminderAsync(int hour, int minute, bool isArabic)
    {
        UNUserNotificationCenter center = UNUserNotificationCenter.Current;
        var (granted, _) = await center.RequestAuthorizationAsync(
            UNAuthorizationOptions.Alert | UNAuthorizationOptions.Sound | UNAuthorizationOptions.Badge);
        if (!granted) return false;

        center.RemovePendingNotificationRequests([DailyRequestId]);

        var content = new UNMutableNotificationContent
        {
            Title = isArabic ? "وقت تدريب الشطرنج اليومي ♞" : "Daily Fares Chess Training ♞",
            Body = isArabic
                ? "حافظ على سلسلة أيامك بحل 3 ألغاز أو مراجعة خط افتتاحي الآن."
                : "Keep your streak alive with a tactical sprint or opening drill.",
            Sound = UNNotificationSound.Default,
        };

        var comps = new NSDateComponents
        {
            Hour = Math.Clamp(hour, 0, 23),
            Minute = Math.Clamp(minute, 0, 59),
        };
        var trigger = UNCalendarNotificationTrigger.CreateTrigger(comps, repeats: true);
        var req = UNNotificationRequest.FromIdentifier(DailyRequestId, content, trigger);
        await center.AddNotificationRequestAsync(req);
        return true;
    }

    public Task DisableDailyReminderAsync()
    {
        UNUserNotificationCenter.Current.RemovePendingNotificationRequests([DailyRequestId]);
        return Task.CompletedTask;
    }

    public async Task<bool> SendTestNotificationAsync(bool isArabic)
    {
        UNUserNotificationCenter center = UNUserNotificationCenter.Current;
        var (granted, _) = await center.RequestAuthorizationAsync(
            UNAuthorizationOptions.Alert | UNAuthorizationOptions.Sound);
        if (!granted) return false;

        var content = new UNMutableNotificationContent
        {
            Title = isArabic ? "تجربة إشعار فارس الشطرنج ♞" : "Fares Chess Test Notification ♞",
            Body = isArabic
                ? "التنبيهات مفعّلة بنجاح على جهازك."
                : "Local streak notifications are configured cleanly.",
            Sound = UNNotificationSound.Default,
        };

        var trigger = UNTimeIntervalNotificationTrigger.CreateTrigger(2, repeats: false);
        var req = UNNotificationRequest.FromIdentifier(TestRequestId, content, trigger);
        await center.AddNotificationRequestAsync(req);
        return true;
    }
}
