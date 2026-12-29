import 'dart:ui' show Size;

import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import '../../cache/cache_scope.dart';

/// What an exporter is asked to draw: [overlay] (its [content]) on a canvas
/// of [canvasPx] pixels, with the project's [audios].
class OverlayExportArgs<T extends OverlayContent> {
  const OverlayExportArgs({
    required this.overlay,
    required this.content,
    required this.canvasPx,
    required this.audios,
    required this.caches,
  });

  final Overlay overlay;
  final T content;
  final Size canvasPx;
  final List<AudioClip> audios;

  /// The caches of this export pass.
  final CacheScope caches;
}

/// A piece of an animated overlay in a [SpriteShotExport]: which rendered
/// piece it shows, its clip rectangles, its keyframes and its blinking, in
/// timeline time.
class SpriteExport {
  const SpriteExport({
    required this.piece,
    required this.clip,
    required this.keyTimes,
    required this.keys,
    required this.blinkPeriodUs,
    required this.blinkOffUs,
    required this.blinkOriginUs,
  });

  final int piece;
  final List<double> clip;
  final List<int> keyTimes;
  final List<double> keys;
  final int blinkPeriodUs;
  final int blinkOffUs;
  final int blinkOriginUs;
}

/// A span of timeline time with a fixed set of sprites.
class SpriteShotExport {
  const SpriteShotExport({
    required this.startUs,
    required this.endUs,
    required this.sprites,
  });

  final int startUs;
  final int endUs;
  final List<SpriteExport> sprites;
}

/// An animated overlay ready to export: its image [pieces] (file paths) and
/// the [shots] that arrange them, on a [width] x [height] bitmap.
class SpriteSceneExport {
  const SpriteSceneExport({
    required this.width,
    required this.height,
    required this.pieces,
    required this.shots,
  });

  final int width;
  final int height;
  final List<String> pieces;
  final List<SpriteShotExport> shots;
}

/// What an exporter draws for one overlay. A picture ([isImage]) names its
/// [source] URI; a still text names the PNG it rendered there; an animated
/// overlay has a [scene] instead. [baseWidthFraction] is the overlay's width
/// at scale 1 as a fraction of the canvas width.
class OverlayExport {
  const OverlayExport({
    required this.baseWidthFraction,
    this.isImage = false,
    this.source = '',
    this.scene,
  });

  final double baseWidthFraction;
  final bool isImage;
  final String source;
  final SpriteSceneExport? scene;
}

/// Draws one kind of [OverlayContent] for the export. The core registers one
/// for text and one for pictures; features add theirs through their
/// `OverlayKind`.
abstract interface class OverlayExporter {
  bool handles(OverlayContent content);

  /// The overlay for the export; null when nothing shows in its range.
  Future<OverlayExport?> export({
    required Overlay overlay,
    required Size canvasPx,
    required List<AudioClip> audios,
    required CacheScope caches,
  });
}

/// The exporters of every kind of content the app can draw. Content nobody
/// handles (an [UnknownContent]) is kept in the project and not exported.
class OverlayExporters {
  const OverlayExporters(this.exporters);

  static const none = OverlayExporters([]);

  final List<OverlayExporter> exporters;

  OverlayExporter? of(OverlayContent content) =>
      exporters.where((e) => e.handles(content)).firstOrNull;
}

/// An [OverlayExporter] of content of type [T] made from one function, for
/// the kinds that have nothing to share between overlays.
class FunctionOverlayExporter<T extends OverlayContent>
    implements OverlayExporter {
  const FunctionOverlayExporter(this._export);

  final Future<OverlayExport?> Function(OverlayExportArgs<T> args) _export;

  @override
  bool handles(OverlayContent content) => content is T;

  @override
  Future<OverlayExport?> export({
    required Overlay overlay,
    required Size canvasPx,
    required List<AudioClip> audios,
    required CacheScope caches,
  }) => _export(
    OverlayExportArgs<T>(
      overlay: overlay,
      content: overlay.content as T,
      canvasPx: canvasPx,
      audios: audios,
      caches: caches,
    ),
  );
}
