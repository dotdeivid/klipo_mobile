import '../../editor/domain/canvas_format.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project.dart';
import '../domain/saved_project.dart';
import 'clip_codec.dart';
import 'overlay_codec.dart';
import '../../core/features/contracts/overlay_content_codec.dart';

/// JSON form of a [SavedProject]. Bump [version] when the shape changes and
/// keep reading the older ones.
abstract final class ProjectCodec {
  /// 2 added clip volume and the project's video mute; 3 added audios,
  /// pictures and fades; 4 added clip speed; 5 added the timeline start of
  /// audios (older ones play back to back from 0); 6 added overlays (older
  /// ones have none); 7 added the speed ramps of clips, with their speeds (older ones
  /// have none); 8 added the speed a ramp in starts from (older ones start
  /// at 1x); 9 added clip filters, color adjustments and transitions (older
  /// ones have none); 10 lets an audio start before 0 (older ones never do);
  /// 11 added overlays of kinds features add (lyrics); 12 made a
  /// transition's duration count on each side of the cut (older ones count
  /// both sides together, so they read halved); 13 added the zoom of clips
  /// at their ends (older ones have none); 14 added the entry and exit
  /// effects of overlays (older ones have none); 15 added sticker overlays
  /// (older apps keep them as unknown content).
  static const version = 15;

  /// First version whose transitions count their duration on each side.
  static const _perSideTransitions = 12;

  /// [codecs] read and write the overlay kinds features add.
  static Map<String, Object?> encode(
    SavedProject saved, {
    OverlayContentCodecs codecs = OverlayContentCodecs.none,
  }) => {
    'version': version,
    'id': saved.id,
    'updatedAt': saved.updatedAt.toUtc().toIso8601String(),
    'canvas': saved.project.canvas.name,
    'videoMuted': saved.project.videoMuted,
    'clips': [
      for (final clip in saved.project.clips) ClipCodec.encodeVisual(clip),
    ],
    'audios': [
      for (final audio in saved.project.audios) ClipCodec.encodeAudio(audio),
    ],
    'overlays': [
      for (final overlay in saved.project.overlays)
        OverlayCodec.encode(overlay, codecs: codecs),
    ],
  };

  /// Throws [FormatException] when [json] is not a project this app reads.
  static SavedProject decode(
    Map<String, Object?> json, {
    OverlayContentCodecs codecs = OverlayContentCodecs.none,
  }) {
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
              ClipCodec.decodeVisual(
                clip as Map<String, Object?>,
                halveTransition: fileVersion < _perSideTransitions,
              ),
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
              OverlayCodec.decode(
                overlay as Map<String, Object?>,
                codecs: codecs,
              ),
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
  static List<AudioClip> _decodeAudios(List<Object?> json) {
    var end = TimelineUs.zero;
    return [
      for (final audio in json.cast<Map<String, Object?>>())
        () {
          final decoded = ClipCodec.decodeAudio(audio, defaultStartUs: end);
          end = decoded.timelineStartUs + decoded.durationUs;
          return decoded;
        }(),
    ];
  }
}
