import 'engine_ports.dart';
import 'generated/engine_api.g.dart';

/// [SystemTheme] backed by the native settings API.
class NativeSystemTheme implements SystemTheme {
  NativeSystemTheme([AppSettingsApi? api]) : _api = api ?? AppSettingsApi();

  final AppSettingsApi _api;

  @override
  Future<void> setDarkTheme(bool dark) => _api.setDarkTheme(dark);
}
