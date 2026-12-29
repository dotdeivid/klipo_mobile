import 'dart:typed_data';

import '../export/domain/export_failure.dart';
import '../export/domain/export_events.dart';
import 'generated/engine_api.g.dart';

export 'generated/engine_api.g.dart'
    show
        AdjustMessage,
        AudioSourceMessage,
        ClipMessage,
        ExportQualityMessage,
        ExportStatusMessage,
        ExportTargetMessage,
        MediaInfoMessage,
        LyricsSceneMessage,
        LyricsShotMessage,
        LyricsSpriteMessage,
        OverlayMessage,
        PlaybackStateMessage,
        VideoSizeMessage;

/// What the preview controller needs from the native engine.
abstract interface class PlaybackEngine {
  Stream<PlaybackStateMessage> get playbackStates;
  Stream<VideoSizeMessage> get videoSizes;
  Stream<EngineFailure> get failures;

  /// Creates the preview player and returns its texture id.
  Future<int> createPreview();

  /// Frames are fitted into a black canvas of [canvasAspectRatio]; [audios]
  /// play back to back from the start.
  Future<void> setClips(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    int clipIndex = 0,
    int positionInClipUs = 0,
    required double canvasAspectRatio,
  });

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(int clipIndex, int positionInClipUs);

  Future<void> setScrubbing(bool enabled);

  /// Changes the gain of each loaded clip and audio, and mutes the clips,
  /// live.
  Future<void> setVolumes(
    List<double> volumes, {
    List<double> audioVolumes = const [],
    required bool muted,
  });

  /// Changes the color filter (LUT asset or null) of each loaded clip, live.
  Future<void> setFilters(List<String?> lutAssets);

  /// Changes the color adjustments of each loaded clip, live.
  Future<void> setAdjusts(List<AdjustMessage> adjusts);

  /// Changes the fades (microseconds from and to black) of each loaded clip,
  /// live.
  Future<void> setFades(List<int> fadeInsUs, List<int> fadeOutsUs);

  /// Changes the zoom and blur at the ends of each clip without reloading:
  /// one duration per clip in each list, 0 for none.
  Future<void> setTransitionSpans(
    List<int> zoomInsUs,
    List<int> zoomOutsUs,
    List<int> blurInsUs,
    List<int> blurOutsUs,
  );

  Future<void> disposePreview();
}

/// The gallery and file pickers.
abstract interface class MediaPickerPort {
  /// Opens the gallery picker for a video or photo. Null when cancelled.
  Future<String?> pickMedia();

  /// Opens the gallery picker for several videos and photos. Empty when
  /// cancelled.
  Future<List<String>> pickManyMedia();

  /// Opens the file picker for a video, which gives its real name. Null when
  /// cancelled.
  Future<String?> pickVideoFile();

  /// Opens the system file picker for audio files. Empty when cancelled.
  Future<List<String>> pickAudios();

  /// Releases the lasting read access to every picked file not in [uris].
  Future<void> keepReadAccessOnly(Set<String> uris);
}

/// Reads what a media file contains.
abstract interface class MediaProbe {
  Future<MediaInfoMessage> probe(String uri);

  /// The sound of [uri]; fails with `EngineFailureKind.noAudio` if it has
  /// none.
  Future<AudioSourceMessage> probeAudio(String uri);

  /// Loudness of the sound of [uri]: one byte (0 silent, 255 loudest) per
  /// [stepUs] of the source.
  Future<Uint8List> audioLevels(String uri, {required int stepUs});
}

/// Frame thumbnails for the timeline.
abstract interface class ThumbnailSource {
  /// JPEG bytes of a frame. Fails with `EngineFailureKind.cancelled` after
  /// [cancelThumbnail].
  Future<Uint8List> thumbnail({
    required int requestId,
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  });

  Future<void> cancelThumbnail(int requestId);
}

/// The export to the gallery.
abstract interface class ExportEngine {
  Stream<ExportEvent> get exportEvents;

  /// Estimated video bitrate in bits per second of an export of [clips] at
  /// [frameRate] and the output [pixelRatio], for the low, recommended and
  /// high levels. Fails like any engine call.
  Future<List<int>> estimateBitrates(
    List<ClipMessage> clips, {
    required double pixelRatio,
    required int frameRate,
  });

  /// Starts exporting [clips], with [audios] mixed in, to the gallery, one
  /// output per entry of [targets] in a single background session; follow it
  /// in [exportEvents] (one completed/failed event per target, in order). The
  /// video is fitted in the black frame each target describes (its canvas
  /// and reduction included). [overlays] are drawn over the frame, in order.
  /// Frees the preview decoders: reload the preview when it ends.
  Future<void> startExport(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    List<OverlayMessage> overlays = const [],
    required List<ExportTargetMessage> targets,
  });

  /// The export running in the background, or null when none is.
  Future<ExportStatusMessage?> exportStatus();

  /// Stops the export; it then ends with `EngineFailureKind.cancelled`.
  Future<void> cancelExport();
}

/// Where the app keeps its private files.
abstract interface class ProjectStorage {
  /// Private directory where projects are saved.
  Future<String> projectsDirectory();

  /// Deletes the saved still frames (see [FrameSaver]) whose file:// URI is
  /// not in [usedUris].
  Future<void> deleteUnusedFrames(Set<String> usedUris);
}

/// Saves single frames of a video as pictures.
abstract interface class FrameSaver {
  /// Saves the exact frame of [uri] at [sourceUs] of its source, upright and
  /// at full resolution, in the app's private storage. Returns its file://
  /// URI.
  Future<String> extractFrame(String uri, int sourceUs);
}

/// The system-level theme the splash screen is drawn with.
abstract interface class SystemTheme {
  /// Remembers the theme for the next start.
  Future<void> setDarkTheme(bool dark);
}

/// What the app knows about itself, and a way to open a web page.
abstract interface class AppInfo {
  /// Version name and build number.
  Future<({String name, int build})> version();

  /// Opens [url] outside the app; does nothing if nothing can handle it.
  Future<void> openUrl(String url);
}
