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
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportJob
import com.klipo.klipo_mobile.engine.ExportListener
import com.klipo.klipo_mobile.engine.ExportWarning
import com.klipo.klipo_mobile.engine.MediaInfo
import com.klipo.klipo_mobile.engine.isOutOfSpace
import kotlinx.coroutines.CompletableDeferred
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

    // State of the output being exported; the batch runs them one by one.
    private var done = false
    private var finished: CompletableDeferred<Unit>? = null
    private var index = 0
    private var total = 1
    private var label = ""

    // Set when the rest of the batch must be skipped (cancelled or timed out).
    private var aborted = false
    private var saved = 0
    private var failed = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val request = ExportCoordinator.takePending()
        startInForeground()
        if (request == null) {
            // Cancelled before starting, or restarted by the system.
            stop()
            return START_NOT_STICKY
        }
        ExportCoordinator.service = this
        scope.launch { exportAll(request) }
        return START_NOT_STICKY
    }

    fun cancelExport() = abort(EngineException(EngineErrorCode.CANCELLED, "Export cancelled"))

    override fun onTimeout(startId: Int, fgsType: Int) {
        // The system limits how long media processing may run in the background.
        abort(EngineException(EngineErrorCode.EXPORT_FAILED, "Export timed out"))
    }

    /** Stops the current output and skips the rest of the batch. */
    private fun abort(error: EngineException) {
        aborted = true
        job?.cancel()
        if (!done) {
            fail(error)
        } else if (index < total - 1) {
            // Between two outputs: Dart still waits for the next one.
            ExportCoordinator.finish()
            repeat(if (error.code == EngineErrorCode.CANCELLED) 1 else total - 1 - index) {
                ExportCoordinator.events?.onFailed(error)
            }
        }
    }

    override fun onDestroy() {
        job?.cancel()
        if (!done) discardOutput()
        ExportStorage.clearTemp(this)
        ExportCoordinator.finish()
        if (ExportCoordinator.service === this) ExportCoordinator.service = null
        scope.cancel()
        super.onDestroy()
    }

    /** Exports every target in turn inside this one foreground session. */
    private suspend fun exportAll(request: ExportRequest) {
        total = request.targets.size
        for ((i, target) in request.targets.withIndex()) {
            if (aborted) break
            beginTarget(i, target)
            exportOne(request, target)
        }
        finishBatch()
    }

    private fun beginTarget(i: Int, target: ExportTarget) {
        index = i
        done = false
        job = null
        output = null
        lastNotifiedPercent = -1
        finished = CompletableDeferred()
        label = target.targetShortSide?.let { "${it}p" } ?: "Original"
        ExportCoordinator.currentIndex = i
        ExportCoordinator.currentPercent = 0
        notify(notification(0))
    }

    /** Runs one target and returns once it ended, saved or failed. */
    private suspend fun exportOne(request: ExportRequest, target: ExportTarget) {
        val clips = request.clips
        try {
            ExportStorage.clearTemp(this)
            val created = withContext(Dispatchers.IO) {
                val created = ExportOutput.create(this@ExportService, target.fileName ?: displayName())
                val sources = clips.filterNot { it.isImage }.map { it.sourceUri }.distinct()
                val infos = sources.associateWith { engine.probe(it) }
                val durations = infos.mapValues { it.value.durationUs }
                val ratio = pixelRatio(infos.values, target.targetShortSide)
                if (!ExportStorage.hasRoomFor(this@ExportService, clips, request.audios, durations, created.copies, ratio)) {
                    created.discard()
                    throw EngineException(EngineErrorCode.NO_SPACE, "Not enough free space")
                }
                created
            }
            output = created
            if (done) {
                discardOutput()
            } else {
                job = engine.startExport(clips, request.audios, request.canvas, target.targetShortSide, request.overlays, created.path, Listener(created))
            }
        } catch (e: EngineException) {
            fail(e)
        } catch (e: IOException) {
            fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot create the output", e))
        }
        finished?.await()
    }

    /** Output pixels over native pixels, from the largest video's short side. */
    private fun pixelRatio(infos: Collection<MediaInfo>, targetShortSide: Int?): Double {
        if (targetShortSide == null) return 1.0
        val native = infos.maxOfOrNull { minOf(it.width, it.height) } ?: return 1.0
        if (native <= 0 || targetShortSide >= native) return 1.0
        val factor = targetShortSide.toDouble() / native
        return factor * factor
    }

    /** Ends the session: one summary notification for the whole batch. */
    private fun finishBatch() {
        ExportCoordinator.finish()
        when {
            saved > 0 -> notifyResultIfInBackground(if (saved > 1) "Videos guardados en la galería" else "Video guardado en la galería")
            failed > 0 -> notifyResultIfInBackground("No se pudo exportar el video")
        }
        stop()
    }

    private inner class Listener(private val target: ExportOutput) : ExportListener {
        override fun onProgress(percent: Int) {
            if (done || percent == lastNotifiedPercent) return
            lastNotifiedPercent = percent
            ExportCoordinator.currentPercent = percent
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
        saved++
        // The last one frees the coordinator before Dart hears about it.
        if (index == total - 1) ExportCoordinator.finish()
        ExportCoordinator.events?.onCompleted(uri, warnings)
        finished?.complete(Unit)
    }

    private fun fail(error: EngineException) {
        if (done) return
        done = true
        discardOutput()
        if (error.code != EngineErrorCode.CANCELLED) failed++
        if (error.code == EngineErrorCode.CANCELLED) aborted = true
        if (aborted || index == total - 1) ExportCoordinator.finish()
        ExportCoordinator.events?.onFailed(error)
        // A timeout skips the rest of the batch: report each skipped output.
        if (aborted && error.code != EngineErrorCode.CANCELLED) {
            repeat(total - 1 - index) { ExportCoordinator.events?.onFailed(error) }
        }
        finished?.complete(Unit)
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
            .setContentTitle(
                when {
                    percent == null -> "Guardando en la galería"
                    total > 1 -> "Exportando ${index + 1} de $total · $label"
                    else -> "Exportando video"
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

    private fun notify(notification: Notification, id: Int = NOTIFICATION_ID) {
        getSystemService(NotificationManager::class.java).notify(id, notification)
    }

    private fun createChannel() {
        val channel = NotificationChannel(CHANNEL_ID, "Exportación", NotificationManager.IMPORTANCE_LOW)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun displayName(): String =
        "Klipo_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date()) + ".mp4"

    private companion object {
        const val CHANNEL_ID = "export"
        const val NOTIFICATION_ID = 1
        const val RESULT_NOTIFICATION_ID = 2
    }
}
