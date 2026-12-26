import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/export/domain/export_options.dart';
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
    final noExport = await store.readExportOptions();
    await store.writeExportOptions(60, 'high');
    final savedExport = await store.readExportOptions();
    // Unknown saved values fall back to the defaults.
    final unknown = ExportOptions.fromSaved(45, 'nope');
    final saved = ExportOptions.fromSaved(30, 'high');

    final cases = <String, (Object?, Object?)>{
      'with no file: light theme, tools under the video': (
        defaults,
        (ThemeMode.light, false),
      ),
      'both preferences are read back': (both, (ThemeMode.dark, true)),
      'writing the theme keeps the layout': (afterTheme, true),
      'export options: unset, then saved': (
        (noExport, savedExport),
        ((null, null), (60, 'high')),
      ),
      'saved export options map to the enums': (
        (unknown.frameRate, unknown.quality, saved.frameRate, saved.quality),
        (
          ExportFrameRate.fps60,
          ExportQuality.recommended,
          ExportFrameRate.fps30,
          ExportQuality.high,
        ),
      ),
    };
    for (final entry in cases.entries) {
      expect(entry.value.$1, entry.value.$2, reason: entry.key);
    }
  });
}
