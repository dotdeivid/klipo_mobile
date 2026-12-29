import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/clip_transform.dart';
import '../domain/transform_snapping.dart';
import 'editor_controller.dart';
import 'playback_controller.dart';

/// A move, pinch or twist of a clip on the canvas, not yet in history.
class CanvasGesture {
  const CanvasGesture({
    required this.clipId,
    required this.base,
    required this.current,
  });

  final String clipId;

  /// Transform when the gesture started.
  final ClipTransform base;

  /// Transform shown now, after snapping, and the guides it locked onto.
  final SnappedTransform current;
}

/// Moves, scales and rotates the clip under the playhead with the fingers.
/// The whole gesture becomes one history step when it ends.
class CanvasGestureController extends Notifier<CanvasGesture?> {
  @override
  CanvasGesture? build() => null;

  /// Starts on the clip under the playhead. Returns false if there is none.
  bool begin({required double canvasWidth, required double canvasHeight}) {
    final editor = ref.read(editorProvider);
    if (editor.trim != null) return false;
    final project = editor.project;
    final location = project.locate(ref.read(playbackPositionProvider));
    if (location == null) return false;
    ref.read(playbackProvider.notifier).pause();
    final clip = project.clips[location.clipIndex];
    _lastTwist = 0;
    _twistTurns = 0;
    state = CanvasGesture(
      clipId: clip.id,
      base: clip.transform,
      // Guides it already sits on count as reached: no click at the start.
      current: snapTransform(
        clip.transform,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
      ),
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
    // The recognizer measures the finger angle with atan2, which jumps by
    // 360° when the fingers cross the horizontal line: undo those jumps.
    final step = rotationDegrees - _lastTwist;
    if (step > 180) _twistTurns -= 1;
    if (step < -180) _twistTurns += 1;
    _lastTwist = rotationDegrees;
    final twist = rotationDegrees + _twistTurns * 360;
    final raw = ClipTransform(
      scale: (base.scale * scale).clamp(minScale, maxScale),
      rotationDegrees: base.rotationDegrees + twist,
      offsetX: base.offsetX + dx / canvasWidth,
      offsetY: base.offsetY + dy / canvasHeight,
    );
    state = CanvasGesture(
      clipId: gesture.clipId,
      base: base,
      current: snapTransform(
        raw,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
      ),
    );
  }

  void end() {
    final gesture = state;
    if (gesture == null) return;
    state = null;
    ref
        .read(editorProvider.notifier)
        .clips
        .setTransform(gesture.clipId, gesture.current.transform);
  }

  double _lastTwist = 0;
  int _twistTurns = 0;

  static const minScale = 0.1;
  static const maxScale = 10.0;
}

/// Placement of the clip under the playhead, including a gesture in progress.
final shownTransformProvider = Provider.autoDispose<ClipTransform>((ref) {
  final gesture = ref.watch(canvasGestureProvider);
  final project = ref.watch(editorProvider.select((s) => s.project));
  final location = project.locate(ref.watch(playbackPositionProvider));
  if (location == null) return ClipTransform.identity;
  final clip = project.clips[location.clipIndex];
  if (gesture != null && gesture.clipId == clip.id) {
    return gesture.current.transform;
  }
  return clip.transform;
});

final canvasGestureProvider =
    NotifierProvider<CanvasGestureController, CanvasGesture?>(
      CanvasGestureController.new,
    );
