import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/media_time.dart';
import '../../domain/overlay_edits.dart';
import 'clip_reorder_controller.dart';
import 'row_move_flow.dart';
import 'row_piece_move_controller.dart';
import 'timeline_gesture_host.dart';
import 'timeline_layout.dart';
import 'timeline_reorder_gesture.dart';
import 'timeline_row_move_gesture.dart';
import 'timeline_scroll_controller.dart';
import 'timeline_trim_scroll_controller.dart';

export 'row_move_flow.dart' show RowMoveFlow, RowPiece;

/// Routes the timeline's touch events to the controller that owns each
/// gesture: [ClipReorderController] (long press on a video clip),
/// [RowPieceMoveController] (long press on an audio or an overlay) and
/// [TimelineTrimScrollController] (trim, pinch and scroll).
///
/// It owns no widget: the controllers share a [TimelineGestureHost] to read
/// the layout and selection, issue editor commands and ask the view to
/// rebuild.
class TimelineGestureCoordinator {
  TimelineGestureCoordinator({
    required WidgetRef ref,
    required TimelineScrollController scroll,
    required TimelineLayout Function() layout,
    required String? Function() selectedId,
    required bool Function() trimming,
    required void Function(VoidCallback mutate) notify,
    required bool Function() isMounted,
  }) : _host = TimelineGestureHost(
         ref: ref,
         scroll: scroll,
         layout: layout,
         selectedId: selectedId,
         trimming: trimming,
         notify: notify,
         isMounted: isMounted,
       ) {
    _reorder = ClipReorderController(_host);
    _rowMoves = RowPieceMoveController(_host);
    _trim = TimelineTrimScrollController(
      _host,
      overlayRowEdges: _rowMoves.overlayMove.rowEdges,
    );
  }

  final TimelineGestureHost _host;
  late final ClipReorderController _reorder;
  late final RowPieceMoveController _rowMoves;
  late final TimelineTrimScrollController _trim;

  ReorderGesture get reorder => _reorder.gesture;
  RowMoveFlow get audioMove => _rowMoves.audioMove;
  RowMoveGesture get audio => _rowMoves.audio;
  RowMoveGesture get overlay => _rowMoves.overlay;

  /// Where piece [id] is drawn while it moves with the held one (see
  /// [RowMoveGesture.followerStartUs]); null when it stays.
  TimelineUs? followerStartUs(String id) =>
      audio.followerStartUs(id) ?? overlay.followerStartUs(id);

  /// A clip or an audio is held: other fingers neither pinch nor scroll.
  bool get holding => reorder.active || _rowMoves.active;

  void dispose() => _host.dispose();

  /// Drops the held clip without moving it.
  void cancelReorder() => _reorder.cancel();

  /// Drops a held audio or overlay (see [RowPieceMoveController.end]).
  void endRowMove(RowMoveFlow flow, {bool drop = false}) =>
      _rowMoves.end(flow, drop: drop);

  // Long press

  /// Holding a clip, an audio or an overlay lifts it; holding a trim handle
  /// keeps trimming.
  void onLongPressStart(LongPressStartDetails details) {
    final layout = _host.layout();
    final local = details.localPosition;
    final y = local.dy;
    if (_host.trimming() || _host.scroll.gesture != TimelineGesture.none) {
      return;
    }
    final edge = _trim.handleAt(local);
    if (edge != null) {
      _trim.beginFromLongPress(edge, local.dx);
      return;
    }
    if (layout.overlayLaneAt(y) != null) {
      // Lyrics locked to a video clip move with it: holding them lifts the
      // clip, like holding the clip does.
      final clipId = _lockedClipOf(
        _rowMoves.pieceAt(_rowMoves.overlayMove, local),
      );
      if (clipId != null) {
        // With one clip there is nothing to reorder; they do not move alone.
        _reorder.beginClip(clipId, local.dx);
        return;
      }
      _rowMoves.begin(_rowMoves.overlayMove, local);
      return;
    }
    if (layout.onAudioRow(y)) {
      _rowMoves.begin(_rowMoves.audioMove, local);
      return;
    }
    _reorder.begin(local);
  }

  /// The video clip overlay [id] is locked to, or null.
  String? _lockedClipOf(String? id) {
    if (id == null) return null;
    final project = _host.layout().project;
    final content = project.findOverlay(id)?.content;
    if (content == null || !content.lockedToAudio) return null;
    final clipId = content.linkedAudioId;
    return project.clips.any((clip) => clip.id == clipId) ? clipId : null;
  }

  void onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    final dx = details.localPosition.dx;
    if (_trim.updateFromLongPress(dx)) return;
    final flow = _rowMoves.activeFlow;
    if (flow != null) {
      final gesture = flow.gesture;
      if ((dx - gesture.fingerX).abs() > kTouchSlop) gesture.moved = true;
      if (gesture.moved) gesture.fingerX = dx;
      _rowMoves.update(flow);
      return;
    }
    _reorder.update(dx);
  }

  void endLongPress() {
    // Cancelled before it started (another gesture won): nothing of its own
    // to end.
    if (_trim.endFromLongPress()) return;
    final flow = _rowMoves.activeFlow;
    if (flow != null) {
      _rowMoves.end(flow, drop: true);
      return;
    }
    _reorder.end();
  }

  /// A cancelled long press drops a moved piece where it was; clips keep the
  /// reorder behaviour.
  void cancelLongPress() {
    final flow = _rowMoves.activeFlow;
    if (flow != null) {
      _rowMoves.end(flow);
      return;
    }
    endLongPress();
  }

  // Trim, pinch and scroll

  void onScaleStart(ScaleStartDetails details) {
    // While a clip is held, other fingers neither pinch nor scroll.
    if (holding) return;
    _trim.onScaleStart(details);
  }

  void onScaleUpdate(ScaleUpdateDetails details) {
    if (holding) return;
    _trim.onScaleUpdate(details);
  }

  void onScaleEnd(ScaleEndDetails details) => _trim.onScaleEnd(details);
}
