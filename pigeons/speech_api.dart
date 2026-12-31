// Bridge contract of on-device speech recognition (lib/speech).
// Regenerate with: dart run pigeon --input pigeons/speech_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/speech/generated/speech_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/com/klipo/klipo_mobile/speech/SpeechApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.klipo.klipo_mobile.speech',
      errorClassName: 'SpeechApiError',
    ),
    dartPackageName: 'klipo_mobile',
  ),
)
/// A recognized word, in microseconds from the start of the file.
class SpeechWordMessage {
  SpeechWordMessage({
    required this.text,
    required this.startUs,
    required this.endUs,
  });

  String text;
  int startUs;
  int endUs;
}

/// Errors are SpeechApiError with code: `unavailable` (no recognizer on this
/// device), `models` (the model files cannot be loaded), `no_audio`,
/// `unsupported_file`, `permission_lost` or `cancelled`.
@HostApi()
abstract class SpeechApi {
  /// Whether this device can run the recognizer (its native library loads).
  bool available();

  /// Recognizes [language] (one code of the pack, such as "es") in the sound
  /// of the media at [uri], with the unpacked models at [packPath] and
  /// [vadPath]. With [vad] the speech detector skips what is not speech
  /// (voice-overs); without it singing over music counts too (songs).
  @async
  List<SpeechWordMessage> transcribe(
    int requestId,
    String uri,
    String packPath,
    String vadPath,
    String language,
    bool vad,
  );

  /// Stops [transcribe] request [requestId], which then fails as `cancelled`.
  void cancel(int requestId);
}
