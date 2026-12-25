import 'clip_transform.dart';
import 'speed_curve.dart';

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
/// [speed] plays the range faster (above 1) or slower, so the clip lasts
/// [durationUs] on the timeline; [startUs], [endUs] and the limits stay in
/// source time.
/// [speedRampInUs] ramps the speed from [speedRampInStartSpeed] (1x, unless
/// the clip is the second part of a split inside a ramp) to
/// [speedRampInSpeed] at the start, and [speedRampOutUs] from the body speed to [speedRampOutSpeed] at
/// the end, in timeline time (see [SpeedCurve]); 0 means no ramp. The ramp in's
/// speed takes priority over the general [speed] for the body of the clip.
/// [fadeInUs] and [fadeOutUs] fade the clip from and to black and silence, in
/// timeline time; together they never exceed [durationUs].
/// [timelineStartUs] is where an audio starts on the timeline; audios sit
/// anywhere on their row. Video clips play back to back, so it stays 0.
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
    this.fadeInUs = 0,
    this.fadeOutUs = 0,
    this.speed = 1,
    this.speedRampInUs = 0,
    this.speedRampInSpeed = 1,
    this.speedRampInStartSpeed = 1,
    this.speedRampOutUs = 0,
    this.speedRampOutSpeed = 1,
    this.timelineStartUs = 0,
  }) : limitEndUs = limitEndUs ?? sourceDurationUs {
    if (limitStartUs < 0 ||
        timelineStartUs < 0 ||
        startUs < limitStartUs ||
        startUs >= endUs ||
        endUs > this.limitEndUs ||
        this.limitEndUs > sourceDurationUs ||
        volume < 0 ||
        volume > maxClipVolume ||
        speed < minClipSpeed ||
        speed > maxClipSpeed ||
        fadeInUs < 0 ||
        fadeOutUs < 0 ||
        speedRampInUs < 0 ||
        speedRampOutUs < 0 ||
        speedRampInSpeed < minClipSpeed ||
        speedRampInSpeed > maxClipSpeed ||
        speedRampInStartSpeed < minClipSpeed ||
        speedRampInStartSpeed > maxClipSpeed ||
        speedRampOutSpeed < minClipSpeed ||
        speedRampOutSpeed > maxClipSpeed ||
        SpeedCurve.rampsSourceUs(
              speed: speed,
              inUs: speedRampInUs,
              inSpeed: speedRampInSpeed,
              inStartSpeed: speedRampInStartSpeed,
              outUs: speedRampOutUs,
              outSpeed: speedRampOutSpeed,
            ) >
            endUs - startUs + 1 ||
        fadeInUs + fadeOutUs > durationUs) {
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
  final int fadeInUs;
  final int fadeOutUs;
  final double speed;
  final int speedRampInUs;
  final double speedRampInSpeed;
  final double speedRampInStartSpeed;
  final int speedRampOutUs;
  final double speedRampOutSpeed;

  /// Where the audio starts on the timeline (always 0 for a video clip).
  final int timelineStartUs;

  /// Length of the range of the source.
  int get sourceSpanUs => endUs - startUs;

  /// Length on the timeline, after the [speed].
  int get durationUs => curve.durationUs;

  /// How the speed varies along the clip.
  late final SpeedCurve curve = SpeedCurve(
    sourceSpanUs: sourceSpanUs,
    speed: speed,
    rampInUs: speedRampInUs,
    rampInSpeed: speedRampInSpeed,
    rampInStartSpeed: speedRampInStartSpeed,
    rampOutUs: speedRampOutUs,
    rampOutSpeed: speedRampOutSpeed,
  );

  /// Source time, from [startUs], covered by [timelineUs] of this clip.
  int sourceOffset(int timelineUs) => curve.sourceAt(timelineUs);

  /// Timeline time, from the clip's start, taken by [sourceUs] of this clip.
  int timelineOffset(int sourceUs) => curve.timelineAt(sourceUs);

  /// Fastest the clip plays anywhere.
  double get fastestSpeed => curve.maxSpeed;

  /// Source seconds per timeline second on average: [speed] unless ramps
  /// change it. Used to draw source time on the timeline.
  double get averageSpeed => curve.hasRamps ? sourceSpanUs / durationUs : speed;

  Clip copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? limitStartUs,
    int? limitEndUs,
    ClipTransform? transform,
    double? volume,
    int? fadeInUs,
    int? fadeOutUs,
    double? speed,
    int? speedRampInUs,
    double? speedRampInSpeed,
    double? speedRampInStartSpeed,
    int? speedRampOutUs,
    double? speedRampOutSpeed,
    int? timelineStartUs,
  }) {
    final start = startUs ?? this.startUs;
    final end = endUs ?? this.endUs;
    final newSpeed = speed ?? this.speed;
    var fadeIn = fadeInUs ?? this.fadeInUs;
    var fadeOut = fadeOutUs ?? this.fadeOutUs;
    // A shorter clip shortens its fades in the same proportion.
    final span = end - start;
    // Ramps that no longer fit shrink in the same proportion too.
    final inSpeed = speedRampInSpeed ?? this.speedRampInSpeed;
    final inStartSpeed = speedRampInStartSpeed ?? this.speedRampInStartSpeed;
    final outSpeed = speedRampOutSpeed ?? this.speedRampOutSpeed;
    final (rampIn, rampOut) = SpeedCurve.clampRamps(
      sourceSpanUs: span,
      speed: newSpeed,
      inUs: speedRampInUs ?? this.speedRampInUs,
      inSpeed: inSpeed,
      inStartSpeed: inStartSpeed,
      outUs: speedRampOutUs ?? this.speedRampOutUs,
      outSpeed: outSpeed,
    );
    final length = SpeedCurve(
      sourceSpanUs: span,
      speed: newSpeed,
      rampInUs: rampIn,
      rampInSpeed: inSpeed,
      rampInStartSpeed: inStartSpeed,
      rampOutUs: rampOut,
      rampOutSpeed: outSpeed,
    ).durationUs;
    if (fadeIn + fadeOut > length) {
      final scale = length / (fadeIn + fadeOut);
      fadeIn = (fadeIn * scale).floor();
      fadeOut = (fadeOut * scale).floor();
    }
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
      fadeInUs: fadeIn,
      fadeOutUs: fadeOut,
      speed: newSpeed,
      speedRampInUs: rampIn,
      // A ramp that is off keeps no speed.
      speedRampInSpeed: rampIn > 0 ? inSpeed : 1,
      speedRampInStartSpeed: rampIn > 0 ? inStartSpeed : 1,
      speedRampOutUs: rampOut,
      speedRampOutSpeed: rampOut > 0 ? outSpeed : 1,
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
      other.fadeInUs == fadeInUs &&
      other.fadeOutUs == fadeOutUs &&
      other.speed == speed &&
      other.speedRampInUs == speedRampInUs &&
      other.speedRampInSpeed == speedRampInSpeed &&
      other.speedRampInStartSpeed == speedRampInStartSpeed &&
      other.speedRampOutUs == speedRampOutUs &&
      other.speedRampOutSpeed == speedRampOutSpeed &&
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
    fadeInUs,
    fadeOutUs,
    speed,
    speedRampInUs,
    speedRampInSpeed,
    speedRampInStartSpeed,
    speedRampOutUs,
    speedRampOutSpeed,
    timelineStartUs,
  ]);

  @override
  String toString() => 'Clip($id, $startUs..$endUs of $sourceDurationUs)';
}

/// Loudest a clip can be made: twice its original volume.
const maxClipVolume = 2.0;

/// Slowest and fastest a clip can play.
const minClipSpeed = 0.25;
const maxClipSpeed = 4.0;

/// Longest a picture can be stretched.
const maxImageDurationUs = 3600 * 1000000;

/// How long a picture lasts when added.
const defaultImageDurationUs = 3 * 1000000;

int _idCounter = 0;

/// Returns an id that is unique within the running app.
String newClipId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_idCounter++}';
