import 'media_time.dart';

/// Scale a clip starts at when its start zooms in (it grows to 1x).
const zoomInStartScale = 0.6;

/// Scale a clip starts at when its start zooms out (it settles to 1x).
const zoomOutStartScale = 1.4;

/// Scale a clip reaches at its end when its end zooms in.
const zoomInEndScale = 1.4;

/// Scale a clip reaches at its end when its end zooms out.
const zoomOutEndScale = 0.6;

/// Scale at the edge of a zoom: below 1 the frame shrinks over the canvas
/// background, above 1 it grows past it.
const minZoomScale = 0.3;
const maxZoomScale = 3.0;

/// How a clip's frame is scaled about its centre at its two ends, in
/// timeline time: it starts [inScale] times its size and settles to 1x over
/// [inUs], and goes from 1x to [outScale] over the last [outUs]. A length of
/// 0 means no zoom at that end (its scale is then 1). Together the lengths
/// never exceed the clip's duration.
class ClipZoom {
  const ClipZoom({
    this.inUs = 0,
    this.inScale = 1,
    this.outUs = 0,
    this.outScale = 1,
  });

  static const none = ClipZoom();

  final int inUs;
  final double inScale;
  final int outUs;
  final double outScale;

  bool get isNone => inUs == 0 && outUs == 0;

  bool get isValid =>
      inUs >= 0 &&
      outUs >= 0 &&
      inScale >= minZoomScale &&
      inScale <= maxZoomScale &&
      outScale >= minZoomScale &&
      outScale <= maxZoomScale;

  /// Whether both zooms fit in a clip of [durationUs].
  bool fitsIn(TimelineUs duration) => inUs + outUs <= duration.us;

  /// The same zooms shortened in the same proportion until they fit in
  /// [duration].
  ClipZoom fitTo(TimelineUs duration) {
    if (fitsIn(duration)) return this;
    final scale = duration.us / (inUs + outUs);
    return _normalized(
      inUs: (inUs * scale).floor(),
      inScale: inScale,
      outUs: (outUs * scale).floor(),
      outScale: outScale,
    );
  }

  /// The zoom with a length or scale changed; a length of 0 resets that
  /// end's scale to 1.
  ClipZoom copyWith({
    int? inUs,
    double? inScale,
    int? outUs,
    double? outScale,
  }) => _normalized(
    inUs: inUs ?? this.inUs,
    inScale: inScale ?? this.inScale,
    outUs: outUs ?? this.outUs,
    outScale: outScale ?? this.outScale,
  );

  /// What the first part of a split keeps: the zoom at the start.
  ClipZoom get startOnly => copyWith(outUs: 0);

  /// What the second part of a split keeps: the zoom at the end.
  ClipZoom get endOnly => copyWith(inUs: 0);

  static ClipZoom _normalized({
    required int inUs,
    required double inScale,
    required int outUs,
    required double outScale,
  }) => ClipZoom(
    inUs: inUs,
    inScale: inUs > 0 ? inScale : 1,
    outUs: outUs,
    outScale: outUs > 0 ? outScale : 1,
  );

  @override
  bool operator ==(Object other) =>
      other is ClipZoom &&
      other.inUs == inUs &&
      other.inScale == inScale &&
      other.outUs == outUs &&
      other.outScale == outScale;

  @override
  int get hashCode => Object.hash(inUs, inScale, outUs, outScale);

  @override
  String toString() => 'ClipZoom($inUs x$inScale, $outUs x$outScale)';
}
