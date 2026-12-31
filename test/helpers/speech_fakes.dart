import 'dart:async';
import 'dart:io';

import 'package:klipo_mobile/speech/asr_model_store.dart';
import 'package:klipo_mobile/speech/asr_models.dart';
import 'package:klipo_mobile/speech/speech_recognizer.dart';

/// Hears [words] in every file, after [gate] completes when given; or fails
/// with [failure]. Records what it was asked.
class FakeRecognizer implements SpeechRecognizer {
  FakeRecognizer({this.words = const [], this.gate, this.failure});

  final List<SpeechWord> words;
  final Completer<void>? gate;
  final String? failure;
  final heardUris = <String>[];
  final asked = <({String language, bool vad})>[];
  var cancelled = 0;

  @override
  Future<bool> available() async => true;

  @override
  SpeechJob transcribe({
    required String uri,
    required AsrModelPaths models,
    required String language,
    bool vad = false,
  }) {
    heardUris.add(uri);
    asked.add((language: language, vad: vad));
    final cancel = Completer<List<SpeechWord>>();
    Future<List<SpeechWord>> run() async {
      await gate?.future;
      if (failure case final code?) throw SpeechException(code);
      return words;
    }

    return SpeechJob(Future.any([run(), cancel.future]), () {
      cancelled++;
      cancel.completeError(const SpeechException('cancelled'));
    });
  }
}

/// Has every model at once, without downloading; or, [offline], none and no
/// way to get them.
class FakeModelStore extends AsrModelStore {
  FakeModelStore({this.offline = false})
    : super(() async => Directory.systemTemp, (_) => throw 'no');

  final bool offline;

  @override
  Future<AsrModelPaths> ensure(AsrPack pack) async {
    if (offline) throw const SocketException('offline');
    return const AsrModelPaths(pack: 'p.tzf', vad: 'v.onnx');
  }
}
