import 'dart:math' as math;

import '../../../core/features/klipo_feature.dart' show TimelineRowKind;
import '../../application/editor_controller.dart';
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

  /// Starts a drag of an edge sitting at [baseEdgeUs] (source time), which
  /// is [baseOffsetUs] into a clip following [curve]. Without a [curve]
  /// (overlays) the edge moves in timeline time.
  void begin({
    required double focalX,
    required int baseEdgeUs,
    SpeedCurve? curve,
    int baseOffsetUs = 0,
  }) {
    _startFocalX = focalX;
    _baseEdgeUs = baseEdgeUs;
    _baseOffsetUs = baseOffsetUs;
    _curve = curve;
  }

  /// Source time the dragged edge takes with the finger at [focalX].
  int edgeUsAt(double focalX, double pxPerUs) {
    final dxUs = (focalX - _startFocalX) / pxPerUs;
    final curve = _curve;
    if (curve == null) return _baseEdgeUs + dxUs.round();
    // The edge is in source time, which passes faster where the clip is.
    final timelineUs = curve.timelineOffsetOf(_baseOffsetUs.toDouble()) + dxUs;
    return _baseEdgeUs +
        (curve.sourceOffsetOf(timelineUs) - _baseOffsetUs).round();
  }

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
      leftPx = overlay.startUs * pxPerUs;
      rightPx = overlay.endUs * pxPerUs;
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
      rightPx = (startUs + clip.durationUs) * pxPerUs;
      // An audio slid before 0 shows its start handle at 0.
      leftPx = math.max(0, startUs) * pxPerUs;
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
