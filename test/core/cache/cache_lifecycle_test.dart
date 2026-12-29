import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/cache/cache_providers.dart';
import 'package:klipo_mobile/core/cache/cache_scope.dart';
import 'package:klipo_mobile/core/cache/lru_cache.dart';
import 'package:klipo_mobile/editor/application/overlay_text_layout.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

/// A cache that only counts how often it was cleared.
class _Probe implements ScopedCache {
  var clears = 0;

  @override
  void clear() => clears++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LruCache evicts the least recently used entry and releases it', () {
    final released = <String>[];
    final cache = LruCache<String, String>(2, onEvict: released.add);

    cache.obtain('a', () => 'A');
    cache.obtain('b', () => 'B');
    // A hit makes "a" the newest, so "b" is the one that goes.
    expect(cache.obtain('a', () => fail('hit must not build')), 'A');
    cache.obtain('c', () => 'C');
    expect(cache.length, 2);
    expect(released, ['B']);

    cache.clear();
    expect(cache.length, 0);
    expect(released.toSet(), {'A', 'B', 'C'});
  });

  test('the scope owns its caches: shared by type, cleared on pressure', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final subscription = container.listen(cacheScopeProvider, (_, _) {});
    final scope = subscription.read();

    final probe = scope.of(_Probe.new);
    expect(scope.of(_Probe.new), same(probe), reason: 'one cache per type');

    // Past its limit the text layouts evict (and dispose) the oldest.
    final layouts = OverlayTextLayouts.of(scope);
    for (var i = 0; i < 30; i++) {
      layouts.measure(TextContent(text: 'text $i'), 20);
    }
    expect(layouts.length, 24);

    container.read(memoryPressureProvider).didHaveMemoryPressure();
    expect((probe.clears, layouts.length), (1, 0));
    // Still usable after being cleared.
    layouts.measure(const TextContent(text: 'again'), 20);
    expect(layouts.length, 1);

    // Leaving the editor releases everything; a new session starts empty.
    subscription.close();
    container.invalidate(cacheScopeProvider);
    expect(layouts.length, 0);
    expect(container.read(cacheScopeProvider), isNot(same(scope)));
  });
}
