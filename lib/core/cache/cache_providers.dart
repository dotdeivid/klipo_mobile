import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../memory/memory_pressure.dart';
import 'cache_scope.dart';

export '../memory/memory_pressure.dart'
    show MemoryPressure, memoryPressureProvider;

/// The caches of the editor session: alive while the editor screen watches
/// it, released when it leaves and emptied under memory pressure. Plain
/// functions (painters, the preview) receive it as a parameter.
final cacheScopeProvider = Provider.autoDispose<CacheScope>((ref) {
  final scope = CacheScope();
  final stop = ref.watch(memoryPressureProvider).listen(scope.clear);
  ref.onDispose(() {
    stop();
    scope.dispose();
  });
  return scope;
});
