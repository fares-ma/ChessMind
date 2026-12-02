package com.chessmind.chessmind

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.SoundPool
import android.os.Build
import android.os.Bundle
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private companion object {
        const val TTS_CHANNEL = "com.chessmind.chessmind/tts"
        const val REMINDER_CHANNEL = "com.chessmind.chessmind/reminder"
        const val SFX_CHANNEL = "com.chessmind.chessmind/sfx"
        const val REQ_NOTIF_PERM = 7102
        const val REMINDER_REQ_CODE = 7100
    }

    private var tts: TextToSpeech? = null
    private var ttsReady: Boolean = false
    private var soundPool: SoundPool? = null
    private val loadedSfxIds = mutableMapOf<String, Int>()
    private val readySfxIds = mutableSetOf<Int>()
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingScheduleArgs: Triple<Int, Int, Boolean>? = null
    private var pendingTestIsArabic: Boolean? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initTtsSafely()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initTtsSafely()
        initSoundPoolSafely()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SFX_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "preload" -> {
                        val assets = call.argument<List<String>>("assets") ?: emptyList()
                        for (path in assets) {
                            preloadSfxAsset(path)
                        }
                        result.success(true)
                    }
                    "play" -> {
                        val asset = call.argument<String>("asset") ?: ""
                        val volume = (call.argument<Double>("volume") ?: 0.85).toFloat().coerceIn(0f, 1f)
                        result.success(playSfxAsset(asset, volume))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TTS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val lang = call.argument<String>("lang") ?: "en-US"
                        val rate = (call.argument<Double>("rate") ?: 0.96)
                            .toFloat()
                            .coerceIn(0.25f, 2.0f)
                        result.success(speakText(text, lang, rate))
                    }
                    "stop" -> {
                        try {
                            tts?.stop()
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "isAvailable" -> {
                        result.success(ttsReady && tts != null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REMINDER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleDaily" -> {
                        val hour = (call.argument<Int>("hour") ?: 20).coerceIn(0, 23)
                        val minute = (call.argument<Int>("minute") ?: 0).coerceIn(0, 59)
                        val isArabic = call.argument<Boolean>("isArabic") ?: true
                        if (hasNotificationPermission()) {
                            result.success(scheduleDailyReminder(hour, minute, isArabic))
                        } else {
                            pendingPermResult = result
                            pendingScheduleArgs = Triple(hour, minute, isArabic)
                            pendingTestIsArabic = null
                            requestNotificationPermission()
                        }
                    }
                    "cancelDaily" -> {
                        cancelDailyReminder()
                        result.success(true)
                    }
                    "sendTest" -> {
                        val isArabic = call.argument<Boolean>("isArabic") ?: true
                        if (hasNotificationPermission()) {
                            DailyReminderReceiver.showReminderNotification(applicationContext, isArabic, true)
                            result.success(true)
                        } else {
                            pendingPermResult = result
                            pendingScheduleArgs = null
                            pendingTestIsArabic = isArabic
                            requestNotificationPermission()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < 33) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF_PERM)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIF_PERM) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            val res = pendingPermResult
            val sched = pendingScheduleArgs
            val testAr = pendingTestIsArabic
            pendingPermResult = null
            pendingScheduleArgs = null
            pendingTestIsArabic = null
            if (res != null) {
                if (!granted) {
                    res.success(false)
                } else if (sched != null) {
                    res.success(scheduleDailyReminder(sched.first, sched.second, sched.third))
                } else if (testAr != null) {
                    DailyReminderReceiver.showReminderNotification(applicationContext, testAr, true)
                    res.success(true)
                } else {
                    res.success(true)
                }
            }
        }
    }

    private fun scheduleDailyReminder(hour: Int, minute: Int, isArabic: Boolean): Boolean {
        return DailyReminderReceiver.scheduleDailyAlarm(applicationContext, hour, minute, isArabic)
    }

    private fun cancelDailyReminder() {
        DailyReminderReceiver.cancelDailyAlarm(applicationContext)
    }

    private fun initTtsSafely() {
        if (tts != null) return
        try {
            tts = TextToSpeech(this, this)
        } catch (_: Exception) {
            tts = null
            ttsReady = false
        }
    }

    override fun onInit(status: Int) {
        ttsReady = status == TextToSpeech.SUCCESS
    }

    private fun speakText(text: String, lang: String, rate: Float): Boolean {
        val engine = tts
        if (!ttsReady || engine == null || text.isBlank()) {
            return false
        }
        return try {
            val isArabic = lang.startsWith("ar", ignoreCase = true)
            val primaryLocale = if (isArabic) Locale("ar") else Locale.US
            val primaryStatus = engine.setLanguage(primaryLocale)

            if (primaryStatus == TextToSpeech.LANG_MISSING_DATA ||
                primaryStatus == TextToSpeech.LANG_NOT_SUPPORTED
            ) {
                val secondaryLocale = if (isArabic) Locale("ar", "SA") else Locale.getDefault()
                val secondaryStatus = engine.setLanguage(secondaryLocale)
                if (secondaryStatus == TextToSpeech.LANG_MISSING_DATA ||
                    secondaryStatus == TextToSpeech.LANG_NOT_SUPPORTED
                ) {
                    val defaultStatus = engine.setLanguage(Locale.getDefault())
                    if (defaultStatus == TextToSpeech.LANG_MISSING_DATA ||
                        defaultStatus == TextToSpeech.LANG_NOT_SUPPORTED
                    ) {
                        return false
                    }
                }
            }

            engine.setSpeechRate(rate)
            val status = engine.speak(
                text,
                TextToSpeech.QUEUE_FLUSH,
                null,
                "chessmind_coach_${System.currentTimeMillis()}"
            )
            status == TextToSpeech.SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    private fun initSoundPoolSafely() {
        if (soundPool != null) return
        try {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            soundPool = SoundPool.Builder()
                .setMaxStreams(6)
                .setAudioAttributes(attrs)
                .build().apply {
                    setOnLoadCompleteListener { _, sampleId, status ->
                        if (status == 0) {
                            readySfxIds.add(sampleId)
                        }
                    }
                }
        } catch (_: Exception) {
            soundPool = null
        }
    }

    private fun preloadSfxAsset(flutterAssetPath: String): Int? {
        val pool = soundPool ?: return null
        loadedSfxIds[flutterAssetPath]?.let { return it }
        return try {
            val afd = assets.openFd("flutter_assets/$flutterAssetPath")
            val id = pool.load(afd, 1)
            afd.close()
            loadedSfxIds[flutterAssetPath] = id
            id
        } catch (_: Exception) {
            null
        }
    }

    private fun playSfxAsset(flutterAssetPath: String, volume: Float): Boolean {
        val pool = soundPool ?: return false
        val id = loadedSfxIds[flutterAssetPath] ?: preloadSfxAsset(flutterAssetPath) ?: return false
        return try {
            if (readySfxIds.contains(id)) {
                pool.play(id, volume, volume, 1, 0, 1.0f) > 0
            } else {
                // First call while async decoding: schedule play immediately once decoded
                pool.play(id, volume, volume, 1, 0, 1.0f) >= 0
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        try {
            soundPool?.release()
        } catch (_: Exception) {
        } finally {
            soundPool = null
            loadedSfxIds.clear()
            readySfxIds.clear()
        }
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (_: Exception) {
        } finally {
            tts = null
            ttsReady = false
        }
        super.onDestroy()
    }
}
