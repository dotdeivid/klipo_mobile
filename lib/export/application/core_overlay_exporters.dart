import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;

import '../../core/cache/cache_scope.dart';
import '../../core/hash/stable_hash.dart';
import '../../editor/application/overlay_text_layout.dart';
import '../../core/features/contracts/overlay_export.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/overlay.dart';
import '../../overlays/overlay_motion_export.dart';
import 'overlay_png_cache.dart';
import 'overlay_renderer.dart';

/// Exports texts: rendered to a transparent PNG with the same layout the
/// preview draws. It is part of the core, not of a feature: a project keeps
/// its texts when the text feature is off.
class TextOverlayExporter implements OverlayExporter {
  const TextOverlayExporter(this._render);

  final OverlayRenderer _render;

  @override
  bool handles(OverlayContent content) => content is TextContent;

  @override
  Future<OverlayExport?> export({
    required Overlay overlay,
    required Size canvasPx,
    required List<AudioClip> audios,
    required CacheScope caches,
  }) async {
    final png = OverlayPngCache.of(caches);
    final source = await _render(overlay, canvasPx, png);
    final widthFraction = await pngWidth(source, png) / canvasPx.width;
    if (overlay.motion.isNone) {
      return OverlayExport(source: source, baseWidthFraction: widthFraction);
    }
    // With an entry or exit effect the PNG is the piece of a scene; the
    // piece has the size the renderer gave the PNG.
    final content = overlay.content as TextContent;
    final layout = OverlayTextLayout(
      content,
      fontSize: content.sizeFraction * canvasPx.height,
    );
    final scale = overlayPngScale(layout.size);
    final pieceSize = Size(
      (layout.size.width * scale).ceilToDouble(),
      (layout.size.height * scale).ceilToDouble(),
    );
    final letters = layout.letterRects;
    layout.dispose();
    return motionOverlayExport(
      overlay: overlay,
      pieceSize: pieceSize,
      pieceWidthFraction: widthFraction,
      letters: letters,
      renderPiece: () async => source,
    );
  }
}

/// Loads the picture at a URI, scaled down so its short edge is at least the
/// given pixels (or a little more); null when it cannot be read.
typedef PictureLoader = Future<Uint8List?> Function(
  String uri,
  int minShortEdgePx,
);

/// Exports pictures: the engine decodes them from their URI, unless the
/// picture enters or leaves with an effect: then it is drawn once, with the
/// size it has in the export, as the piece of a scene.
class ImageOverlayExporter implements OverlayExporter {
  const ImageOverlayExporter(this._load);

  final PictureLoader _load;

  @override
  bool handles(OverlayContent content) => content is ImageContent;

  @override
  Future<OverlayExport?> export({
    required Overlay overlay,
    required Size canvasPx,
    required List<AudioClip> audios,
    required CacheScope caches,
  }) async {
    final content = overlay.content as ImageContent;
    final still = OverlayExport(
      isImage: true,
      source: content.sourceUri,
      baseWidthFraction: content.baseWidthFraction,
    );
    if (overlay.motion.isNone) return still;
    // Drawn as large as it shows when enlarged, at most 3x its box.
    final enlarge = overlay.placement.scale.clamp(1.0, 3.0);
    var width = content.baseWidthFraction * canvasPx.width * enlarge;
    var height = width / content.aspectRatio;
    final shrink = overlayPngScale(Size(width, height));
    width *= shrink;
    height *= shrink;
    final pieceSize = Size(
      math.max(1, width.ceil()).toDouble(),
      math.max(1, height.ceil()).toDouble(),
    );
    final bytes = await _load(
      content.sourceUri,
      math.min(pieceSize.width, pieceSize.height).ceil(),
    );
    // A picture that cannot be read here is left to the engine, unanimated.
    if (bytes == null) return still;
    try {
      return await motionOverlayExport(
        overlay: overlay,
        pieceSize: pieceSize,
        pieceWidthFraction: content.baseWidthFraction,
        renderPiece: () => renderPicturePng(
          bytes,
          pieceSize.width.toInt(),
          pieceSize.height.toInt(),
          'image_${stableHash('${content.sourceUri}|${pieceSize.width}x${pieceSize.height}')}',
          OverlayPngCache.of(caches),
        ),
      );
    } on Exception {
      // Bytes that do not decode (or cannot be written) leave the picture
      // to the engine, unanimated, as an unreadable one does.
      return still;
    }
  }
}
