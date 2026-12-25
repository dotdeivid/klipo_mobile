import 'clip_transform.dart';
import 'effect.dart';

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
/// [fadeInUs] and [fadeOutUs] fade the clip from and to black and silence;
/// together they never exceed the clip's length.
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
    List<Effect> effects = const [],
  }) : limitEndUs = limitEndUs ?? sourceDurationUs,
       effects = List.unmodifiable(effects) {
    if (limitStartUs < 0 ||
        startUs < limitStartUs ||
        startUs >= endUs ||
        endUs > this.limitEndUs ||
        this.limitEndUs > sourceDurationUs ||
        volume < 0 ||
        volume > maxClipVolume ||
        fadeInUs < 0 ||
        fadeOutUs < 0 ||
        fadeInUs + fadeOutUs > endUs - startUs) {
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
  final List<Effect> effects;
  final double volume;

  /// Name shown for an audio: the file it comes from. Null for videos.
  final String? name;

  final bool isImage;
  final int fadeInUs;
  final int fadeOutUs;

  int get durationUs => endUs - startUs;

  Clip copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? limitStartUs,
    int? limitEndUs,
    ClipTransform? transform,
    List<Effect>? effects,
    double? volume,
    int? fadeInUs,
    int? fadeOutUs,
  }) {
    final start = startUs ?? this.startUs;
    final end = endUs ?? this.endUs;
    var fadeIn = fadeInUs ?? this.fadeInUs;
    var fadeOut = fadeOutUs ?? this.fadeOutUs;
    // A shorter clip shortens its fades in the same proportion.
    final length = end - start;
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
      effects: effects ?? this.effects,
      volume: volume ?? this.volume,
      name: name,
      isImage: isImage,
      fadeInUs: fadeIn,
      fadeOutUs: fadeOut,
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
      _sameItems(other.effects, effects);

  @override
  int get hashCode => Object.hash(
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
    Object.hashAll(effects),
  );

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

bool _sameItems<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
