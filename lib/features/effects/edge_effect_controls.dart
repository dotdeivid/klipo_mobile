import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/time/time_format.dart';
import '../../editor/domain/speed_curve.dart';
import '../../editor/presentation/widgets/choice_tile.dart';
import 'edge_effect.dart';

/// The selectable effect tiles of one edge ("Ninguno" and each effect) and,
/// for every selected effect, its length.
class EdgeEffects extends StatelessWidget {
  const EdgeEffects({super.key, required this.effects, required this.onClear});

  final List<EdgeEffect> effects;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ChoiceTile(
              label: 'Ninguno',
              selected: effects.every((effect) => !effect.on),
              onTap: onClear,
            ),
            for (final effect in effects)
              ChoiceTile(
                label: effect.name,
                selected: effect.on,
                onTap: effect.available ? () => _toggle(effect) : null,
              ),
          ],
        ),
        for (final effect in effects)
          if (!effect.available)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${effect.name}: ${effect.hint}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        for (final effect in effects)
          if (effect.on && effect.maxUs > fadeStepUs) ...[
            if (effect.speedStop != null) const _Caption('Duración'),
            _LengthSlider(effect: effect),
            if (effect.speedStop != null) ...[
              const _Caption('Velocidad'),
              _SpeedStopSlider(effect: effect),
            ],
          ],
      ],
    );
  }

  /// Turns [effect] on, or off while another effect stays on: the last one
  /// is only taken off with "Ninguno".
  void _toggle(EdgeEffect effect) {
    if (!effect.on) {
      effect.onCommit(math.min(effect.defaultUs, effect.maxUs));
    } else if (effects.where((other) => other.on).length > 1) {
      effect.onCommit(0);
    }
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(text, style: Theme.of(context).textTheme.labelMedium),
  );
}

/// The desired speed of a speed effect, on the stops of the general speed.
class _SpeedStopSlider extends StatelessWidget {
  const _SpeedStopSlider({required this.effect});

  final EdgeEffect effect;

  @override
  Widget build(BuildContext context) {
    final stop = effect.speedStop!;
    return Row(
      children: [
        Expanded(
          child: Slider(
            value: stop.toDouble(),
            max: (speedStops.length - 1).toDouble(),
            divisions: speedStops.length - 1,
            label: formatSpeed(speedStops[stop]),
            onChanged: (value) => effect.onSpeedChanged!(value.round()),
            onChangeEnd: (value) => effect.onSpeedCommit!(value.round()),
          ),
        ),
        _Value(formatSpeed(speedStops[stop])),
      ],
    );
  }
}

/// The length slider of a selected effect.
class _LengthSlider extends StatelessWidget {
  const _LengthSlider({required this.effect});

  final EdgeEffect effect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Slider(
              value: effect.valueUs.clamp(fadeStepUs, effect.maxUs).toDouble(),
              min: fadeStepUs.toDouble(),
              max: effect.maxUs.toDouble(),
              divisions: (effect.maxUs - fadeStepUs) ~/ fadeStepUs,
              label: formatSeconds(effect.valueUs),
              onChanged: (value) => effect.onChanged(value.round()),
              onChangeEnd: (value) => effect.onCommit(value.round()),
            ),
          ),
          _Value(formatSeconds(effect.valueUs)),
        ],
      ),
    );
  }
}

/// The value next to a slider.
class _Value extends StatelessWidget {
  const _Value(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    child: Text(
      text,
      textAlign: TextAlign.end,
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    ),
  );
}
