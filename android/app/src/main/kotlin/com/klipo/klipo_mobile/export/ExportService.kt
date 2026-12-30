package com.klipo.klipo_mobile.export

import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.ServiceCompat
import com.klipo.klipo_mobile.klipo
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Runs the export in the foreground so it survives leaving the app. The work is [BatchRunner]'s (it checks the
 * free space, writes a temporary file, publishes it in the gallery and always deletes the temporary file); the
 * notifications are [ExportNotifier]'s. This class only ties them to the service lifecycle.
 *
 * Threads: every callback (onStartCommand, onTimeout, the coroutines of the MainScope) runs on the main thread.
 */
class ExportService : Service() {
    private val scope = MainScope()
    private val notifier by lazy { ExportNotifier(this) }
    private val coordinator by lazy { klipo.exportCoordinator }
    private val runner by lazy { BatchRunner(this, scope, klipo.engine, klipo.engine, coordinator, notifier) }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val request = coordinator.takePending()
        if (!startInForeground()) {
            // The system refused the foreground state: nothing can run.
            coordinator.finish()
            coordinator.events?.onFailed(EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot start the export service"))
            stop()
            return START_NOT_STICKY
        }
        if (request == null) {
            // Cancelled before starting, or restarted by the system. A batch already running (cancel + a new start
            // before the first command) must not be killed by the empty command.
            if (!coordinator.store.state.value.running) stop()
            return START_NOT_STICKY
        }
        // Subscribes right away (UNDISPATCHED), so a cancel from now on reaches this export.
        cancelWatcher?.cancel()
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            coordinator.cancelRequests.collect { cancelExport() }
        }.also { cancelWatcher = it }
        scope.launch {
            runner.run(request)
            stop()
        }
        return START_NOT_STICKY
    }

    private var cancelWatcher: Job? = null

    private fun cancelExport() = runner.abort(EngineException(EngineErrorCode.CANCELLED, "Export cancelled"))

    override fun onTimeout(startId: Int, fgsType: Int) {
        // The system limits how long media processing may run in the background.
        runner.abort(EngineException(EngineErrorCode.EXPORT_FAILED, "Export timed out"))
    }

    override fun onDestroy() {
        runner.close()
        ExportStorage.clearTemp(this)
        coordinator.finish()
        scope.cancel()
        super.onDestroy()
    }

    private fun stop() {
        cancelWatcher?.cancel()
        ExportStorage.clearTemp(this)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** False when the system refuses to start the foreground state (restricted background start, missing permission). */
    private fun startInForeground(): Boolean {
        notifier.createChannel()
        val type = if (Build.VERSION.SDK_INT >= 35) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
        } else {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        }
        return try {
            // Not ServiceCompat: on API 34+ it masks the type to the API 34 types,
            // which drops mediaProcessing and leaves "none" (rejected).
            startForeground(ExportNotifier.NOTIFICATION_ID, notifier.progress(coordinator.store.state.value, 0), type)
            true
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cannot start the foreground service", e)
            false
        }
    }

    private companion object {
        const val TAG = "ExportService"
    }
}
