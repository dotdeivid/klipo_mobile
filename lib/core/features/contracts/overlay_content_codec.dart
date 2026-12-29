// The private function fields back the erased [encode] and [decode].
// ignore_for_file: prefer_initializing_formals

import '../../../../editor/domain/overlay.dart';

/// JSON form of one kind of [OverlayContent] a feature adds (text and
/// pictures are built into [OverlayCodec]). [type] is the persisted `type`
/// field; [encode] and [decode] handle the content's own fields.
class OverlayContentCodec<T extends OverlayContent> {
  const OverlayContentCodec({
    required this.type,
    required T Function(Map<String, Object?> json) decode,
    required Map<String, Object?> Function(T content) encode,
  }) : _decode = decode,
       _encode = encode;

  final String type;
  final T Function(Map<String, Object?> json) _decode;
  final Map<String, Object?> Function(T content) _encode;

  bool handles(OverlayContent content) => content is T;

  OverlayContent decode(Map<String, Object?> json) => _decode(json);

  /// The fields of [content] (a [T]), `type` first.
  Map<String, Object?> encode(OverlayContent content) => {
    'type': type,
    ..._encode(content as T),
  };
}

/// The content codecs of the enabled features. Content of a type none of
/// them reads is kept as [UnknownContent], so its data survives a save.
class OverlayContentCodecs {
  const OverlayContentCodecs(this.codecs);

  static const none = OverlayContentCodecs([]);

  final List<OverlayContentCodec> codecs;

  OverlayContentCodec? forType(String type) =>
      codecs.where((codec) => codec.type == type).firstOrNull;

  OverlayContentCodec? forContent(OverlayContent content) =>
      codecs.where((codec) => codec.handles(content)).firstOrNull;
}
