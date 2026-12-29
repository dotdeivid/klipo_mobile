import 'clip_adjust.dart';
import 'clip_fades.dart';
import 'clip_speed.dart';
import 'clip_transform.dart';
import 'clip_transition.dart';
import 'speed_curve.dart';

export 'clip_adjust.dart';
export 'clip_fades.dart';
export 'clip_speed.dart';
export 'clip_transition.dart';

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
    this.limitStartUs = 0,
    int? limitEndUs,
    this.volume = 1,
    this.fades = ClipFades.none,
    this.speed = ClipSpeed.none,
  }) : limitEndUs = limitEndUs ?? sourceDurationUs {
    if (limitStartUs < 0 ||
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
  final int sourceDurationUs;
  final int startUs;
  final int endUs;
  final int limitStartUs;
  final int limitEndUs;
  final double volume;
  final ClipFades fades;
  final ClipSpeed speed;

  /// Whether this is a still picture (only a [VisualClip] can be one).
  bool get isImage;

  /// Length of the range of the source.
  int get sourceSpanUs => endUs - startUs;

  /// Length on the timeline, after the [speed].
  int get durationUs => curve.durationUs;

  /// How the speed varies along the clip.
  late final SpeedCurve curve = speed.curveFor(sourceSpanUs);

  /// Source time, from [startUs], covered by [timelineUs] of this clip.
  int sourceOffset(int timelineUs) => curve.sourceAt(timelineUs);

  /// Timeline time, from the clip's start, taken by [sourceUs] of this clip.
  int timelineOffset(int sourceUs) => curve.timelineAt(sourceUs);

  /// Fastest the clip plays anywhere.
  double get fastestSpeed => curve.maxSpeed;

  /// Source seconds per timeline second on average: [speed] unless ramps
  /// change it. Used to draw source time on the timeline.
  double get averageSpeed =>
      curve.hasRamps ? sourceSpanUs / durationUs : speed.base;

  /// The same kind of clip with the given fields changed; each subtype adds
  /// the fields only it has and narrows the result to its own type.
  Clip copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? limitStartUs,
    int? limitEndUs,
    double? volume,
    ClipFades? fades,
    ClipSpeed? speed,
  });

  /// The [speed] and [fades] a copy with the range [start]..[end] keeps: a
  /// shorter clip shortens its ramps and fades in the same proportion. For
  /// the subtypes' `copyWith`.
  ({ClipSpeed speed, ClipFades fades}) fittedTo(
    int start,
    int end, {
    ClipSpeed? speed,
    ClipFades? fades,
  }) {
    final newSpeed = (speed ?? this.speed).fitTo(end - start);
    final newFades = (fades ?? this.fades).fitTo(
      newSpeed.curveFor(end - start).durationUs,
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

/// Loudest a clip can be made: twice its original volume.
const maxClipVolume = 2.0;

/// Longest a picture can be stretched.
const maxImageDurationUs = 3600 * 1000000;

/// How long a picture lasts when added.
const defaultImageDurationUs = 3 * 1000000;

int _idCounter = 0;

/// Returns an id that is unique within the running app.
String newClipId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_idCounter++}';
