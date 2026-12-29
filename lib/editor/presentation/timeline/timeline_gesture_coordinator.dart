import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../../domain/timeline_snapping.dart';
import 'timeline_constants.dart';
import 'timeline_layout.dart';
import 'timeline_reorder_gesture.dart';
import 'timeline_row_move_gesture.dart';
import 'timeline_scroll_controller.dart';
import 'timeline_trim_gesture.dart';

/// The piece grabbed by a row move: its id, length and timeline start.
typedef RowPiece = ({String id, int durationUs, int startUs});

/// One kind of row move (audio or overlay): the gesture state plus what
/// differs between kinds. The flow itself is shared by the coordinator.
class RowMoveFlow {
  RowMoveFlow({
    required this.locate,
    required this.rowEdges,
    required this.place,
    required this.commit,
    this.minStartUs = _fromZero,
  });

  static int _fromZero(int durationUs) => 0;

  final RowMoveGesture gesture = RowMoveGesture();

  /// The piece under the finger ([x] is the timeline x of [local]).
  final RowPiece? Function(
    TimelineLayout layout,
    Offset local,
    double x,
    int fingerUs,
  )
  locate;

  /// Edges of the row's other pieces, worth snapping to besides the shared
  /// targets of [TimelineSnapping].
  final Iterable<int> Function(Project project, String id) rowEdges;

  /// Where the piece is drawn, where it lands for a snapped [startUs] and
  /// how long it is once landed (an audio dropped before 0 is cut).
  final ({int startUs, int landingUs, int landingDurationUs}) Function(
    Project project,
    String id,
    int startUs,
  )
  place;

  /// Applies the drop to the project.
  final void Function(String id, int startUs) commit;

  /// Earliest start of a piece of a given length: 0 unless the row lets
  /// pieces hang before the start.
  final int Function(int durationUs) minStartUs;
}

/// The gesture state machines of the timeline: long-press reorder, audio and
/// overlay moves, trim, pinch and scroll, plus the edge auto-scroll timer.
///
/// It owns no widget: it reads the layout and selection through callbacks,
/// issues editor commands through [ref] and asks the view to rebuild through
/// [notify].
class TimelineGestureCoordinator {
  TimelineGestureCoordinator({
    required this.ref,
    required this.scroll,
    required this.layout,
    required this.selectedId,
    required this.trimming,
    required this.notify,
    required this.isMounted,
  }) {
    audioMove = RowMoveFlow(
      locate: (layout, local, x, fingerUs) {
        final location = x < 0 ? null : layout.project.locateAudio(fingerUs);
        if (location == null) return null;
        final audio = layout.project.audios[location.clipIndex];
        return (
          id: audio.id,
          durationUs: audio.durationUs,
          startUs: audio.timelineStartUs,
        );
      },
      rowEdges: (project, id) => [
        for (final other in project.audios)
          if (other.id != id) ...[
            other.timelineStartUs,
            other.timelineStartUs + other.durationUs,
          ],
      ],
      place: (project, id, startUs) {
        final landed = project.moveAudio(id, startUs);
        final landing = landed.audios.where((a) => a.id == id).firstOrNull;
        final whole = project.audios.firstWhere((a) => a.id == id);
        return (
          startUs: startUs,
          landingUs: landing?.timelineStartUs ?? startUs,
          landingDurationUs: landing?.durationUs ?? whole.durationUs,
        );
      },
      commit: (id, startUs) =>
          ref.read(editorProvider.notifier).moveAudio(id, startUs),
      minStartUs: AudioEdits.minStartUs,
    );
    overlayMove = RowMoveFlow(
      locate: (layout, local, x, fingerUs) {
        final cell = layout.overlayLaneAt(local.dy);
        final index = x < 0 || cell == null
            ? -1
            : layout.overlayIndexAt(cell.images, cell.lane, fingerUs);
        if (index < 0) return null;
        final overlay = layout.project.overlays[index];
        return (
          id: overlay.id,
          durationUs: overlay.durationUs,
          startUs: overlay.startUs,
        );
      },
      rowEdges: (project, id) => [
        for (final other in project.overlays)
          if (other.id != id) ...[other.startUs, other.endUs],
      ],
      place: (project, id, startUs) {
        // Never past the point where the video has ended.
        final latest = math.max(0, project.durationUs - minOverlayDurationUs);
        final start = math.min(startUs, latest);
        final overlay = project.overlays.firstWhere((o) => o.id == id);
        return (
          startUs: start,
          landingUs: start,
          landingDurationUs: overlay.durationUs,
        );
      },
      commit: (id, startUs) =>
          ref.read(editorProvider.notifier).moveOverlay(id, startUs),
    );
  }

  final WidgetRef ref;
  final TimelineScrollController scroll;
  final TimelineLayout Function() layout;
  final String? Function() selectedId;
  final bool Function() trimming;

  /// Runs a state mutation and rebuilds the view.
  final void Function(VoidCallback mutate) notify;
  final bool Function() isMounted;

  final trimGesture = TrimGesture();
  final reorder = ReorderGesture();
  late final RowMoveFlow audioMove;
  late final RowMoveFlow overlayMove;
  Timer? _autoScroll;

  RowMoveGesture get audio => audioMove.gesture;
  RowMoveGesture get overlay => overlayMove.gesture;

  /// A clip or an audio is held: other fingers neither pinch nor scroll.
  bool get holding => reorder.active || audio.active || overlay.active;

  void dispose() => _autoScroll?.cancel();

  void _stopAutoScroll() {
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  /// Pauses everything that moves the strip and flags the held state.
  void _lift() {
    scroll.stopFling();
    scroll.stopFollow();
    ref.read(playbackProvider.notifier).pause();
    HapticFeedback.mediumImpact();
    ref.read(reorderingProvider.notifier).set(true);
  }

  // Long press

  /// Holding a video clip lifts it: every clip shrinks to a square and the
  /// held one follows the finger until it is dropped.
  void onLongPressStart(LongPressStartDetails details) {
    final layout = this.layout();
    final project = layout.project;
    final y = details.localPosition.dy;
    if (trimming() || scroll.gesture != TimelineGesture.none) return;
    // A finger resting on a trim handle wins over the trim's own gesture
    // after a while; it keeps trimming instead of moving the clip.
    final edge = _handleAt(details.localPosition);
    if (edge != null) {
      trimGesture.fromLongPress = true;
      _beginTrim(edge, details.localPosition.dx);
      return;
    }
    if (layout.overlayLaneAt(y) != null) {
      _beginRowMove(overlayMove, details.localPosition);
      return;
    }
    if (layout.onAudioRow(y)) {
      _beginRowMove(audioMove, details.localPosition);
      return;
    }
    if (project.clips.length < 2 ||
        y < TimelineMetrics.stripTop ||
        y > TimelineMetrics.stripTop + TimelineMetrics.stripHeight) {
      return;
    }
    final x = scroll.timelineX(details.localPosition);
    if (x < 0 || x >= layout.totalWidthPx) return;
    final location = project.locate((x / layout.pxPerUs).round());
    if (location == null) return;
    _lift();
    final fingerX = details.localPosition.dx;
    notify(() {
      reorder.begin(
        id: project.clips[location.clipIndex].id,
        index: location.clipIndex,
        fingerX: fingerX,
      );
    });
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (isMounted() && reorder.active) {
        notify(() => reorder.settled = true);
      }
    });
    _autoScroll = Timer.periodic(
      TimelineMetrics.reorderScrollTick,
      (_) => _scrollReorderRow(),
    );
  }

  void onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (trimGesture.fromLongPress) {
      _updateTrim(details.localPosition.dx);
      return;
    }
    for (final flow in [audioMove, overlayMove]) {
      if (flow.gesture.active) {
        flow.gesture.fingerX = details.localPosition.dx;
        _updateRowMove(flow);
        return;
      }
    }
    if (!reorder.active) return;
    notify(() {
      reorder.fingerX = details.localPosition.dx;
      reorder.to = reorder.targetIndex(layout().project.clips.length);
    });
  }

  void endLongPress() {
    // Cancelled before it started (another gesture won): nothing of its own
    // to end.
    if (trimGesture.fromLongPress) {
      trimGesture.fromLongPress = false;
      _endTrimGesture();
      return;
    }
    for (final flow in [audioMove, overlayMove]) {
      if (flow.gesture.active) {
        endRowMove(flow, drop: true);
        return;
      }
    }
    _endReorder();
  }

  /// A cancelled long press drops a moved piece where it was; clips keep the
  /// reorder behaviour.
  void cancelLongPress() {
    for (final flow in [audioMove, overlayMove]) {
      if (flow.gesture.active) {
        endRowMove(flow);
        return;
      }
    }
    endLongPress();
  }

  // Reordering clips

  /// With the finger near an edge, moves the row the other way so far
  /// clips come into reach.
  void _scrollReorderRow() {
    if (!reorder.active) return;
    final count = layout().project.clips.length;
    final left = reorder.scrolledRowLeft(
      count: count,
      viewportWidth: scroll.viewportWidth,
    );
    if (left == null) return;
    notify(() {
      reorder.rowLeft = left;
      reorder.to = reorder.targetIndex(count);
    });
  }

  /// Drops the held clip without moving it.
  void cancelReorder() {
    if (!isMounted() || !reorder.active) return;
    reorder.to = reorder.from;
    _endReorder();
  }

  void _endReorder() {
    final clipId = reorder.clipId;
    if (clipId == null) return;
    _stopAutoScroll();
    final to = reorder.to;
    notify(() => reorder.clipId = null);
    ref.read(reorderingProvider.notifier).set(false);
    if (to != reorder.from) {
      ref.read(editorProvider.notifier).moveClip(clipId, to);
    }
  }

  // Moving an audio or an overlay

  /// Holding a piece lifts it: it follows the finger along its row until it
  /// is dropped.
  void _beginRowMove(RowMoveFlow flow, Offset local) {
    final layout = this.layout();
    final x = scroll.timelineX(local);
    final fingerUs = (x / layout.pxPerUs).round();
    final piece = flow.locate(layout, local, x, fingerUs);
    if (piece == null) return;
    _lift();
    notify(() {
      flow.gesture.begin(
        id: piece.id,
        durationUs: piece.durationUs,
        pieceStartUs: piece.startUs,
        fingerUs: fingerUs,
        fingerX: local.dx,
      );
    });
    _autoScroll = Timer.periodic(
      TimelineMetrics.reorderScrollTick,
      (_) => _scrollRow(flow),
    );
  }

  /// With the finger near an edge, scrolls the timeline so far places come
  /// into reach; the piece keeps following the finger.
  void _scrollRow(RowMoveFlow flow) {
    if (!flow.gesture.active) return;
    final delta = ReorderGesture.edgeScrollDelta(
      flow.gesture.fingerX,
      scroll.viewportWidth,
    );
    if (delta == 0) return;
    scroll.setScroll(scroll.scrollPx.value - delta, scrub: false);
    _updateRowMove(flow);
  }

  /// Places the held piece under the finger (snapped to the playhead, the
  /// video's cuts and other pieces) and works out where it would land. A
  /// light tick marks each time it locks onto a point.
  void _updateRowMove(RowMoveFlow flow) {
    final gesture = flow.gesture;
    final id = gesture.pieceId;
    if (id == null) return;
    final layout = this.layout();
    final pxPerUs = layout.pxPerUs;
    final fingerUs = (scroll.timelineX(Offset(gesture.fingerX, 0)) / pxPerUs)
        .round();
    final snapped = RowMoveGesture.startAt(
      fingerUs: fingerUs,
      grabUs: gesture.grabUs,
      durationUs: gesture.durationUs,
      snapPointsUs: TimelineSnapping.targetsUs(
        project: layout.project,
        playheadUs: (scroll.scrollPx.value / pxPerUs).round(),
        rowEdgesUs: flow.rowEdges(layout.project, id),
      ),
      radiusUs: (TimelineMetrics.rowSnapPx / pxPerUs).round(),
      minStartUs: flow.minStartUs(gesture.durationUs),
    );
    if (gesture.lockOnto(snapped.snappedToUs)) HapticFeedback.selectionClick();
    final placed = flow.place(layout.project, id, snapped.startUs);
    notify(() {
      gesture.startUs = placed.startUs;
      gesture.landingUs = placed.landingUs;
      gesture.landingDurationUs = placed.landingDurationUs;
    });
  }

  /// Ends the move: dropped, the piece goes where it was drawn; otherwise it
  /// stays where it was.
  void endRowMove(RowMoveFlow flow, {bool drop = false}) {
    final id = flow.gesture.pieceId;
    if (id == null) return;
    _stopAutoScroll();
    final startUs = flow.gesture.startUs;
    notify(() => flow.gesture.pieceId = null);
    ref.read(reorderingProvider.notifier).set(false);
    if (drop) flow.commit(id, startUs);
  }

  // Trim, pinch and scroll

  /// The handle of the selected clip under [local], if any.
  TrimEdge? _handleAt(Offset local) => TrimGesture.handleAt(
    layout: layout(),
    selectedClipId: selectedId(),
    localY: local.dy,
    timelineX: scroll.timelineX(local),
  );

  void onScaleStart(ScaleStartDetails details) {
    // While a clip is held, other fingers neither pinch nor scroll.
    if (holding) return;
    scroll.beginScale();
    if (details.pointerCount >= 2) {
      scroll.beginGesture(TimelineGesture.pinch);
      return;
    }
    final edge = _handleAt(details.localFocalPoint);
    if (edge != null && scroll.gesture == TimelineGesture.none) {
      _beginTrim(edge, details.localFocalPoint.dx);
      return;
    }
    scroll.beginGesture(TimelineGesture.scroll);
  }

  /// The point the dragged overlay edge is snapped to now, if any.
  int? _trimSnappedToUs;

  void _beginTrim(TrimEdge edge, double focalX) {
    scroll.gesture = TimelineGesture.trim;
    _trimSnappedToUs = null;
    scroll.stopFollow();
    final clipId = selectedId()!;
    final project = layout().project;
    final overlay = project.findOverlay(clipId);
    // An audio slid before 0 is trimmed from what shows at 0.
    final found = overlay == null ? project.findClip(clipId) : null;
    final clip = found == null ? null : audioFromZero(found);
    if (overlay == null && clip == null) {
      scroll.gesture = TimelineGesture.none;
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
    ref.read(editorProvider.notifier).beginTrim(clipId, edge);
  }

  void _endTrimGesture() {
    scroll.gesture = TimelineGesture.none;
    // The playback controller moves the playhead to the edited edge.
    ref.read(editorProvider.notifier).endTrim();
  }

  void onScaleUpdate(ScaleUpdateDetails details) {
    if (holding) return;
    switch (scroll.gesture) {
      case TimelineGesture.trim:
        _updateTrim(details.localFocalPoint.dx);
      case TimelineGesture.pinch:
        _updatePinch(details.scale);
      case TimelineGesture.scroll:
        if (details.pointerCount >= 2) {
          scroll.gesture = TimelineGesture.pinch;
          _updatePinch(details.scale);
        } else {
          scroll.setScroll(
            scroll.scrollPx.value - details.focalPointDelta.dx,
            scrub: true,
          );
        }
      case TimelineGesture.none:
        break;
    }
  }

  void _updateTrim(double focalX) {
    final trim = ref.read(editorProvider).trim;
    if (trim == null) return;
    // Clips keep their positions during the drag, so the handle simply
    // follows the finger.
    final pxPerUs = layout().pxPerUs;
    final edgeUs = trimGesture.edgeUsAt(focalX, pxPerUs);
    ref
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
        playheadUs: (scroll.scrollPx.value / pxPerUs).round(),
        rowEdgesUs: overlayMove.rowEdges(base, id),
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
    notify(() => scroll.updatePinch(scale));
  }

  void onScaleEnd(ScaleEndDetails details) {
    // Lifting one finger of a pinch restarts the gesture with the other one.
    if (details.pointerCount > 0) return;
    if (scroll.gesture == TimelineGesture.trim) {
      _endTrimGesture();
      return;
    }
    scroll.endScale(-details.velocity.pixelsPerSecond.dx);
  }
}
