package com.klipo.klipo_mobile

import android.Manifest
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.activity.result.contract.ActivityResultContracts
import com.klipo.klipo_mobile.bridge.AppSettingsApi
import com.klipo.klipo_mobile.bridge.AppVersionMessage
import com.klipo.klipo_mobile.bridge.EngineApi
import com.klipo.klipo_mobile.bridge.EngineBridge
import com.klipo.klipo_mobile.bridge.EngineEventsApi
import com.klipo.klipo_mobile.bridge.FrameStoreApi
import com.klipo.klipo_mobile.bridge.FrameStoreBridge
import com.klipo.klipo_mobile.bridge.MediaPermissionApi
import com.klipo.klipo_mobile.bridge.MediaPermissionBridge
import com.klipo.klipo_mobile.bridge.MediaProbeApi
import com.klipo.klipo_mobile.bridge.MediaProbeBridge
import com.klipo.klipo_mobile.bridge.PickerBridge
import com.klipo.klipo_mobile.bridge.ProjectStorageApi
import com.klipo.klipo_mobile.bridge.ProjectStorageBridge
import com.klipo.klipo_mobile.bridge.ThumbnailApi
import com.klipo.klipo_mobile.bridge.ThumbnailBridge
import com.klipo.klipo_mobile.bridge.VideoPickerApi
import com.klipo.klipo_mobile.gallery.GalleryApi
import com.klipo.klipo_mobile.gallery.GalleryBridge
import com.klipo.klipo_mobile.picker.MediaPermission
import com.klipo.klipo_mobile.picker.MediaPicker
import com.klipo.klipo_mobile.speech.SpeechApi
import com.klipo.klipo_mobile.speech.SpeechBridge
import com.klipo.klipo_mobile.speech.SpeechTranscriber
import com.klipo.klipo_mobile.voiceover.MicPermission
import com.klipo.klipo_mobile.voiceover.VoiceoverApi
import com.klipo.klipo_mobile.voiceover.VoiceoverBridge
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    // Activity result launchers must be registered before the activity starts.
    private val mediaPicker = MediaPicker(this)
    private val mediaPermission = MediaPermission(this)
    private val micPermission = MicPermission(this)
    private var voiceover: VoiceoverBridge? = null

    // Only shows the export progress; exporting works without it.
    private val notificationPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) {}
    private var engineBridge: EngineBridge? = null
    private var thumbnailBridge: ThumbnailBridge? = null
    private var speechBridge: SpeechBridge? = null
    private var galleryBridge: GalleryBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val engine = klipo.engine
        val coordinator = klipo.exportCoordinator
        val bridge = EngineBridge(
            context = applicationContext,
            inspector = engine,
            previews = engine,
            coordinator = coordinator,
            textures = flutterEngine.renderer,
            events = EngineEventsApi(messenger),
            onExportStarting = ::askForNotifications,
        )
        engineBridge = bridge
        coordinator.events = bridge
        EngineApi.setUp(messenger, bridge)
        MediaProbeApi.setUp(messenger, MediaProbeBridge(engine))
        val thumbnails = ThumbnailBridge(engine)
        thumbnailBridge = thumbnails
        ThumbnailApi.setUp(messenger, thumbnails)
        FrameStoreApi.setUp(messenger, FrameStoreBridge(engine, engine))
        ProjectStorageApi.setUp(messenger, ProjectStorageBridge(applicationContext))
        VideoPickerApi.setUp(messenger, PickerBridge(mediaPicker))
        MediaPermissionApi.setUp(messenger, MediaPermissionBridge(mediaPermission))
        galleryBridge = GalleryBridge(applicationContext).also { GalleryApi.setUp(messenger, it) }
        val voiceoverBridge = VoiceoverBridge(applicationContext, micPermission, engine::registerPrivateDirectory)
        voiceover = voiceoverBridge
        VoiceoverApi.setUp(messenger, voiceoverBridge)
        speechBridge = SpeechBridge(SpeechTranscriber(applicationContext)).also { SpeechApi.setUp(messenger, it) }
        AppSettingsApi.setUp(messenger, object : AppSettingsApi {
            override fun setDarkTheme(dark: Boolean) = applyNightMode(dark)
            override fun appVersion(): AppVersionMessage = readAppVersion()
            override fun openUrl(url: String) = openInBrowser(url)
        })
    }

    @Suppress("DEPRECATION")
    private fun readAppVersion(): AppVersionMessage {
        val info = packageManager.getPackageInfo(packageName, 0)
        return AppVersionMessage(info.versionName ?: "", info.longVersionCode)
    }

    private fun openInBrowser(url: String) {
        // resolveActivity() needs <queries> since Android 11; trying is simpler.
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        } catch (_: ActivityNotFoundException) {
            // No browser installed: nothing to open.
        }
    }

    /** Remembered by Android: the next splash screen uses the app's theme (Android 12+). */
    private fun applyNightMode(dark: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        getSystemService(UiModeManager::class.java)?.setApplicationNightMode(
            if (dark) UiModeManager.MODE_NIGHT_YES else UiModeManager.MODE_NIGHT_NO,
        )
    }

    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) return
        notificationPermission.launch(permission)
    }

    // The recognizer's models (~80 MB) are the first thing to give back.
    @Suppress("DEPRECATION")
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (isMemoryPressure(level)) speechBridge?.trimMemory()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EngineApi.setUp(messenger, null)
        MediaProbeApi.setUp(messenger, null)
        ThumbnailApi.setUp(messenger, null)
        FrameStoreApi.setUp(messenger, null)
        ProjectStorageApi.setUp(messenger, null)
        thumbnailBridge?.dispose()
        thumbnailBridge = null
        VideoPickerApi.setUp(messenger, null)
        MediaPermissionApi.setUp(messenger, null)
        GalleryApi.setUp(messenger, null)
        galleryBridge?.dispose()
        galleryBridge = null
        VoiceoverApi.setUp(messenger, null)
        SpeechApi.setUp(messenger, null)
        speechBridge?.dispose()
        speechBridge = null
        voiceover?.dispose()
        voiceover = null
        AppSettingsApi.setUp(messenger, null)
        engineBridge?.dispose()
        engineBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
