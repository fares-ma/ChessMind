using Android.App;
using Android.Content;
using Android.OS;

namespace ChessMind.Maui.Platforms.Android;

[BroadcastReceiver(Enabled = true, Exported = false)]
public sealed class DailyReminderReceiver : BroadcastReceiver
{
    public const string ChannelId = "fares_chess_daily_reminder";
    public const string ExtraIsArabic = "extra_is_arabic";
    public const int NotificationId = 7101;

    public override void OnReceive(Context? context, Intent? intent)
    {
        if (context is null) return;
        bool isAr = intent?.GetBooleanExtra(ExtraIsArabic, true) ?? true;
        ShowReminderNotification(context, isAr);
    }

    internal static void ShowReminderNotification(Context context, bool isArabic, bool isTest = false)
    {
        var manager = context.GetSystemService(Context.NotificationService) as NotificationManager;
        if (manager is null) return;

        if (OperatingSystem.IsAndroidVersionAtLeast(26))
        {
            var channel = new NotificationChannel(
                ChannelId,
                isArabic ? "تذكير التدريب اليومي" : "Daily Chess Reminder",
                NotificationImportance.Default)
            {
                Description = isArabic
                    ? "تذكير يومي للحفاظ على سلسلة التدريب والافتتاحيات في فارس الشطرنج"
                    : "Daily reminder to keep your Fares Chess training streak alive",
            };
            manager.CreateNotificationChannel(channel);
        }

        var launchIntent = new Intent(context, typeof(MainActivity));
        launchIntent.SetFlags(ActivityFlags.NewTask | ActivityFlags.ClearTop | ActivityFlags.SingleTop);
        PendingIntentFlags piFlags = OperatingSystem.IsAndroidVersionAtLeast(23)
            ? (PendingIntentFlags.UpdateCurrent | PendingIntentFlags.Immutable)
            : PendingIntentFlags.UpdateCurrent;
        PendingIntent? tapIntent = PendingIntent.GetActivity(
            context,
            0,
            launchIntent,
            piFlags);

        string title = isTest
            ? (isArabic ? "تجربة إشعار فارس الشطرنج ♞" : "Fares Chess Notification Test ♞")
            : (isArabic ? "وقت تدريب الشطرنج اليومي ♞" : "Time for your daily chess session ♞");
        string body = isArabic
            ? "حافظ على سلسلة أيامك بحل 3 ألغاز أو مراجعة خط افتتاحي الآن."
            : "Keep your streak alive with a quick tactical sprint or opening drill.";

        int iconRes = context.ApplicationInfo?.Icon is int appIcon && appIcon != 0
            ? appIcon
            : global::Android.Resource.Drawable.IcDialogInfo;

        Notification.Builder builder = OperatingSystem.IsAndroidVersionAtLeast(26)
            ? new Notification.Builder(context, ChannelId)
            : new Notification.Builder(context);

        builder
            .SetSmallIcon(iconRes)
            .SetContentTitle(title)
            .SetContentText(body)
            .SetAutoCancel(true);

        if (tapIntent is not null)
            builder.SetContentIntent(tapIntent);

        Notification? notification = builder.Build();
        if (notification is not null)
            manager.Notify(isTest ? NotificationId + 1 : NotificationId, notification);
    }
}
