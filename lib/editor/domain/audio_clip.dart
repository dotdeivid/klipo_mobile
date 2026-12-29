part of 'clip.dart';

/// A [Clip] on the audio row: the sound of a source (an audio file, a
/// voiceover or the soundtrack of a video).
///
/// [name] is shown on the row: the file it comes from.
/// [timelineStartUs] is where the audio starts on the timeline; audios sit
/// anywhere on their row, even partly before 0 (that part is not played;
/// edits keep some of it after 0, see [AudioEdits.minStartUs]).
final class AudioClip extends Clip {
  AudioClip({
    required super.id,
    required super.sourceUri,
    required super.sourceDurationUs,
    required super.startUs,
    required super.endUs,
    super.limitStartUs,
    super.limitEndUs,
    super.volume,
    super.fades,
    super.speed,
    this.name,
    this.timelineStartUs = TimelineUs.zero,
  });

  final String? name;
  final TimelineUs timelineStartUs;

  @override
  AudioClip copyWith({
    String? id,
    SourceUs? startUs,
    SourceUs? endUs,
    SourceUs? limitStartUs,
    SourceUs? limitEndUs,
    double? volume,
    ClipFades? fades,
    ClipSpeed? speed,
    TimelineUs? timelineStartUs,
  }) {
    final start = startUs ?? this.startUs;
    final end = endUs ?? this.endUs;
    final fitted = fittedTo(start, end, speed: speed, fades: fades);
    return AudioClip(
      id: id ?? this.id,
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      startUs: start,
      endUs: end,
      limitStartUs: limitStartUs ?? this.limitStartUs,
      limitEndUs: limitEndUs ?? this.limitEndUs,
      volume: volume ?? this.volume,
      name: name,
      fades: fitted.fades,
      speed: fitted.speed,
      timelineStartUs: timelineStartUs ?? this.timelineStartUs,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioClip &&
      sameSpanAs(other) &&
      other.name == name &&
      other.timelineStartUs == timelineStartUs;

  @override
  int get hashCode => Object.hashAll([...spanFields, name, timelineStartUs]);
}
