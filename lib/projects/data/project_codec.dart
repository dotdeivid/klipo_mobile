import '../../editor/domain/canvas_format.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/clip_transform.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/domain/project.dart';
import '../domain/saved_project.dart';

/// JSON form of a [SavedProject]. Bump [version] when the shape changes and
/// keep reading the older ones.
abstract final class ProjectCodec {
  /// 2 added clip volume and the project's video mute; 3 added audios,
  /// pictures and fades; 4 added clip speed; 5 added the timeline start of
  /// audios (older ones play back to back from 0); 6 added overlays (older
  /// ones have none); 7 added the speed ramps of clips, with their speeds (older ones
  /// have none); 8 added the speed a ramp in starts from (older ones start
  /// at 1x).
  static const version = 8;

  static Map<String, Object?> encode(SavedProject saved) => {
    'version': version,
    'id': saved.id,
    'updatedAt': saved.updatedAt.toUtc().toIso8601String(),
    'canvas': saved.project.canvas.name,
    'videoMuted': saved.project.videoMuted,
    'clips': [for (final clip in saved.project.clips) _encodeClip(clip)],
    'audios': [for (final audio in saved.project.audios) _encodeClip(audio)],
    'overlays': [
      for (final overlay in saved.project.overlays) _encodeOverlay(overlay),
    ],
  };

  /// Throws [FormatException] when [json] is not a project this app reads.
  static SavedProject decode(Map<String, Object?> json) {
    try {
      final fileVersion = json['version'] as int;
      if (fileVersion > version) {
        throw FormatException('Project version $fileVersion is too new');
      }
      final canvasName = json['canvas'] as String;
      return SavedProject(
        id: json['id'] as String,
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        project: Project(
          [
            for (final clip in json['clips'] as List<Object?>)
              _decodeClip(clip as Map<String, Object?>),
          ],
          CanvasFormat.values.firstWhere(
            (format) => format.name == canvasName,
            orElse: () => CanvasFormat.original,
          ),
          json['videoMuted'] as bool? ?? false,
          _decodeAudios(json['audios'] as List<Object?>? ?? const []),
          [
            for (final overlay
                in json['overlays'] as List<Object?>? ?? const [])
              _decodeOverlay(overlay as Map<String, Object?>),
          ],
        ),
      );
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      // Missing fields, wrong types or invalid clip ranges.
      throw FormatException('Unreadable project: $error');
    }
  }

  /// Audios before version 5 have no start: they play back to back from 0.
  static List<Clip> _decodeAudios(List<Object?> json) {
    var endUs = 0;
    return [
      for (final audio in json.cast<Map<String, Object?>>())
        () {
          final decoded = _decodeClip(audio);
          final placed = decoded.copyWith(
            timelineStartUs: audio['timelineStartUs'] as int? ?? endUs,
          );
          endUs = placed.timelineStartUs + placed.durationUs;
          return placed;
        }(),
    ];
  }

  static Map<String, Object?> _encodeClip(Clip clip) => {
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
    if (clip.fadeInUs > 0) 'fadeInUs': clip.fadeInUs,
    if (clip.fadeOutUs > 0) 'fadeOutUs': clip.fadeOutUs,
    if (clip.speed != 1) 'speed': clip.speed,
    if (clip.speedRampInUs > 0) ...{
      'speedRampInUs': clip.speedRampInUs,
      'speedRampInSpeed': clip.speedRampInSpeed,
      if (clip.speedRampInStartSpeed != 1)
        'speedRampInStartSpeed': clip.speedRampInStartSpeed,
    },
    if (clip.speedRampOutUs > 0) ...{
      'speedRampOutUs': clip.speedRampOutUs,
      'speedRampOutSpeed': clip.speedRampOutSpeed,
    },
    if (clip.timelineStartUs > 0) 'timelineStartUs': clip.timelineStartUs,
    'transform': {
      'scale': clip.transform.scale,
      'rotationDegrees': clip.transform.rotationDegrees,
      'offsetX': clip.transform.offsetX,
      'offsetY': clip.transform.offsetY,
    },
  };

  static Clip _decodeClip(Map<String, Object?> json) {
    final transform = json['transform'] as Map<String, Object?>?;
    return Clip(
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
      fadeInUs: json['fadeInUs'] as int? ?? 0,
      fadeOutUs: json['fadeOutUs'] as int? ?? 0,
      speed: (json['speed'] as num?)?.toDouble() ?? 1,
      speedRampInUs: json['speedRampInUs'] as int? ?? 0,
      speedRampInSpeed: (json['speedRampInSpeed'] as num?)?.toDouble() ?? 1,
      speedRampInStartSpeed:
          (json['speedRampInStartSpeed'] as num?)?.toDouble() ?? 1,
      speedRampOutUs: json['speedRampOutUs'] as int? ?? 0,
      speedRampOutSpeed: (json['speedRampOutSpeed'] as num?)?.toDouble() ?? 1,
      transform: transform == null
          ? ClipTransform.identity
          : ClipTransform(
              scale: (transform['scale'] as num).toDouble(),
              rotationDegrees: (transform['rotationDegrees'] as num).toDouble(),
              offsetX: (transform['offsetX'] as num).toDouble(),
              offsetY: (transform['offsetY'] as num).toDouble(),
            ),
    );
  }

  static Map<String, Object?> _encodeOverlay(Overlay overlay) => {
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

  static Overlay _decodeOverlay(Map<String, Object?> json) {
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
