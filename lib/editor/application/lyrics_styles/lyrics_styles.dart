import '../../domain/lyrics.dart';
import '../../domain/overlay.dart';
import '../lyrics_layout.dart';
import '../lyrics_scene.dart';
import 'block_scene.dart';
import 'teleprompter_scene.dart';
import 'typewriter_scene.dart';
import 'wheel_scene.dart';

/// The scene of [content] when its fragment starts at song time
/// [fragmentStartUs] (null: the whole song, without waiting dots). Built by
/// its style and shared while the content and the fragment start stay.
LyricsScene lyricsSceneOf(LyricsContent content, int? fragmentStartUs) {
  final key = (content.lrc, content.style, content.font, fragmentStartUs);
  final hit = _cache.remove(key);
  final scene = hit ?? _build(LyricsLayout.of(content), fragmentStartUs);
  _cache[key] = scene;
  if (_cache.length > _cacheLimit) _cache.remove(_cache.keys.first);
  return scene;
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
