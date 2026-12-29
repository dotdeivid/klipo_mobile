import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media_picker/media_selector.dart';
import '../../core/media_picker/media_selector_provider.dart';
import '../../engine/engine_providers.dart';
import '../domain/clip.dart';

/// Videos and pictures the user picked, ready to be placed on the timeline.
class ImportedVideos {
  const ImportedVideos(this.clips, {required this.allHaveAudio});

  final List<VisualClip> clips;

  /// Whether every video has sound (pictures never do and are not counted).
  final bool allHaveAudio;
}

/// How many files are probed at once when several are picked.
const _probeConcurrency = 3;

/// Applies [action] to every item of [items] with at most [_probeConcurrency]
/// running at once, and returns the results in the order of [items]. The
/// first failure is rethrown and no further item is started.
Future<List<R>> mapConcurrently<T, R>(
  List<T> items,
  Future<R> Function(T item) action,
) async {
  final results = List<R?>.filled(items.length, null);
  var next = 0;
  var failed = false;
  Future<void> worker() async {
    while (!failed && next < items.length) {
      final index = next++;
      try {
        results[index] = await action(items[index]);
      } catch (_) {
        failed = true;
        rethrow;
      }
    }
  }

  await Future.wait([
    for (var i = 0; i < _probeConcurrency && i < items.length; i++) worker(),
  ]);
  return [for (final result in results) result as R];
}

/// Picks videos and pictures with the app's media selector and turns them into
/// clips: a whole video, or a picture shown for [defaultImageDurationUs].
class VideoImporter {
  VideoImporter(this._picker, this._probe);

  final MediaSelector _picker;
  final MediaProbe _probe;

  /// One video or picture, or null when the user cancels.
  Future<ImportedVideos?> pickOne() async {
    final uri = await _picker.pickOne();
    return uri == null ? null : _load([uri]);
  }

  /// Several videos and pictures in the order chosen, or null when the user
  /// cancels.
  Future<ImportedVideos?> pickMany() async {
    final uris = await _picker.pickMany();
    return uris.isEmpty ? null : _load(uris);
  }

  Future<ImportedVideos> _load(List<String> uris) async {
    final infos = await mapConcurrently(uris, _probe.probe);
    return ImportedVideos([
      for (final info in infos)
        if (info.isImage)
          VisualClip(
            id: newClipId(),
            sourceUri: info.uri,
            sourceDurationUs: maxImageDuration,
            sourceAspectRatio: _displayAspectRatio(info),
            startUs: SourceUs.zero,
            endUs: defaultImageDuration,
            isImage: true,
          )
        else
          VisualClip.full(
            id: newClipId(),
            sourceUri: info.uri,
            sourceDurationUs: info.durationUs,
            sourceAspectRatio: _displayAspectRatio(info),
          ),
    ], allHaveAudio: infos.every((info) => info.isImage || info.hasAudio));
  }

  /// Width / height as shown: a quarter turn swaps the stored dimensions.
  static double _displayAspectRatio(MediaInfo info) {
    if (info.width <= 0 || info.height <= 0) return 16 / 9;
    final quarterTurn = info.rotationDegrees % 180 != 0;
    return quarterTurn ? info.height / info.width : info.width / info.height;
  }
}

final videoImporterProvider = Provider<VideoImporter>(
  (ref) => VideoImporter(
    ref.watch(mediaSelectorProvider),
    ref.watch(mediaProbeProvider),
  ),
);
