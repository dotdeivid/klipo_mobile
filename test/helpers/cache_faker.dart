import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/cache/cache_scope.dart';

/// A fresh [CacheScope] disposed when the current test ends, so no layout
/// leaks from one test to the next.
CacheScope testCaches() {
  final scope = CacheScope();
  addTearDown(scope.dispose);
  return scope;
}
