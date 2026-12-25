import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_providers.dart';
import '../domain/clip.dart';

/// Videos and pictures the user picked, ready to be placed on the timeline.
class ImportedVideos {
  const ImportedVideos(this.clips, {required this.allHaveAudio});

  final List<Clip> clips;

  /// Whether every video has sound (pictures never do and are not counted).
  final bool allHaveAudio;
}

/// Picks videos and pictures with the system picker and turns them into
/// clips: a whole video, or a picture shown for [defaultImageDurationUs].
class VideoImporter {
  VideoImporter(this._picker, this._probe);

  final MediaPickerPort _picker;
  final MediaProbe _probe;

  /// One video or picture, or null when the user cancels.
  Future<ImportedVideos?> pickOne() async {
    final uri = await _picker.pickMedia();
    return uri == null ? null : _load([uri]);
  }

  /// Several videos and pictures in the order chosen, or null when the user
  /// cancels.
  Future<ImportedVideos?> pickMany() async {
    final uris = await _picker.pickManyMedia();
    return uris.isEmpty ? null : _load(uris);
  }

  Future<ImportedVideos> _load(List<String> uris) async {
    final infos = [for (final uri in uris) await _probe.probe(uri)];
    return ImportedVideos([
      for (final info in infos)
        if (info.isImage)
          Clip(
            id: newClipId(),
            sourceUri: info.uri,
            sourceDurationUs: maxImageDurationUs,
            sourceAspectRatio: _displayAspectRatio(info),
            startUs: 0,
            endUs: defaultImageDurationUs,
            isImage: true,
          )
        else
          Clip.full(
            id: newClipId(),
            sourceUri: info.uri,
            sourceDurationUs: info.durationUs,
            sourceAspectRatio: _displayAspectRatio(info),
          ),
    ], allHaveAudio: infos.every((info) => info.isImage || info.hasAudio));
  }

  /// Width / height as shown: a quarter turn swaps the stored dimensions.
  static double _displayAspectRatio(MediaInfoMessage info) {
    if (info.width <= 0 || info.height <= 0) return 16 / 9;
    final quarterTurn = info.rotationDegrees % 180 != 0;
    return quarterTurn ? info.height / info.width : info.width / info.height;
  }
}

final videoImporterProvider = Provider<VideoImporter>(
  (ref) => VideoImporter(
    ref.watch(mediaPickerProvider),
    ref.watch(mediaProbeProvider),
  ),
);
