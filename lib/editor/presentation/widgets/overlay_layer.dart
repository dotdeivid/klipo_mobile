import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/cache/cache_providers.dart';
import '../../../core/cache/cache_scope.dart';
import '../../../core/features/ui/feature_registry.dart';
import '../../../core/features/ui/overlay_kind.dart';
import '../../../overlays/overlay_motion_draft.dart';
import '../../../overlays/overlay_motion_view.dart';
import '../../application/editor_controller.dart';
import '../../application/overlay_geometry.dart';
import '../../application/overlay_gesture_controller.dart';
import '../../application/overlay_text_layout.dart';
import '../../application/playback_controller.dart';
import '../../application/text_draft_controller.dart';
import '../../domain/audio_edits.dart';
import '../../domain/clip.dart';
import '../../domain/overlay.dart' as domain;
import '../../application/reference_canvas.dart';
import 'transform_readout.dart';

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
    // Rebuilds when the set of overlays showing changes, not at every tick of
    // the playback: only the content that animates follows the position.
    ref.watch(
      playbackPositionProvider.select(
        (positionUs) => _ActiveOverlays.at(overlays, positionUs),
      ),
    );
    final positionUs = ref.read(playbackPositionProvider);
    // What synced content follows: the audios and the clips' sounds.
    ref.watch(editorProvider.select((s) => s.project.audios));
    ref.watch(editorProvider.select((s) => s.project.clips));
    final audios = ref.read(editorProvider).project.followableSounds;
    final gesture = ref.watch(overlayGestureProvider);
    final draft = ref.watch(textDraftProvider);
    final motionDraft = ref.watch(overlayMotionDraftProvider);
    final kinds = ref.watch(featureRegistryProvider).overlayKinds;
    final caches = ref.watch(cacheScopeProvider);
    final shown = [
      for (final overlay in overlaysAt(overlays, positionUs))
        overlay.copyWith(
          content: overlay.id == draft?.overlayId ? draft!.content : null,
          motion: overlay.id == motionDraft?.overlayId
              ? motionDraft!.motion
              : null,
        ),
      // A new text shows centered, as it will be added, while it is styled.
      if (draft != null &&
          draft.overlayId == null &&
          draft.content.text.trim().isNotEmpty)
        domain.Overlay(
          id: '',
          content: draft.content,
          startUs: positionUs,
          durationUs: const TimelineUs(1),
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
              audios: audios,
              kinds: kinds,
              caches: caches,
              selected: overlay.id == selectedId,
              frameColor: frame,
            ),
          if (gesture != null)
            for (final overlay in shown)
              if (overlay.id == gesture.overlayId)
                _readout(overlay, gesture, caches, kinds),
        ],
      ),
    );
  }

  /// The size and angle [gesture] gives [overlay], at its corner.
  Widget _readout(
    domain.Overlay overlay,
    OverlayGesture gesture,
    CacheScope caches,
    OverlayKinds kinds,
  ) {
    final at = gesture.placement;
    final box = overlayBoxOf(
      overlay,
      canvas,
      caches,
      placement: at,
      kinds: kinds,
    );
    return TransformReadout(
      bounds: turnedBounds(box.center, box.size, box.rotationRadians),
      lines: transformReadoutLines(
        baseScale: gesture.base.scale,
        baseDegrees: gesture.base.rotationDegrees,
        scale: at.scale,
        degrees: at.rotationDegrees,
        size: ReferenceCanvas.of(box.size, canvas),
      ),
    );
  }
}

/// The ids of the overlays showing at one time, to rebuild only when they
/// change.
@immutable
class _ActiveOverlays {
  const _ActiveOverlays(this.ids);

  factory _ActiveOverlays.at(
    List<domain.Overlay> overlays,
    TimelineUs positionUs,
  ) => _ActiveOverlays([
    for (final overlay in overlaysAt(overlays, positionUs)) overlay.id,
  ]);

  final List<String> ids;

  @override
  bool operator ==(Object other) =>
      other is _ActiveOverlays && listEquals(ids, other.ids);

  @override
  int get hashCode => Object.hashAll(ids);
}

class _OverlayView extends StatelessWidget {
  const _OverlayView({
    required this.overlay,
    required this.canvas,
    required this.placement,
    required this.selected,
    required this.frameColor,
    required this.audios,
    required this.kinds,
    required this.caches,
    super.key,
  });

  final domain.Overlay overlay;
  final Size canvas;
  final domain.OverlayPlacement? placement;
  final bool selected;
  final Color frameColor;

  /// The project's audios, which content synced to one follows.
  final List<AudioClip> audios;

  /// How the content of the kinds features add is measured and drawn.
  final OverlayKinds kinds;

  /// The editor session's layout caches.
  final CacheScope caches;

  @override
  Widget build(BuildContext context) {
    final at = placement ?? overlay.placement;
    final box = overlayBoxOf(
      overlay,
      canvas,
      caches,
      placement: at,
      kinds: kinds,
    );
    final kind = kinds.of(overlay.content);
    Widget preview(TimelineUs positionUs) => kind!.buildPreview(
      context,
      overlay: overlay,
      canvas: canvas,
      scale: at.scale,
      size: box.size,
      positionUs: positionUs,
      audios: audios,
      caches: caches,
    );
    final content = overlay.content;
    final Widget child = switch (kind) {
      null => const SizedBox.shrink(),
      // Only content that follows the playback position, or that enters or
      // leaves with an effect, rebuilds with it.
      _ when kind.followsPlayback || !overlay.motion.isNone => Consumer(
        builder: (context, ref, _) {
          final positionUs = ref.watch(playbackPositionProvider);
          if (overlay.motion.isNone) return preview(positionUs);
          return OverlayMotionView(
            motion: overlay.motion,
            durationUs: overlay.durationUs.us,
            elapsedUs: (positionUs - overlay.startUs).us,
            size: box.size,
            letters: content is domain.TextContent
                ? OverlayTextLayouts.of(caches)
                      .layout(
                        content,
                        content.sizeFraction * canvas.height * at.scale,
                      )
                      .letterRects
                : const [],
            piece: (context) =>
                preview(kind.followsPlayback ? positionUs : TimelineUs.zero),
          );
        },
      ),
      _ => preview(TimelineUs.zero),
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
