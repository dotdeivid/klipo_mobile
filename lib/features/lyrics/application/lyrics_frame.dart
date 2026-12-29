import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import '../../../overlays/sprite_scene.dart';
import '../domain/lyrics_clock.dart';
import '../domain/lyrics_content.dart';
import 'lyrics_caches.dart';
import 'styles/lyrics_styles.dart';

/// The frame of lyrics [overlay] at timeline [timelineUs], with the song
/// time its [LyricsClock] gives among the project's [audios]; the fragment
/// starts at the overlay's start.
SpriteFrame? lyricsFrameAt(
  LyricsCaches caches,
  Overlay overlay,
  LyricsContent content,
  TimelineUs timelineUs,
  List<AudioClip> audios,
) {
  final clock = LyricsClock.of(overlay, content, audios);
  return lyricsSceneOf(
    caches,
    content,
    clock.songAt(overlay.startUs),
  ).frameAt(clock.songAt(timelineUs));
}
