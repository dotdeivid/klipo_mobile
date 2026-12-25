import 'dart:math' as math;

import '../domain/clip.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'editor_controller.dart';
import 'playback_plan.dart';

/// Preview state of a trim drag: while a handle is dragged the edited clip
/// plays its whole trimmable range, so the preview can show frames that are
/// currently trimmed away.
class TrimPreviewSession {
  /// Frame under the playhead when a trim began: it stays there afterwards
  /// unless the trim removed it.
  SourcePoint? _anchor;

  /// Starts a trim at the timeline [positionUs]: remembers the frame under
  /// the playhead and returns the expanded playlist and the item location to
  /// show.
  ({PlaybackPlan plan, ClipLocation location}) begin(
    TrimSession trim,
    int positionUs,
  ) {
    _anchor = trim.base.sourceAt(positionUs);
    final index = trim.base.indexOfClip(trim.clipId);
    final clip = trim.base.clips[index];
    final clips = [...trim.base.clips];
    clips[index] = clip.copyWith(
      startUs: clip.limitStartUs,
      endUs: clip.limitEndUs,
    );
    return (
      plan: PlaybackPlan.ofClips(clips, merge: false),
      location: ClipLocation(index, _edgeOffsetUs(clip, clip, trim.edge)),
    );
  }

  /// Location, in the expanded playlist, of the frame of the dragged edge.
  ClipLocation edgeLocation(TrimSession trim, Project draft) {
    final base = trim.base.clips[trim.base.indexOfClip(trim.clipId)];
    final clip = draft.clips[draft.indexOfClip(trim.clipId)];
    return ClipLocation(
      trim.base.indexOfClip(trim.clipId),
      _edgeOffsetUs(base, clip, trim.edge),
    );
  }

  /// Ends the trim: the timeline position in [project] of the frame the
  /// playhead was on, or null if it is gone (or there was none).
  int? finish(Project project) {
    final anchor = _anchor;
    _anchor = null;
    return anchor == null ? null : project.positionOf(anchor);
  }

  /// Timeline offset, inside the expanded [base] clip, of the frame shown
  /// for the dragged edge of [clip]. Edges are in source time, which the
  /// clip's speed shortens or stretches on the timeline.
  static int _edgeOffsetUs(Clip base, Clip clip, TrimEdge edge) {
    final sourceUs = switch (edge) {
      TrimEdge.start => clip.startUs,
      TrimEdge.end => math.max(clip.startUs, clip.endUs - 1000),
    };
    return base.timelineOffset(sourceUs - base.limitStartUs);
  }
}
