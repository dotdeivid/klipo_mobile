import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import 'timeline_constants.dart';
import 'timeline_gesture_host.dart';
import 'timeline_reorder_gesture.dart';

/// Long-press reorder of the video clips: every clip shrinks to a square, the
/// held one follows the finger and the row scrolls when the finger nears an
/// edge.
class ClipReorderController {
  ClipReorderController(this._host);

  final TimelineGestureHost _host;

  final gesture = ReorderGesture();

  /// Lifts the clip under [local] if there is one to reorder; false when the
  /// press is not on a clip of a strip with at least two.
  bool begin(Offset local) {
    final layout = _host.layout();
    final project = layout.project;
    final y = local.dy;
    if (project.clips.length < 2 ||
        y < TimelineMetrics.stripTop ||
        y > TimelineMetrics.stripTop + TimelineMetrics.stripHeight) {
      return false;
    }
    final x = _host.scroll.timelineX(local);
    if (x < 0 || x >= layout.totalWidthPx) return false;
    final location = project.locate(layout.timeAtX(x));
    if (location == null) return false;
    return beginClip(project.clips[location.clipIndex].id, local.dx);
  }

  /// Lifts clip [id] with the finger at [fingerX], as if it were held; false
  /// when it is not a clip of a strip with at least two.
  bool beginClip(String id, double fingerX) {
    final clips = _host.layout().project.clips;
    final index = clips.indexWhere((clip) => clip.id == id);
    if (clips.length < 2 || index < 0) return false;
    _host.lift();
    _host.notify(() {
      gesture.begin(id: id, index: index, fingerX: fingerX);
    });
    final hold = gesture.hold;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_host.isMounted() || !gesture.active || gesture.hold != hold) {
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
    _host.startAutoScroll(_scrollRow);
    return true;
  }

  void update(double fingerX) {
    if (!gesture.active) return;
    _host.notify(() {
      gesture.fingerX = fingerX;
      gesture.to = gesture.targetIndex(_host.layout().project.clips.length);
    });
  }

  /// With the finger near an edge, moves the row the other way so far
  /// clips come into reach.
  void _scrollRow() {
    if (!gesture.active) return;
    final count = _host.layout().project.clips.length;
    final left = gesture.scrolledRowLeft(
      count: count,
      viewportWidth: _host.scroll.viewportWidth,
    );
    if (left == null) return;
    _host.notify(() {
      gesture.rowLeft = left;
      gesture.to = gesture.targetIndex(count);
    });
  }

  /// Where the held clip is in the strip now: an edit while it is held may
  /// have moved it since it was picked.
  int get _from {
    final id = gesture.clipId;
    return _host.layout().project.clips.indexWhere((clip) => clip.id == id);
  }

  /// Drops the held clip without moving it.
  void cancel() {
    if (!_host.isMounted() || !gesture.active) return;
    gesture.to = _from;
    end();
  }

  /// Drops the held clip where it landed.
  void end() {
    final clipId = gesture.clipId;
    if (clipId == null) return;
    _host.stopAutoScroll();
    final to = gesture.to;
    final from = _from;
    _host.notify(() => gesture.clipId = null);
    _host.drop();
    if (from >= 0 && to != from) {
      _host.ref.read(editorProvider.notifier).clips.moveClip(clipId, to);
    }
  }
}
