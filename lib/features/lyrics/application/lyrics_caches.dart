import '../../../core/cache/cache_scope.dart';
import '../../../core/cache/lru_cache.dart';
import '../../../overlays/sprite_scene.dart';
import '../domain/lyrics_content.dart';
import 'lyrics_layout.dart';

/// The lyrics layouts and scenes of a session, shared by the preview and the
/// export. Layouts hold text painters, so they are disposed when evicted or
/// cleared; a scene is dropped with them (it was built from a layout), and
/// nobody keeps either past the call that got it.
class LyricsCaches implements ScopedCache {
  static const _layoutLimit = 6;
  static const _sceneLimit = 8;

  /// The lyrics caches of [scope].
  static LyricsCaches of(CacheScope scope) => scope.of(LyricsCaches.new);

  final _layouts = LruCache<Object, LyricsLayout>(
    _layoutLimit,
    onEvict: (layout) => layout.dispose(),
  );
  final _scenes = LruCache<Object, SpriteScene>(_sceneLimit);

  int get layoutCount => _layouts.length;
  int get sceneCount => _scenes.length;

  /// The shared layout of [content]; owned by the cache. Keyed by what
  /// changes the drawing only, so moving or trimming the overlay reuses it.
  LyricsLayout layoutOf(LyricsContent content) => _layouts.obtain((
    content.timedLrc,
    content.style,
    content.font,
    content.weight,
    content.color,
    content.background,
  ), () => LyricsLayout(content));

  /// The shared scene under [key], built by [build] when missing.
  SpriteScene sceneFor(Object key, SpriteScene Function() build) =>
      _scenes.obtain(key, build);

  @override
  void clear() {
    _scenes.clear();
    _layouts.clear();
  }
}
