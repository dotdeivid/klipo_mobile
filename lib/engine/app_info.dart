import 'engine_ports.dart';
import 'generated/engine_api.g.dart';

/// [AppInfo] backed by the native settings API.
class NativeAppInfo implements AppInfo {
  NativeAppInfo([AppSettingsApi? api]) : _api = api ?? AppSettingsApi();

  final AppSettingsApi _api;

  @override
  Future<({String name, int build})> version() async {
    final v = await _api.appVersion();
    return (name: v.name, build: v.build);
  }

  @override
  Future<void> openUrl(String url) => _api.openUrl(url);
}
