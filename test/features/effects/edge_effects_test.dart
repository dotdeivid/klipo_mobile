import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/effects/edge_effect.dart';
import 'package:klipo_mobile/features/effects/edge_effect_controls.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('an effect tile turns off only while another stays on', (
    tester,
  ) async {
    for (final (name, fadeUs, rampUs, expected) in [
      ('off turns on', 0, 0, defaultFadeUs),
      ('on with another on turns off', defaultFadeUs, 900000, 0),
      ('the only one on stays', defaultFadeUs, 0, null),
    ]) {
      int? committed;
      EdgeEffect effect(String label, int valueUs, {ValueChanged<int>? on}) =>
          EdgeEffect(
            name: label,
            valueUs: valueUs,
            maxUs: maxFadeUs,
            defaultUs: defaultFadeUs,
            hint: '',
            onChanged: (_) {},
            onCommit: on ?? (_) {},
          );
      var cleared = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EdgeEffects(
              effects: [
                effect('Fade', fadeUs, on: (us) => committed = us),
                effect('Velocidad', rampUs),
              ],
              onClear: () => cleared = true,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Fade'));
      expect((committed, cleared), (expected, false), reason: name);
    }
  });
}
