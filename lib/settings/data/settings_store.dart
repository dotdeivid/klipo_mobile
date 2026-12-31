import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// App preferences in one small JSON file. Each write keeps the other keys.
class SettingsStore {
  SettingsStore(this._file);

  final Future<File> Function() _file;

  /// The writes, one after another: each reads what the last one left.
  Future<void> _writes = Future.value();

  /// The saved theme, or light when there is none or it cannot be read.
  Future<ThemeMode> readThemeMode() async =>
      (await _read())['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;

  Future<void> writeThemeMode(ThemeMode mode) =>
      _write('theme', mode == ThemeMode.dark ? 'dark' : 'light');

  /// Whether the editor shows its tools beside the video (tablets), false
  /// when unset or unreadable.
  Future<bool> readEditorSideLayout() async =>
      (await _read())['editorLayout'] == 'side';

  Future<void> writeEditorSideLayout(bool side) =>
      _write('editorLayout', side ? 'side' : 'bottom');

  /// A yes/no preference of a feature; [key] is its own, [defaultValue] when
  /// unset or unreadable.
  Future<bool> readFlag(String key, {bool defaultValue = false}) async =>
      (await _read())[key] as bool? ?? defaultValue;

  Future<void> writeFlag(String key, bool value) => _write(key, value);

  /// Last export options: frame rate (null when unset) and quality name.
  Future<(int?, String?)> readExportOptions() async {
    final json = await _read();
    return (json['exportFps'] as int?, json['exportQuality'] as String?);
  }

  Future<void> writeExportOptions(int fps, String quality) async {
    await _write('exportFps', fps);
    await _write('exportQuality', quality);
  }

  /// A text preference of a feature; [key] is its own. Null when unset or
  /// unreadable.
  Future<String?> readString(String key) async =>
      (await _read())[key] as String?;

  Future<void> writeString(String key, String value) => _write(key, value);

  Future<Map<String, Object?>> _read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return {};
      return jsonDecode(await file.readAsString()) as Map<String, Object?>;
    } on Object {
      return {};
    }
  }

  Future<void> _write(String key, Object value) =>
      _writes = _writes.then((_) => _writeNow(key, value), onError: (_) {});

  Future<void> _writeNow(String key, Object value) async {
    final json = {...await _read(), key: value};
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename(file.path);
  }
}
