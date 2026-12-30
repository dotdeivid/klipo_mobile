// The private function fields exist so the erased methods below can cast to
// [T] safely, which named initializing formals cannot express.
// ignore_for_file: prefer_initializing_formals

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Overlay;

import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import '../../cache/cache_scope.dart';
import '../contracts/overlay_content_codec.dart';
import '../contracts/overlay_export.dart';
import 'klipo_feature.dart' show EditorContext;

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
  final TimelineUs positionUs;

  /// The project's audios, which content synced to one follows.
  final List<AudioClip> audios;

  /// The editor session's caches, for layouts the kind reuses between frames.
  final CacheScope caches;
}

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
    this.codec,
    this.editorContext = EditorContext.overlay,
    this.editToolId,
    this.followsPlayback = true,
    Widget Function(BuildContext context, T content)? chipFill,
    Widget Function(BuildContext context, T content)? chipBadge,
    OverlayExporter Function(Ref ref)? exporter,
  }) : _chipFill = chipFill,
       _chipBadge = chipBadge,
       _chipLabel = chipLabel,
       _measure = measure,
       _preview = preview,
       _exporter = exporter;

  /// How the content is saved; its `type` names the kind. Null for the kinds
  /// the core saves itself (text, pictures).
  final OverlayContentCodec<T>? codec;

  /// The toolbar the editor shows while an overlay of this kind is selected.
  final EditorContext editorContext;

  /// The id of the tool a double tap on the overlay runs, if any (the tool
  /// must exist, otherwise the tap only selects).
  final String? editToolId;

  /// Whether the preview changes with the playback position (lyrics do); the
  /// editor then rebuilds it as the position moves, and only then.
  final bool followsPlayback;

  /// In the timeline chip.
  final IconData icon;

  /// Tells why a split at the playhead did nothing.
  final String splitMessage;

  final Widget Function(BuildContext context, T content)? _chipFill;
  final Widget Function(BuildContext context, T content)? _chipBadge;
  final String Function(T content) _chipLabel;
  final Size Function(T content, Size canvas, double scale, CacheScope caches)
  _measure;
  final Widget Function(BuildContext context, OverlayPreviewArgs<T> args)
  _preview;
  final OverlayExporter Function(Ref ref)? _exporter;

  bool handles(OverlayContent content) => content is T;

  String labelOf(OverlayContent content) => _chipLabel(content as T);

  /// What fills the timeline chip instead of the icon and label (a picture's
  /// thumbnails), or null when the chip shows the icon and label.
  Widget? buildChipFill(BuildContext context, OverlayContent content) =>
      _chipFill?.call(context, content as T);

  /// What follows the chip's label, such as the state of work on [content]
  /// (an empty widget when there is none), or null when the kind shows
  /// nothing there.
  Widget? buildChipBadge(BuildContext context, OverlayContent content) =>
      _chipBadge?.call(context, content as T);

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
    required TimelineUs positionUs,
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

  /// The exporter of this kind's content, built with the services [ref]
  /// gives (the export port; see [OverlayExporter]); null when the core
  /// exports it itself (text, pictures).
  OverlayExporter? exporterFor(Ref ref) => _exporter?.call(ref);
}

/// The overlay kinds of the enabled features.
class OverlayKinds {
  const OverlayKinds(this.kinds);

  static const none = OverlayKinds([]);

  final List<OverlayKind> kinds;

  /// The kind that handles [content]; null for content nobody registered.
  OverlayKind? of(OverlayContent content) =>
      kinds.where((kind) => kind.handles(content)).firstOrNull;

  /// The codecs that read and write these kinds.
  OverlayContentCodecs get codecs =>
      OverlayContentCodecs([for (final kind in kinds) ?kind.codec]);

  /// The exporters of these kinds, built with the services [ref] gives.
  OverlayExporters exporters(Ref ref) =>
      OverlayExporters([for (final kind in kinds) ?kind.exporterFor(ref)]);
}
