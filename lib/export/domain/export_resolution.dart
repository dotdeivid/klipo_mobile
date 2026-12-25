import '../../editor/domain/project.dart';
import '../../engine/engine_ports.dart' show MediaInfoMessage;

/// A size the project can be exported at. [shortSide] is the output's short
/// side in pixels; null keeps the native size.
enum ExportResolution {
  original(null, 'Original'),
  p1080(1080, '1080p'),
  p720(720, '720p');

  const ExportResolution(this.shortSide, this.label);

  final int? shortSide;
  final String label;

  /// Added to the file name, before the extension.
  String get fileSuffix => shortSide == null ? '' : '_$label';
}

/// Short side, in pixels, of the project's native output, or null when it
/// cannot be known (only pictures). [infos] maps each source URI to its probe.
///
/// A canvas format sets its short side from the largest video; the original
/// canvas keeps the size of the largest video.
/// Long side the engine reduces a picture to (Pictures.MAX_LONG_SIDE).
const _pictureMaxLongSide = 1920;

int? nativeShortSide(Project project, Map<String, MediaInfoMessage> infos) {
  // Like the engine: the videos set the size, or the pictures when there
  // are only pictures, reduced to a long side of [_pictureMaxLongSide].
  ({int width, int height}) sizeOf(MediaInfoMessage info) {
    final turned = info.rotationDegrees % 180 != 0;
    var width = turned ? info.height : info.width;
    var height = turned ? info.width : info.height;
    final long = width > height ? width : height;
    if (info.isImage && long > _pictureMaxLongSide) {
      width = width * _pictureMaxLongSide ~/ long;
      height = height * _pictureMaxLongSide ~/ long;
    }
    return (width: width, height: height);
  }

  final used = [for (final clip in project.clips) ?infos[clip.sourceUri]];
  final videos = used.where((info) => !info.isImage).toList();
  final sizes = (videos.isEmpty ? used : videos).map(sizeOf).toList();
  if (sizes.isEmpty) return null;
  int shortOf(({int width, int height}) s) =>
      s.width < s.height ? s.width : s.height;
  if (project.canvas.aspectRatio != null) {
    return sizes.map(shortOf).reduce((a, b) => a > b ? a : b);
  }
  var largest = sizes.first;
  for (final size in sizes) {
    if (size.width * size.height > largest.width * largest.height) {
      largest = size;
    }
  }
  return shortOf(largest);
}

/// Whether [resolution] can be offered: scaled sizes must be smaller than the
/// native one. An unknown native size offers everything.
bool isResolutionAvailable(ExportResolution resolution, int? nativeShort) {
  final target = resolution.shortSide;
  return target == null || nativeShort == null || target <= nativeShort;
}
