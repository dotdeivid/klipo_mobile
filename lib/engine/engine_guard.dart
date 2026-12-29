import 'package:flutter/services.dart';

import '../export/domain/export_failure.dart';

/// Runs a native [call], turning a platform error into an [EngineFailure].
Future<T> guardEngine<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on PlatformException catch (e) {
    throw EngineFailure(EngineFailureKind.fromWire(e.code), e.message);
  }
}
