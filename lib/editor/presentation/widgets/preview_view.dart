import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/canvas_gesture_controller.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../domain/clip_transform.dart';
import '../../domain/transform_snapping.dart';

/// The project's black canvas with the clip under the playhead fitted,
/// centered and placed by its transform, like the export composes it.
/// One finger moves the clip; two fingers scale and rotate it.
class PreviewView extends ConsumerStatefulWidget {
  const PreviewView({super.key});

  @override
  ConsumerState<PreviewView> createState() => _PreviewViewState();
}

class _PreviewViewState extends ConsumerState<PreviewView> {
  Offset? _gestureStart;

  @override
  Widget build(BuildContext context) {
    final textureId = ref.watch(playbackProvider.select((s) => s.textureId));
    final geometry = ref.watch(playbackProvider.select((s) => s.geometry));
    final canvasAspectRatio = ref.watch(
      editorProvider.select((s) => s.project.canvasAspectRatio),
    );
    final transform = ref.watch(shownTransformProvider);
    final snapped = ref.watch(canvasGestureProvider.select((g) => g?.current));
    ref.listen(canvasGestureProvider, (previous, next) {
      final before = previous?.current;
      final now = next?.current;
      if (before == null || now == null) return;
      // A firmer click for right angles, a light one for the center lines.
      if (now.rightAngle && !before.rightAngle) {
        HapticFeedback.mediumImpact();
      } else if ((now.centeredHorizontally && !before.centeredHorizontally) ||
          (now.centeredVertically && !before.centeredVertically)) {
        HapticFeedback.selectionClick();
      }
    });
    if (textureId == null || geometry == null) return const SizedBox.expand();

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: AspectRatio(
          aspectRatio: canvasAspectRatio,
          child: LayoutBuilder(
            builder: (context, box) {
              final size = box.biggest;
              return GestureDetector(
                onScaleStart: (details) => _start(details, size),
                onScaleUpdate: (details) => _update(details, size),
                onScaleEnd: (_) => _end(),
                child: ClipRect(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Transform(
                          alignment: Alignment.center,
                          transform: _matrixOf(transform, size),
                          child: Center(
                            child: AspectRatio(
                              aspectRatio: geometry.aspectRatio,
                              child: RotatedBox(
                                quarterTurns: geometry.quarterTurns,
                                child: Texture(textureId: textureId),
                              ),
                            ),
                          ),
                        ),
                        if (snapped != null)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _CenterGuidesPainter(
                                vertical: snapped.centeredHorizontally,
                                horizontal: snapped.centeredVertically,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _start(ScaleStartDetails details, Size canvas) {
    final started = ref
        .read(canvasGestureProvider.notifier)
        .begin(canvasWidth: canvas.width, canvasHeight: canvas.height);
    _gestureStart = started ? details.focalPoint : null;
  }

  void _update(ScaleUpdateDetails details, Size canvas) {
    final start = _gestureStart;
    if (start == null) return;
    final travel = details.focalPoint - start;
    ref
        .read(canvasGestureProvider.notifier)
        .update(
          scale: details.scale,
          rotationDegrees: details.rotation * 180 / math.pi,
          dx: travel.dx,
          dy: travel.dy,
          canvasWidth: canvas.width,
          canvasHeight: canvas.height,
        );
  }

  void _end() {
    if (_gestureStart == null) return;
    _gestureStart = null;
    ref.read(canvasGestureProvider.notifier).end();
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
