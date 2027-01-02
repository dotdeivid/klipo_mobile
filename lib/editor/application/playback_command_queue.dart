import 'dart:developer' as developer;

import '../../export/domain/export_failure.dart';

/// Runs native player calls one after another, so a seek can never land on a
/// playlist that was replaced after it was requested.
///
/// Also counts the playlists sent to the engine: only the latest is loaded.
class PlaybackCommandQueue {
  PlaybackCommandQueue({required this.isActive, required this.onFailure});

  final bool Function() isActive;
  final void Function(EngineFailure failure) onFailure;
  Future<void> _tail = Future.value();
  int _loadGeneration = 0;

  /// Registers a new playlist load and returns its generation.
  int nextGeneration() => ++_loadGeneration;

  /// The generation of the latest load requested.
  int get generation => _loadGeneration;

  /// Whether [generation] is still the latest requested load. A later
  /// playlist already waiting makes loading an older one wasted work.
  bool isLatest(int generation) => generation == _loadGeneration;

  /// Runs [action] after everything queued before it. Engine failures are
  /// reported, not thrown; nothing runs once the owner is no longer active.
  /// Anything else is logged, so one bad call never stops the commands after
  /// it.
  Future<void> enqueue(Future<void> Function() action) {
    final next = _tail.then((_) async {
      if (!isActive()) return;
      try {
        await action();
      } on EngineFailure catch (failure) {
        if (isActive()) onFailure(failure);
      } on Object catch (error, stack) {
        developer.log(
          'A player command failed: $error',
          name: 'klipo',
          error: error,
          stackTrace: stack,
        );
      }
    });
    _tail = next;
    return next;
  }
}
