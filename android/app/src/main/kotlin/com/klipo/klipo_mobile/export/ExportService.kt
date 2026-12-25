package com.klipo.klipo_mobile.export

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import com.klipo.klipo_mobile.EngineHolder
import com.klipo.klipo_mobile.MainActivity
import com.klipo.klipo_mobile.R
import com.klipo.klipo_mobile.engine.CanvasAspect
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportJob
import com.klipo.klipo_mobile.engine.ExportListener
import com.klipo.klipo_mobile.engine.ExportWarning
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Runs the export in the foreground so it survives leaving the app: checks
 * the free space, writes a temporary file, publishes it in the gallery and
 * always deletes the temporary file (on success, failure or cancellation).
 */
class ExportService : Service() {
    private val scope = MainScope()
    private val engine by lazy { EngineHolder.get(this) }
    private var job: ExportJob? = null
    private var output: ExportOutput? = null
    private var lastNotifiedPercent = -1
    private var done = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val canvas = ExportCoordinator.pendingCanvas
        val clips = ExportCoordinator.takePendingClips()
        startInForeground()
        if (clips == null) {
            // Cancelled before starting, or restarted by the system.
            stop()
            return START_NOT_STICKY
        }
        ExportCoordinator.service = this
        scope.launch { export(clips, canvas) }
        return START_NOT_STICKY
    }

    fun cancelExport() {
        job?.cancel()
        fail(EngineException(EngineErrorCode.CANCELLED, "Export cancelled"))
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // The system limits how long media processing may run in the background.
        job?.cancel()
        fail(EngineException(EngineErrorCode.EXPORT_FAILED, "Export timed out"))
    }

    override fun onDestroy() {
        job?.cancel()
        if (!done) discardOutput()
        ExportStorage.clearTemp(this)
        if (ExportCoordinator.service === this) ExportCoordinator.service = null
        scope.cancel()
        super.onDestroy()
    }

    private suspend fun export(clips: List<EngineClip>, canvas: CanvasAspect?) {
        try {
            ExportStorage.clearTemp(this)
            val target = withContext(Dispatchers.IO) {
                val target = ExportOutput.create(this@ExportService, displayName())
                val durations = clips.map { it.sourceUri }.distinct()
                    .associateWith { engine.probe(it).durationUs }
                if (!ExportStorage.hasRoomFor(this@ExportService, clips, durations, target.copies)) {
                    target.discard()
                    throw EngineException(EngineErrorCode.NO_SPACE, "Not enough free space")
                }
                target
            }
            output = target
            if (done) {
                discardOutput()
                return
            }
            job = engine.startExport(clips, canvas, target.path, Listener(target))
        } catch (e: EngineException) {
            fail(e)
        } catch (e: IOException) {
            fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot create the output", e))
        }
    }

    private inner class Listener(private val target: ExportOutput) : ExportListener {
        override fun onProgress(percent: Int) {
            if (done || percent == lastNotifiedPercent) return
            lastNotifiedPercent = percent
            notify(notification(percent))
            ExportCoordinator.events?.onProgress(percent)
        }

        override fun onCompleted(warnings: List<ExportWarning>) {
            if (done) return
            notify(notification(null))
            scope.launch {
                try {
                    val uri = withContext(Dispatchers.IO) { target.publish() }
                    succeed(uri.toString(), warnings)
                } catch (e: IOException) {
                    fail(EngineException(EngineErrorCode.NO_SPACE.takeIf { e.isOutOfSpace() } ?: EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot save", e))
                } catch (e: SecurityException) {
                    fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot save", e))
                }
            }
        }

        override fun onFailed(error: EngineException) = fail(error)
    }

    private fun succeed(uri: String, warnings: List<ExportWarning>) {
        if (done) return
        done = true
        output = null
        ExportCoordinator.finish()
        ExportCoordinator.events?.onCompleted(uri, warnings)
        notifyResultIfInBackground("Video guardado en la galería")
        stop()
    }

    private fun fail(error: EngineException) {
        if (done) return
        done = true
        discardOutput()
        ExportCoordinator.finish()
        ExportCoordinator.events?.onFailed(error)
        if (error.code != EngineErrorCode.CANCELLED) notifyResultIfInBackground("No se pudo exportar el video")
        stop()
    }

    private fun discardOutput() {
        val target = output ?: return
        output = null
        // Off the main thread: deleting a large file can take a moment.
        Thread { runCatching { target.discard() } }.start()
    }

    private fun stop() {
        ExportStorage.clearTemp(this)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** The dialog shows the result in the app; elsewhere, a notification does. */
    private fun notifyResultIfInBackground(title: String) {
        val state = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(state)
        if (state.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND) return
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_export)
            .setContentTitle(title)
            .setAutoCancel(true)
            .setContentIntent(openAppIntent())
            .build()
        notify(notification, RESULT_NOTIFICATION_ID)
    }

    private fun openAppIntent(): PendingIntent = PendingIntent.getActivity(
        this,
        0,
        Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE,
    )

    private fun startInForeground() {
        createChannel()
        val type = if (Build.VERSION.SDK_INT >= 35) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
        } else {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        }
        // Not ServiceCompat: on API 34+ it masks the type to the API 34 types,
        // which drops mediaProcessing and leaves "none" (rejected).
        startForeground(NOTIFICATION_ID, notification(0), type)
    }

    /** [percent] null means the final save to the gallery. */
    private fun notification(percent: Int?): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_export)
            .setContentTitle(if (percent == null) "Guardando en la galería" else "Exportando video")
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

    private fun notify(notification: Notification, id: Int = NOTIFICATION_ID) {
        getSystemService(NotificationManager::class.java).notify(id, notification)
    }

    private fun createChannel() {
        val channel = NotificationChannel(CHANNEL_ID, "Exportación", NotificationManager.IMPORTANCE_LOW)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun displayName(): String =
        "Klipo_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date()) + ".mp4"

    private fun Throwable.isOutOfSpace(): Boolean =
        generateSequence(this) { it.cause }.any { it.message?.contains("ENOSPC") == true }

    private companion object {
        const val CHANNEL_ID = "export"
        const val NOTIFICATION_ID = 1
        const val RESULT_NOTIFICATION_ID = 2
    }
}
