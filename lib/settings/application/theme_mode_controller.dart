import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/video_engine.dart';
import '../data/settings_store.dart';

final settingsStoreProvider = Provider<SettingsStore>((ref) {
  final engine = ref.watch(videoEngineProvider);
  // Next to the projects directory, in the app's private files.
  return SettingsStore(() async {
    final projects = Directory(await engine.projectsDirectory());
    return File('${projects.parent.path}/settings.json');
  });
});

/// Light or dark theme, chosen by the user and remembered.
class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.light;

  /// Loads the saved theme. Called before the first frame (see main), so
  /// the app never opens in the wrong one.
  Future<void> restore() async {
    state = await ref.read(settingsStoreProvider).readThemeMode();
  }

  Future<void> toggle() async {
    state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    await ref.read(settingsStoreProvider).writeThemeMode(state);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);
