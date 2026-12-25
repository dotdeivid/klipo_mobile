import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// App preferences in one small JSON file.
class SettingsStore {
  SettingsStore(this._file);

  final Future<File> Function() _file;

  /// The saved theme, or light when there is none or it cannot be read.
  Future<ThemeMode> readThemeMode() async {
    try {
      final file = await _file();
      if (!await file.exists()) return ThemeMode.light;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, Object?>;
      return json['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;
    } on Object {
      return ThemeMode.light;
    }
  }

  Future<void> writeThemeMode(ThemeMode mode) async {
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({'theme': mode == ThemeMode.dark ? 'dark' : 'light'}),
      flush: true,
    );
    await temp.rename(file.path);
  }
}
