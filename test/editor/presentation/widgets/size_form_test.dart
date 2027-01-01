import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/presentation/widgets/size_panel.dart';
import 'package:material_ui/material_ui.dart';

/// One user action on the form: tap a label, or type text in a field.
typedef _Step = (String label, String? text);

void main() {
  testWidgets('the size typed becomes the scale, keeping the shape', (
    tester,
  ) async {
    // A tall element of 200 x 800 px at 50 %.
    final cases = <String, (List<_Step>, double?)>{
      'a percentage is the scale': ([('Porcentaje', '150')], 1.5),
      'a width scales from the current size': (
        [('Píxeles', null), ('Ancho', '400')],
        1.0,
      ),
      'one pixel more of height counts': (
        [('Píxeles', null), ('Alto', '801')],
        0.5 * 801 / 800,
      ),
      'past the pinch limit it stops': ([('Porcentaje', '5000')], 10.0),
      'nothing typed changes nothing': ([], null),
      'an emptied side applies nothing': (
        [('Píxeles', null), ('Alto', '')],
        null,
      ),
      'a percentage carries over to pixels': (
        [('Porcentaje', '100'), ('Píxeles', null)],
        1.0,
      ),
    };
    for (final MapEntry(key: name, value: (steps, scale)) in cases.entries) {
      double? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizeForm(
              key: UniqueKey(),
              size: const Size(200, 800),
              scale: 0.5,
              onApply: (value) => applied = value,
            ),
          ),
        ),
      );
      for (final (label, text) in steps) {
        if (text == null) {
          await tester.tap(find.text(label));
        } else {
          await tester.enterText(find.widgetWithText(TextField, label), text);
        }
        await tester.pump();
      }
      await tester.tap(find.text('Aplicar'));
      await tester.pump();
      expect(
        applied,
        scale == null ? isNull : moreOrLessEquals(scale),
        reason: name,
      );
    }

    // Carried over, the pixels show the typed percentage: 100 % is 400 x 1600.
    expect(find.widgetWithText(TextField, '1600'), findsOneWidget);

    // Typing one side sets the other to keep the shape.
    await tester.enterText(find.widgetWithText(TextField, 'Ancho'), '100');
    await tester.pump();
    expect(find.widgetWithText(TextField, '400'), findsOneWidget);
  });
}
