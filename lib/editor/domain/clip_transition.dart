/// How a clip hands over to the next one.
enum TransitionType { fadeBlack }

/// Shortest transition the editor offers.
const minTransitionUs = 200000;

/// Longest transition the editor offers.
const maxTransitionUs = 2000000;

/// Transition from a clip to the one that follows it: the clip closes to
/// black and the next one opens from black, half of [durationUs] on each
/// side of the cut. Stored on the outgoing clip.
class ClipTransition {
  const ClipTransition({required this.type, required this.durationUs});

  const ClipTransition.fadeBlack(int durationUs)
    : this(type: TransitionType.fadeBlack, durationUs: durationUs);

  final TransitionType type;
  final int durationUs;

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
