import '../../domain/lyrics.dart';
import '../../domain/overlay.dart';
import '../lyrics_frame.dart';
import '../lyrics_layout.dart';
import '../lyrics_scene.dart';
import 'block_scene.dart';
import 'teleprompter_scene.dart';
import 'typewriter_scene.dart';
import 'wheel_scene.dart';

/// The scene of [content] when its fragment starts at song time
/// [fragmentStartUs] (null: the whole song, without waiting dots). Built by
/// its style and shared while the content and the line the fragment starts
/// in stay, so trimming or sliding inside a sung line reuses it.
LyricsScene lyricsSceneOf(LyricsContent content, int? fragmentStartUs) {
  final startUs = _sceneStart(content.lines, fragmentStartUs);
  final key = (content.lrc, content.style, content.font, startUs);
  final hit = _cache.remove(key);
  final scene = hit ?? _build(LyricsLayout.of(content), startUs);
  _cache[key] = scene;
  if (_cache.length > _cacheLimit) _cache.remove(_cache.keys.first);
  return scene;
}

/// The start that builds the same scene as [fragmentStartUs]: inside a
/// sung line, that line's start (the scene only depends on the line);
/// in a pause, the start itself (the waiting dots begin there).
int? _sceneStart(List<LyricLine> lines, int? fragmentStartUs) {
  if (fragmentStartUs == null) return null;
  final index = LyricsAnimation.lineIndexAt(lines, fragmentStartUs);
  return index == null ? fragmentStartUs : lines[index].startUs;
}

LyricsScene _build(LyricsLayout layout, int? fragmentStartUs) =>
    switch (layout.content.style) {
      LyricsStyle.block => blockScene(layout, fragmentStartUs),
      LyricsStyle.typewriter => typewriterScene(layout, fragmentStartUs),
      LyricsStyle.teleprompter => teleprompterScene(layout, fragmentStartUs),
      LyricsStyle.wheel => wheelScene(layout, fragmentStartUs),
    };

const _cacheLimit = 8;
final _cache = <Object, LyricsScene>{};
