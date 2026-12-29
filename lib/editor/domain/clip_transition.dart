import 'clip_fades.dart';

/// How a clip hands over to the next one: closing to black, or zooming or
/// blurring out of one clip and into the next.
enum TransitionType { fadeBlack, zoom, blur }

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

/// The zoom and blur a clip plays at its two ends because of its
/// transitions: how long each lasts at the start ([ClipFades.inUs]) and at
/// the end ([ClipFades.outUs]); 0 means none. Fades to black are not here:
/// they play as the clip's fades.
class TransitionSpans {
  const TransitionSpans({
    this.zoom = ClipFades.none,
    this.blur = ClipFades.none,
  });

  static const none = TransitionSpans();

  final ClipFades zoom;
  final ClipFades blur;

  /// The spans of the start of this clip with those of the end of [last].
  TransitionSpans joinedWithEndOf(TransitionSpans last) => TransitionSpans(
    zoom: ClipFades(inUs: zoom.inUs, outUs: last.zoom.outUs),
    blur: ClipFades(inUs: blur.inUs, outUs: last.blur.outUs),
  );

  @override
  bool operator ==(Object other) =>
      other is TransitionSpans && other.zoom == zoom && other.blur == blur;

  @override
  int get hashCode => Object.hash(zoom, blur);
}
