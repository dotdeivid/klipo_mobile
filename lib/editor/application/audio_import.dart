import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_providers.dart';
import '../domain/clip.dart';
import 'video_import.dart' show mapConcurrently;

/// Picks sounds and turns them into whole audios for the audio row.
class AudioImporter {
  AudioImporter(this._picker, this._probe);

  final MediaPickerPort _picker;
  final MediaProbe _probe;

  /// Audio files, or the sound of videos, from the file picker, in the
  /// order returned and named after their files; null when the user
  /// cancels. Fails with `EngineFailureKind.noAudio` when one has no sound.
  Future<List<AudioClip>?> pickFiles() async {
    final uris = await _picker.pickAudios();
    if (uris.isEmpty) return null;
    return mapConcurrently(uris, _audioOf);
  }

  /// The sound of video [clip] as an audio of its own: the same part of
  /// its file at the same speed, so it plays in step when placed where the
  /// clip starts. The rest of the file stays recoverable by trimming. Fails
  /// with `EngineFailureKind.noAudio` when the clip has no sound.
  Future<AudioClip> audioOfClip(VisualClip clip) async {
    final source = await _probe.probeAudio(clip.sourceUri);
    final endUs = clip.endUs.min(source.durationUs);
    return AudioClip(
      id: newClipId(),
      sourceUri: source.uri,
      sourceDurationUs: source.durationUs,
      startUs: clip.startUs.min(endUs),
      endUs: endUs,
      speed: clip.speed,
      name: source.name,
    );
  }

  Future<AudioClip> _audioOf(String uri) async {
    final source = await _probe.probeAudio(uri);
    return AudioClip(
      id: newClipId(),
      sourceUri: source.uri,
      sourceDurationUs: source.durationUs,
      startUs: SourceUs.zero,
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
