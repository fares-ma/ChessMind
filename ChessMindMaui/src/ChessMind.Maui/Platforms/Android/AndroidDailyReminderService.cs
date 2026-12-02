using Android.App;
using Android.Content;
using ChessMind.Maui.Services;
using Microsoft.Maui.ApplicationModel;

namespace ChessMind.Maui.Platforms.Android;

public sealed class AndroidDailyReminderService : IDailyReminderService
{
    private const int RequestCode = 7100;

    public async Task<bool> EnableDailyReminderAsync(int hour, int minute, bool isArabic)
    {
        if (OperatingSystem.IsAndroidVersionAtLeast(33))
        {
            PermissionStatus status = await Permissions.CheckStatusAsync<Permissions.PostNotifications>();
            if (status != PermissionStatus.Granted)
                status = await Permissions.RequestAsync<Permissions.PostNotifications>();
            if (status != PermissionStatus.Granted)
                return false;
        }

        Context context = global::Android.App.Application.Context;
        var alarm = context.GetSystemService(Context.AlarmService) as AlarmManager;
        if (alarm is null) return false;

        PendingIntent? pending = BuildPendingIntent(context, isArabic);
        if (pending is null) return false;

        DateTime now = DateTime.Now;
        DateTime next = new(now.Year, now.Month, now.Day, Math.Clamp(hour, 0, 23), Math.Clamp(minute, 0, 59), 0);
        if (next <= now)
            next = next.AddDays(1);

        long triggerUtcMillis = new DateTimeOffset(next).ToUnixTimeMilliseconds();
        alarm.Cancel(pending);
        alarm.SetInexactRepeating(AlarmType.RtcWakeup, triggerUtcMillis, AlarmManager.IntervalDay, pending);
        return true;
    }

    public Task DisableDailyReminderAsync()
    {
        Context context = global::Android.App.Application.Context;
        var alarm = context.GetSystemService(Context.AlarmService) as AlarmManager;
        PendingIntent? pending = BuildPendingIntent(context, isArabic: true);
        if (alarm is not null && pending is not null)
        {
            alarm.Cancel(pending);
            pending.Cancel();
        }
        return Task.CompletedTask;
    }

    public async Task<bool> SendTestNotificationAsync(bool isArabic)
    {
        if (OperatingSystem.IsAndroidVersionAtLeast(33))
        {
            PermissionStatus status = await Permissions.CheckStatusAsync<Permissions.PostNotifications>();
            if (status != PermissionStatus.Granted)
                status = await Permissions.RequestAsync<Permissions.PostNotifications>();
            if (status != PermissionStatus.Granted)
                return false;
        }

        DailyReminderReceiver.ShowReminderNotification(global::Android.App.Application.Context, isArabic, isTest: true);
        return true;
    }

    private static PendingIntent? BuildPendingIntent(Context context, bool isArabic)
    {
        var intent = new Intent(context, typeof(DailyReminderReceiver));
        intent.PutExtra(DailyReminderReceiver.ExtraIsArabic, isArabic);
        PendingIntentFlags piFlags = OperatingSystem.IsAndroidVersionAtLeast(23)
            ? (PendingIntentFlags.UpdateCurrent | PendingIntentFlags.Immutable)
            : PendingIntentFlags.UpdateCurrent;
        return PendingIntent.GetBroadcast(
            context,
            RequestCode,
            intent,
            piFlags);
    }
}
