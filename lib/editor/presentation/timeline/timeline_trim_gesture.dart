import 'dart:math' as math;

import '../../../core/features/ui/klipo_feature.dart' show TimelineRowKind;
import '../../application/editor_controller.dart';
import '../../domain/media_time.dart';
import '../../domain/project_edits.dart';
import '../../domain/speed_curve.dart';
import 'timeline_constants.dart';
import 'timeline_layout.dart';

/// State and math of a trim drag on a selected clip's handle.
class TrimGesture {
  double _startFocalX = 0;
  int _baseEdgeUs = 0;
  int _baseOffsetUs = 0;
  SpeedCurve? _curve;

  /// Whether the running trim started from a long press on a handle.
  bool fromLongPress = false;

  /// Starts a drag of a clip or audio edge sitting at [baseEdge] (source
  /// time), which is [baseOffset] into a clip following [curve].
  void begin({
    required double focalX,
    required SourceUs baseEdge,
    required SpeedCurve curve,
    SourceUs baseOffset = SourceUs.zero,
  }) {
    _startFocalX = focalX;
    _baseEdgeUs = baseEdge.us;
    _baseOffsetUs = baseOffset.us;
    _curve = curve;
  }

  /// Starts a drag of an overlay edge sitting at [baseEdge] (timeline time):
  /// it moves with the finger, whatever the speeds below it.
  void beginOverlay({required double focalX, required TimelineUs baseEdge}) {
    _startFocalX = focalX;
    _baseEdgeUs = baseEdge.us;
    _baseOffsetUs = 0;
    _curve = null;
  }

  /// Source time the dragged edge of a clip takes with the finger at
  /// [focalX].
  SourceUs sourceEdgeAt(double focalX, double pxPerUs) {
    final dxUs = (focalX - _startFocalX) / pxPerUs;
    final curve = _curve!;
    // The edge is in source time, which passes faster where the clip is.
    final timelineUs = curve.timelineOffsetOf(_baseOffsetUs.toDouble()) + dxUs;
    return SourceUs(
      _baseEdgeUs + (curve.sourceOffsetOf(timelineUs) - _baseOffsetUs).round(),
    );
  }

  /// Timeline time the dragged edge of an overlay takes with the finger at
  /// [focalX].
  TimelineUs timelineEdgeAt(double focalX, double pxPerUs) =>
      TimelineUs(_baseEdgeUs + ((focalX - _startFocalX) / pxPerUs).round());

  /// The handle of the selected clip [selectedClipId] under a point at
  /// [localY] (widget space) and [timelineX] (timeline space), if any.
  static TrimEdge? handleAt({
    required TimelineLayout layout,
    required String? selectedClipId,
    required double localY,
    required double timelineX,
  }) {
    final clipId = selectedClipId;
    if (clipId == null) return null;
    final project = layout.project;
    final pxPerUs = layout.pxPerUs;
    final double top;
    final double height;
    final double leftPx;
    final double rightPx;
    final overlayIndex = project.indexOfOverlay(clipId);
    if (overlayIndex >= 0) {
      final overlay = project.overlays[overlayIndex];
      if (!layout.overlayHasRow(overlayIndex)) return null;
      top = TimelineMetrics.overlayLaneTop(
        layout.overlayRowTop(overlayIndex),
        layout.overlayLanes[overlayIndex],
      );
      height = TimelineMetrics.overlayLaneHeight;
      leftPx = overlay.startUs.us * pxPerUs;
      rightPx = overlay.endUs.us * pxPerUs;
    } else {
      final clip = project.findClip(clipId);
      if (clip == null) return null;
      final audioIndex = project.indexOfAudio(clipId);
      final audio = audioIndex >= 0;
      if (audio && !layout.hasRow(TimelineRowKind.audio)) return null;
      top = audio ? layout.audioTop : TimelineMetrics.stripTop;
      height = audio
          ? TimelineMetrics.audioHeight
          : TimelineMetrics.stripHeight;
      final startUs = audio
          ? project.audioStartUs(audioIndex)
          : project.clipStartUs(project.indexOfClip(clipId));
      rightPx = (startUs + clip.durationUs).us * pxPerUs;
      // An audio slid before 0 shows its start handle at 0.
      leftPx = startUs.max(TimelineUs.zero).us * pxPerUs;
    }
    // The rows are close: vertically, the slop must not reach the other row.
    const rowSlopPx = TimelineMetrics.handleRowSlopPx;
    if (localY < top - rowSlopPx || localY > top + height + rowSlopPx) {
      return null;
    }
    const center = TimelineMetrics.handleWidthPx / 2;
    final toStart = (timelineX - (leftPx + center)).abs();
    final toEnd = (timelineX - (rightPx - center)).abs();
    if (math.min(toStart, toEnd) > center + TimelineMetrics.handleHitSlopPx) {
      return null;
    }
    return toStart <= toEnd ? TrimEdge.start : TrimEdge.end;
  }
}
