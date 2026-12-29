import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Every file the project open in the editor uses, which is not saved yet
/// (its debounced save may not have reached the disk). The editor provides
/// it (see `editorPortOverrides`); projects only read it, so they do not
/// depend on the editor. Empty by default: nothing is open.
///
/// A function, read only when access is released: watching the editor here
/// would recompute the set on every edit frame for a rare reader.
final openProjectFilesProvider = Provider<Set<String> Function()>(
  (ref) =>
      () => const {},
);
