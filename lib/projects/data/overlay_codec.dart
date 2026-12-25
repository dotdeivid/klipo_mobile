import '../../editor/domain/overlay.dart';

/// JSON form of an [Overlay] (text or picture).
abstract final class OverlayCodec {
  static Map<String, Object?> encode(Overlay overlay) => {
    'id': overlay.id,
    'startUs': overlay.startUs,
    'durationUs': overlay.durationUs,
    'centerX': overlay.placement.centerX,
    'centerY': overlay.placement.centerY,
    'scale': overlay.placement.scale,
    'rotationDegrees': overlay.placement.rotationDegrees,
    ...switch (overlay.content) {
      TextContent(
        :final text,
        :final font,
        :final sizeFraction,
        :final color,
        :final background,
      ) =>
        {
          'type': 'text',
          'text': text,
          'font': font.name,
          'sizeFraction': sizeFraction,
          'color': color,
          'background': ?background,
        },
      ImageContent(:final sourceUri, :final aspectRatio) => {
        'type': 'image',
        'sourceUri': sourceUri,
        'aspectRatio': aspectRatio,
      },
    },
  };

  static Overlay decode(Map<String, Object?> json) {
    final content = switch (json['type']) {
      'text' => TextContent(
        text: json['text'] as String,
        font: OverlayFont.values.firstWhere(
          (font) => font.name == json['font'],
          orElse: () => OverlayFont.sansSerif,
        ),
        sizeFraction: (json['sizeFraction'] as num).toDouble(),
        color: json['color'] as int,
        background: json['background'] as int?,
      ),
      'image' => ImageContent(
        sourceUri: json['sourceUri'] as String,
        aspectRatio: (json['aspectRatio'] as num).toDouble(),
      ),
      final other => throw FormatException('Unknown overlay type $other'),
    };
    return Overlay(
      id: json['id'] as String,
      content: content,
      startUs: json['startUs'] as int,
      durationUs: json['durationUs'] as int,
      placement: OverlayPlacement(
        centerX: (json['centerX'] as num).toDouble(),
        centerY: (json['centerY'] as num).toDouble(),
        scale: (json['scale'] as num).toDouble(),
        rotationDegrees: (json['rotationDegrees'] as num).toDouble(),
      ),
    );
  }
}
