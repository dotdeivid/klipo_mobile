import 'media_time.dart';

/// Fades of a clip from and to black and silence, in timeline time. Together
/// they never exceed the clip's duration.
class ClipFades {
  const ClipFades({this.inUs = 0, this.outUs = 0});

  static const none = ClipFades();

  final int inUs;
  final int outUs;

  bool get isNone => inUs == 0 && outUs == 0;

  bool get isNonNegative => inUs >= 0 && outUs >= 0;

  /// Whether both fades fit in a clip of [durationUs].
  bool fitsIn(TimelineUs duration) => inUs + outUs <= duration.us;

  /// The same fades shortened in the same proportion until they fit in
  /// [durationUs].
  ClipFades fitTo(TimelineUs duration) {
    if (fitsIn(duration)) return this;
    final scale = duration.us / (inUs + outUs);
    return ClipFades(
      inUs: (inUs * scale).floor(),
      outUs: (outUs * scale).floor(),
    );
  }

  ClipFades copyWith({int? inUs, int? outUs}) =>
      ClipFades(inUs: inUs ?? this.inUs, outUs: outUs ?? this.outUs);

  @override
  bool operator ==(Object other) =>
      other is ClipFades && other.inUs == inUs && other.outUs == outUs;

  @override
  int get hashCode => Object.hash(inUs, outUs);
}
