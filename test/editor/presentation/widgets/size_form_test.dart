import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/presentation/widgets/size_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the size typed becomes the scale, keeping the shape', (
    tester,
  ) async {
    // An element of 400 x 200 px at 50 %.
    final cases = <String, (bool pixels, String field, String text, double?)>{
      'a percentage is the scale': (false, 'Porcentaje', '150', 1.5),
      'a width scales from the current size': (true, 'Ancho', '800', 1.0),
      'a height does too': (true, 'Alto', '100', 0.25),
      'past the pinch limit it stops': (false, 'Porcentaje', '5000', 10.0),
      'the size it opened with changes nothing': (true, 'Ancho', '400', null),
    };
    for (final MapEntry(key: name, value: (pixels, label, text, scale))
        in cases.entries) {
      double? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizeForm(
              key: UniqueKey(),
              size: const Size(400, 200),
              scale: 0.5,
              onApply: (value) => applied = value,
            ),
          ),
        ),
      );
      if (pixels) await tester.tap(find.text('Píxeles'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, label), text);
      await tester.tap(find.text('Aplicar'));
      await tester.pump();
      expect(
        applied,
        scale == null ? isNull : moreOrLessEquals(scale),
        reason: name,
      );
    }

    // Typing one side sets the other to keep the shape.
    await tester.tap(find.text('Píxeles'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'Ancho'), '600');
    await tester.pump();
    expect(find.widgetWithText(TextField, '300'), findsOneWidget);
  });
}
