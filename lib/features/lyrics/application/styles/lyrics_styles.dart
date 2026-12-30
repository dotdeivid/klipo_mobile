import '../../../../overlays/sprite_scene.dart';
import '../../domain/lyric_line.dart';
import '../../domain/lyrics_content.dart';
import '../../domain/lyrics_style.dart';
import '../lyrics_animation.dart';
import '../lyrics_caches.dart';
import '../lyrics_layout.dart';
import 'block_scene.dart';
import 'teleprompter_scene.dart';
import 'typewriter_scene.dart';
import 'wheel_scene.dart';

/// The scene of [content] when its fragment starts at song time
/// [fragmentStartUs] (null: the whole song, without waiting dots). Built by
/// its style and shared while the content and the line the fragment starts
/// in stay, so trimming or sliding inside a sung line reuses it.
SpriteScene lyricsSceneOf(
  LyricsCaches caches,
  LyricsContent content,
  int? fragmentStartUs,
) {
  final startUs = _sceneStart(content.lines, fragmentStartUs);
  final key = (
    content.timedLrc,
    content.style,
    content.font,
    content.weight,
    startUs,
  );
  return caches.sceneFor(key, () => _build(caches.layoutOf(content), startUs));
}

/// The scene of [layout] from [fragmentStartUs], built anew: for a layout
/// of its own, not the shared one (see [lyricsSceneOf]).
SpriteScene lyricsSceneFor(LyricsLayout layout, int? fragmentStartUs) =>
    _build(layout, _sceneStart(layout.content.lines, fragmentStartUs));

/// The start that builds the same scene as [fragmentStartUs]: inside a
/// sung line, that line's start (the scene only depends on the line);
/// in a pause, the start itself (the waiting dots begin there).
int? _sceneStart(List<LyricLine> lines, int? fragmentStartUs) {
  if (fragmentStartUs == null) return null;
  final index = LyricsAnimation.lineIndexAt(lines, fragmentStartUs);
  return index == null ? fragmentStartUs : lines[index].startUs;
}

SpriteScene _build(LyricsLayout layout, int? fragmentStartUs) =>
    switch (layout.content.style) {
      LyricsStyle.block => blockScene(layout, fragmentStartUs),
      LyricsStyle.typewriter => typewriterScene(layout, fragmentStartUs),
      LyricsStyle.teleprompter => teleprompterScene(layout, fragmentStartUs),
      LyricsStyle.wheel => wheelScene(layout, fragmentStartUs),
    };
