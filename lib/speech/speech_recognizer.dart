import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'asr_model_store.dart';
import 'generated/speech_api.g.dart';

/// A recognized word, in microseconds from the start of the media file.
class SpeechWord {
  const SpeechWord(this.text, this.startUs, this.endUs);

  final String text;
  final int startUs;
  final int endUs;

  @override
  String toString() => 'SpeechWord($text, $startUs, $endUs)';
}

/// Why a recognition did not finish: [code] is `unavailable`, `models`,
/// `no_audio`, `unsupported_file`, `permission_lost`, `cancelled` or another
/// failure.
class SpeechException implements Exception {
  const SpeechException(this.code, [this.message]);

  final String code;
  final String? message;

  @override
  String toString() =>
      'SpeechException($code${message == null ? '' : ': $message'})';
}

/// A recognition in progress: [words] completes, or fails with a
/// [SpeechException]; [cancel] stops it (then it fails as `cancelled`).
class SpeechJob {
  const SpeechJob(this.words, this.cancel);

  final Future<List<SpeechWord>> words;
  final void Function() cancel;
}

/// Recognizes the words of a media file on the device.
abstract class SpeechRecognizer {
  /// Whether this device can run the recognizer.
  Future<bool> available();

  /// Recognizes [language] (one code of the pack, such as "es") in the sound
  /// of the media at [uri], with the [models] of that language. With [vad]
  /// only speech counts (voice-overs); without it singing over music counts
  /// too (songs).
  SpeechJob transcribe({
    required String uri,
    required AsrModelPaths models,
    required String language,
    bool vad = false,
  });
}

/// The recognizer of the Android side (tinyasr).
class NativeSpeechRecognizer implements SpeechRecognizer {
  NativeSpeechRecognizer([SpeechApi? api]) : _api = api ?? SpeechApi();

  final SpeechApi _api;
  int _nextId = 0;

  @override
  Future<bool> available() => _guard(_api.available);

  @override
  SpeechJob transcribe({
    required String uri,
    required AsrModelPaths models,
    required String language,
    bool vad = false,
  }) {
    final id = _nextId++;
    final words =
        _guard(
          () =>
              _api.transcribe(id, uri, models.pack, models.vad, language, vad),
        ).then(
          (list) => [
            for (final w in list) SpeechWord(w.text, w.startUs, w.endUs),
          ],
        );
    return SpeechJob(words, () => _api.cancel(id));
  }

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      throw SpeechException(e.code, e.message);
    }
  }
}

final speechRecognizerProvider = Provider<SpeechRecognizer>(
  (ref) => NativeSpeechRecognizer(),
);
