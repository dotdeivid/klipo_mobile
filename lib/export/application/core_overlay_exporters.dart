import 'dart:ui' show Size;

import '../../core/cache/cache_scope.dart';
import '../../core/features/contracts/overlay_export.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/overlay.dart';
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
    return OverlayExport(
      source: source,
      baseWidthFraction: await pngWidth(source, png) / canvasPx.width,
    );
  }
}

/// Exports pictures: the engine decodes them from their URI.
class ImageOverlayExporter implements OverlayExporter {
  const ImageOverlayExporter();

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
    return OverlayExport(
      isImage: true,
      source: content.sourceUri,
      baseWidthFraction: content.baseWidthFraction,
    );
  }
}
