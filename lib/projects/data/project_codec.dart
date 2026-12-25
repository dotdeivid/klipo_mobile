import '../../editor/domain/canvas_format.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/clip_transform.dart';
import '../../editor/domain/project.dart';
import '../domain/saved_project.dart';

/// JSON form of a [SavedProject]. Bump [version] when the shape changes and
/// keep reading the older ones.
abstract final class ProjectCodec {
  static const version = 1;

  static Map<String, Object?> encode(SavedProject saved) => {
    'version': version,
    'id': saved.id,
    'updatedAt': saved.updatedAt.toUtc().toIso8601String(),
    'canvas': saved.project.canvas.name,
    'clips': [for (final clip in saved.project.clips) _encodeClip(clip)],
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
        ),
      );
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      // Missing fields, wrong types or invalid clip ranges.
      throw FormatException('Unreadable project: $error');
    }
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
}
