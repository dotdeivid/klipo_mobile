import '../../editor/domain/overlay_motion.dart';

/// JSON form of an [OverlayMotion]: `{entry: {kind, us}, exit: {kind, us}}`,
/// each edge left out when it has no effect. An edge of an unknown kind (a
/// newer file) or of no length is dropped.
abstract final class OverlayMotionCodec {
  static Map<String, Object?> encode(OverlayMotion motion) => {
    'entry': ?_encodeEdge(motion.entry),
    'exit': ?_encodeEdge(motion.exit),
  };

  static Map<String, Object?>? _encodeEdge(MotionEdge? edge) =>
      edge == null ? null : {'kind': edge.kind.name, 'us': edge.lengthUs};

  static OverlayMotion decode(Object? json) {
    if (json is! Map) return OverlayMotion.none;
    return OverlayMotion(
      entry: _decodeEdge(json['entry']),
      exit: _decodeEdge(json['exit']),
    );
  }

  static MotionEdge? _decodeEdge(Object? json) {
    if (json is! Map) return null;
    final kind = OverlayMotionKind.values
        .where((kind) => kind.name == json['kind'])
        .firstOrNull;
    final us = json['us'];
    return kind == null || us is! int || us <= 0 ? null : MotionEdge(kind, us);
  }
}
