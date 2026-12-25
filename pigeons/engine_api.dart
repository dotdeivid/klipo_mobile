// Bridge contract between Dart and the Kotlin engine.
// Regenerate with: dart run pigeon --input pigeons/engine_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/engine/generated/engine_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/com/klipo/klipo_mobile/bridge/EngineApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.klipo.klipo_mobile.bridge',
      errorClassName: 'EngineApiError',
    ),
    dartPackageName: 'klipo_mobile',
  ),
)
/// Technical description of a source video. Times are in microseconds.
class MediaInfoMessage {
  MediaInfoMessage({
    required this.uri,
    required this.durationUs,
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.hasAudio,
  });

  String uri;
  int durationUs;
  int width;
  int height;
  int rotationDegrees;
  bool hasAudio;
}

/// A trimmed range of a source video.
class ClipMessage {
  ClipMessage({
    required this.sourceUri,
    required this.startUs,
    required this.endUs,
    required this.scale,
    required this.rotationDegrees,
    required this.offsetX,
    required this.offsetY,
  });

  String sourceUri;
  int startUs;
  int endUs;

  /// Placement on the canvas (export only): scale over the fitted size,
  /// clockwise degrees, and offsets as fractions of the canvas size.
  double scale;
  double rotationDegrees;
  double offsetX;
  double offsetY;
}

/// Size of the video as it must be displayed (already rotated).
/// [rotationCorrectionDegrees] is the clockwise rotation the UI still has to
/// apply to the texture because the native surface did not apply it.
class VideoSizeMessage {
  VideoSizeMessage({
    required this.width,
    required this.height,
    required this.rotationCorrectionDegrees,
    required this.pixelAspectRatio,
  });

  int width;
  int height;
  int rotationCorrectionDegrees;
  double pixelAspectRatio;
}

/// Playback position expressed as a clip index plus an offset inside it.
class PlaybackStateMessage {
  PlaybackStateMessage({
    required this.isPlaying,
    required this.clipIndex,
    required this.positionInClipUs,
    required this.ended,
  });

  bool isPlaying;
  int clipIndex;
  int positionInClipUs;
  bool ended;
}

/// Something the export had to change, e.g. `resolution_reduced` (value:
/// output height) or `hdr_to_sdr`.
class ExportWarningMessage {
  ExportWarningMessage({required this.code, this.value});

  String code;
  int? value;
}

class ExportResultMessage {
  ExportResultMessage({required this.uri, required this.warnings});

  /// content:// URI of the saved video in the gallery.
  String uri;
  List<ExportWarningMessage> warnings;
}

@HostApi()
abstract class VideoPickerApi {
  /// Opens the system video picker. Returns the content:// URI, or null when
  /// the user cancels.
  @async
  String? pickVideo();

  /// Opens the system picker allowing several videos, in the order chosen.
  /// Returns an empty list when the user cancels.
  @async
  List<String> pickVideos();
}

@HostApi()
abstract class EngineApi {
  @async
  MediaInfoMessage probe(String uri);

  /// Creates the preview player and returns the Flutter texture id.
  int createPreview();

  /// Replaces the playlist and moves to [positionInClipUs] of [clipIndex].
  void setClips(List<ClipMessage> clips, int clipIndex, int positionInClipUs);

  void play();

  void pause();

  void seekTo(int clipIndex, int positionInClipUs);

  /// Optimizes the player for many quick seeks while the user drags.
  void setScrubbing(bool enabled);

  /// Returns a JPEG thumbnail of the frame at [timeUs] of the source video,
  /// with its short edge at least [minShortEdgePx]. When [exact] is false the
  /// nearest key frame is used (much faster).
  @async
  Uint8List thumbnail(
    int requestId,
    String uri,
    int timeUs,
    int minShortEdgePx,
    bool exact,
  );

  /// Cancels a pending [thumbnail] request; it then fails with `cancelled`.
  void cancelThumbnail(int requestId);

  /// Exports [clips] to the gallery in a foreground service. Releases the
  /// preview decoders; reload the preview with [setClips] when it ends.
  /// Progress and the result arrive through [EngineEventsApi].
  ///
  /// The video is fitted, centered and letterboxed in black, into a frame of
  /// [canvasAspectWidth]:[canvasAspectHeight]; both 0 keep the video's shape.
  void startExport(
    List<ClipMessage> clips,
    int canvasAspectWidth,
    int canvasAspectHeight,
  );

  /// Cancels the export; it then fails with `cancelled`.
  void cancelExport();

  void disposePreview();

  /// Private directory where projects are saved; created if missing.
  String projectsDirectory();
}

@FlutterApi()
abstract class EngineEventsApi {
  void onPlaybackState(PlaybackStateMessage state);

  void onVideoSize(VideoSizeMessage size);

  void onError(String code, String message);

  void onExportProgress(int percent);

  void onExportCompleted(ExportResultMessage result);

  void onExportFailed(String code, String message);
}
