import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/video_engine.dart';
import '../domain/clip.dart';

/// Videos the user picked, ready to be placed on the timeline.
class ImportedVideos {
  const ImportedVideos(this.clips, {required this.allHaveAudio});

  final List<Clip> clips;
  final bool allHaveAudio;
}

/// Picks videos with the system picker and turns them into whole clips.
class VideoImporter {
  VideoImporter(this._engine);

  final VideoEngine _engine;

  /// One video, or null when the user cancels.
  Future<ImportedVideos?> pickOne() async {
    final uri = await _engine.pickVideo();
    return uri == null ? null : _probe([uri]);
  }

  /// Several videos in the order chosen, or null when the user cancels.
  Future<ImportedVideos?> pickMany() async {
    final uris = await _engine.pickVideos();
    return uris.isEmpty ? null : _probe(uris);
  }

  Future<ImportedVideos> _probe(List<String> uris) async {
    final infos = [for (final uri in uris) await _engine.probe(uri)];
    return ImportedVideos([
      for (final info in infos)
        Clip.full(
          id: newClipId(),
          sourceUri: info.uri,
          sourceDurationUs: info.durationUs,
          sourceAspectRatio: _displayAspectRatio(info),
        ),
    ], allHaveAudio: infos.every((info) => info.hasAudio));
  }

  /// Width / height as shown: a quarter turn swaps the stored dimensions.
  static double _displayAspectRatio(MediaInfoMessage info) {
    if (info.width <= 0 || info.height <= 0) return 16 / 9;
    final quarterTurn = info.rotationDegrees % 180 != 0;
    return quarterTurn ? info.height / info.width : info.width / info.height;
  }
}

final videoImporterProvider = Provider<VideoImporter>(
  (ref) => VideoImporter(ref.watch(videoEngineProvider)),
);
