// The private function fields exist so the erased methods below can cast to
// [T] safely, which named initializing formals cannot express.
// ignore_for_file: prefer_initializing_formals

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Overlay;

import '../cache/cache_scope.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/overlay.dart';
import '../../engine/engine_ports.dart';
import '../../projects/data/overlay_content_codec.dart';

/// What a kind needs to measure or draw [overlay] (its [content]) on a canvas
/// of [canvas] pixels, at [scale] over its natural size.
class OverlayPreviewArgs<T extends OverlayContent> {
  const OverlayPreviewArgs({
    required this.overlay,
    required this.content,
    required this.canvas,
    required this.scale,
    required this.size,
    required this.positionUs,
    required this.audios,
    required this.caches,
  });

  final Overlay overlay;
  final T content;
  final Size canvas;
  final double scale;

  /// The overlay's box as measured by the kind, rotation excluded.
  final Size size;

  /// Timeline time shown, for content that changes with it.
  final int positionUs;

  /// The project's audios, which content synced to one follows.
  final List<AudioClip> audios;

  /// The editor session's caches, for layouts the kind reuses between frames.
  final CacheScope caches;
}

/// What the export asks a kind to draw: [overlay] (its [content]) on a canvas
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

/// An animated overlay ready for the engine: its [scene] and its width at
/// scale 1 as a fraction of the canvas width.
typedef OverlayExport = ({SpriteSceneMessage scene, double baseWidthFraction});

/// A kind of [OverlayContent] a feature adds to the core's text and pictures:
/// how it is saved, measured, drawn in the preview, labeled in the timeline
/// and exported. The core handles overlays only through this contract, so a
/// project keeps the data of a kind whose feature is off (see
/// [UnknownContent]).
///
/// The erased methods ([sizeOf], [buildPreview], ...) take any content and
/// cast it to [T]; call them only for content this kind [handles].
class OverlayKind<T extends OverlayContent> {
  const OverlayKind({
    required this.codec,
    required this.icon,
    required this.splitMessage,
    required String Function(T content) chipLabel,
    required Size Function(
      T content,
      Size canvas,
      double scale,
      CacheScope caches,
    )
    measure,
    required Widget Function(BuildContext context, OverlayPreviewArgs<T> args)
    preview,
    required Future<OverlayExport?> Function(Ref ref, OverlayExportArgs<T> args)
    export,
  }) : _chipLabel = chipLabel,
       _measure = measure,
       _preview = preview,
       _export = export;

  /// How the content is saved; its `type` names the kind.
  final OverlayContentCodec<T> codec;

  /// In the timeline chip.
  final IconData icon;

  /// Tells why a split at the playhead did nothing.
  final String splitMessage;

  final String Function(T content) _chipLabel;
  final Size Function(T content, Size canvas, double scale, CacheScope caches)
  _measure;
  final Widget Function(BuildContext context, OverlayPreviewArgs<T> args)
  _preview;
  final Future<OverlayExport?> Function(Ref ref, OverlayExportArgs<T> args)
  _export;

  bool handles(OverlayContent content) => content is T;

  String labelOf(OverlayContent content) => _chipLabel(content as T);

  /// The size of [content]'s box on [canvas], at [scale].
  Size sizeOf(
    OverlayContent content,
    Size canvas,
    double scale,
    CacheScope caches,
  ) => _measure(content as T, canvas, scale, caches);

  Widget buildPreview(
    BuildContext context, {
    required Overlay overlay,
    required Size canvas,
    required double scale,
    required Size size,
    required int positionUs,
    required List<AudioClip> audios,
    required CacheScope caches,
  }) => _preview(
    context,
    OverlayPreviewArgs<T>(
      overlay: overlay,
      content: overlay.content as T,
      canvas: canvas,
      scale: scale,
      size: size,
      positionUs: positionUs,
      audios: audios,
      caches: caches,
    ),
  );

  /// The overlay for the export; null when nothing shows in its range.
  Future<OverlayExport?> exportOf(
    Ref ref, {
    required Overlay overlay,
    required Size canvasPx,
    required List<AudioClip> audios,
    required CacheScope caches,
  }) => _export(
    ref,
    OverlayExportArgs<T>(
      overlay: overlay,
      content: overlay.content as T,
      canvasPx: canvasPx,
      audios: audios,
      caches: caches,
    ),
  );
}

/// The overlay kinds of the enabled features.
class OverlayKinds {
  const OverlayKinds(this.kinds);

  static const none = OverlayKinds([]);

  final List<OverlayKind> kinds;

  /// The kind that handles [content]; null for text, pictures and content
  /// nobody registered.
  OverlayKind? of(OverlayContent content) =>
      kinds.where((kind) => kind.handles(content)).firstOrNull;

  /// The codecs that read and write these kinds.
  OverlayContentCodecs get codecs =>
      OverlayContentCodecs([for (final kind in kinds) kind.codec]);
}
