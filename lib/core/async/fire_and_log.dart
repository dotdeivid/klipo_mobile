import 'dart:async';
import 'dart:developer' as developer;

/// Runs [future] without waiting for it and logs its error under [name]
/// instead of losing it as an unhandled async error.
void fireAndLog(Future<Object?> future, String name) {
  unawaited(
    future.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        developer.log(
          '$name failed: $error',
          name: 'klipo',
          error: error,
          stackTrace: stack,
        );
      },
    ),
  );
}
