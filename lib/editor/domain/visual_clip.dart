part of 'clip.dart';

/// A [Clip] shown on the video track: a trimmed range of a source video, or
/// a still picture ([isImage]) shown for a while. Visual clips play back to
/// back, without gaps.
///
/// A picture has no length of its own: its source lasts [maxImageDuration],
/// so it can be stretched like a long video.
///
/// [sourceAspectRatio] is the source's width / height as displayed (after
/// its rotation).
/// [transform] is the placement on the canvas; both pieces of a split keep it.
/// [filter] is the id of the color filter (LUT) applied to the clip, or null
/// for none; the editor core only carries it (see lib/features/filters).
/// [adjust] are the color adjustments (brightness, contrast, ...) applied on
/// top of the filter; neutral by default (see lib/features/adjust).
/// [zoom] scales the clip about its centre at its ends, in timeline time.
/// [transition] hands this clip over to the next one: closing to black, or
/// zooming or blurring (see [ProjectQueries.effectiveFadesAt] and
/// [ProjectQueries.transitionSpansAt]); the last clip never has one.
final class VisualClip extends Clip {
  VisualClip({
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
    this.sourceAspectRatio = 16 / 9,
    this.transform = ClipTransform.identity,
    this.isImage = false,
    this.filter,
    this.adjust = ClipAdjust.neutral,
    this.transition,
    this.zoom = ClipZoom.none,
  }) {
    if (!zoom.isValid || !zoom.fitsIn(durationUs)) {
      throw ArgumentError('Invalid zoom $zoom for a clip of $durationUs us');
    }
  }

  /// A clip covering the whole source.
  factory VisualClip.full({
    required String id,
    required String sourceUri,
    required SourceUs sourceDurationUs,
    required double sourceAspectRatio,
  }) => VisualClip(
    id: id,
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    sourceAspectRatio: sourceAspectRatio,
    startUs: SourceUs.zero,
    endUs: sourceDurationUs,
  );

  final double sourceAspectRatio;
  final ClipTransform transform;
  final bool isImage;
  final String? filter;
  final ClipAdjust adjust;
  final ClipTransition? transition;
  final ClipZoom zoom;

  @override
  VisualClip copyWith({
    String? id,
    SourceUs? startUs,
    SourceUs? endUs,
    SourceUs? limitStartUs,
    SourceUs? limitEndUs,
    double? volume,
    ClipFades? fades,
    ClipSpeed? speed,
    ClipTransform? transform,
    String? filter,
    bool clearFilter = false,
    ClipAdjust? adjust,
    ClipTransition? transition,
    bool clearTransition = false,
    ClipZoom? zoom,
  }) {
    final start = startUs ?? this.startUs;
    final end = endUs ?? this.endUs;
    final fitted = fittedTo(start, end, speed: speed, fades: fades);
    return VisualClip(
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
      isImage: isImage,
      fades: fitted.fades,
      speed: fitted.speed,
      filter: clearFilter ? null : (filter ?? this.filter),
      adjust: adjust ?? this.adjust,
      transition: clearTransition ? null : (transition ?? this.transition),
      zoom: (zoom ?? this.zoom).fitTo(
        fitted.speed.curveFor(end - start).duration,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is VisualClip &&
      sameSpanAs(other) &&
      other.sourceAspectRatio == sourceAspectRatio &&
      other.transform == transform &&
      other.isImage == isImage &&
      other.filter == filter &&
      other.adjust == adjust &&
      other.transition == transition &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hashAll([
    ...spanFields,
    sourceAspectRatio,
    transform,
    isImage,
    filter,
    adjust,
    transition,
    zoom,
  ]);
}

/// Whether [clip] is a still picture: only a [VisualClip] can be one.
bool isStillImage(Clip? clip) => clip is VisualClip && clip.isImage;
