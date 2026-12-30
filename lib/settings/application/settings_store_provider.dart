import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_providers.dart';
import '../data/settings_store.dart';

/// The store of the user's settings, shared by every setting's controller and
/// by the features that read one.
final settingsStoreProvider = Provider<SettingsStore>((ref) {
  final storage = ref.watch(projectStorageProvider);
  // Next to the projects directory, in the app's private files.
  return SettingsStore(() async {
    final projects = Directory(await storage.projectsDirectory());
    return File('${projects.parent.path}/settings.json');
  });
});
