import '../../editor/domain/media_time.dart';
import '../../editor/domain/overlay.dart';
import '../../core/features/contracts/overlay_content_codec.dart';
import 'overlay_motion_codec.dart';

/// JSON form of an [Overlay]: text and pictures are built in; any other kind
/// goes through the [OverlayContentCodecs] of the enabled features, and a kind
/// none reads is kept as it is (see [UnknownContent]).
abstract final class OverlayCodec {
  static Map<String, Object?> encode(
    Overlay overlay, {
    OverlayContentCodecs codecs = OverlayContentCodecs.none,
  }) => {
    'id': overlay.id,
    'startUs': overlay.startUs.us,
    'durationUs': overlay.durationUs.us,
    'centerX': overlay.placement.centerX,
    'centerY': overlay.placement.centerY,
    'scale': overlay.placement.scale,
    'rotationDegrees': overlay.placement.rotationDegrees,
    'motion': ?(overlay.motion.isNone
        ? null
        : OverlayMotionCodec.encode(overlay.motion)),
    ...switch (overlay.content) {
      TextContent(
        :final text,
        :final font,
        :final weight,
        :final sizeFraction,
        :final color,
        :final background,
      ) =>
        {
          'type': 'text',
          'text': text,
          'font': font.name,
          // Regular, the weight texts had before it was saved, is left out.
          'weight': ?(weight == OverlayWeight.regular ? null : weight.name),
          'sizeFraction': sizeFraction,
          'color': color,
          'background': ?background,
        },
      ImageContent(:final sourceUri, :final aspectRatio) => {
        'type': 'image',
        'sourceUri': sourceUri,
        'aspectRatio': aspectRatio,
      },
      UnknownContent(:final fields) => fields,
      final other => _encodeKind(other, codecs),
    },
  };

  static Map<String, Object?> _encodeKind(
    OverlayContent content,
    OverlayContentCodecs codecs,
  ) {
    final codec = codecs.forContent(content);
    if (codec == null) {
      throw StateError('No codec for overlay content $content');
    }
    return codec.encode(content);
  }

  static Overlay decode(
    Map<String, Object?> json, {
    OverlayContentCodecs codecs = OverlayContentCodecs.none,
  }) {
    final content = switch (json['type']) {
      'text' => TextContent(
        text: json['text'] as String,
        font: _font(json),
        weight:
            OverlayWeight.values
                .where((weight) => weight.name == json['weight'])
                .firstOrNull ??
            OverlayWeight.regular,
        sizeFraction: (json['sizeFraction'] as num).toDouble(),
        color: json['color'] as int,
        background: json['background'] as int?,
      ),
      'image' => ImageContent(
        sourceUri: json['sourceUri'] as String,
        aspectRatio: (json['aspectRatio'] as num).toDouble(),
      ),
      final String type => _decodeKind(type, json, codecs),
      final other => throw FormatException('Unknown overlay type $other'),
    };
    return Overlay(
      id: json['id'] as String,
      content: content,
      startUs: TimelineUs(json['startUs'] as int),
      durationUs: TimelineUs(json['durationUs'] as int),
      placement: OverlayPlacement(
        centerX: (json['centerX'] as num).toDouble(),
        centerY: (json['centerY'] as num).toDouble(),
        scale: (json['scale'] as num).toDouble(),
        rotationDegrees: (json['rotationDegrees'] as num).toDouble(),
      ),
      motion: OverlayMotionCodec.decode(json['motion']),
    );
  }

  /// Keys of [json] that belong to the overlay, not to its content.
  static const _overlayKeys = {
    'id',
    'startUs',
    'durationUs',
    'centerX',
    'centerY',
    'scale',
    'rotationDegrees',
    'motion',
  };

  static OverlayContent _decodeKind(
    String type,
    Map<String, Object?> json,
    OverlayContentCodecs codecs,
  ) =>
      codecs.forType(type)?.decode(json) ??
      UnknownContent(
        type: type,
        fields: {
          for (final MapEntry(:key, :value) in json.entries)
            if (!_overlayKeys.contains(key)) key: value,
        },
      );

  static OverlayFont _font(Map<String, Object?> json) =>
      OverlayFont.values.firstWhere(
        (font) => font.name == json['font'],
        orElse: () => OverlayFont.sansSerif,
      );
}
