package com.chessmind.chessmind

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Calendar
import java.util.concurrent.TimeUnit

class DailyReminderReceiver : BroadcastReceiver() {
    companion object {
        const val CHANNEL_ID = "chessmind_daily_reminder"
        const val COACH_CHANNEL_ID = "chessmind_coach_analysis"
        const val ACTION_COACH_BG_SYNC = "com.chessmind.chessmind.ACTION_COACH_BG_SYNC"
        const val EXTRA_IS_ARABIC = "is_arabic"
        const val EXTRA_IS_TEST = "is_test"
        const val EXTRA_NOTIFICATION_ROUTE = "notification_route"

        private const val NOTIFICATION_ID = 7101
        private const val COACH_NOTIFICATION_ID = 7105
        private const val REMINDER_REQ_CODE = 7100
        private const val BG_SYNC_REQ_CODE = 7106
        private const val BG_SYNC_WORK_NAME = "chessmind_coach_bg_sync"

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

        private fun buildBgSyncPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context.applicationContext, DailyReminderReceiver::class.java).apply {
                action = ACTION_COACH_BG_SYNC
            }
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            return PendingIntent.getBroadcast(
                context.applicationContext,
                BG_SYNC_REQ_CODE,
                intent,
                piFlags
            )
        }

        fun configureBackgroundSyncAlarm(context: Context, enabled: Boolean): Boolean {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            if (am != null) {
                val pending = buildBgSyncPendingIntent(context)
                am.cancel(pending)
                pending.cancel()
            }
            return try {
                val wm = WorkManager.getInstance(context.applicationContext)
                if (!enabled) {
                    wm.cancelUniqueWork(BG_SYNC_WORK_NAME)
                } else {
                    val constraints = Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build()
                    val request = PeriodicWorkRequestBuilder<CoachSyncWorker>(
                        3,
                        TimeUnit.HOURS
                    )
                        .setConstraints(constraints)
                        .build()
                    wm.enqueueUniquePeriodicWork(
                        BG_SYNC_WORK_NAME,
                        ExistingPeriodicWorkPolicy.UPDATE,
                        request
                    )
                }
                true
            } catch (_: Exception) {
                false
            }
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

        private fun canPostNotifications(context: Context): Boolean {
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
                return false
            }
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                return false
            }
            return true
        }

        fun showReminderNotification(context: Context, isArabic: Boolean, isTest: Boolean) {
            if (!canPostNotifications(context)) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val name = if (isArabic) "تذكير التدريب اليومي" else "Daily Training Reminder"
                val channel = NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT)
                nm.createNotificationChannel(channel)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(EXTRA_NOTIFICATION_ROUTE, "/puzzles")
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
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
                .setSmallIcon(R.drawable.ic_stat_chessmind)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)

            if (contentIntent != null) {
                builder.setContentIntent(contentIntent)
            }
            nm.notify(NOTIFICATION_ID, builder.build())
        }

        fun showCoachAnalysisNotification(
            context: Context,
            title: String,
            body: String,
            route: String = "/flashcards"
        ) {
            if (!canPostNotifications(context)) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val isAr = java.util.Locale.getDefault().language.startsWith("ar")
                val channel = NotificationChannel(
                    COACH_CHANNEL_ID,
                    if (isAr) "تحليل المباريات والأخطاء" else "ChessMind Coach Analysis",
                    NotificationManager.IMPORTANCE_HIGH
                )
                nm.createNotificationChannel(channel)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(EXTRA_NOTIFICATION_ROUTE, route)
            }
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val contentIntent = if (launchIntent != null) {
                PendingIntent.getActivity(context, COACH_NOTIFICATION_ID, launchIntent, piFlags)
            } else null

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, COACH_CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
                .setSmallIcon(R.drawable.ic_stat_chessmind)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)

            if (contentIntent != null) {
                builder.setContentIntent(contentIntent)
            }
            nm.notify(COACH_NOTIFICATION_ID, builder.build())
        }

        private fun httpGetText(urlStr: String, acceptHeader: String = "application/json"): String? {
            var conn: HttpURLConnection? = null
            return try {
                conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 10000
                    readTimeout = 12000
                    setRequestProperty("User-Agent", "ChessMind/9.2.1")
                    setRequestProperty("Accept", acceptHeader)
                }
                if (conn.responseCode in 200..299) {
                    BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { it.readText() }
                } else {
                    null
                }
            } catch (_: Exception) {
                null
            } finally {
                conn?.disconnect()
            }
        }

        internal fun checkNewOnlineGamesAndNotify(context: Context) {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val lichessUser = (prefs.getString("flutter.settings_lichess_user", "") ?: "").trim()
            val chessComUser = (prefs.getString("flutter.settings_chesscom_user", "") ?: "").trim().lowercase()
            if (lichessUser.isEmpty() && chessComUser.isEmpty()) return

            val locale = prefs.getString("flutter.settings_locale", "ar") ?: "ar"
            val isArabic = locale != "en"
            val notifiedRaw = prefs.getString("flutter.coach_notified_game_ids_csv", "") ?: ""
            val notifiedIds = notifiedRaw.split(",").map { it.trim() }.filter { it.isNotEmpty() }.toMutableSet()
            val newlyDetected = mutableListOf<String>()

            if (lichessUser.isNotEmpty()) {
                val enc = URLEncoder.encode(lichessUser, "UTF-8")
                val ndjson = httpGetText(
                    "https://lichess.org/api/games/user/$enc?max=10&pgnInJson=true",
                    "application/x-ndjson"
                )
                if (!ndjson.isNullOrBlank()) {
                    for (line in ndjson.lineSequence()) {
                        val trimmed = line.trim()
                        if (trimmed.isEmpty()) continue
                        try {
                            val obj = JSONObject(trimmed)
                            val gid = "lichess_" + obj.optString("id", "").trim()
                            if (gid != "lichess_" && !notifiedIds.contains(gid)) {
                                newlyDetected.add(gid)
                            }
                        } catch (_: Exception) {}
                    }
                }
            }

            if (chessComUser.isNotEmpty()) {
                val enc = URLEncoder.encode(chessComUser, "UTF-8")
                val archTxt = httpGetText("https://api.chess.com/pub/player/$enc/games/archives")
                if (!archTxt.isNullOrBlank()) {
                    try {
                        val archArr = JSONObject(archTxt).optJSONArray("archives")
                        if (archArr != null && archArr.length() > 0) {
                            val latestUrl = archArr.optString(archArr.length() - 1, "")
                            if (latestUrl.isNotEmpty()) {
                                val monthTxt = httpGetText(latestUrl)
                                if (!monthTxt.isNullOrBlank()) {
                                    val gamesArr = JSONObject(monthTxt).optJSONArray("games")
                                    if (gamesArr != null) {
                                        val start = (gamesArr.length() - 10).coerceAtLeast(0)
                                        for (i in (gamesArr.length() - 1) downTo start) {
                                            val gObj = gamesArr.optJSONObject(i) ?: continue
                                            val gUrl = gObj.optString("url", "").trim()
                                            val tail = gUrl.substringAfterLast('/', "")
                                            if (tail.isNotEmpty()) {
                                                val gid = "chess.com_$tail"
                                                if (!notifiedIds.contains(gid)) {
                                                    newlyDetected.add(gid)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } catch (_: Exception) {}
                }
            }

            // Seed initial baseline quietly without spamming notifications on first background sync
            if (notifiedRaw.isBlank()) {
                if (newlyDetected.isNotEmpty()) {
                    val baseline = newlyDetected.asReversed().distinct().takeLast(250)
                    prefs.edit()
                        .putString("flutter.coach_notified_game_ids_csv", baseline.joinToString(","))
                        .apply()
                }
                return
            }

            // Only notify once at least 3 new completed games have accumulated since last digest
            if (newlyDetected.size >= 3 && canPostNotifications(context)) {
                notifiedIds.addAll(newlyDetected.asReversed())
                val trimmedSet = if (notifiedIds.size > 250) {
                    notifiedIds.toList().takeLast(250)
                } else {
                    notifiedIds.toList()
                }
                prefs.edit()
                    .putString("flutter.coach_notified_game_ids_csv", trimmedSet.joinToString(","))
                    .apply()

                val count = newlyDetected.size
                val title = if (isArabic) {
                    "تحليل مبارياتك الـ $count الأخيرة جاهز 🎯"
                } else {
                    "Analysis Ready for Your Last $count Games 🎯"
                }
                val body = if (isArabic) {
                    "افتح تقرير المدرب لمراجعة الأخطاء والفرص الضائعة، واكتشف ما تحتاج للتدرب عليه الآن."
                } else {
                    "Tap to review the mistakes you made, missed tactics, and your personalized study plan!"
                }
                showCoachAnalysisNotification(context, title, body, "/coach-report")
            }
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
            val hasAccounts = !(prefs.getString("flutter.settings_lichess_user", "").isNullOrBlank() &&
                prefs.getString("flutter.settings_chesscom_user", "").isNullOrBlank())
            if (hasAccounts) {
                configureBackgroundSyncAlarm(context, true)
            }
            return
        }

        if (action == ACTION_COACH_BG_SYNC) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val work = OneTimeWorkRequestBuilder<CoachSyncWorker>()
                .setConstraints(constraints)
                .build()
            WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(
                "chessmind_coach_bg_sync_once",
                ExistingWorkPolicy.KEEP,
                work
            )
            return
        }

        val isArabic = intent?.getBooleanExtra(EXTRA_IS_ARABIC, true) ?: true
        val isTest = intent?.getBooleanExtra(EXTRA_IS_TEST, false) ?: false
        showReminderNotification(context, isArabic, isTest)
    }
}
