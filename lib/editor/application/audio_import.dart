import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/video_engine.dart';
import '../domain/clip.dart';

/// Picks sounds and turns them into whole audios for the audio row.
class AudioImporter {
  AudioImporter(this._engine);

  final VideoEngine _engine;

  /// Audio files from the file picker, in the order returned; null when the
  /// user cancels.
  Future<List<Clip>?> pickFiles() async {
    final uris = await _engine.pickAudios();
    if (uris.isEmpty) return null;
    return [for (final uri in uris) await _audioOf(uri)];
  }

  /// The sound of a video chosen with the file picker, named after the
  /// video's file; null when the user cancels. Fails with
  /// `EngineFailureKind.noAudio` when the video has no sound.
  Future<Clip?> extractFromVideo() async {
    final uri = await _engine.pickVideoFile();
    return uri == null ? null : _audioOf(uri);
  }

  Future<Clip> _audioOf(String uri) async {
    final source = await _engine.probeAudio(uri);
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
  (ref) => AudioImporter(ref.watch(videoEngineProvider)),
);
