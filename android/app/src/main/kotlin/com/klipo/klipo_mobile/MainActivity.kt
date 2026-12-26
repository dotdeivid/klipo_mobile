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
import com.klipo.klipo_mobile.bridge.MediaPermissionApi
import com.klipo.klipo_mobile.bridge.MediaPermissionBridge
import com.klipo.klipo_mobile.bridge.PickerBridge
import com.klipo.klipo_mobile.bridge.VideoPickerApi
import com.klipo.klipo_mobile.export.ExportCoordinator
import com.klipo.klipo_mobile.gallery.GalleryApi
import com.klipo.klipo_mobile.gallery.GalleryBridge
import com.klipo.klipo_mobile.picker.MediaPermission
import com.klipo.klipo_mobile.picker.MediaPicker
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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val bridge = EngineBridge(
            context = applicationContext,
            engine = EngineHolder.get(this),
            textures = flutterEngine.renderer,
            events = EngineEventsApi(messenger),
            onExportStarting = ::askForNotifications,
        )
        engineBridge = bridge
        ExportCoordinator.events = bridge
        EngineApi.setUp(messenger, bridge)
        VideoPickerApi.setUp(messenger, PickerBridge(mediaPicker))
        MediaPermissionApi.setUp(messenger, MediaPermissionBridge(mediaPermission))
        GalleryApi.setUp(messenger, GalleryBridge(applicationContext))
        val voiceoverBridge = VoiceoverBridge(applicationContext, micPermission)
        voiceover = voiceoverBridge
        VoiceoverApi.setUp(messenger, voiceoverBridge)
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EngineApi.setUp(messenger, null)
        VideoPickerApi.setUp(messenger, null)
        MediaPermissionApi.setUp(messenger, null)
        GalleryApi.setUp(messenger, null)
        VoiceoverApi.setUp(messenger, null)
        voiceover?.dispose()
        voiceover = null
        AppSettingsApi.setUp(messenger, null)
        engineBridge?.dispose()
        engineBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
