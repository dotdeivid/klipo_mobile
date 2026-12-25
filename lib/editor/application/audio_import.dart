import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_providers.dart';
import '../domain/clip.dart';
import 'video_import.dart' show mapConcurrently;

/// Picks sounds and turns them into whole audios for the audio row.
class AudioImporter {
  AudioImporter(this._picker, this._probe);

  final MediaPickerPort _picker;
  final MediaProbe _probe;

  /// Audio files from the file picker, in the order returned; null when the
  /// user cancels.
  Future<List<Clip>?> pickFiles() async {
    final uris = await _picker.pickAudios();
    if (uris.isEmpty) return null;
    return mapConcurrently(uris, _audioOf);
  }

  /// The sound of a video chosen with the file picker, named after the
  /// video's file; null when the user cancels. Fails with
  /// `EngineFailureKind.noAudio` when the video has no sound.
  Future<Clip?> extractFromVideo() async {
    final uri = await _picker.pickVideoFile();
    return uri == null ? null : _audioOf(uri);
  }

  Future<Clip> _audioOf(String uri) async {
    final source = await _probe.probeAudio(uri);
    return Clip(
      id: newClipId(),
      sourceUri: source.uri,
      sourceDurationUs: source.durationUs,
      startUs: 0,
      endUs: source.durationUs,
      name: source.name,
    );
  }
}

final audioImporterProvider = Provider<AudioImporter>(
  (ref) => AudioImporter(
    ref.watch(mediaPickerProvider),
    ref.watch(mediaProbeProvider),
  ),
);
