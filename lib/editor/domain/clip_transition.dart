import 'clip_fades.dart';
import 'clip_zoom.dart';

/// How a clip hands over to the next one: closing to black, or zooming or
/// blurring out of one clip and into the next. [zoom] grows the frame
/// through the cut, [zoomOut] shrinks it.
enum TransitionType { fadeBlack, zoom, blur, zoomOut }

/// Shortest transition the editor offers.
const minTransitionUs = 200000;

/// Longest transition the editor offers.
const maxTransitionUs = 5000000;

/// Transition from a clip to the one that follows it: [durationUs] on each
/// side of the cut, over the end of the outgoing clip and the start of the
/// incoming one (the clips never overlap). Stored on the outgoing clip.
class ClipTransition {
  const ClipTransition({required this.type, required this.durationUs});

  const ClipTransition.fadeBlack(int durationUs)
    : this(type: TransitionType.fadeBlack, durationUs: durationUs);

  final TransitionType type;
  final int durationUs;

  const ClipTransition.zoom(int durationUs)
    : this(type: TransitionType.zoom, durationUs: durationUs);

  const ClipTransition.blur(int durationUs)
    : this(type: TransitionType.blur, durationUs: durationUs);

  const ClipTransition.zoomOut(int durationUs)
    : this(type: TransitionType.zoomOut, durationUs: durationUs);

  ClipTransition copyWith({int? durationUs}) =>
      ClipTransition(type: type, durationUs: durationUs ?? this.durationUs);

  @override
  bool operator ==(Object other) =>
      other is ClipTransition &&
      other.type == type &&
      other.durationUs == durationUs;

  @override
  int get hashCode => Object.hash(type, durationUs);

  @override
  String toString() => 'ClipTransition($type, $durationUs)';
}

/// The zoom and blur a clip plays at its two ends: how long each lasts at the
/// start (`inUs`) and at the end (`outUs`); 0 means none. The zoom is the
/// clip's own merged with its transitions' (a transition at an edge wins);
/// the blur comes from transitions only. Fades to black are not here: they
/// play as the clip's fades.
class TransitionSpans {
  const TransitionSpans({
    this.zoom = ClipZoom.none,
    this.blur = ClipFades.none,
  });

  static const none = TransitionSpans();

  final ClipZoom zoom;
  final ClipFades blur;

  /// The spans of the start of this clip with those of the end of [last].
  TransitionSpans joinedWithEndOf(TransitionSpans last) => TransitionSpans(
    zoom: ClipZoom(
      inUs: zoom.inUs,
      inScale: zoom.inScale,
      outUs: last.zoom.outUs,
      outScale: last.zoom.outScale,
    ),
    blur: ClipFades(inUs: blur.inUs, outUs: last.blur.outUs),
  );

  @override
  bool operator ==(Object other) =>
      other is TransitionSpans && other.zoom == zoom && other.blur == blur;

  @override
  int get hashCode => Object.hash(zoom, blur);
}
