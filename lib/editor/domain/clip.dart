import 'clip_adjust.dart';
import 'clip_fades.dart';
import 'clip_speed.dart';
import 'clip_transition.dart';
import 'clip_transform.dart';
import 'speed_curve.dart';

export 'clip_adjust.dart';
export 'clip_fades.dart';
export 'clip_speed.dart';
export 'clip_transition.dart';

/// A trimmed range of a source video, a still picture shown for a while, or
/// the sound of a source when it is an audio of the project. Times are in
/// microseconds.
///
/// A picture ([isImage]) has no length of its own: its source lasts
/// [maxImageDurationUs], so it can be stretched like a long video.
///
/// [limitStartUs] and [limitEndUs] bound how far trims can recover: the whole
/// source for an imported clip, the piece's own range for a split part.
/// [sourceAspectRatio] is the source's width / height as displayed (after
/// its rotation).
/// [volume] scales the clip's own sound: 0 silences it, 1 keeps it, up to
/// [maxClipVolume].
/// [speed] plays the range faster (above 1) or slower, with optional ramps,
/// so the clip lasts [durationUs] on the timeline; [startUs], [endUs] and the
/// limits stay in source time (see [ClipSpeed]).
/// [fades] fade the clip from and to black and silence, in timeline time;
/// together they never exceed [durationUs].
/// [filter] is the id of the color filter (LUT) applied to the clip, or null
/// for none; the editor core only carries it (see lib/features/filters).
/// [adjust] are the color adjustments (brightness, contrast, ...) applied on
/// top of the filter; neutral by default (see lib/features/adjust).
/// [transition] hands this clip over to the next one: closing to black, or
/// zooming or blurring (see [ProjectQueries.effectiveFadesAt] and
/// [ProjectQueries.transitionSpansAt]); the last clip never has one.
/// [timelineStartUs] is where an audio starts on the timeline; audios sit
/// anywhere on their row, even partly before 0 (that part is not played;
/// edits keep some of it after 0, see [AudioEdits.minStartUs]). Video clips
/// play back to back, so it stays 0.
/// Immutable: editing operations always return new instances.
class Clip {
  Clip({
    required this.id,
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    this.sourceAspectRatio = 16 / 9,
    this.transform = ClipTransform.identity,
    this.limitStartUs = 0,
    int? limitEndUs,
    this.volume = 1,
    this.name,
    this.isImage = false,
    this.fades = ClipFades.none,
    this.speed = ClipSpeed.none,
    this.filter,
    this.adjust = ClipAdjust.neutral,
    this.transition,
    this.timelineStartUs = 0,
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

  /// A clip covering the whole source.
  factory Clip.full({
    required String id,
    required String sourceUri,
    required int sourceDurationUs,
    required double sourceAspectRatio,
  }) => Clip(
    id: id,
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    sourceAspectRatio: sourceAspectRatio,
    startUs: 0,
    endUs: sourceDurationUs,
  );

  final String id;
  final String sourceUri;
  final int sourceDurationUs;
  final double sourceAspectRatio;

  /// Placement on the canvas; kept by both pieces of a split.
  final ClipTransform transform;
  final int startUs;
  final int endUs;
  final int limitStartUs;
  final int limitEndUs;
  final double volume;

  /// Name shown for an audio: the file it comes from. Null for videos.
  final String? name;

  final bool isImage;
  final ClipFades fades;
  final ClipSpeed speed;
  final String? filter;
  final ClipAdjust adjust;
  final ClipTransition? transition;

  /// Where the audio starts on the timeline (always 0 for a video clip).
  final int timelineStartUs;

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

  Clip copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? limitStartUs,
    int? limitEndUs,
    ClipTransform? transform,
    double? volume,
    ClipFades? fades,
    ClipSpeed? speed,
    String? filter,
    bool clearFilter = false,
    ClipAdjust? adjust,
    ClipTransition? transition,
    bool clearTransition = false,
    int? timelineStartUs,
  }) {
    final start = startUs ?? this.startUs;
    final end = endUs ?? this.endUs;
    // A shorter clip shortens its ramps and fades in the same proportion.
    final newSpeed = (speed ?? this.speed).fitTo(end - start);
    final newFades = (fades ?? this.fades).fitTo(
      newSpeed.curveFor(end - start).durationUs,
    );
    return Clip(
      id: id ?? this.id,
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      sourceAspectRatio: sourceAspectRatio,
      transform: transform ?? this.transform,
      startUs: start,
      endUs: end,
      limitStartUs: limitStartUs ?? this.limitStartUs,
      limitEndUs: limitEndUs ?? this.limitEndUs,
      volume: volume ?? this.volume,
      name: name,
      isImage: isImage,
      fades: newFades,
      speed: newSpeed,
      filter: clearFilter ? null : (filter ?? this.filter),
      adjust: adjust ?? this.adjust,
      transition: clearTransition ? null : (transition ?? this.transition),
      timelineStartUs: timelineStartUs ?? this.timelineStartUs,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Clip &&
      other.id == id &&
      other.sourceUri == sourceUri &&
      other.sourceDurationUs == sourceDurationUs &&
      other.sourceAspectRatio == sourceAspectRatio &&
      other.transform == transform &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.limitStartUs == limitStartUs &&
      other.limitEndUs == limitEndUs &&
      other.volume == volume &&
      other.name == name &&
      other.isImage == isImage &&
      other.fades == fades &&
      other.speed == speed &&
      other.filter == filter &&
      other.adjust == adjust &&
      other.transition == transition &&
      other.timelineStartUs == timelineStartUs;

  @override
  int get hashCode => Object.hashAll([
    id,
    sourceUri,
    sourceDurationUs,
    sourceAspectRatio,
    transform,
    startUs,
    endUs,
    limitStartUs,
    limitEndUs,
    volume,
    name,
    isImage,
    fades,
    speed,
    filter,
    adjust,
    transition,
    timelineStartUs,
  ]);

  @override
  String toString() => 'Clip($id, $startUs..$endUs of $sourceDurationUs)';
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
