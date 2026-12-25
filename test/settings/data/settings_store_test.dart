import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/settings/data/settings_store.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('settings store keeps every preference across writes', () async {
    final directory = await Directory.systemTemp.createTemp('klipo_settings');
    addTearDown(() => directory.delete(recursive: true));
    final store = SettingsStore(
      () async => File('${directory.path}/settings.json'),
    );

    final defaults = (
      await store.readThemeMode(),
      await store.readEditorSideLayout(),
    );
    await store.writeThemeMode(ThemeMode.dark);
    await store.writeEditorSideLayout(true);
    final both = (
      await store.readThemeMode(),
      await store.readEditorSideLayout(),
    );
    await store.writeThemeMode(ThemeMode.light);
    final afterTheme = await store.readEditorSideLayout();

    final cases = <String, (Object?, Object?)>{
      'with no file: light theme, tools under the video': (
        defaults,
        (ThemeMode.light, false),
      ),
      'both preferences are read back': (both, (ThemeMode.dark, true)),
      'writing the theme keeps the layout': (afterTheme, true),
    };
    for (final entry in cases.entries) {
      expect(entry.value.$1, entry.value.$2, reason: entry.key);
    }
  });
}
