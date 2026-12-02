package com.chessmind.chessmind

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

class DailyReminderReceiver : BroadcastReceiver() {
    companion object {
        const val CHANNEL_ID = "chessmind_daily_reminder"
        const val EXTRA_IS_ARABIC = "is_arabic"
        const val EXTRA_IS_TEST = "is_test"
        private const val NOTIFICATION_ID = 7101
        private const val REMINDER_REQ_CODE = 7100

        fun buildPendingIntent(context: Context, isArabic: Boolean): PendingIntent {
            val intent = Intent(context.applicationContext, DailyReminderReceiver::class.java).apply {
                putExtra(EXTRA_IS_ARABIC, isArabic)
            }
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            return PendingIntent.getBroadcast(
                context.applicationContext,
                REMINDER_REQ_CODE,
                intent,
                piFlags
            )
        }

        fun scheduleDailyAlarm(context: Context, hour: Int, minute: Int, isArabic: Boolean): Boolean {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
            val pending = buildPendingIntent(context, isArabic)
            val cal = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
                set(Calendar.MINUTE, minute.coerceIn(0, 59))
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                if (timeInMillis <= System.currentTimeMillis()) {
                    add(Calendar.DAY_OF_YEAR, 1)
                }
            }
            am.cancel(pending)
            am.setInexactRepeating(
                AlarmManager.RTC_WAKEUP,
                cal.timeInMillis,
                AlarmManager.INTERVAL_DAY,
                pending
            )
            return true
        }

        fun cancelDailyAlarm(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val pending = buildPendingIntent(context, true)
            am.cancel(pending)
            pending.cancel()
        }

        fun showReminderNotification(context: Context, isArabic: Boolean, isTest: Boolean) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val name = if (isArabic) "تذكير التدريب اليومي" else "Daily Training Reminder"
                val channel = NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT)
                nm.createNotificationChannel(channel)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val contentIntent = if (launchIntent != null) {
                PendingIntent.getActivity(context, 0, launchIntent, piFlags)
            } else null

            val title = when {
                isTest && isArabic -> "عقل الشطرنج — تنبيه تجريبي"
                isTest -> "ChessMind — Test Reminder"
                isArabic -> "وقت تدريبك الشطرنجي اليوم!"
                else -> "Time for your daily ChessMind drill!"
            }
            val body = if (isArabic) {
                "حافظ على سلسلتك اليومية بألغاز التكتيك ومراجعة الافتتاحيات."
            } else {
                "Keep your streak alive with a quick tactics & opening session."
            }

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                android.app.Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                android.app.Notification.Builder(context)
            }
                .setSmallIcon(context.applicationInfo.icon)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)

            if (contentIntent != null) {
                builder.setContentIntent(contentIntent)
            }
            nm.notify(NOTIFICATION_ID, builder.build())
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action
        if (action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val enabled = prefs.getBoolean("flutter.settings_reminder_enabled", false)
            if (enabled) {
                val hour = prefs.getLong("flutter.settings_reminder_hour", 20L).toInt().coerceIn(0, 23)
                val minute = prefs.getLong("flutter.settings_reminder_minute", 0L).toInt().coerceIn(0, 59)
                val locale = prefs.getString("flutter.settings_locale", "ar") ?: "ar"
                scheduleDailyAlarm(context, hour, minute, locale != "en")
            }
            return
        }
        val isArabic = intent?.getBooleanExtra(EXTRA_IS_ARABIC, true) ?: true
        val isTest = intent?.getBooleanExtra(EXTRA_IS_TEST, false) ?: false
        showReminderNotification(context, isArabic, isTest)
    }
}
