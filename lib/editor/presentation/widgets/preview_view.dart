import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/ui/feature_registry.dart';
import '../../application/canvas_gesture_controller.dart';
import '../../application/editor_controller.dart';
import '../../application/overlay_gesture_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reference_canvas.dart';
import '../../domain/clip_transform.dart';
import '../../domain/project_queries.dart';
import '../../domain/transform_snapping.dart';
import 'overlay_layer.dart';
import 'transform_readout.dart';

/// The project's black canvas with the clip under the playhead fitted,
/// centered and placed by its transform, like the export composes it.
/// One finger moves the clip; two fingers scale and rotate it. The overlays
/// (texts and pictures) are drawn on top; tapping one selects it, and with
/// one selected the same gestures move, scale and rotate it instead.
class PreviewView extends ConsumerStatefulWidget {
  const PreviewView({super.key});

  @override
  ConsumerState<PreviewView> createState() => _PreviewViewState();
}

class _PreviewViewState extends ConsumerState<PreviewView> {
  Offset? _gestureStart;

  /// Whether the running gesture moves the selected overlay, not a clip.
  bool _onOverlay = false;

  @override
  Widget build(BuildContext context) {
    final textureId = ref.watch(playbackProvider.select((s) => s.textureId));
    final geometry = ref.watch(playbackProvider.select((s) => s.geometry));
    final canvasAspectRatio = ref.watch(
      editorProvider.select((s) => s.project.canvasAspectRatio),
    );
    final transform = ref.watch(shownTransformProvider);
    final clipGesture = ref.watch(canvasGestureProvider);
    final snapped =
        clipGesture?.current ??
        ref.watch(overlayGestureProvider.select((g) => g?.snap));
    ref.listen(canvasGestureProvider, (previous, next) {
      _haptics(previous?.current, next?.current);
    });
    ref.listen(overlayGestureProvider, (previous, next) {
      _haptics(previous?.snap, next?.snap);
    });
    if (textureId == null || geometry == null) return const SizedBox.expand();

    // Taps around the canvas (its margin and letterbox) clear the selection.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _outsideDown,
      onPointerUp: _outsideUp,
      onPointerCancel: (_) => _outsidePointer = null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          child: AspectRatio(
            aspectRatio: canvasAspectRatio,
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.biggest;
                // A raw listener spots taps without joining the gesture arena,
                // so it cannot delay the scale recognizer below.
                return Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (event) => _tapDown(event),
                  onPointerMove: _tapMove,
                  onPointerUp: (event) => _tapUp(event, size),
                  onPointerCancel: (_) => _tapPointer = null,
                  child: GestureDetector(
                    onScaleStart: (details) => _start(details, size),
                    onScaleUpdate: (details) => _update(details, size),
                    onScaleEnd: (_) => _end(),
                    child: ClipRect(
                      child: ColoredBox(
                        color: Colors.black,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            PreviewVideo(
                              textureId: textureId,
                              geometry: geometry,
                              transform: transform,
                              canvas: size,
                            ),
                            OverlayLayer(canvas: size),
                            for (final layer
                                in ref
                                    .watch(featureRegistryProvider)
                                    .previewLayers)
                              layer.builder(context, ref, size),
                            if (clipGesture != null)
                              _clipReadout(clipGesture, geometry, size),
                            if (snapped != null)
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: _CenterGuidesPainter(
                                    vertical: snapped.centeredHorizontally,
                                    horizontal: snapped.centeredVertically,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The size and angle [gesture] gives the clip, at its corner: the clip
  /// fits the [canvas] by its own aspect ratio (the preview texture has the
  /// canvas's), then takes its transform.
  Widget _clipReadout(
    CanvasGesture gesture,
    PreviewGeometry geometry,
    Size canvas,
  ) {
    final t = gesture.current.transform;
    final clip = ref.read(editorProvider).project.findVisual(gesture.clipId);
    final fitted = ReferenceCanvas.fit(
      clip?.sourceAspectRatio ?? geometry.aspectRatio,
      canvas,
    );
    return TransformReadout(
      bounds: turnedBounds(
        canvas.center(
          Offset(t.offsetX * canvas.width, t.offsetY * canvas.height),
        ),
        fitted * t.scale,
        degreesToRadians(t.rotationDegrees),
      ),
      lines: transformReadoutLines(
        baseScale: gesture.base.scale,
        baseDegrees: gesture.base.rotationDegrees,
        scale: t.scale,
        degrees: t.rotationDegrees,
        size: ReferenceCanvas.of(fitted * t.scale, canvas),
      ),
    );
  }

  /// The pointer of a tap that started outside the canvas.
  int? _outsidePointer;
  Offset _outsideFrom = Offset.zero;
  DateTime _outsideAt = DateTime.now();

  void _outsideDown(PointerDownEvent event) {
    // The canvas listener sees its pointers first and claims them.
    _outsidePointer = _tapPointer == null ? event.pointer : null;
    _outsideFrom = event.localPosition;
    _outsideAt = DateTime.now();
  }

  void _outsideUp(PointerUpEvent event) {
    final isTap =
        _outsidePointer == event.pointer &&
        (event.localPosition - _outsideFrom).distance <= _tapSlop &&
        DateTime.now().difference(_outsideAt) < _tapMax;
    _outsidePointer = null;
    if (isTap) ref.read(editorProvider.notifier).toggleSelection(null);
  }

  int? _tapPointer;
  Offset _tapFrom = Offset.zero;
  DateTime _tapAt = DateTime.now();

  static const _tapSlop = 18.0;
  static const _tapMax = Duration(milliseconds: 350);

  void _tapDown(PointerDownEvent event) {
    // A second finger makes it a gesture, not a tap.
    final single = _tapPointer == null && event.down;
    _tapPointer = single ? event.pointer : -1;
    _tapFrom = event.localPosition;
    _tapAt = DateTime.now();
  }

  void _tapMove(PointerMoveEvent event) {
    if (_tapPointer == event.pointer &&
        (event.localPosition - _tapFrom).distance > _tapSlop) {
      _tapPointer = -1;
    }
  }

  void _tapUp(PointerUpEvent event, Size canvas) {
    final isTap =
        _tapPointer == event.pointer &&
        DateTime.now().difference(_tapAt) < _tapMax;
    _tapPointer = null;
    if (isTap) _tap(event.localPosition, canvas);
  }

  /// A firmer click for right angles, a light one for the center lines.
  void _haptics(SnappedTransform? before, SnappedTransform? now) {
    if (before == null || now == null) return;
    if (now.rightAngle && !before.rightAngle) {
      HapticFeedback.mediumImpact();
    } else if ((now.centeredHorizontally && !before.centeredHorizontally) ||
        (now.centeredVertically && !before.centeredVertically)) {
      HapticFeedback.selectionClick();
    }
  }

  /// A tap goes to the preview layers first (the overlays select the topmost
  /// one under the finger); with an overlay selected, tapping elsewhere
  /// clears the selection.
  void _tap(Offset point, Size canvas) {
    final editor = ref.read(editorProvider);
    if (editor.trim != null) return;
    final editing = ref.read(editorProvider.notifier);
    for (final layer in ref.read(featureRegistryProvider).previewLayers) {
      if (layer.onTap?.call(context, ref, point, canvas) ?? false) return;
    }
    if (editor.overlaySelected) editing.toggleSelection(editor.selectedClipId);
  }

  void _start(ScaleStartDetails details, Size canvas) {
    _onOverlay = ref.read(editorProvider).overlaySelected;
    final started = _onOverlay
        ? ref
              .read(overlayGestureProvider.notifier)
              .begin(canvasWidth: canvas.width, canvasHeight: canvas.height)
        : ref
              .read(canvasGestureProvider.notifier)
              .begin(canvasWidth: canvas.width, canvasHeight: canvas.height);
    _gestureStart = started ? details.focalPoint : null;
  }

  void _update(ScaleUpdateDetails details, Size canvas) {
    final start = _gestureStart;
    if (start == null) return;
    final travel = details.focalPoint - start;
    final rotation = details.rotation * 180 / math.pi;
    if (_onOverlay) {
      ref
          .read(overlayGestureProvider.notifier)
          .update(
            scale: details.scale,
            rotationDegrees: rotation,
            dx: travel.dx,
            dy: travel.dy,
            canvasWidth: canvas.width,
            canvasHeight: canvas.height,
          );
      return;
    }
    ref
        .read(canvasGestureProvider.notifier)
        .update(
          scale: details.scale,
          rotationDegrees: rotation,
          dx: travel.dx,
          dy: travel.dy,
          canvasWidth: canvas.width,
          canvasHeight: canvas.height,
        );
  }

  void _end() {
    if (_gestureStart == null) return;
    _gestureStart = null;
    if (_onOverlay) {
      ref.read(overlayGestureProvider.notifier).end();
    } else {
      ref.read(canvasGestureProvider.notifier).end();
    }
  }
}

/// The player texture fitted, centered and placed by [transform] inside a
/// canvas of size [canvas]. Shared by the editor preview and the fullscreen
/// one.
class PreviewVideo extends StatelessWidget {
  const PreviewVideo({
    super.key,
    required this.textureId,
    required this.geometry,
    required this.transform,
    required this.canvas,
  });

  final int textureId;
  final PreviewGeometry geometry;
  final ClipTransform transform;
  final Size canvas;

  @override
  Widget build(BuildContext context) {
    return Transform(
      alignment: Alignment.center,
      transform: _matrixOf(transform, canvas),
      child: Center(
        child: AspectRatio(
          aspectRatio: geometry.aspectRatio,
          child: RotatedBox(
            quarterTurns: geometry.quarterTurns,
            child: Texture(textureId: textureId),
          ),
        ),
      ),
    );
  }

  /// Offset, then rotation and scale around the center (with
  /// [Transform.alignment] centered). The export applies the same.
  static Matrix4 _matrixOf(ClipTransform transform, Size canvas) {
    if (transform.isIdentity) return Matrix4.identity();
    return Matrix4.identity()
      ..translateByDouble(
        transform.offsetX * canvas.width,
        transform.offsetY * canvas.height,
        0,
        1,
      )
      ..rotateZ(degreesToRadians(transform.rotationDegrees))
      ..scaleByDouble(transform.scale, transform.scale, 1, 1);
  }
}

/// Dashed lines across the whole canvas through its center.
class _CenterGuidesPainter extends CustomPainter {
  const _CenterGuidesPainter({
    required this.vertical,
    required this.horizontal,
    required this.color,
  });

  final bool vertical;
  final bool horizontal;
  final Color color;

  static const _dash = 8.0;
  static const _gap = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    if (vertical) {
      final x = size.width / 2;
      for (var y = 0.0; y < size.height; y += _dash + _gap) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, (y + _dash).clamp(0, size.height)),
          paint,
        );
      }
    }
    if (horizontal) {
      final y = size.height / 2;
      for (var x = 0.0; x < size.width; x += _dash + _gap) {
        canvas.drawLine(
          Offset(x, y),
          Offset((x + _dash).clamp(0, size.width), y),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CenterGuidesPainter old) =>
      old.vertical != vertical ||
      old.horizontal != horizontal ||
      old.color != color;
}
