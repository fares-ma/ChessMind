package com.chessmind.chessmind

import android.content.Context
import androidx.work.Worker
import androidx.work.WorkerParameters

/**
 * Battery-safe WorkManager worker that periodically checks linked Lichess/Chess.com
 * accounts for newly completed games and surfaces a study notification when 3+ accumulate.
 */
class CoachSyncWorker(
    appContext: Context,
    workerParams: WorkerParameters
) : Worker(appContext, workerParams) {

    override fun doWork(): Result {
        return try {
            DailyReminderReceiver.checkNewOnlineGamesAndNotify(applicationContext)
            Result.success()
        } catch (_: Exception) {
            Result.retry()
        }
    }
}
