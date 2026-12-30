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

  testWidgets('a panel opened over another swaps it in place', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: EditorSidePanel())),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    final first = showEditorPanel<String>(
      context,
      id: 'effects',
      builder: (_) => const Text('Efectos'),
    );
    await tester.pumpAndSettle();
    final efectos = tester.element(find.text('Efectos'));

    // The same panel again: nothing changes, the open one keeps its state.
    expect(
      await showEditorPanel<String>(
        context,
        id: 'effects',
        builder: (_) => const Text('Efectos'),
      ),
      isNull,
    );
    await tester.pump();
    expect(tester.element(find.text('Efectos')), same(efectos));

    final second = showEditorPanel<String>(
      context,
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).pop('done'),
        child: const Text('Transición'),
      ),
    );
    // One frame, no closing and reopening: the new content is already there.
    await tester.pump();
    expect(find.text('Efectos'), findsNothing);
    expect(find.text('Transición'), findsOneWidget);
    expect(await first, isNull);

    await tester.tap(find.text('Transición'));
    await tester.pumpAndSettle();
    expect(await second, 'done');
    expect(find.text('Transición'), findsNothing);
  });
}
