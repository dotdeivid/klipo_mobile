import '../../editor/domain/clip.dart';
import 'clip_adjust_codec.dart';
import 'clip_fades_codec.dart';
import 'clip_filter_codec.dart';
import 'clip_speed_codec.dart';
import 'clip_transform_codec.dart';
import 'clip_transition_codec.dart';

/// JSON form of a [Clip] (video, picture or audio). Each effect writes and
/// reads its own keys.
abstract final class ClipCodec {
  static Map<String, Object?> encode(Clip clip) => {
    'id': clip.id,
    'sourceUri': clip.sourceUri,
    'sourceDurationUs': clip.sourceDurationUs,
    'sourceAspectRatio': clip.sourceAspectRatio,
    'startUs': clip.startUs,
    'endUs': clip.endUs,
    'limitStartUs': clip.limitStartUs,
    'limitEndUs': clip.limitEndUs,
    'volume': clip.volume,
    if (clip.name != null) 'name': clip.name,
    if (clip.isImage) 'image': true,
    ...ClipFadesCodec.encode(clip.fades),
    ...ClipSpeedCodec.encode(clip.speed),
    ...ClipFilterCodec.encode(clip.filter),
    ...ClipAdjustCodec.encode(clip.adjust),
    ...ClipTransitionCodec.encode(clip.transition),
    if (clip.timelineStartUs != 0) 'timelineStartUs': clip.timelineStartUs,
    'transform': ClipTransformCodec.encode(clip.transform),
  };

  static Clip decode(Map<String, Object?> json) => Clip(
    id: json['id'] as String,
    sourceUri: json['sourceUri'] as String,
    sourceDurationUs: json['sourceDurationUs'] as int,
    sourceAspectRatio: (json['sourceAspectRatio'] as num).toDouble(),
    startUs: json['startUs'] as int,
    endUs: json['endUs'] as int,
    limitStartUs: json['limitStartUs'] as int,
    limitEndUs: json['limitEndUs'] as int,
    volume: (json['volume'] as num?)?.toDouble() ?? 1,
    name: json['name'] as String?,
    isImage: json['image'] as bool? ?? false,
    fades: ClipFadesCodec.decode(json),
    speed: ClipSpeedCodec.decode(json),
    filter: ClipFilterCodec.decode(json),
    adjust: ClipAdjustCodec.decode(json),
    transition: ClipTransitionCodec.decode(json),
    transform: ClipTransformCodec.decode(
      json['transform'] as Map<String, Object?>?,
    ),
  );
}
