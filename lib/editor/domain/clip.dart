import 'clip_adjust.dart';
import 'clip_fades.dart';
import 'clip_speed.dart';
import 'clip_transform.dart';
import 'clip_transition.dart';
import 'clip_zoom.dart';
import 'media_time.dart';
import 'speed_curve.dart';

export 'clip_adjust.dart';
export 'clip_fades.dart';
export 'clip_speed.dart';
export 'clip_transition.dart';
export 'clip_zoom.dart';
export 'media_time.dart';

part 'audio_clip.dart';
part 'visual_clip.dart';

/// A trimmed range of a source, as an item of the timeline. Times are in
/// microseconds.
///
/// It is either a [VisualClip] (a video or a still picture, played back to
/// back on the video track) or an [AudioClip] (the sound of a source, placed
/// anywhere on the audio row). What only one of them has lives in its own
/// type, so no clip carries fields it cannot use.
///
/// [limitStartUs] and [limitEndUs] bound how far trims can recover: the whole
/// source for an imported clip, the piece's own range for a split part.
/// [volume] scales the clip's own sound: 0 silences it, 1 keeps it, up to
/// [maxClipVolume].
/// [speed] plays the range faster (above 1) or slower, with optional ramps,
/// so the clip lasts [durationUs] on the timeline; [startUs], [endUs] and the
/// limits stay in source time (see [ClipSpeed]).
/// [fades] fade the clip from and to black and silence, in timeline time;
/// together they never exceed [durationUs].
/// Immutable: editing operations always return new instances.
sealed class Clip {
  Clip({
    required this.id,
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    this.limitStartUs = SourceUs.zero,
    SourceUs? limitEndUs,
    this.volume = 1,
    this.fades = ClipFades.none,
    this.speed = ClipSpeed.none,
  }) : limitEndUs = limitEndUs ?? sourceDurationUs {
    if (limitStartUs.isNegative ||
        startUs < limitStartUs ||
        startUs >= endUs ||
        endUs > this.limitEndUs ||
        this.limitEndUs > sourceDurationUs ||
        volume < 0 ||
        volume > maxClipVolume ||
        !speed.isInRange ||
        !fades.isNonNegative ||
        !speed.fitsIn(endUs - startUs) ||
        !fades.fitsIn(durationUs)) {
      throw ArgumentError(
        'Invalid range [$startUs, $endUs] within [$limitStartUs, '
        '${this.limitEndUs}] of a $sourceDurationUs us source',
      );
    }
  }

  final String id;
  final String sourceUri;
  final SourceUs sourceDurationUs;
  final SourceUs startUs;
  final SourceUs endUs;
  final SourceUs limitStartUs;
  final SourceUs limitEndUs;
  final double volume;
  final ClipFades fades;
  final ClipSpeed speed;

  /// Length of the range of the source.
  SourceUs get sourceSpanUs => endUs - startUs;

  /// Length on the timeline, after the [speed].
  TimelineUs get durationUs => curve.duration;

  /// How the speed varies along the clip.
  late final SpeedCurve curve = speed.curveFor(sourceSpanUs);

  /// Source time, from [startUs], covered by [timelineUs] of this clip.
  SourceUs sourceOffset(TimelineUs timeline) => curve.sourceAt(timeline);

  /// Timeline time, from the clip's start, taken by [sourceUs] of this clip.
  TimelineUs timelineOffset(SourceUs source) => curve.timelineAt(source);

  /// Fastest the clip plays anywhere.
  double get fastestSpeed => curve.maxSpeed;

  /// Source seconds per timeline second on average: [speed] unless ramps
  /// change it. Used to draw source time on the timeline.
  double get averageSpeed =>
      curve.hasRamps ? sourceSpanUs.us / durationUs.us : speed.base;

  /// The same kind of clip with the given fields changed; each subtype adds
  /// the fields only it has and narrows the result to its own type.
  Clip copyWith({
    String? id,
    SourceUs? startUs,
    SourceUs? endUs,
    SourceUs? limitStartUs,
    SourceUs? limitEndUs,
    double? volume,
    ClipFades? fades,
    ClipSpeed? speed,
  });

  /// The [speed] and [fades] a copy with the range [start]..[end] keeps: a
  /// shorter clip shortens its ramps and fades in the same proportion. For
  /// the subtypes' `copyWith`.
  ({ClipSpeed speed, ClipFades fades}) fittedTo(
    SourceUs start,
    SourceUs end, {
    ClipSpeed? speed,
    ClipFades? fades,
  }) {
    final newSpeed = (speed ?? this.speed).fitTo(end - start);
    final newFades = (fades ?? this.fades).fitTo(
      newSpeed.curveFor(end - start).duration,
    );
    return (speed: newSpeed, fades: newFades);
  }

  /// Whether [other] has the same shared fields; for the subtypes' `==`.
  bool sameSpanAs(Clip other) =>
      other.id == id &&
      other.sourceUri == sourceUri &&
      other.sourceDurationUs == sourceDurationUs &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.limitStartUs == limitStartUs &&
      other.limitEndUs == limitEndUs &&
      other.volume == volume &&
      other.fades == fades &&
      other.speed == speed;

  /// Hash of the shared fields; for the subtypes' `hashCode`.
  List<Object?> get spanFields => [
    id,
    sourceUri,
    sourceDurationUs,
    startUs,
    endUs,
    limitStartUs,
    limitEndUs,
    volume,
    fades,
    speed,
  ];

  @override
  String toString() =>
      '$runtimeType($id, $startUs..$endUs of $sourceDurationUs)';
}

/// A clip's end is not a frame: the last one shown is this far before it.
/// Used wherever a point "at the end" of a clip must still be a frame of it.
const lastFrameMargin = SourceUs(1000);

/// Loudest a clip can be made: twice its original volume.
const maxClipVolume = 2.0;

/// Longest a picture can be stretched.
const maxImageDuration = SourceUs(3600 * 1000000);

/// How long a picture lasts when added.
const defaultImageDuration = SourceUs(3 * 1000000);

int _idCounter = 0;

/// Returns an id that is unique within the running app.
String newClipId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_idCounter++}';
