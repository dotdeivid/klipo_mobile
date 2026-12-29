import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../application/lyrics_frame.dart';
import '../../application/lyrics_layout.dart';
import '../../application/overlay_geometry.dart';
import '../../application/overlay_gesture_controller.dart';
import '../../application/overlay_text_layout.dart';
import '../../application/playback_controller.dart';
import '../../application/text_draft_controller.dart';
import '../../domain/clip.dart';
import '../../domain/overlay.dart' as domain;
import '../timeline/thumbnail_tile.dart';

/// The overlays showing at the playhead, drawn over the video on a canvas of
/// [canvas] pixels in list order (later on top). Text is painted with the
/// same layout the export renders; the selected overlay gets a thin frame and
/// follows a gesture in progress. Ignores touches: the preview does the hit
/// testing.
class OverlayLayer extends ConsumerWidget {
  const OverlayLayer({required this.canvas, super.key});

  final Size canvas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overlays = ref.watch(
      editorProvider.select((s) => s.project.overlays),
    );
    final selectedId = ref.watch(
      editorProvider.select((s) => s.selectedClipId),
    );
    final positionUs = ref.watch(playbackPositionProvider);
    final audios = ref.watch(editorProvider.select((s) => s.project.audios));
    final gesture = ref.watch(overlayGestureProvider);
    final draft = ref.watch(textDraftProvider);
    final shown = [
      for (final overlay in overlaysAt(overlays, positionUs))
        overlay.id == draft?.overlayId
            ? overlay.copyWith(content: draft!.content)
            : overlay,
      // A new text shows centered, as it will be added, while it is styled.
      if (draft != null &&
          draft.overlayId == null &&
          draft.content.text.trim().isNotEmpty)
        domain.Overlay(
          id: '',
          content: draft.content,
          startUs: positionUs,
          durationUs: 1,
        ),
    ];
    final frame = Theme.of(context).colorScheme.primary;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final overlay in shown)
            _OverlayView(
              key: ValueKey(overlay.id),
              overlay: overlay,
              canvas: canvas,
              placement: gesture?.overlayId == overlay.id
                  ? gesture!.placement
                  : null,
              positionUs: positionUs,
              audios: audios,
              selected: overlay.id == selectedId,
              frameColor: frame,
            ),
        ],
      ),
    );
  }
}

/// The thumbnail short edge to ask for an overlay drawn [pixels] wide on
/// screen: the next of a few sizes, so zooming an overlay does not request a
/// new picture at every step.
int _previewEdgePx(double pixels) {
  for (final edge in const [256, 512]) {
    if (pixels <= edge) return edge;
  }
  return 1024;
}

class _OverlayView extends StatelessWidget {
  const _OverlayView({
    required this.overlay,
    required this.canvas,
    required this.placement,
    required this.selected,
    required this.frameColor,
    required this.positionUs,
    required this.audios,
    super.key,
  });

  final domain.Overlay overlay;
  final Size canvas;
  final domain.OverlayPlacement? placement;
  final bool selected;
  final Color frameColor;

  /// Timeline time shown, for content that changes with it (lyrics).
  final int positionUs;

  /// The project's audios, which linked lyrics follow.
  final List<Clip> audios;

  @override
  Widget build(BuildContext context) {
    final at = placement ?? overlay.placement;
    final box = overlayBoxOf(overlay, canvas, placement: at);
    final Widget child = switch (overlay.content) {
      final domain.TextContent content => CustomPaint(
        size: box.size,
        painter: OverlayTextPainter(
          content,
          content.sizeFraction * canvas.height * at.scale,
        ),
      ),
      final domain.LyricsContent content => CustomPaint(
        size: box.size,
        painter: LyricsOverlayPainter(
          content,
          lyricsFrameAt(overlay, content, positionUs, audios),
          content.sizeFraction * canvas.height * at.scale,
        ),
      ),
      domain.ImageContent(:final sourceUri) => ThumbnailTile(
        uri: sourceUri,
        timeUs: 0,
        minShortEdgePx: _previewEdgePx(
          math.min(box.size.width, box.size.height) *
              MediaQuery.devicePixelRatioOf(context),
        ),
        exact: false,
      ),
    };
    return Positioned(
      left: box.center.dx - box.size.width / 2,
      top: box.center.dy - box.size.height / 2,
      width: box.size.width,
      height: box.size.height,
      child: Transform.rotate(
        angle: box.rotationRadians,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: selected ? Border.all(color: frameColor, width: 1.5) : null,
          ),
          child: child,
        ),
      ),
    );
  }
}
