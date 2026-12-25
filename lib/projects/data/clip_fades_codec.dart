import '../../editor/domain/clip_fades.dart';

/// JSON keys of [ClipFades], written into the clip's map; absent means 0.
abstract final class ClipFadesCodec {
  static Map<String, Object?> encode(ClipFades fades) => {
    if (fades.inUs > 0) 'fadeInUs': fades.inUs,
    if (fades.outUs > 0) 'fadeOutUs': fades.outUs,
  };

  static ClipFades decode(Map<String, Object?> json) => ClipFades(
    inUs: json['fadeInUs'] as int? ?? 0,
    outUs: json['fadeOutUs'] as int? ?? 0,
  );
}
