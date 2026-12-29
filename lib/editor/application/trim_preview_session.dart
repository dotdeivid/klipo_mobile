import '../domain/clip.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'editor_controller.dart';
import 'playback_plan.dart';

/// How far past its end a picture's trim preview reaches, instead of the
/// full hour a picture can be stretched to.
const maxPhotoTrimPreview = SourceUs(10 * 60 * 1000000);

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
    TimelineUs positionUs,
  ) {
    _anchor = trim.base.sourceAt(positionUs);
    final index = trim.base.indexOfClip(trim.clipId);
    final clip = trim.base.clips[index];
    final clips = [...trim.base.clips];
    clips[index] = _expanded(clip);
    return (
      plan: PlaybackPlan.unmerged(clips),
      location: ClipLocation(index, _edgeOffset(clip, clip, trim.edge)),
    );
  }

  /// Location, in the expanded playlist, of the frame of the dragged edge.
  ClipLocation edgeLocation(TrimSession trim, Project draft) {
    final base = trim.base.clips[trim.base.indexOfClip(trim.clipId)];
    final clip = draft.clips[draft.indexOfClip(trim.clipId)];
    // A picture stretched past its bounded preview shows the preview's end.
    final preview = _expanded(base).durationUs;
    return ClipLocation(
      trim.base.indexOfClip(trim.clipId),
      _edgeOffset(base, clip, trim.edge).clamp(TimelineUs.zero, preview),
    );
  }

  /// [clip] as it plays while it is trimmed: its whole trimmable range at 1x.
  /// The speed is dropped because a ramp or a speed belongs to the range the
  /// clip has now, not to the one it is being stretched to.
  static VisualClip _expanded(VisualClip clip) => clip.copyWith(
    startUs: clip.limitStartUs,
    endUs: _previewEnd(clip),
    speed: ClipSpeed.none,
  );

  /// End of [clip]'s expanded range while it is trimmed: a picture reaches
  /// [maxPhotoTrimPreview] past its end instead of the full hour.
  static SourceUs _previewEnd(VisualClip clip) => clip.isImage
      ? clip.limitEndUs.min(clip.endUs + maxPhotoTrimPreview)
      : clip.limitEndUs;

  /// Ends the trim: the timeline position in [project] of the frame the
  /// playhead was on, or null if it is gone (or there was none).
  TimelineUs? finish(Project project) {
    final anchor = _anchor;
    _anchor = null;
    return anchor == null ? null : project.positionOf(anchor);
  }

  /// Offset, inside the expanded [base] clip, of the frame shown for the
  /// dragged edge of [clip]. The expanded clip plays at 1x, so it is just the
  /// distance in the source from where the expanded range starts.
  static TimelineUs _edgeOffset(
    VisualClip base,
    VisualClip clip,
    TrimEdge edge,
  ) {
    final source = switch (edge) {
      TrimEdge.start => clip.startUs,
      TrimEdge.end => clip.startUs.max(clip.endUs - lastFrameMargin),
    };
    // Plays at 1x: the same distance on the timeline.
    return TimelineUs((source - base.limitStartUs).us);
  }
}
