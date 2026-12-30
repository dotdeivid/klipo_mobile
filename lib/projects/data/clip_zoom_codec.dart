import '../../editor/domain/clip_zoom.dart';

/// JSON keys of [ClipZoom], written into the clip's map; absent means no
/// zoom at that end. A scale is only written with its length.
abstract final class ClipZoomCodec {
  static Map<String, Object?> encode(ClipZoom zoom) => {
    if (zoom.inUs > 0) ...{'zoomInUs': zoom.inUs, 'zoomInScale': zoom.inScale},
    if (zoom.outUs > 0) ...{
      'zoomOutUs': zoom.outUs,
      'zoomOutScale': zoom.outScale,
    },
  };

  static ClipZoom decode(Map<String, Object?> json) => ClipZoom(
    inUs: json['zoomInUs'] as int? ?? 0,
    inScale: (json['zoomInScale'] as num?)?.toDouble() ?? 1,
    outUs: json['zoomOutUs'] as int? ?? 0,
    outScale: (json['zoomOutScale'] as num?)?.toDouble() ?? 1,
  );
}
