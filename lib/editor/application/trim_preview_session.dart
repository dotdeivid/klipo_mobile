import 'dart:math' as math;

import '../domain/clip.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'editor_controller.dart';
import 'playback_plan.dart';

/// How far past its end a picture's trim preview reaches, instead of the
/// full hour a picture can be stretched to.
const maxPhotoTrimPreviewUs = 10 * 60 * 1000000;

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
    clips[index] = _expanded(clip);
    return (
      plan: PlaybackPlan.ofClips(clips, merge: false),
      location: ClipLocation(index, _edgeOffsetUs(clip, clip, trim.edge)),
    );
  }

  /// Location, in the expanded playlist, of the frame of the dragged edge.
  ClipLocation edgeLocation(TrimSession trim, Project draft) {
    final base = trim.base.clips[trim.base.indexOfClip(trim.clipId)];
    final clip = draft.clips[draft.indexOfClip(trim.clipId)];
    // A picture stretched past its bounded preview shows the preview's end.
    final previewUs = _expanded(base).durationUs;
    return ClipLocation(
      trim.base.indexOfClip(trim.clipId),
      _edgeOffsetUs(base, clip, trim.edge).clamp(0, previewUs),
    );
  }

  /// [clip] as it plays while it is trimmed: its whole trimmable range at 1x.
  /// The speed is dropped because a ramp or a speed belongs to the range the
  /// clip has now, not to the one it is being stretched to.
  static VisualClip _expanded(VisualClip clip) => clip.copyWith(
    startUs: clip.limitStartUs,
    endUs: _previewEndUs(clip),
    speed: ClipSpeed.none,
  );

  /// End of [clip]'s expanded range while it is trimmed: a picture reaches
  /// [maxPhotoTrimPreviewUs] past its end instead of the full hour.
  static int _previewEndUs(VisualClip clip) => clip.isImage
      ? math.min(clip.limitEndUs, clip.endUs + maxPhotoTrimPreviewUs)
      : clip.limitEndUs;

  /// Ends the trim: the timeline position in [project] of the frame the
  /// playhead was on, or null if it is gone (or there was none).
  int? finish(Project project) {
    final anchor = _anchor;
    _anchor = null;
    return anchor == null ? null : project.positionOf(anchor);
  }

  /// Offset, inside the expanded [base] clip, of the frame shown for the
  /// dragged edge of [clip]. The expanded clip plays at 1x, so it is just the
  /// distance in the source from where the expanded range starts.
  static int _edgeOffsetUs(VisualClip base, VisualClip clip, TrimEdge edge) {
    final sourceUs = switch (edge) {
      TrimEdge.start => clip.startUs,
      TrimEdge.end => math.max(clip.startUs, clip.endUs - 1000),
    };
    return sourceUs - base.limitStartUs;
  }
}
