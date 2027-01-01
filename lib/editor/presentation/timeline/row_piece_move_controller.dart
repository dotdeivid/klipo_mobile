import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../application/editor_controller.dart';
import '../../domain/media_time.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../../domain/timeline_snapping.dart';
import 'row_move_flow.dart';
import 'timeline_constants.dart';
import 'timeline_gesture_host.dart';
import 'timeline_reorder_gesture.dart';
import 'timeline_row_move_gesture.dart';

/// Long-press move of an audio or an overlay along its row: the piece
/// follows the finger, snaps to the playhead, the video's cuts and the other
/// pieces, and the timeline scrolls when the finger nears an edge.
class RowPieceMoveController {
  RowPieceMoveController(this._host) {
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
        // With its locked overlays and split parts, where they all can go.
        final landed = project.moveAudioWithLocked(id, startUs);
        final landing = landed.audios.where((a) => a.id == id).firstOrNull;
        final whole = project.audios.firstWhere((a) => a.id == id);
        return (
          startUs: startUs,
          landingUs: landing?.timelineStartUs ?? startUs,
          landingDurationUs: landing?.durationUs ?? whole.durationUs,
        );
      },
      commit: (id, startUs) =>
          _host.ref.read(editorProvider.notifier).audios.moveAudio(id, startUs),
      minStartUs: AudioEdits.minStartUs,
      partners: _audioPartners,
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
      rowEdges: (project, id) {
        final moving = _overlayPartners(project, id);
        return [
          for (final other in project.overlays)
            if (other.id != id && !moving.containsKey(other.id)) ...[
              other.startUs,
              other.endUs,
            ],
        ];
      },
      place: (project, id, startUs) {
        // Never past the point where the video has ended.
        final latest = (project.durationUs - minOverlayDuration).max(
          TimelineUs.zero,
        );
        final start = startUs.min(latest);
        final overlay = project.overlays.firstWhere((o) => o.id == id);
        // Locked, it lands where its audio can go (another audio in the way).
        final landed = project.moveOverlayWithLocked(id, start).findOverlay(id);
        return (
          startUs: start,
          landingUs: landed?.startUs ?? start,
          landingDurationUs: landed?.durationUs ?? overlay.durationUs,
        );
      },
      commit: (id, startUs) => _host.ref
          .read(editorProvider.notifier)
          .overlays
          .moveOverlay(id, startUs),
      partners: _overlayPartners,
    );
  }

  /// An audio with locked overlays moves them and the parts split from it
  /// (see [LinkedEdits.moveAudioWithLocked]).
  static Map<String, TimelineUs> _audioPartners(Project project, String id) {
    final locked = project.lockedTo(id).toList();
    if (locked.isEmpty) return const {};
    return {for (final o in locked) o.id: o.startUs};
  }

  /// A locked overlay moves its audio, with everything that audio moves
  /// (see [LinkedEdits.moveOverlayWithLocked]).
  static Map<String, TimelineUs> _overlayPartners(Project project, String id) {
    final content = project.findOverlay(id)?.content;
    final audioId = content?.lockedToAudio ?? false
        ? content!.linkedAudioId
        : null;
    final index = audioId == null ? -1 : project.indexOfAudio(audioId);
    if (index < 0) return const {};
    return {
      audioId!: project.audios[index].timelineStartUs,
      ..._audioPartners(project, audioId),
    }..remove(id);
  }

  final TimelineGestureHost _host;

  late final RowMoveFlow audioMove;
  late final RowMoveFlow overlayMove;

  List<RowMoveFlow> get flows => [audioMove, overlayMove];

  RowMoveGesture get audio => audioMove.gesture;
  RowMoveGesture get overlay => overlayMove.gesture;

  bool get active => audio.active || overlay.active;

  /// The flow with a piece held, if any.
  RowMoveFlow? get activeFlow {
    for (final flow in flows) {
      if (flow.gesture.active) return flow;
    }
    return null;
  }

  /// Id of the piece of [flow] under [local], or null.
  String? pieceAt(RowMoveFlow flow, Offset local) {
    final layout = _host.layout();
    final x = _host.scroll.timelineX(local);
    final fingerUs = TimelineUs((x / layout.pxPerUs).round());
    return flow.locate(layout, local, x, fingerUs)?.id;
  }

  /// Holding a piece lifts it: it shrinks into a square under the finger (its
  /// left edge where it would start) and follows the finger along its row
  /// until it is dropped.
  void begin(RowMoveFlow flow, Offset local) {
    final layout = _host.layout();
    final x = _host.scroll.timelineX(local);
    final fingerUs = TimelineUs((x / layout.pxPerUs).round());
    final piece = flow.locate(layout, local, x, fingerUs);
    if (piece == null) return;
    _host.lift();
    _host.notify(() {
      flow.gesture.begin(
        id: piece.id,
        durationUs: piece.durationUs,
        pieceStartUs: piece.startUs,
        fingerUs: fingerUs,
        fingerX: local.dx,
        partners: flow.partners(layout.project, piece.id),
      );
      // Held by the middle of its square.
      flow.gesture.grabUs = TimelineUs(
        (TimelineMetrics.stripHeight / 2 / layout.pxPerUs).round(),
      );
    });
    update(flow);
    final gesture = flow.gesture;
    final hold = gesture.hold;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_host.isMounted() || gesture.hold != hold || !gesture.active) {
        return;
      }
      _host.notify(() {
        gesture.settled = true;
        gesture.shrinking = true;
      });
      Future.delayed(TimelineMetrics.reorderAnimation, () {
        if (_host.isMounted() && gesture.hold == hold && gesture.shrinking) {
          _host.notify(() => gesture.shrinking = false);
        }
      });
    });
    _host.startAutoScroll(() => _scrollRow(flow));
  }

  /// With the finger near an edge, scrolls the timeline so far places come
  /// into reach; the piece keeps following the finger.
  void _scrollRow(RowMoveFlow flow) {
    if (!flow.gesture.active) return;
    final delta = ReorderGesture.edgeScrollDelta(
      flow.gesture.fingerX,
      _host.scroll.viewportWidth,
    );
    if (delta == 0) return;
    flow.gesture.moved = true;
    _host.scroll.setScroll(_host.scroll.scrollPx.value - delta, scrub: false);
    update(flow);
  }

  /// Places the held piece under the finger (snapped to the playhead, the
  /// video's cuts and other pieces) and works out where it would land. A
  /// light tick marks each time it locks onto a point.
  void update(RowMoveFlow flow) {
    final gesture = flow.gesture;
    final id = gesture.pieceId;
    if (id == null) return;
    final layout = _host.layout();
    final scroll = _host.scroll;
    final pxPerUs = layout.pxPerUs;
    final fingerUs = TimelineUs(
      (scroll.timelineX(Offset(gesture.fingerX, 0)) / pxPerUs).round(),
    );
    final snapped = RowMoveGesture.startAt(
      fingerUs: fingerUs,
      grabUs: gesture.grabUs,
      durationUs: gesture.durationUs,
      snapPointsUs: TimelineSnapping.targetsUs(
        project: layout.project,
        playheadUs: TimelineUs((scroll.scrollPx.value / pxPerUs).round()),
        rowEdgesUs: flow.rowEdges(layout.project, id),
      ),
      radiusUs: TimelineUs((TimelineMetrics.rowSnapPx / pxPerUs).round()),
      minStartUs: flow.minStartUs(gesture.durationUs),
    );
    if (gesture.lockOnto(snapped.snappedToUs)) HapticFeedback.selectionClick();
    final placed = flow.place(layout.project, id, snapped.startUs);
    _host.notify(() {
      gesture.startUs = placed.startUs;
      gesture.landingUs = placed.landingUs;
      gesture.landingDurationUs = placed.landingDurationUs;
    });
  }

  /// Ends the move: dropped after moving, the piece goes where it was
  /// drawn; otherwise it stays where it was.
  void end(RowMoveFlow flow, {bool drop = false}) {
    final id = flow.gesture.pieceId;
    if (id == null) return;
    _host.stopAutoScroll();
    final startUs = flow.gesture.startUs;
    final moved = flow.gesture.moved;
    _host.notify(() => flow.gesture.pieceId = null);
    _host.drop();
    if (drop && moved) flow.commit(id, startUs);
  }
}
