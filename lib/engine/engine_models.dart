import '../core/features/contracts/overlay_export.dart';
import '../editor/domain/media_time.dart';
import '../editor/domain/overlay.dart';
import '../export/domain/export_events.dart';
import '../export/domain/export_options.dart';
import '../export/domain/export_resolution.dart';

/// What the engine ports take and return, in the app's own terms. The
/// conversion to and from the native wire format (Pigeon messages) happens
/// only inside `lib/engine/` (see `message_mapper.dart`).

/// What a media file contains.
class MediaInfo {
  const MediaInfo({
    required this.uri,
    required this.durationUs,
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.hasAudio,
    required this.isImage,
  });

  final String uri;

  /// 0 for a picture, which lasts as long as the clip made from it.
  final SourceUs durationUs;
  final int width;
  final int height;
  final int rotationDegrees;
  final bool hasAudio;

  /// A still picture (photo); its size is already upright.
  final bool isImage;
}

/// The sound of a file: an audio file or the soundtrack of a video.
class AudioSourceInfo {
  const AudioSourceInfo({
    required this.uri,
    required this.name,
    required this.durationUs,
  });

  final String uri;

  /// File name without its extension, to show to the user.
  final String name;
  final SourceUs durationUs;
}

/// Where the preview player is: a clip of the playlist plus an offset inside
/// it.
class EnginePlaybackState {
  const EnginePlaybackState({
    required this.isPlaying,
    required this.clipIndex,
    required this.positionInClip,
    required this.ended,
  });

  final bool isPlaying;
  final int clipIndex;
  final TimelineUs positionInClip;
  final bool ended;
}

/// Size of the video as it must be displayed (already rotated).
/// [rotationCorrectionDegrees] is the clockwise rotation the UI still has to
/// apply to the texture because the native surface did not apply it.
class EngineVideoSize {
  const EngineVideoSize({
    required this.width,
    required this.height,
    required this.rotationCorrectionDegrees,
    required this.pixelAspectRatio,
  });

  final int width;
  final int height;
  final int rotationCorrectionDegrees;
  final double pixelAspectRatio;
}

/// One output of an export: [resolution] named [fileName], sized as
/// [outputWidth] x [outputHeight] at [pixelRatio] of the source.
class ExportTarget {
  const ExportTarget({
    required this.resolution,
    required this.fileName,
    required this.outputWidth,
    required this.outputHeight,
    required this.pixelRatio,
    required this.options,
    this.audioOnly = false,
  });

  final ExportResolution resolution;
  final String fileName;
  final int outputWidth;
  final int outputHeight;
  final double pixelRatio;
  final ExportOptions options;

  /// Writes only the sound (an .m4a in Music) instead of a video.
  final bool audioOnly;
}

/// An [overlay] to draw over the exported video, with what its exporter
/// drew ([export]).
class ExportOverlay {
  const ExportOverlay(this.overlay, this.export);

  final Overlay overlay;
  final OverlayExport export;
}

/// The export running in the native service.
class ExportStatus {
  const ExportStatus({
    required this.resolutions,
    required this.fileNames,
    required this.index,
    required this.percent,
    required this.outcomes,
    this.audioOnly = false,
  });

  /// Every output of the batch, in export order, and their file names.
  final List<ExportResolution> resolutions;
  final List<String> fileNames;

  /// Position of the output being exported, from 0.
  final int index;
  final int percent;

  /// How the outputs that already ended did, so a recreated UI learns the
  /// failures it missed.
  final List<ExportOutcome> outcomes;

  /// The outputs are sound files, not videos.
  final bool audioOnly;
}
