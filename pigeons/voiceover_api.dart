// Bridge contract of the optional voice-over module (lib/features/voiceover).
// Regenerate with: dart run pigeon --input pigeons/voiceover_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/features/voiceover/generated/voiceover_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/com/klipo/klipo_mobile/voiceover/VoiceoverApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.klipo.klipo_mobile.voiceover',
      errorClassName: 'VoiceoverApiError',
    ),
    dartPackageName: 'klipo_mobile',
  ),
)
/// Whether the app may record from the microphone.
enum MicPermissionMessage {
  granted,

  /// Not granted, but the system dialog can still be shown.
  denied,

  /// Not granted and Android no longer shows the dialog: only the app
  /// settings can change it.
  permanentlyDenied,
}

/// A finished recording.
class VoiceTakeMessage {
  VoiceTakeMessage({required this.uri, required this.durationUs});

  /// file:// URI of the .m4a in the app's private storage.
  String uri;
  int durationUs;
}

@HostApi()
abstract class VoiceoverApi {
  /// What the app may do now, without asking.
  MicPermissionMessage micStatus();

  /// Shows the system dialog; without one (Android no longer asks) returns
  /// the current status.
  @async
  MicPermissionMessage micRequest();

  /// Opens the system settings page of the app.
  void openAppSettings();

  /// Starts recording AAC in .m4a (mono, 44.1 kHz, 128 kbps); returns once the
  /// microphone is capturing.
  @async
  void start();

  /// Stops the recording started by [start] and returns the saved file.
  @async
  VoiceTakeMessage stop();

  /// Stops and deletes the recording in progress, if any.
  @async
  void cancel();

  /// Deletes a take returned by [stop] that was discarded. Only files inside
  /// the app's voice-over directory are touched; anything else is ignored.
  @async
  void deleteTake(String uri);
}
