import 'effect.dart';

/// A trimmed range of a source video. Times are in microseconds.
///
/// [limitStartUs] and [limitEndUs] bound how far trims can recover: the whole
/// source for an imported clip, the piece's own range for a split part.
/// Immutable: editing operations always return new instances.
class Clip {
  Clip({
    required this.id,
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    this.limitStartUs = 0,
    int? limitEndUs,
    List<Effect> effects = const [],
  }) : limitEndUs = limitEndUs ?? sourceDurationUs,
       effects = List.unmodifiable(effects) {
    if (limitStartUs < 0 ||
        startUs < limitStartUs ||
        startUs >= endUs ||
        endUs > this.limitEndUs ||
        this.limitEndUs > sourceDurationUs) {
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
  }) => Clip(
    id: id,
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    startUs: 0,
    endUs: sourceDurationUs,
  );

  final String id;
  final String sourceUri;
  final int sourceDurationUs;
  final int startUs;
  final int endUs;
  final int limitStartUs;
  final int limitEndUs;
  final List<Effect> effects;

  int get durationUs => endUs - startUs;

  Clip copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? limitStartUs,
    int? limitEndUs,
    List<Effect>? effects,
  }) => Clip(
    id: id ?? this.id,
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    startUs: startUs ?? this.startUs,
    endUs: endUs ?? this.endUs,
    limitStartUs: limitStartUs ?? this.limitStartUs,
    limitEndUs: limitEndUs ?? this.limitEndUs,
    effects: effects ?? this.effects,
  );

  @override
  bool operator ==(Object other) =>
      other is Clip &&
      other.id == id &&
      other.sourceUri == sourceUri &&
      other.sourceDurationUs == sourceDurationUs &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.limitStartUs == limitStartUs &&
      other.limitEndUs == limitEndUs &&
      _sameItems(other.effects, effects);

  @override
  int get hashCode => Object.hash(
    id,
    sourceUri,
    sourceDurationUs,
    startUs,
    endUs,
    limitStartUs,
    limitEndUs,
    Object.hashAll(effects),
  );

  @override
  String toString() => 'Clip($id, $startUs..$endUs of $sourceDurationUs)';
}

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
