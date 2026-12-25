import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/features/about/about_dialog.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAppInfo implements AppInfo {
  final opened = <String>[];

  @override
  Future<({String name, int build})> version() async =>
      (name: '1.2.3', build: 45);

  @override
  Future<void> openUrl(String url) async => opened.add(url);
}

void main() {
  testWidgets('about dialog shows the version and opens the author link', (
    tester,
  ) async {
    final info = _FakeAppInfo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appInfoProvider.overrideWithValue(info)],
        child: const MaterialApp(home: Scaffold(body: KlipoAboutDialog())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Versión 1.2.3 (45)'), findsOneWidget);
    expect(find.text('Licencias de código abierto'), findsOneWidget);

    await tester.tapOnText(find.textRange.ofSubstring('dotdeivid').first);
    expect(info.opened, ['https://github.com/dotdeivid']);
  });
}
