import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../domain/clip.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../../domain/timeline_snapping.dart';
import 'timeline_constants.dart';
import 'timeline_gesture_host.dart';
import 'timeline_row_move_gesture.dart';
import 'timeline_scroll_controller.dart';
import 'timeline_trim_gesture.dart';

/// The scale gesture of the timeline, which scrolls, pinches or trims the
/// selected piece depending on where it starts.
class TimelineTrimScrollController {
  TimelineTrimScrollController(this._host, {required this.overlayRowEdges});

  final TimelineGestureHost _host;

  /// Edges of the other overlays an overlay edge snaps to.
  final Iterable<int> Function(Project project, String id) overlayRowEdges;

  final trimGesture = TrimGesture();

  /// The point the dragged overlay edge is snapped to now, if any.
  int? _trimSnappedToUs;

  TimelineScrollController get _scroll => _host.scroll;

  /// The handle of the selected clip under [local], if any.
  TrimEdge? handleAt(Offset local) => TrimGesture.handleAt(
    layout: _host.layout(),
    selectedClipId: _host.selectedId(),
    localY: local.dy,
    timelineX: _scroll.timelineX(local),
  );

  /// A finger resting on a trim handle wins over the trim's own gesture
  /// after a while; it keeps trimming instead of moving the clip.
  void beginFromLongPress(TrimEdge edge, double focalX) {
    trimGesture.fromLongPress = true;
    beginTrim(edge, focalX);
  }

  /// Follows a long press that began on a handle; false when it did not.
  bool updateFromLongPress(double focalX) {
    if (!trimGesture.fromLongPress) return false;
    _updateTrim(focalX);
    return true;
  }

  /// Ends a long press that began on a handle; false when it did not.
  bool endFromLongPress() {
    if (!trimGesture.fromLongPress) return false;
    trimGesture.fromLongPress = false;
    _endTrimGesture();
    return true;
  }

  void onScaleStart(ScaleStartDetails details) {
    _scroll.beginScale();
    if (details.pointerCount >= 2) {
      _scroll.beginGesture(TimelineGesture.pinch);
      return;
    }
    final edge = handleAt(details.localFocalPoint);
    if (edge != null && _scroll.gesture == TimelineGesture.none) {
      beginTrim(edge, details.localFocalPoint.dx);
      return;
    }
    _scroll.beginGesture(TimelineGesture.scroll);
  }

  void beginTrim(TrimEdge edge, double focalX) {
    _scroll.gesture = TimelineGesture.trim;
    _trimSnappedToUs = null;
    _scroll.stopFollow();
    final clipId = _host.selectedId()!;
    final project = _host.layout().project;
    final overlay = project.findOverlay(clipId);
    // An audio slid before 0 is trimmed from what shows at 0.
    final found = overlay == null ? project.findClip(clipId) : null;
    final clip = found is AudioClip ? audioFromZero(found) : found;
    if (overlay == null && clip == null) {
      _scroll.gesture = TimelineGesture.none;
      return;
    }
    // Overlays are trimmed in timeline time, clips in source time.
    trimGesture.begin(
      focalX: focalX,
      baseEdgeUs: overlay != null
          ? (edge == TrimEdge.start ? overlay.startUs : overlay.endUs)
          : (edge == TrimEdge.start ? clip!.startUs : clip!.endUs),
      curve: clip?.curve,
      baseOffsetUs: clip != null && edge == TrimEdge.end
          ? clip.sourceSpanUs
          : 0,
    );
    _host.ref.read(editorProvider.notifier).beginTrim(clipId, edge);
  }

  void _endTrimGesture() {
    _scroll.gesture = TimelineGesture.none;
    // The playback controller moves the playhead to the edited edge.
    _host.ref.read(editorProvider.notifier).endTrim();
  }

  void onScaleUpdate(ScaleUpdateDetails details) {
    switch (_scroll.gesture) {
      case TimelineGesture.trim:
        _updateTrim(details.localFocalPoint.dx);
      case TimelineGesture.pinch:
        _updatePinch(details.scale);
      case TimelineGesture.scroll:
        if (details.pointerCount >= 2) {
          _scroll.gesture = TimelineGesture.pinch;
          _updatePinch(details.scale);
        } else {
          _scroll.setScroll(
            _scroll.scrollPx.value - details.focalPointDelta.dx,
            scrub: true,
          );
        }
      case TimelineGesture.none:
        break;
    }
  }

  void _updateTrim(double focalX) {
    final trim = _host.ref.read(editorProvider).trim;
    if (trim == null) return;
    // Clips keep their positions during the drag, so the handle simply
    // follows the finger.
    final pxPerUs = _host.layout().pxPerUs;
    final edgeUs = trimGesture.edgeUsAt(focalX, pxPerUs);
    _host.ref
        .read(editorProvider.notifier)
        .updateTrim(_snapOverlayEdge(trim.base, trim.clipId, edgeUs, pxPerUs));
  }

  /// [edgeUs] of overlay [id] snapped, like a moved piece, to the video's
  /// cuts (its end included), the playhead and the edges of the other
  /// overlays; a light tick marks each lock. Clip edges (source time) are
  /// left as they are.
  int _snapOverlayEdge(Project base, String id, int edgeUs, double pxPerUs) {
    if (!base.isOverlay(id)) return edgeUs;
    final snapped = RowMoveGesture.startAt(
      fingerUs: edgeUs,
      grabUs: 0,
      durationUs: 0,
      snapPointsUs: TimelineSnapping.targetsUs(
        project: base,
        playheadUs: (_scroll.scrollPx.value / pxPerUs).round(),
        rowEdgesUs: overlayRowEdges(base, id),
      ),
      radiusUs: (TimelineMetrics.rowSnapPx / pxPerUs).round(),
    );
    if (snapped.snappedToUs != null &&
        snapped.snappedToUs != _trimSnappedToUs) {
      HapticFeedback.selectionClick();
    }
    _trimSnappedToUs = snapped.snappedToUs;
    return snapped.startUs;
  }

  void _updatePinch(double scale) {
    _host.notify(() => _scroll.updatePinch(scale));
  }

  void onScaleEnd(ScaleEndDetails details) {
    // Lifting one finger of a pinch restarts the gesture with the other one.
    if (details.pointerCount > 0) return;
    if (_scroll.gesture == TimelineGesture.trim) {
      _endTrimGesture();
      return;
    }
    _scroll.endScale(-details.velocity.pixelsPerSecond.dx);
  }
}
