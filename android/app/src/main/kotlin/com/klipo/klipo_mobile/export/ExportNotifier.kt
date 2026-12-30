package com.klipo.klipo_mobile.export

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import com.klipo.klipo_mobile.MainActivity
import com.klipo.klipo_mobile.R

/** The notifications of an export session: the channel, the ongoing progress and the final result. */
internal class ExportNotifier(private val context: Context) {
    fun createChannel() {
        val channel = NotificationChannel(CHANNEL_ID, context.getString(R.string.export_channel), NotificationManager.IMPORTANCE_LOW)
        manager().createNotificationChannel(channel)
    }

    /** The ongoing notification for the output [state] is on; [percent] null means the final save to the gallery. */
    fun progress(state: ExportSessionState, percent: Int?): Notification {
        val total = maxOf(state.total, 1)
        return NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_export)
            .setContentTitle(
                when {
                    percent == null -> context.getString(R.string.export_saving)
                    // No request: cancelled before the service started, nothing to name yet.
                    state.request == null -> context.getString(R.string.export_preparing)
                    total > 1 -> context.getString(R.string.export_progress_batch, state.index + 1, total, label(state))
                    state.request?.targets?.getOrNull(state.index)?.audioOnly == true ->
                        context.getString(R.string.export_progress_audio)
                    else -> context.getString(R.string.export_progress_single)
                },
            )
            .setContentText(percent?.let { "$it %" })
            .setProgress(100, percent ?: 100, percent == null)
            // Android 12+ otherwise waits up to 10 s before showing it, so
            // short exports never showed their progress.
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setContentIntent(openAppIntent())
            .build()
    }

    fun showProgress(state: ExportSessionState, percent: Int?) = manager().notify(NOTIFICATION_ID, progress(state, percent))

    /** One summary notification for the whole batch: saved if any output was, else failed; none when all were cancelled. */
    fun showResult(state: ExportSessionState) {
        when {
            state.savedCount > 0 -> notifyResultIfInBackground(context.getString(savedTitle(state)))
            state.failedCount > 0 -> notifyResultIfInBackground(context.getString(if (isAudio(state)) R.string.export_failed_audio else R.string.export_failed))
        }
    }

    /** The dialog shows the result in the app; elsewhere, a notification does. */
    private fun notifyResultIfInBackground(title: String) {
        val state = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(state)
        if (state.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND) return
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_export)
            .setContentTitle(title)
            .setAutoCancel(true)
            .setContentIntent(openAppIntent())
            .build()
        manager().notify(RESULT_NOTIFICATION_ID, notification)
    }

    // The session flag, not the request: the request is already cleared when the result is shown.
    private fun isAudio(state: ExportSessionState) = state.audioOnly

    private fun savedTitle(state: ExportSessionState) = when {
        isAudio(state) -> R.string.export_saved_audio
        state.savedCount > 1 -> R.string.export_saved_many
        else -> R.string.export_saved_one
    }

    private fun label(state: ExportSessionState): String {
        val target = state.request?.targets?.getOrNull(state.index)
        return target?.targetShortSide?.let { "${it}p" } ?: context.getString(R.string.export_label_original)
    }

    private fun openAppIntent(): PendingIntent = PendingIntent.getActivity(
        context,
        0,
        Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE,
    )

    private fun manager() = context.getSystemService(NotificationManager::class.java)

    companion object {
        private const val CHANNEL_ID = "export"

        /** Id of the ongoing notification, also the foreground service's. */
        const val NOTIFICATION_ID = 1
        private const val RESULT_NOTIFICATION_ID = 2
    }
}
