import '../../../core/cache/cache_scope.dart';
import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import '../../../editor/application/overlay_text_layout.dart';
import '../../../core/features/contracts/overlay_export.dart';
import '../../../export/application/overlay_png_cache.dart';
import '../../../overlays/sprite_export.dart';
import '../application/lyrics_caches.dart';
import '../application/styles/lyrics_styles.dart';
import '../domain/lyrics_clock.dart';
import '../domain/lyrics_content.dart';
import 'lyrics_piece_renderer.dart';

/// The scene of lyrics [overlay] for the export, the same the preview
/// draws (see [lyricsSceneOf]), in timeline time (see [LyricsClock], with
/// the project's [audios]): shots cut to the overlay's range, and each
/// piece they use rendered once by [render] at [fontSize], downscaled with
/// the box like texts. Null when nothing shows in the range.
Future<SpriteSceneExport?> lyricsSceneExport(
  CacheScope caches,
  Overlay overlay,
  LyricsContent content,
  double fontSize,
  LyricsPieceRenderer render,
  List<AudioClip> audios,
) {
  final lyrics = LyricsCaches.of(caches);
  final png = OverlayPngCache.of(caches);
  final layout = lyrics.layoutOf(content);
  final clock = LyricsClock.of(overlay, content, audios);
  final drawSize = fontSize * overlayPngScale(layout.sizeAt(fontSize));
  return spriteSceneExport(
    scene: lyricsSceneOf(lyrics, content, clock.songAt(overlay.startUs)),
    overlayStartUs: overlay.startUs.us,
    overlayEndUs: overlay.endUs.us,
    timelineAt: (songUs) => clock.timelineAt(songUs).us,
    size: layout.sizeAt(drawSize),
    renderPiece: (piece) => render(layout, piece, drawSize, png),
  );
}
