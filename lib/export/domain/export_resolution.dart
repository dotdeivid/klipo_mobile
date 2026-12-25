import 'dart:math' as math;

import '../../editor/domain/project.dart';
import '../../engine/engine_ports.dart' show ClipMessage, MediaInfoMessage;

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
  final sizeOf = _displaySize;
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

typedef _Size = ({int width, int height});

/// Size of a source as displayed (rotation applied); a picture is reduced to
/// a long side of [_pictureMaxLongSide], like the engine does when drawing it.
_Size _displaySize(MediaInfoMessage info) {
  final turned = info.rotationDegrees % 180 != 0;
  var width = turned ? info.height : info.width;
  var height = turned ? info.width : info.height;
  final long = math.max(width, height);
  if (info.isImage) {
    final scale = math.min(1.0, _pictureMaxLongSide / long);
    width = math.max(2, _even(width * scale));
    height = math.max(2, _even(height * scale));
  }
  return (width: width, height: height);
}

/// Nearest even number: encoders need even sizes.
int _even(double value) => (value / 2).round() * 2;

/// The frame an export writes: [width] x [height], or 0 x 0 to write the
/// video as is (no frame is drawn, so the engine may copy the streams).
/// [pixelRatio] is the output's pixels over the native ones, at most 1.
class ExportOutput {
  const ExportOutput({this.width = 0, this.height = 0, this.pixelRatio = 1});

  final int width;
  final int height;
  final double pixelRatio;

  bool get isAsIs => width == 0 || height == 0;
}

/// Size of the frame to export [clips] at, on a canvas of
/// [canvasAspectWidth]:[canvasAspectHeight] (both 0 keep the video's shape),
/// reduced so its short side has [targetShortSide] pixels (never up; null
/// keeps the native size). [infos] maps each source URI to its probe.
///
/// A frame is drawn when there is a canvas, a clip is placed or is a
/// picture, or the sources differ in size. The native frame is the canvas
/// (its short side the largest short side of the videos) or the largest
/// video; the videos set the size, or the pictures when there are only
/// pictures.
ExportOutput exportOutputFor({
  required List<ClipMessage> clips,
  required Map<String, MediaInfoMessage> infos,
  int canvasAspectWidth = 0,
  int canvasAspectHeight = 0,
  int? targetShortSide,
}) {
  if (clips.isEmpty) return const ExportOutput();
  final sizes = {
    for (final uri in {for (final clip in clips) clip.sourceUri})
      uri: _displaySize(infos[uri]!),
  };
  final used = [for (final clip in clips) clip.sourceUri];
  final videoUris = [
    for (final clip in clips)
      if (!clip.isImage) clip.sourceUri,
  ];
  final main = [
    for (final uri in videoUris.isEmpty ? used : videoUris) sizes[uri]!,
  ];

  final hasCanvas = canvasAspectWidth > 0 && canvasAspectHeight > 0;
  final needsFrame =
      hasCanvas ||
      clips.any(
        (clip) =>
            clip.isImage ||
            clip.scale != 1 ||
            clip.rotationDegrees != 0 ||
            clip.offsetX != 0 ||
            clip.offsetY != 0,
      ) ||
      sizes.values.toSet().length > 1;

  _Size? native;
  if (needsFrame) {
    if (hasCanvas) {
      final short = main
          .map((s) => math.min(s.width, s.height))
          .reduce(math.max);
      native = canvasAspectWidth >= canvasAspectHeight
          ? (
              width: _even(short * canvasAspectWidth / canvasAspectHeight),
              height: _even(short.toDouble()),
            )
          : (
              width: _even(short.toDouble()),
              height: _even(short * canvasAspectHeight / canvasAspectWidth),
            );
    } else {
      native = main.reduce(
        (a, b) => b.width * b.height > a.width * a.height ? b : a,
      );
    }
  }

  final base = native ?? main.first;
  _Size? output = native;
  final shortSide = math.min(base.width, base.height);
  if (targetShortSide != null && targetShortSide < shortSide) {
    final factor = targetShortSide / shortSide;
    output = (
      width: _even(base.width * factor),
      height: _even(base.height * factor),
    );
  }
  if (output == null) return const ExportOutput();
  final ratio = math.min(
    1.0,
    output.width * output.height / (base.width * base.height),
  );
  return ExportOutput(
    width: output.width,
    height: output.height,
    pixelRatio: ratio,
  );
}
