import '../../editor/domain/clip.dart';
import '../../editor/domain/clip_transform.dart';
import 'clip_adjust_codec.dart';
import 'clip_fades_codec.dart';
import 'clip_filter_codec.dart';
import 'clip_speed_codec.dart';
import 'clip_transform_codec.dart';
import 'clip_transition_codec.dart';
import 'clip_zoom_codec.dart';

/// JSON form of a [VisualClip] (video or picture) and of an [AudioClip]. Each
/// effect writes and reads its own keys.
///
/// The format has one shape for both: an audio also writes the visual keys
/// it does not use (aspect ratio and identity transform), as files always
/// have, so older versions keep reading what this one saves; when reading,
/// those keys are ignored for an audio.
abstract final class ClipCodec {
  /// The aspect ratio a file stores for an audio, which has none of its own.
  static const _audioAspectRatio = 16 / 9;

  static Map<String, Object?> encodeVisual(VisualClip clip) => {
    ..._encodeSpan(clip),
    'sourceAspectRatio': clip.sourceAspectRatio,
    if (clip.isImage) 'image': true,
    ...ClipFilterCodec.encode(clip.filter),
    ...ClipAdjustCodec.encode(clip.adjust),
    ...ClipTransitionCodec.encode(clip.transition),
    ...ClipZoomCodec.encode(clip.zoom),
    'transform': ClipTransformCodec.encode(clip.transform),
  };

  static Map<String, Object?> encodeAudio(AudioClip clip) => {
    ..._encodeSpan(clip),
    'sourceAspectRatio': _audioAspectRatio,
    if (clip.name != null) 'name': clip.name,
    if (!clip.timelineStartUs.isZero)
      'timelineStartUs': clip.timelineStartUs.us,
    'transform': ClipTransformCodec.encode(ClipTransform.identity),
  };

  /// [halveTransition] reads a transition saved before its duration counted
  /// on each side of the cut.
  static VisualClip decodeVisual(
    Map<String, Object?> json, {
    bool halveTransition = false,
  }) => VisualClip(
    id: json['id'] as String,
    sourceUri: json['sourceUri'] as String,
    sourceDurationUs: SourceUs(json['sourceDurationUs'] as int),
    startUs: SourceUs(json['startUs'] as int),
    endUs: SourceUs(json['endUs'] as int),
    limitStartUs: SourceUs(json['limitStartUs'] as int),
    limitEndUs: SourceUs(json['limitEndUs'] as int),
    volume: _volume(json),
    fades: ClipFadesCodec.decode(json),
    speed: ClipSpeedCodec.decode(json),
    sourceAspectRatio: (json['sourceAspectRatio'] as num).toDouble(),
    isImage: json['image'] as bool? ?? false,
    filter: ClipFilterCodec.decode(json),
    adjust: ClipAdjustCodec.decode(json),
    transition: ClipTransitionCodec.decode(json, halved: halveTransition),
    zoom: ClipZoomCodec.decode(json),
    transform: ClipTransformCodec.decode(
      json['transform'] as Map<String, Object?>?,
    ),
  );

  /// [defaultStartUs] is where an audio without its own start begins (files
  /// saved before audios had one).
  static AudioClip decodeAudio(
    Map<String, Object?> json, {
    required TimelineUs defaultStartUs,
  }) => AudioClip(
    id: json['id'] as String,
    sourceUri: json['sourceUri'] as String,
    sourceDurationUs: SourceUs(json['sourceDurationUs'] as int),
    startUs: SourceUs(json['startUs'] as int),
    endUs: SourceUs(json['endUs'] as int),
    limitStartUs: SourceUs(json['limitStartUs'] as int),
    limitEndUs: SourceUs(json['limitEndUs'] as int),
    volume: _volume(json),
    fades: ClipFadesCodec.decode(json),
    speed: ClipSpeedCodec.decode(json),
    name: json['name'] as String?,
    timelineStartUs: TimelineUs(
      json['timelineStartUs'] as int? ?? defaultStartUs.us,
    ),
  );

  static Map<String, Object?> _encodeSpan(Clip clip) => {
    'id': clip.id,
    'sourceUri': clip.sourceUri,
    'sourceDurationUs': clip.sourceDurationUs.us,
    'startUs': clip.startUs.us,
    'endUs': clip.endUs.us,
    'limitStartUs': clip.limitStartUs.us,
    'limitEndUs': clip.limitEndUs.us,
    'volume': clip.volume,
    ...ClipFadesCodec.encode(clip.fades),
    ...ClipSpeedCodec.encode(clip.speed),
  };

  static double _volume(Map<String, Object?> json) =>
      (json['volume'] as num?)?.toDouble() ?? 1;
}
