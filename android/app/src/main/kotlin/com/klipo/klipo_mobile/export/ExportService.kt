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
import android.util.Log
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
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * Runs the export in the foreground so it survives leaving the app: checks
 * the free space, writes a temporary file, publishes it in the gallery and
 * always deletes the temporary file (on success, failure or cancellation).
 */
class ExportService : Service() {
    private val scope = MainScope()
    private val engine by lazy { EngineHolder.get(this) }
    // Threads: every callback (onStartCommand, onTimeout, the Media3 listener, which uses the main
    // looper, and the MainScope coroutines) runs on the main thread. The state is still safe against
    // other threads: volatile fields and atomic check-and-set on the end of each output.
    @Volatile private var job: ExportJob? = null
    @Volatile private var output: ExportOutput? = null
    @Volatile private var lastNotifiedPercent = -1

    // State of the output being exported; the batch runs them one by one.
    private val done = AtomicBoolean(false)

    // The overlays of this service's batch are closed once: by finishBatch, or by onDestroy when it never ran.
    private val batchEnded = AtomicBoolean(false)
    @Volatile private var finished: CompletableDeferred<Unit>? = null
    @Volatile private var index = 0
    @Volatile private var total = 1
    @Volatile private var label = ""

    // Set when the rest of the batch must be skipped (cancelled or timed out).
    @Volatile private var aborted = false
    private val saved = AtomicInteger(0)
    private val failed = AtomicInteger(0)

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
        if (!done.get()) {
            fail(error)
        } else if (index < total - 1) {
            // Between two outputs: Dart still waits for the next one.
            val skipped = if (error.code == EngineErrorCode.CANCELLED) 1 else total - 1 - index
            recordSkipped(error, skipped)
            ExportCoordinator.finish()
            repeat(skipped) { ExportCoordinator.events?.onFailed(error) }
        }
    }

    override fun onDestroy() {
        job?.cancel()
        endBatch()
        if (!done.get()) discardOutput()
        ExportStorage.clearTemp(this)
        ExportCoordinator.finish()
        if (ExportCoordinator.service === this) ExportCoordinator.service = null
        scope.cancel()
        super.onDestroy()
    }

    /** Exports every target in turn inside this one foreground session. */
    private suspend fun exportAll(request: ExportRequest) {
        total = request.targets.size
        batchEnded.set(false)
        if (!hasRoomForBatch(request)) return
        for ((i, target) in request.targets.withIndex()) {
            if (aborted) break
            beginTarget(i, target)
            exportOne(request, target)
        }
        finishBatch()
    }

    /**
     * Checks once that every output of the batch fits together. When it does not, the whole batch fails at once: the
     * first output reports it and the rest are reported as skipped.
     */
    private suspend fun hasRoomForBatch(request: ExportRequest): Boolean {
        val fits = try {
            withContext(Dispatchers.IO) {
                val sources = request.clips.filterNot { it.isImage }.map { it.sourceUri }.distinct()
                val durations = sources.associateWith { engine.probe(it).durationUs }
                val outputs = request.targets.map { (it.frame?.pixelRatio ?: 1.0) to it.options.quality.factor }
                // Android 10 writes through a temporary copy (see ExportOutput).
                val copies = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) 1 else 2
                ExportStorage.hasRoomForAll(this@ExportService, request.clips, request.audios, durations, outputs, copies)
            }
        } catch (e: EngineException) {
            // Unreadable source: the per-output export reports it with its own error.
            Log.w(TAG, "Cannot estimate the batch size", e)
            true
        }
        if (fits) return true
        beginTarget(0, request.targets.first())
        aborted = true
        fail(EngineException(EngineErrorCode.NO_SPACE, "Not enough free space"))
        finishBatch()
        return false
    }

    private fun beginTarget(i: Int, target: ExportTarget) {
        index = i
        done.set(false)
        job = null
        output = null
        lastNotifiedPercent = -1
        finished = CompletableDeferred()
        label = target.targetShortSide?.let { "${it}p" } ?: getString(R.string.export_label_original)
        ExportCoordinator.store.beginTarget(i)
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
                val ratio = target.frame?.pixelRatio ?: 1.0
                if (!ExportStorage.hasRoomFor(this@ExportService, clips, request.audios, durations, created.copies, ratio, target.options.quality.factor)) {
                    created.discard()
                    throw EngineException(EngineErrorCode.NO_SPACE, "Not enough free space")
                }
                created
            }
            output = created
            if (done.get()) {
                discardOutput()
            } else {
                job = engine.startExport(clips, request.audios, target.frame, target.options, request.overlays, created.path, Listener(created))
            }
        } catch (e: EngineException) {
            Log.w(TAG, "Export of output ${index + 1} failed", e)
            fail(e)
        } catch (e: IOException) {
            Log.w(TAG, "Cannot create the output", e)
            fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot create the output", e))
        }
        finished?.await()
    }

    /** Closes this batch's shared overlays, once; a later batch's are not touched. */
    private fun endBatch() {
        if (batchEnded.compareAndSet(false, true)) engine.endExportBatch()
    }

    /** Ends the session: one summary notification for the whole batch. */
    private fun finishBatch() {
        endBatch()
        ExportCoordinator.finish()
        when {
            saved.get() > 0 -> notifyResultIfInBackground(getString(if (saved.get() > 1) R.string.export_saved_many else R.string.export_saved_one))
            failed.get() > 0 -> notifyResultIfInBackground(getString(R.string.export_failed))
        }
        stop()
    }

    private inner class Listener(private val target: ExportOutput) : ExportListener {
        override fun onProgress(percent: Int) {
            if (done.get() || percent == lastNotifiedPercent) return
            lastNotifiedPercent = percent
            ExportCoordinator.store.setPercent(percent)
            notify(notification(percent))
            ExportCoordinator.events?.onProgress(percent)
        }

        override fun onCompleted(warnings: List<ExportWarning>) {
            if (done.get()) return
            notify(notification(null))
            scope.launch {
                try {
                    val uri = withContext(Dispatchers.IO) { target.publish() }
                    succeed(uri.toString(), warnings)
                } catch (e: IOException) {
                    Log.w(TAG, "Cannot publish the output", e)
                    fail(EngineException(EngineErrorCode.NO_SPACE.takeIf { e.isOutOfSpace() } ?: EngineErrorCode.EXPORT_FAILED, e.message ?: getString(R.string.export_cannot_save), e))
                } catch (e: SecurityException) {
                    Log.w(TAG, "Cannot publish the output", e)
                    fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: getString(R.string.export_cannot_save), e))
                }
            }
        }

        override fun onFailed(error: EngineException) = fail(error)
    }

    private fun succeed(uri: String, warnings: List<ExportWarning>) {
        if (!done.compareAndSet(false, true)) return
        output = null
        saved.incrementAndGet()
        ExportCoordinator.store.record(index, TargetOutcome.Saved(uri, warnings))
        // The last one frees the coordinator before Dart hears about it.
        if (index == total - 1) ExportCoordinator.finish()
        ExportCoordinator.events?.onCompleted(uri, warnings)
        finished?.complete(Unit)
    }

    private fun fail(error: EngineException) {
        if (!done.compareAndSet(false, true)) return
        discardOutput()
        if (error.code != EngineErrorCode.CANCELLED) failed.incrementAndGet()
        if (error.code == EngineErrorCode.CANCELLED) aborted = true
        ExportCoordinator.store.record(index, TargetOutcome.Failed(error))
        // A timeout skips the rest of the batch: report each skipped output.
        val skipped = if (aborted && error.code != EngineErrorCode.CANCELLED) total - 1 - index else 0
        // Recorded before the coordinator is freed, so a re-attached UI sees every outcome.
        recordSkipped(error, skipped)
        if (aborted || index == total - 1) ExportCoordinator.finish()
        ExportCoordinator.events?.onFailed(error)
        repeat(skipped) { ExportCoordinator.events?.onFailed(error) }
        finished?.complete(Unit)
    }

    /** Records [count] outputs after the current one as failed with [error]; the UI is told by the caller. */
    private fun recordSkipped(error: EngineException, count: Int) {
        for (i in index + 1..index + count) ExportCoordinator.store.record(i, TargetOutcome.Failed(error))
    }

    private fun discardOutput() {
        val target = output ?: return
        output = null
        // Off the main thread: deleting a large file can take a moment.
        scope.launch(Dispatchers.IO) {
            runCatching { target.discard() }.onFailure { Log.w(TAG, "Cannot discard the export output", it) }
        }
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
                    percent == null -> getString(R.string.export_saving)
                    total > 1 -> getString(R.string.export_progress_batch, index + 1, total, label)
                    else -> getString(R.string.export_progress_single)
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
        val channel = NotificationChannel(CHANNEL_ID, getString(R.string.export_channel), NotificationManager.IMPORTANCE_LOW)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun displayName(): String =
        "Klipo_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date()) + ".mp4"

    private companion object {
        const val TAG = "ExportService"
        const val CHANNEL_ID = "export"
        const val NOTIFICATION_ID = 1
        const val RESULT_NOTIFICATION_ID = 2
    }
}
