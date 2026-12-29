import '../../editor/domain/lyrics.dart';
import '../../editor/domain/overlay.dart';

/// JSON form of an [Overlay] (text, lyrics or picture).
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
      LyricsContent(
        :final lrc,
        :final style,
        :final font,
        :final sizeFraction,
        :final color,
        :final songOffsetUs,
        :final audioId,
      ) =>
        {
          'type': 'lyrics',
          'lrc': lrc,
          'style': style.name,
          'font': font.name,
          'sizeFraction': sizeFraction,
          'color': color,
          'songOffsetUs': songOffsetUs,
          'audioId': ?audioId,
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
        font: _font(json),
        sizeFraction: (json['sizeFraction'] as num).toDouble(),
        color: json['color'] as int,
        background: json['background'] as int?,
      ),
      'lyrics' => LyricsContent(
        lrc: json['lrc'] as String,
        style: LyricsStyle.values.firstWhere(
          (style) => style.name == json['style'],
          orElse: () => LyricsStyle.block,
        ),
        font: _font(json),
        sizeFraction: (json['sizeFraction'] as num).toDouble(),
        color: json['color'] as int,
        songOffsetUs: json['songOffsetUs'] as int,
        audioId: json['audioId'] as String?,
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

  static OverlayFont _font(Map<String, Object?> json) =>
      OverlayFont.values.firstWhere(
        (font) => font.name == json['font'],
        orElse: () => OverlayFont.sansSerif,
      );
}
