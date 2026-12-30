import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'settings_store_provider.dart';

/// Whether the editor puts its timeline and tools beside the video instead
/// of under it. Only tablets in landscape offer it; remembered.
class EditorLayoutController extends Notifier<bool> {
  @override
  bool build() => false;

  /// Loads the saved layout before the first frame (see main).
  Future<void> restore() async {
    state = await ref.read(settingsStoreProvider).readEditorSideLayout();
  }

  Future<void> toggle() async {
    state = !state;
    await ref.read(settingsStoreProvider).writeEditorSideLayout(state);
  }
}

final editorSideLayoutProvider = NotifierProvider<EditorLayoutController, bool>(
  EditorLayoutController.new,
);
