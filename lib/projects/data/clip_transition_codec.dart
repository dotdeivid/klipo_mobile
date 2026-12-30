import '../../editor/domain/clip_transition.dart';

/// JSON key of a clip's [ClipTransition]; absent means none. Unknown types
/// read as none, so a project saved by a newer version still opens.
abstract final class ClipTransitionCodec {
  static Map<String, Object?> encode(ClipTransition? transition) => {
    if (transition != null)
      'transition': {
        'type': transition.type.name,
        'durationUs': transition.durationUs,
      },
  };

  /// [halved] reads a duration that counted both sides of the cut together.
  static ClipTransition? decode(
    Map<String, Object?> json, {
    bool halved = false,
  }) {
    final data = json['transition'];
    if (data is! Map) return null;
    final type = TransitionType.values.asNameMap()[data['type']];
    final durationUs = data['durationUs'];
    if (type == null || durationUs is! int || durationUs <= 0) return null;
    return ClipTransition(
      type: type,
      durationUs: halved ? durationUs ~/ 2 : durationUs,
    );
  }
}
