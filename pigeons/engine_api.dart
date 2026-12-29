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
/// Technical description of a source video or picture. Times are in
/// microseconds.
class MediaInfoMessage {
  MediaInfoMessage({
    required this.uri,
    required this.durationUs,
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.hasAudio,
    required this.isImage,
  });

  String uri;

  /// 0 for a picture, which lasts as long as the clip made from it.
  int durationUs;
  int width;
  int height;
  int rotationDegrees;
  bool hasAudio;

  /// A still picture (photo); its size is already upright.
  bool isImage;
}

/// The sound of a file: an audio file or the soundtrack of a video.
class AudioSourceMessage {
  AudioSourceMessage({
    required this.uri,
    required this.name,
    required this.durationUs,
  });

  String uri;

  /// File name without its extension, to show to the user.
  String name;
  int durationUs;
}

/// A piece of a stepped speed curve: from [startUs] of source time (from the
/// start of the clip) the clip plays at [speed], until the next step.
class SpeedStepMessage {
  SpeedStepMessage({required this.startUs, required this.speed});

  int startUs;
  double speed;
}

/// A trimmed range of a source video, or of the sound of a source.
class ClipMessage {
  ClipMessage({
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    required this.volume,
    required this.scale,
    required this.rotationDegrees,
    required this.offsetX,
    required this.offsetY,
    required this.isImage,
    required this.fadeInUs,
    required this.fadeOutUs,
    required this.zoomInUs,
    required this.zoomOutUs,
    required this.blurInUs,
    required this.blurOutUs,
    required this.speed,
    required this.durationUs,
    required this.maxSpeed,
    required this.speedSteps,
    required this.timelineStartUs,
    this.lutAsset,
    this.adjust,
  });

  String sourceUri;

  /// Length of the whole source, before trimming.
  int sourceDurationUs;
  int startUs;
  int endUs;

  /// Gain of the clip's sound: 0 silences it, 1 keeps it, 2 doubles it.
  double volume;

  /// Placement on the canvas (export only): scale over the fitted size,
  /// clockwise degrees, and offsets as fractions of the canvas size.
  double scale;
  double rotationDegrees;
  double offsetX;
  double offsetY;

  /// A still picture shown for [endUs] - [startUs].
  bool isImage;

  /// Fade from black and silence at the start, and to them at the end; 0
  /// means none.
  int fadeInUs;
  int fadeOutUs;

  /// Zoom and blur of the clip's transitions at its start and end, in
  /// timeline time; 0 means none.
  int zoomInUs;
  int zoomOutUs;
  int blurInUs;
  int blurOutUs;

  /// Playback speed: 2 plays twice as fast, so the clip lasts half as long.
  /// Fades are in timeline time, after the speed.
  double speed;

  /// Length of the item on the timeline, after its speed and its speed ramps.
  /// Computed by Dart, which owns the speed curve; the engine only plays it.
  int durationUs;

  /// Fastest speed anywhere along the item.
  double maxSpeed;

  /// Progressive speed, already worked out by Dart: empty when the item plays
  /// at the constant [speed]; otherwise the steps of constant speed it plays
  /// (at most 100 ms of timeline each), in order, replacing [speed].
  List<SpeedStepMessage> speedSteps;

  /// Where the item starts on the timeline. Audios use it to leave silent
  /// gaps; for video clips, which play back to back, it is informational.
  int timelineStartUs;

  /// Flutter asset path of the color filter's LUT image (an N x N^2 PNG), or
  /// null for no filter. Only video clips and pictures carry one.
  String? lutAsset;

  /// Color adjustments drawn after the filter; null means none.
  AdjustMessage? adjust;
}

/// Color adjustments of a clip, as set by the user: [brightness], [contrast],
/// [saturation] and [temperature] go from -100 to 100 (0 changes nothing),
/// [vignette] from 0 to 100.
class AdjustMessage {
  AdjustMessage({
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.temperature,
    required this.vignette,
  });

  int brightness;
  int contrast;
  int saturation;
  int temperature;
  int vignette;
}

/// A text or picture drawn over the exported video, in canvas coordinates.
///
/// Mapping to the output frame of W x H pixels (the canvas): the overlay's
/// bitmap is drawn [widthFraction] * W pixels wide (the height keeps the
/// bitmap's aspect ratio), its center at ([centerX] * W, [centerY] * H) from
/// the top left, rotated [rotationDegrees] clockwise around its center. It is
/// visible from [startUs] to [startUs] + [durationUs] of the timeline.
class OverlayMessage {
  OverlayMessage({
    required this.isImage,
    required this.startUs,
    required this.durationUs,
    required this.centerX,
    required this.centerY,
    required this.widthFraction,
    required this.rotationDegrees,
    required this.source,
    this.lyrics,
  });

  /// False: [source] is the path of a transparent PNG rendered by Flutter (a
  /// text). True: [source] is the content URI of a picture to decode. With
  /// [lyrics] (animated lyrics) [source] is unused.
  bool isImage;
  int startUs;
  int durationUs;
  double centerX;
  double centerY;

  /// Final displayed width (scale included) as a fraction of the canvas
  /// width.
  double widthFraction;
  double rotationDegrees;
  String source;

  /// The scene of animated lyrics; null for any other overlay.
  LyricsSceneMessage? lyrics;
}

/// Animated lyrics drawn into one bitmap of [width] x [height] pixels (the
/// overlay's box): [pieces] are PNGs of laid out lines, drawn by the
/// sprites of the shot shown at each time.
class LyricsSceneMessage {
  LyricsSceneMessage({
    required this.width,
    required this.height,
    required this.pieces,
    required this.shots,
  });

  int width;
  int height;
  List<String> pieces;
  List<LyricsShotMessage> shots;
}

/// The sprites shown from [startUs] until [endUs] of the timeline; shots
/// come in time order and never overlap.
class LyricsShotMessage {
  LyricsShotMessage({
    required this.startUs,
    required this.endUs,
    required this.sprites,
  });

  int startUs;
  int endUs;
  List<LyricsSpriteMessage> sprites;
}

/// Piece [piece] (an index into [LyricsSceneMessage.pieces]) drawn at its
/// own pixel size, only through [clip] when not empty (left, top, right,
/// bottom of each rect as fractions of the piece). Its pose at a time comes
/// from [keyTimes] (timeline) and [keys], six values per key: center x and
/// y as fractions of the bitmap, scale x and y, opacity, and 1 when it jumps
/// to that key instead of moving there linearly (else 0). Before the first
/// key it has the first pose; after the last, the last. With [blinkPeriodUs]
/// above 0 it is hidden for the last [blinkOffUs] of every period counted
/// from its shot's start.
class LyricsSpriteMessage {
  LyricsSpriteMessage({
    required this.piece,
    required this.clip,
    required this.keyTimes,
    required this.keys,
    required this.blinkPeriodUs,
    required this.blinkOffUs,
  });

  int piece;
  List<double> clip;
  List<int> keyTimes;
  List<double> keys;
  int blinkPeriodUs;
  int blinkOffUs;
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
  /// Opens the system gallery picker for one video or photo. Returns the
  /// content:// URI, or null when the user cancels.
  @async
  String? pickMedia();

  /// Opens the system gallery picker allowing several videos and photos, in
  /// the order chosen. Returns an empty list when the user cancels.
  @async
  List<String> pickManyMedia();

  /// Opens the system file picker for one video, which, unlike the gallery
  /// picker, gives its real file name. Null when the user cancels.
  @async
  String? pickVideoFile();

  /// Opens the system file picker for audio files, allowing several.
  /// Returns an empty list when the user cancels.
  @async
  List<String> pickAudios();

  /// Gives back the lasting read access to every picked file not in [uris]:
  /// Android keeps a limited number of them per app.
  void keepReadAccessOnly(List<String> uris);
}

/// Video bitrate level of an export, relative to the recommended one.
enum ExportQualityMessage {
  /// About half of the recommended bitrate.
  low,

  /// The bitrate of the source scaled to the output size.
  recommended,

  /// About one and a half times the recommended bitrate.
  high,
}

/// One output of an export batch.
class ExportTargetMessage {
  ExportTargetMessage({
    required this.targetShortSide,
    required this.fileName,
    this.frameRate = 30,
    this.quality = ExportQualityMessage.recommended,
    this.outputWidth = 0,
    this.outputHeight = 0,
    this.pixelRatio = 1,
  });

  /// Wanted short side in pixels (never scales up); 0 keeps the native size.
  /// Informational: the size to write is [outputWidth] x [outputHeight].
  int targetShortSide;

  /// Size of the frame to write, computed by Dart (canvas, placements and
  /// reduction included); 0 x 0 writes the video as is, with no frame drawn.
  int outputWidth;
  int outputHeight;

  /// Output pixels over native pixels (at most 1): scales the bitrate and
  /// the space the export needs.
  double pixelRatio;

  /// Highest frame rate of the output, 30 or 60: faster sources are reduced,
  /// slower ones keep their own rate.
  int frameRate;

  /// Bitrate level of the output.
  ExportQualityMessage quality;

  /// Name in the gallery; empty picks a timestamped name.
  String fileName;
}

/// The export running in the native service, if any.
class ExportStatusMessage {
  ExportStatusMessage({
    required this.targets,
    required this.index,
    required this.percent,
  });

  /// Every output of the batch, in export order.
  List<ExportTargetMessage> targets;

  /// Position of the output being exported, from 0.
  int index;
  int percent;
}

@HostApi()
abstract class EngineApi {
  @async
  MediaInfoMessage probe(String uri);

  /// Reads the sound of [uri] (an audio file or a video). Fails with
  /// `no_audio` when it has none.
  @async
  AudioSourceMessage probeAudio(String uri);

  /// Loudness of the sound of [uri]: one byte (0 silent, 255 loudest peak)
  /// per [stepUs] of the source, from its start.
  @async
  Uint8List audioLevels(String uri, int stepUs);

  /// Estimated video bitrate in bits per second of an export of [clips] at
  /// [frameRate] (30 or 60) and the output [pixelRatio], for the low,
  /// recommended and high levels: the export's own rule, averaged by clip
  /// duration.
  @async
  List<int> estimateBitrates(
    List<ClipMessage> clips,
    double pixelRatio,
    int frameRate,
  );

  /// Creates the preview player and returns the Flutter texture id.
  int createPreview();

  /// Replaces the playlist and moves to [positionInClipUs] of [clipIndex].
  /// Frames are fitted into a black canvas of [canvasAspectRatio]. [audios]
  /// play back to back from the start, mixed with the sound of the clips.
  void setClips(
    List<ClipMessage> clips,
    List<ClipMessage> audios,
    int clipIndex,
    int positionInClipUs,
    double canvasAspectRatio,
  );

  void play();

  void pause();

  void seekTo(int clipIndex, int positionInClipUs);

  /// Optimizes the player for many quick seeks while the user drags.
  void setScrubbing(bool enabled);

  /// Changes the sound while playing, without loading the clips again:
  /// [volumes] and [audioVolumes] have one gain per clip and audio of the
  /// last [setClips], and [muted] silences the clips (not the audios).
  void setVolumes(List<double> volumes, List<double> audioVolumes, bool muted);

  /// Changes the color filter of each clip of the last [setClips] without
  /// loading them again: [lutAssets] has one LUT asset (or null) per clip.
  void setFilters(List<String?> lutAssets);

  /// Changes the color adjustments of each clip of the last [setClips]
  /// without loading them again: [adjusts] has one entry per clip.
  void setAdjusts(List<AdjustMessage> adjusts);

  /// Changes the fades of each clip of the last [setClips] without loading
  /// them again: [fadeInsUs] and [fadeOutsUs] have one value per clip, the
  /// time it takes to come from and to black.
  void setFades(List<int> fadeInsUs, List<int> fadeOutsUs);

  /// Changes the zoom and blur transitions at the ends of each clip of the
  /// last [setClips] without loading them again: each list has one duration
  /// per clip (how long the effect lasts at the clip's start or end), 0 for
  /// none.
  void setTransitionSpans(
    List<int> zoomInsUs,
    List<int> zoomOutsUs,
    List<int> blurInsUs,
    List<int> blurOutsUs,
  );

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

  /// Exports [clips], with [audios] mixed in, to the gallery in one foreground
  /// service session that runs every entry of [targets] one after another.
  /// Releases the preview decoders; reload the preview with [setClips] when it
  /// ends. Progress and the result of each target arrive, in order, through
  /// [EngineEventsApi]: each target ends with `onExportCompleted` or
  /// `onExportFailed`; a cancellation ends the current target and skips the
  /// rest.
  ///
  /// Each video is fitted, centered and letterboxed in black, into the frame
  /// its target describes (the canvas shape included).
  /// [overlays] are drawn on top of the composed frame, in list order. Each
  /// target carries the size to write (`outputWidth` x `outputHeight`), which
  /// Dart computes.
  void startExport(
    List<ClipMessage> clips,
    List<ClipMessage> audios,
    List<OverlayMessage> overlays,
    List<ExportTargetMessage> targets,
  );

  /// The export running now, or null; lets a recreated UI follow it.
  ExportStatusMessage? exportStatus();

  /// Cancels the export; it then fails with `cancelled`.
  void cancelExport();

  void disposePreview();

  /// Private directory where projects are saved; created if missing.
  String projectsDirectory();

  /// Saves the frame of video [uri] at [sourceUs] of its source as a
  /// full-resolution, upright JPEG in the app's private `frames` directory and
  /// returns its file:// URI. The frame is the exact one at that time.
  @async
  String extractFrame(String uri, int sourceUs);

  /// Deletes the saved frames whose file:// URI is not in [usedUris] (the
  /// ones no project references). Recent frames are kept: they may belong to
  /// a project not saved yet.
  @async
  void deleteUnusedFrames(List<String> usedUris);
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

/// Installed app version.
class AppVersionMessage {
  AppVersionMessage({required this.name, required this.build});

  String name;
  int build;
}

@HostApi()
abstract class AppSettingsApi {
  /// Makes Android use the app's light or dark theme for what it draws
  /// before the app starts, such as the splash screen (Android 12+).
  void setDarkTheme(bool dark);

  /// Version name and build number of the installed app.
  AppVersionMessage appVersion();

  /// Opens [url] in the browser; does nothing when no app can handle it.
  void openUrl(String url);
}

/// How much of the device's photos and videos the app may read.
enum MediaAccessMessage {
  /// All of them.
  full,

  /// Only the ones the user chose (Android 14 partial access).
  partial,
  denied,
}

@HostApi()
abstract class MediaPermissionApi {
  /// What the app may read now, without asking.
  MediaAccessMessage status();

  /// Shows the system permission dialog and returns the result. Returns the
  /// current status without a dialog when Android no longer shows it.
  @async
  MediaAccessMessage request();
}
