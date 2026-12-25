import 'dart:math' as math;

import '../../application/editor_controller.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import 'timeline_constants.dart';

/// State and math of a trim drag on a selected clip's handle.
class TrimGesture {
  double _startFocalX = 0;
  int _baseEdgeUs = 0;
  double _speed = 1;

  /// Whether the running trim started from a long press on a handle.
  bool fromLongPress = false;

  /// Starts a drag of an edge sitting at [baseEdgeUs] (source time) of a clip
  /// playing at [speed].
  void begin({
    required double focalX,
    required int baseEdgeUs,
    required double speed,
  }) {
    _startFocalX = focalX;
    _baseEdgeUs = baseEdgeUs;
    _speed = speed;
  }

  /// Source time the dragged edge takes with the finger at [focalX].
  int edgeUsAt(double focalX, double pxPerUs) {
    // The edge is in source time, which passes faster on a faster clip.
    final dxUs = ((focalX - _startFocalX) / pxPerUs * _speed).round();
    return _baseEdgeUs + dxUs;
  }

  /// The handle of the selected clip [selectedClipId] under a point at
  /// [localY] (widget space) and [timelineX] (timeline space), if any.
  static TrimEdge? handleAt({
    required Project project,
    required String? selectedClipId,
    required double pxPerUs,
    required double localY,
    required double timelineX,
  }) {
    final clipId = selectedClipId;
    if (clipId == null) return null;
    final clip = project.findClip(clipId);
    if (clip == null) return null;
    final audioIndex = project.indexOfAudio(clipId);
    final audio = audioIndex >= 0;
    final top = audio ? TimelineMetrics.audioTop : TimelineMetrics.stripTop;
    final height = audio
        ? TimelineMetrics.audioHeight
        : TimelineMetrics.stripHeight;
    // The rows are close: vertically, the slop must not reach the other row.
    const rowSlopPx = TimelineMetrics.handleRowSlopPx;
    if (localY < top - rowSlopPx || localY > top + height + rowSlopPx) {
      return null;
    }
    final startUs = audio
        ? project.audioStartUs(audioIndex)
        : project.clipStartUs(project.indexOfClip(clipId));
    final leftPx = startUs * pxPerUs;
    final rightPx = leftPx + clip.durationUs * pxPerUs;
    const center = TimelineMetrics.handleWidthPx / 2;
    final toStart = (timelineX - (leftPx + center)).abs();
    final toEnd = (timelineX - (rightPx - center)).abs();
    if (math.min(toStart, toEnd) > center + TimelineMetrics.handleHitSlopPx) {
      return null;
    }
    return toStart <= toEnd ? TrimEdge.start : TrimEdge.end;
  }
}
