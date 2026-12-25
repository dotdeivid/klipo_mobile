import '../../editor/domain/clip_transform.dart';

/// JSON form of a [ClipTransform]; a missing one reads as the identity.
abstract final class ClipTransformCodec {
  static Map<String, Object?> encode(ClipTransform transform) => {
    'scale': transform.scale,
    'rotationDegrees': transform.rotationDegrees,
    'offsetX': transform.offsetX,
    'offsetY': transform.offsetY,
  };

  static ClipTransform decode(Map<String, Object?>? json) => json == null
      ? ClipTransform.identity
      : ClipTransform(
          scale: (json['scale'] as num).toDouble(),
          rotationDegrees: (json['rotationDegrees'] as num).toDouble(),
          offsetX: (json['offsetX'] as num).toDouble(),
          offsetY: (json['offsetY'] as num).toDouble(),
        );
}
