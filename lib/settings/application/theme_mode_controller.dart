import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/engine_providers.dart';
import '../data/settings_store.dart';

final settingsStoreProvider = Provider<SettingsStore>((ref) {
  final storage = ref.watch(projectStorageProvider);
  // Next to the projects directory, in the app's private files.
  return SettingsStore(() async {
    final projects = Directory(await storage.projectsDirectory());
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
    _applyToSystem();
  }

  Future<void> toggle() async {
    state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    _applyToSystem();
    await ref.read(settingsStoreProvider).writeThemeMode(state);
  }

  /// The splash screen is drawn by Android before the app runs: it learns
  /// the theme here for the next start.
  void _applyToSystem() {
    ref
        .read(systemThemeProvider)
        .setDarkTheme(state == ThemeMode.dark)
        .catchError((Object error) {
          developer.log('Theme sync failed: $error', name: 'klipo.settings');
        });
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);
