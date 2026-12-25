import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../export/domain/export_failure.dart';
import '../../engine/engine_providers.dart';

/// Source time covered by each value of [audioLevelsProvider].
const audioLevelStepUs = 50000;

/// Loudness of the sound of a source (0 silent, 255 loudest), one value per
/// [audioLevelStepUs], for drawing its waveform. Empty when the source has no
/// sound or cannot be read any more. Other failures (e.g. the decoder busy
/// while the preview loads the same audio) fail the provider, which Riverpod
/// retries with a growing delay.
final audioLevelsProvider = FutureProvider.family<Uint8List, String>((
  ref,
  uri,
) async {
  try {
    return await ref
        .watch(mediaProbeProvider)
        .audioLevels(uri, stepUs: audioLevelStepUs);
  } on EngineFailure catch (failure) {
    if (failure.kind == EngineFailureKind.noAudio ||
        failure.kind == EngineFailureKind.permissionLost) {
      return Uint8List(0);
    }
    rethrow;
  }
});
