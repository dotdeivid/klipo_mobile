import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/presentation/widgets/editor_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('remounting the side panel with a tool open leaves Back working', (
    tester,
  ) async {
    var sideLayout = true;
    late StateSetter rebuild;
    var backs = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (_, _) => backs++,
                child: Scaffold(
                  body: sideLayout
                      ? const EditorSidePanel()
                      : const SizedBox.shrink(),
                ),
              );
            },
          ),
        ),
      ),
    );
    // The editor's own PopScope is replaced by the panel's inner one only when
    // it can pop: here the outer one counts how many Backs reach the editor.
    final context = tester.element(find.byType(Scaffold));
    showEditorPanel<void>(context, builder: (_) => const Text('Tool'));
    await tester.pumpAndSettle();
    expect(find.text('Tool'), findsOneWidget);

    // Rotation: the side layout goes away with the panel still open, then
    // comes back.
    rebuild(() => sideLayout = false);
    await tester.pumpAndSettle();
    rebuild(() => sideLayout = true);
    await tester.pumpAndSettle();
    expect(find.text('Tool'), findsNothing);

    // Back is not swallowed by a stale "panel open" flag: it reaches the
    // outer route.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(backs, 1);
  });
}
