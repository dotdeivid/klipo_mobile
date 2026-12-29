// Bridge contract of the media sources: pickers, probing, thumbnails and
// the private storage.
// Regenerate with: dart run pigeon --input pigeons/media_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/engine/generated/media_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/com/klipo/klipo_mobile/bridge/MediaApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.klipo.klipo_mobile.bridge',
      errorClassName: 'MediaApiError',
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

  /// Opens the system file picker for audio files and videos (for their
  /// sound), allowing several. Returns an empty list when the user cancels.
  @async
  List<String> pickAudios();

  /// Gives back the lasting read access to every picked file not in [uris]:
  /// Android keeps a limited number of them per app.
  void keepReadAccessOnly(List<String> uris);
}

@HostApi()
abstract class MediaProbeApi {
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
}

@HostApi()
abstract class ThumbnailApi {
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
}

@HostApi()
abstract class FrameStoreApi {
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

@HostApi()
abstract class ProjectStorageApi {
  /// Private directory where projects are saved; created if missing.
  String projectsDirectory();
}
