import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The lifecycle of a panel that shows a draft of an edit while a slider is
/// dragged and commits it when the finger lifts.
///
/// The panel only supplies [preview], which plays the draft, and [restore],
/// which plays what the project has again. The mixin owns the draft, tells
/// [dragging] and restores when the panel is unmounted mid-drag (swipe
/// dismiss, rotation), so a new panel cannot forget it.
mixin LivePreviewDraft<W extends ConsumerStatefulWidget, T>
    on ConsumerState<W> {
  T? _draft;

  /// The draft being shown, or null when nothing is being dragged.
  T? get draft => _draft;

  /// Whether a draft is being shown and has not been committed.
  bool get dragging => _draft != null;

  /// Plays [draft] without editing the project.
  void preview(T draft);

  /// Plays what the project has, undoing [preview].
  void restore();

  /// Starts or continues the drag: shows [value] and plays it.
  void update(T value) {
    setState(() => _draft = value);
    preview(value);
  }

  /// Ends the drag after [apply] edited the project: the project's value is
  /// shown again, and no restoration is needed.
  void commit([VoidCallback? apply]) {
    apply?.call();
    if (_draft != null) setState(() => _draft = null);
  }

  /// Ends the drag without editing the project: plays what it has.
  void cancel() {
    if (_draft == null) return;
    setState(() => _draft = null);
    restore();
  }

  @override
  void dispose() {
    // Unmounted mid-drag: the draft was never committed. Restoring may
    // reload the player and move providers, which cannot happen while the
    // tree is being finalized, so it runs right after.
    if (_draft != null) Future.microtask(restore);
    super.dispose();
  }
}
