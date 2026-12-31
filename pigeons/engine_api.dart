// Bridge contract of the preview player and the export (they share the clip
// messages). The media, storage and app contracts live in media_api.dart and
// app_api.dart.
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
    required this.zoomInScale,
    required this.zoomOutUs,
    required this.zoomOutScale,
    required this.blurInUs,
    required this.blurOutUs,
    required this.steadyBlur,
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

  /// Zoom and blur at the clip's start and end, in timeline time; 0 means
  /// none. A zoom scales the frame about its centre from [zoomInScale] to 1x
  /// at the start and from 1x to [zoomOutScale] at the end.
  int zoomInUs;
  double zoomInScale;
  int zoomOutUs;
  double zoomOutScale;
  int blurInUs;
  int blurOutUs;

  /// Blurs the whole item, as its "Desenfoque" filter.
  bool steadyBlur;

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
    this.scene,
  });

  /// False: [source] is the path of a transparent PNG rendered by Flutter (a
  /// text). True: [source] is the content URI of a picture to decode. With
  /// [scene] (an animated overlay) [source] is unused.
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

  /// The scene of an animated overlay; null for any other.
  SpriteSceneMessage? scene;
}

/// An animated overlay drawn into one bitmap of [width] x [height] pixels (the
/// overlay's box): [pieces] are PNGs of laid out pieces, drawn by the
/// sprites of the shot shown at each time.
class SpriteSceneMessage {
  SpriteSceneMessage({
    required this.width,
    required this.height,
    required this.pieces,
    required this.shots,
  });

  int width;
  int height;
  List<String> pieces;
  List<SpriteShotMessage> shots;
}

/// The sprites shown from [startUs] until [endUs] of the timeline; shots
/// come in time order and never overlap.
class SpriteShotMessage {
  SpriteShotMessage({
    required this.startUs,
    required this.endUs,
    required this.sprites,
  });

  int startUs;
  int endUs;
  List<SpriteMessage> sprites;
}

/// Piece [piece] (an index into [SpriteSceneMessage.pieces]) drawn at its
/// own pixel size, only through [clip] when not empty (left, top, right,
/// bottom of each rect as fractions of the piece). Its pose at a time comes
/// from [keyTimes] (timeline) and [keys], six values per key: center x and
/// y as fractions of the bitmap, scale x and y, opacity, and 1 when it jumps
/// to that key instead of moving there linearly (else 0). Before the first
/// key it has the first pose; after the last, the last. With [blinkPeriodUs]
/// above 0 it is hidden for the last [blinkOffUs] of every period counted
/// from [blinkOriginUs] (timeline), where its shot starts in the song.
class SpriteMessage {
  SpriteMessage({
    required this.piece,
    required this.clip,
    required this.keyTimes,
    required this.keys,
    required this.blinkPeriodUs,
    required this.blinkOffUs,
    required this.blinkOriginUs,
  });

  int piece;
  List<double> clip;
  List<int> keyTimes;
  List<double> keys;
  int blinkPeriodUs;
  int blinkOffUs;
  int blinkOriginUs;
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
    this.audioOnly = false,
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

  /// Writes only the mixed sound, as AAC in an .m4a saved to Music; the
  /// frame and video options are ignored.
  bool audioOnly;
}

/// What of a clip can change while the preview plays, without loading it
/// again (see `setLiveParams`). An audio only has meaning for [volume].
class ClipLiveMessage {
  ClipLiveMessage({
    required this.volume,
    required this.fadeInUs,
    required this.fadeOutUs,
    required this.zoomInUs,
    required this.zoomInScale,
    required this.zoomOutUs,
    required this.zoomOutScale,
    required this.blurInUs,
    required this.blurOutUs,
    required this.steadyBlur,
    this.lutAsset,
    this.adjust,
  });

  /// Gain of the clip's sound: 0 silences it, 1 keeps it, 2 doubles it.
  double volume;

  /// Fades and transition spans, in timeline time; 0 means none.
  int fadeInUs;
  int fadeOutUs;
  int zoomInUs;
  double zoomInScale;
  int zoomOutUs;
  double zoomOutScale;
  int blurInUs;
  int blurOutUs;

  /// Blurs the whole clip, as its "Desenfoque" filter.
  bool steadyBlur;

  /// Asset of the clip's color filter; null for none.
  String? lutAsset;

  /// Color adjustments; null for neutral.
  AdjustMessage? adjust;
}

/// How one finished output of an export batch ended.
class ExportOutcomeMessage {
  ExportOutcomeMessage({
    required this.index,
    required this.saved,
    required this.warnings,
    required this.errorCode,
    required this.errorMessage,
  });

  /// Position of the output in the batch, from 0.
  int index;
  bool saved;

  /// What the export changed, when [saved].
  List<ExportWarningMessage> warnings;

  /// Why it ended without a video, when not [saved]; empty otherwise.
  String errorCode;
  String errorMessage;
}

/// The export running in the native service, if any.
class ExportStatusMessage {
  ExportStatusMessage({
    required this.targets,
    required this.index,
    required this.percent,
    required this.outcomes,
  });

  /// Every output of the batch, in export order.
  List<ExportTargetMessage> targets;

  /// Position of the output being exported, from 0.
  int index;
  int percent;

  /// How the outputs that already ended did, so a recreated UI learns the
  /// failures it missed.
  List<ExportOutcomeMessage> outcomes;
}

@HostApi()
abstract class EngineApi {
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

  /// Changes what varies while playing, without loading the clips again:
  /// [clips] and [audios] carry one entry per clip and audio of the last
  /// [setClips] (their lengths must match, or the call fails), and [muted]
  /// silences the clips (not the audios).
  void setLiveParams(
    List<ClipLiveMessage> clips,
    List<ClipLiveMessage> audios,
    bool muted,
  );

  /// Exports [clips], with [audios] mixed in, to the gallery in one foreground
  /// service session that runs every entry of [targets] one after another.
  /// Releases the preview decoders; reload the preview with [setClips] when it
  /// ends. Progress and the result of each target arrive, in order, through
  /// [EngineEventsApi]: each target that runs ends with `onExportCompleted`
  /// or `onExportFailed`; a cancellation ends the current target and skips the
  /// rest, which `onExportBatchFinished` reports once.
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
}

@FlutterApi()
abstract class EngineEventsApi {
  void onPlaybackState(PlaybackStateMessage state);

  void onVideoSize(VideoSizeMessage size);

  void onError(String code, String message);

  void onExportProgress(int percent);

  void onExportCompleted(ExportResultMessage result);

  void onExportFailed(String code, String message);

  /// The batch ended with outputs that never ran (skipped after a failure or
  /// a cancel): the outcome of every output, in order, once. Outputs that
  /// ran were already reported by [onExportCompleted] / [onExportFailed].
  void onExportBatchFinished(List<ExportOutcomeMessage> outcomes);
}
