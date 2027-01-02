import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/clip_transform.dart';
import '../domain/overlay.dart';
import '../domain/transform_snapping.dart';
import 'editor_controller.dart';
import 'element_scale.dart';

/// A move, pinch or twist of the selected overlay, not yet in history.
class OverlayGesture {
  const OverlayGesture({
    required this.overlayId,
    required this.base,
    required this.placement,
    required this.snap,
  });

  final String overlayId;

  /// Placement when the gesture started.
  final OverlayPlacement base;

  /// Placement shown now, after snapping.
  final OverlayPlacement placement;

  /// Which guides [placement] locked onto.
  final SnappedTransform snap;
}

/// Moves, scales and rotates the selected overlay with the fingers. The whole
/// gesture becomes one history step when it ends. Snapping reuses the clip
/// rules: right angles and the canvas center lines.
class OverlayGestureController extends Notifier<OverlayGesture?> {
  @override
  OverlayGesture? build() => null;

  final _twist = TwistTracker();

  /// Starts on the selected overlay. Returns false if there is none.
  bool begin({required double canvasWidth, required double canvasHeight}) {
    final editor = ref.read(editorProvider);
    final overlay = editor.selectedOverlay;
    if (editor.trim != null || overlay == null) return false;
    _twist.reset();
    state = _gesture(
      overlay.id,
      overlay.placement,
      overlay.placement,
      canvasWidth,
      canvasHeight,
    );
    return true;
  }

  /// [scale] and [rotationDegrees] are relative to the start of the gesture;
  /// [dx] and [dy] are the finger travel in canvas pixels.
  void update({
    required double scale,
    required double rotationDegrees,
    required double dx,
    required double dy,
    required double canvasWidth,
    required double canvasHeight,
  }) {
    final gesture = state;
    if (gesture == null || canvasWidth <= 0 || canvasHeight <= 0) return;
    final base = gesture.base;
    final raw = OverlayPlacement(
      centerX: base.centerX + dx / canvasWidth,
      centerY: base.centerY + dy / canvasHeight,
      scale: (base.scale * scale).clamp(minElementScale, maxElementScale),
      rotationDegrees: base.rotationDegrees + _twist.twist(rotationDegrees),
    );
    state = _gesture(gesture.overlayId, base, raw, canvasWidth, canvasHeight);
  }

  void end() {
    final gesture = state;
    if (gesture == null) return;
    state = null;
    ref
        .read(editorProvider.notifier)
        .overlays
        .updateOverlay(
          gesture.overlayId,
          (overlay) => overlay.copyWith(placement: gesture.placement),
        );
  }

  /// Snaps [raw] (center lines are at 0.5, so offsets are relative to it).
  static OverlayGesture _gesture(
    String id,
    OverlayPlacement base,
    OverlayPlacement raw,
    double canvasWidth,
    double canvasHeight,
  ) {
    final snapped = snapTransform(
      ClipTransform(
        scale: raw.scale,
        rotationDegrees: raw.rotationDegrees,
        offsetX: raw.centerX - 0.5,
        offsetY: raw.centerY - 0.5,
      ),
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
    );
    final t = snapped.transform;
    return OverlayGesture(
      overlayId: id,
      base: base,
      placement: OverlayPlacement(
        centerX: 0.5 + t.offsetX,
        centerY: 0.5 + t.offsetY,
        scale: t.scale,
        rotationDegrees: t.rotationDegrees,
      ),
      snap: snapped,
    );
  }
}

final overlayGestureProvider =
    NotifierProvider<OverlayGestureController, OverlayGesture?>(
      OverlayGestureController.new,
    );
