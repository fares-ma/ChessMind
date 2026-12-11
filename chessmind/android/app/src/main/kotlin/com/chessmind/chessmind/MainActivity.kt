package com.chessmind.chessmind

import android.Manifest
import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.SoundPool
import android.os.Build
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Collections
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private companion object {
        const val TTS_CHANNEL = "com.chessmind.chessmind/tts"
        const val REMINDER_CHANNEL = "com.chessmind.chessmind/reminder"
        const val SFX_CHANNEL = "com.chessmind.chessmind/sfx"
        const val OAUTH_CHANNEL = "com.chessmind.chessmind/oauth"
        const val APP_ICON_CHANNEL = "com.chessmind.chessmind/app_icon"
        const val SHARE_CHANNEL = "com.chessmind.chessmind/share"
        const val REQ_NOTIF_PERM = 7102

        private val APP_ICON_ALIASES = listOf(
            ".MainActivityAliasClassic",
            ".MainActivityAliasLotus",
            ".MainActivityAliasBlue",
            ".MainActivityAliasEmerald",
            ".MainActivityAliasViolet",
            ".MainActivityAliasGold",
            ".MainActivityAliasCrimson",
        )
    }

    private var tts: TextToSpeech? = null
    private var ttsReady: Boolean = false
    @Volatile
    private var activeUtteranceId: String? = null
    private var soundPool: SoundPool? = null
    private val loadedSfxIds = mutableMapOf<String, Int>()
    private val readySfxIds = Collections.synchronizedSet(mutableSetOf<Int>())
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingScheduleArgs: Triple<Int, Int, Boolean>? = null
    private var pendingTestIsArabic: Boolean? = null
    private var pendingCoachNotification: Triple<String, String, String>? = null
    private var oauthChannel: MethodChannel? = null
    private var reminderChannel: MethodChannel? = null
    private var ttsChannel: MethodChannel? = null
    private var pendingOAuthCallbackUri: String? = null
    private var pendingNotificationRoute: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initTtsSafely()
        captureIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureIncomingIntent(intent)
    }

    private fun captureIncomingIntent(intent: Intent?) {
        val uri = intent?.dataString
        // Always keep the value pending and clear it only once Dart confirms it
        // handled the live call. On a cold start (e.g. process death while the
        // user was in the browser) the channel exists before the Dart isolate
        // runs, so a fire-and-forget invoke is silently dropped and the OAuth
        // code / notification route was lost. If the message is dropped or no
        // handler is registered yet, consumePending*() picks it up later.
        if (uri != null && uri.startsWith("chessmind://auth", ignoreCase = true)) {
            pendingOAuthCallbackUri = uri
            oauthChannel?.invokeMethod("onCallback", uri, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (pendingOAuthCallbackUri == uri) pendingOAuthCallbackUri = null
                }
                override fun error(code: String, msg: String?, details: Any?) {}
                override fun notImplemented() {}
            })
        }
        val notifRoute = intent?.getStringExtra(DailyReminderReceiver.EXTRA_NOTIFICATION_ROUTE)
        if (!notifRoute.isNullOrBlank()) {
            intent.removeExtra(DailyReminderReceiver.EXTRA_NOTIFICATION_ROUTE)
            pendingNotificationRoute = notifRoute
            reminderChannel?.invokeMethod("onNotificationRoute", notifRoute, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (pendingNotificationRoute == notifRoute) pendingNotificationRoute = null
                }
                override fun error(code: String, msg: String?, details: Any?) {}
                override fun notImplemented() {}
            })
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initTtsSafely()
        initSoundPoolSafely()

        oauthChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OAUTH_CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingCallback" -> {
                        val uri = pendingOAuthCallbackUri
                        pendingOAuthCallbackUri = null
                        result.success(uri)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_ICON_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIcon" -> {
                        val alias = call.argument<String>("alias")
                        if (alias != null && APP_ICON_ALIASES.contains(alias)) {
                            try {
                                val pm = applicationContext.packageManager
                                val pkg = applicationContext.packageName
                                val targetCn = ComponentName(pkg, "$pkg$alias")
                                // Enable target alias first only if not already enabled.
                                if (pm.getComponentEnabledSetting(targetCn) != PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                                    pm.setComponentEnabledSetting(
                                        targetCn,
                                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                                        PackageManager.DONT_KILL_APP,
                                    )
                                }
                                for (other in APP_ICON_ALIASES) {
                                    if (other != alias) {
                                        val otherCn = ComponentName(pkg, "$pkg$other")
                                        val state = pm.getComponentEnabledSetting(otherCn)
                                        val effectiveEnabled = state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                                            (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && other == ".MainActivityAliasClassic")
                                        if (effectiveEnabled) {
                                            pm.setComponentEnabledSetting(
                                                otherCn,
                                                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                                                PackageManager.DONT_KILL_APP,
                                            )
                                        }
                                    }
                                }
                                val verified = pm.getComponentEnabledSetting(targetCn) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                                result.success(verified)
                            } catch (e: Exception) {
                                result.error("ICON_SWITCH_FAILED", e.message, null)
                            }
                        } else {
                            result.error("INVALID_ALIAS", "Unknown icon alias: $alias", null)
                        }
                    }
                    "getActiveIcon" -> {
                        try {
                            val pm = applicationContext.packageManager
                            val pkg = applicationContext.packageName
                            var active: String? = null
                            for (alias in APP_ICON_ALIASES) {
                                val cn = ComponentName(pkg, "$pkg$alias")
                                val state = pm.getComponentEnabledSetting(cn)
                                if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                                    (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && alias == ".MainActivityAliasClassic")
                                ) {
                                    active = alias
                                    break
                                }
                            }
                            result.success(active ?: ".MainActivityAliasClassic")
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "sharePng") {
                    val bytes = call.argument<ByteArray>("bytes")
                    val rawName = call.argument<String>("fileName") ?: "chessmind_card.png"
                    val shareText = call.argument<String>("text") ?: ""
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("EMPTY_IMAGE", "PNG bytes cannot be empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val safeBase = rawName
                            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
                            .ifBlank { "chessmind_card.png" }
                        val finalName = if (safeBase.endsWith(".png", ignoreCase = true)) {
                            safeBase
                        } else {
                            "$safeBase.png"
                        }
                        val dir = File(cacheDir, "shared_cards").apply { mkdirs() }
                        val outFile = File(dir, finalName)
                        outFile.writeBytes(bytes)
                        val uri = FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            outFile
                        )
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/png"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            if (shareText.isNotBlank()) {
                                putExtra(Intent.EXTRA_TEXT, shareText)
                            }
                            clipData = ClipData.newRawUri("ChessMind Card", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooserIntent = Intent.createChooser(sendIntent, "Share ChessMind Card").apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(chooserIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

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

        ttsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TTS_CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val lang = call.argument<String>("lang") ?: "en-US"
                        val rate = (call.argument<Double>("rate") ?: 0.96)
                            .toFloat()
                            .coerceIn(0.25f, 2.0f)
                        val volume = (call.argument<Double>("volume") ?: 1.0)
                            .toFloat()
                            .coerceIn(0.0f, 1.0f)
                        result.success(speakText(text, lang, rate, volume))
                    }
                    "stop" -> {
                        activeUtteranceId = null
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
        }

        reminderChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REMINDER_CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingRoute" -> {
                        val r = pendingNotificationRoute
                        pendingNotificationRoute = null
                        result.success(r)
                    }
                    "configureBackgroundSync" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(DailyReminderReceiver.configureBackgroundSyncAlarm(applicationContext, enabled))
                    }
                    "sendCoachAnalysis" -> {
                        val title = call.argument<String>("title") ?: "ChessMind"
                        val body = call.argument<String>("body") ?: ""
                        val route = call.argument<String>("route") ?: "/flashcards"
                        if (hasNotificationPermission()) {
                            DailyReminderReceiver.showCoachAnalysisNotification(applicationContext, title, body, route)
                            result.success(true)
                        } else {
                            setPendingPermissionRequest(result)
                            pendingScheduleArgs = null
                            pendingTestIsArabic = null
                            pendingCoachNotification = Triple(title, body, route)
                            requestNotificationPermission()
                        }
                    }
                    "scheduleDaily" -> {
                        val hour = (call.argument<Int>("hour") ?: 20).coerceIn(0, 23)
                        val minute = (call.argument<Int>("minute") ?: 0).coerceIn(0, 59)
                        val isArabic = call.argument<Boolean>("isArabic") ?: true
                        if (hasNotificationPermission()) {
                            result.success(scheduleDailyReminder(hour, minute, isArabic))
                        } else {
                            setPendingPermissionRequest(result)
                            pendingScheduleArgs = Triple(hour, minute, isArabic)
                            pendingTestIsArabic = null
                            pendingCoachNotification = null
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
                            setPendingPermissionRequest(result)
                            pendingScheduleArgs = null
                            pendingTestIsArabic = isArabic
                            pendingCoachNotification = null
                            requestNotificationPermission()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun setPendingPermissionRequest(result: MethodChannel.Result) {
        pendingPermResult?.let { prev ->
            try {
                prev.success(false)
            } catch (_: Exception) {
            }
        }
        pendingPermResult = result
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
            val coachNotif = pendingCoachNotification
            pendingPermResult = null
            pendingScheduleArgs = null
            pendingTestIsArabic = null
            pendingCoachNotification = null
            if (res != null) {
                if (!granted) {
                    res.success(false)
                } else if (sched != null) {
                    res.success(scheduleDailyReminder(sched.first, sched.second, sched.third))
                } else if (testAr != null) {
                    DailyReminderReceiver.showReminderNotification(applicationContext, testAr, true)
                    res.success(true)
                } else if (coachNotif != null) {
                    DailyReminderReceiver.showCoachAnalysisNotification(
                        applicationContext,
                        coachNotif.first,
                        coachNotif.second,
                        coachNotif.third
                    )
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
        if (ttsReady) {
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) {
                    if (utteranceId == null || utteranceId != activeUtteranceId) return
                    activeUtteranceId = null
                    runOnUiThread {
                        ttsChannel?.invokeMethod("onFinished", null)
                    }
                }
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    if (utteranceId == null || utteranceId != activeUtteranceId) return
                    activeUtteranceId = null
                    runOnUiThread {
                        ttsChannel?.invokeMethod("onFinished", null)
                    }
                }
                override fun onError(utteranceId: String?, errorCode: Int) {
                    if (utteranceId == null || utteranceId != activeUtteranceId) return
                    activeUtteranceId = null
                    runOnUiThread {
                        ttsChannel?.invokeMethod("onFinished", null)
                    }
                }
            })
        }
    }

    private fun speakText(
        text: String,
        lang: String,
        rate: Float,
        volume: Float = 1.0f,
    ): Boolean {
        val engine = tts
        if (!ttsReady || engine == null || text.isBlank()) {
            return false
        }
        return try {
            val isArabic = lang.startsWith("ar", ignoreCase = true)
            // Never fall back Arabic text to Locale.getDefault() (English mangles Arabic words).
            val candidates = if (isArabic) {
                listOf(Locale("ar", "SA"), Locale("ar", "EG"), Locale("ar"))
            } else {
                listOf(Locale.US, Locale.ENGLISH, Locale.getDefault())
            }
            var chosen = false
            for (loc in candidates) {
                val res = engine.setLanguage(loc)
                if (res != TextToSpeech.LANG_MISSING_DATA && res != TextToSpeech.LANG_NOT_SUPPORTED) {
                    chosen = true
                    break
                }
            }
            if (!chosen) return false

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                try {
                    val targetLang = if (isArabic) "ar" else "en"
                    val bestVoice = engine.voices
                        ?.filter {
                            it.locale != null &&
                                it.locale.language.equals(targetLang, ignoreCase = true) &&
                                !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                        }
                        ?.sortedWith(
                            compareByDescending<android.speech.tts.Voice> { !it.isNetworkConnectionRequired }
                                .thenByDescending { it.quality }
                                .thenByDescending {
                                    isArabic && (it.locale.country.equals("SA", ignoreCase = true) ||
                                        it.locale.country.equals("EG", ignoreCase = true))
                                }
                        )
                        ?.firstOrNull()
                    if (bestVoice != null) {
                        engine.voice = bestVoice
                    }
                } catch (_: Exception) {
                }
            }

            val effectiveRate = if (isArabic) (rate * 0.94f).coerceIn(0.6f, 1.5f) else rate
            engine.setSpeechRate(effectiveRate)
            val uttId = "chessmind_coach_${System.nanoTime()}"
            activeUtteranceId = uttId
            val params = Bundle().apply {
                putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume.coerceIn(0.0f, 1.0f))
            }
            val status = engine.speak(
                text,
                TextToSpeech.QUEUE_FLUSH,
                params,
                uttId
            )
            if (status != TextToSpeech.SUCCESS) {
                activeUtteranceId = null
            }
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
            val id = assets.openFd("flutter_assets/$flutterAssetPath").use { afd ->
                pool.load(afd, 1)
            }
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
            pool.play(id, volume, volume, 1, 0, 1.0f) > 0
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        pendingPermResult?.let { prev ->
            try {
                prev.success(false)
            } catch (_: Exception) {
            }
        }
        pendingPermResult = null
        pendingScheduleArgs = null
        pendingTestIsArabic = null
        pendingCoachNotification = null
        oauthChannel = null
        reminderChannel = null
        ttsChannel = null
        activeUtteranceId = null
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
