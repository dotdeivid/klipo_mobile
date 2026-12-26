import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../core/time/time_format.dart';
import '../../editor/domain/speed_curve.dart';

import 'package:flutter/painting.dart' as painting;

import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/editor_panel.dart';

/// Fade length used when a fade is turned on.
const defaultFadeUs = 500000;

/// Length of a speed ramp when it is turned on.
const defaultSpeedRampUs = 1000000;

/// Longest fade offered.
const maxFadeUs = 10 * 1000000;

/// Shortest fade, and the step of the sliders.
const fadeStepUs = 100000;

/// Lets the user fade clip or audio [clipId] in and out, with a length for
/// each. Fade in and fade out together never exceed the clip. The "Inicio"
/// tab holds the effects at the clip's start, "Final" those at its end.
Future<void> showFadeSheet(BuildContext context, WidgetRef ref, String clipId) {
  return showEditorPanel<void>(
    context,
    builder: (context) => _FadeSheet(clipId: clipId),
  );
}

class _FadeSheet extends ConsumerStatefulWidget {
  const _FadeSheet({required this.clipId});

  final String clipId;

  @override
  ConsumerState<_FadeSheet> createState() => _FadeSheetState();
}

class _FadeSheetState extends ConsumerState<_FadeSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

  /// Length shown while a slider is dragged, by effect name; committed when
  /// it is released.
  final Map<String, int> _dragging = {};

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clip = project.findClip(widget.clipId);
    if (clip == null) return const SizedBox.shrink();
    final atStart = _tabs.index == 0;
    final editor = ref.read(editorProvider.notifier);
    final fadeName = atStart ? 'Fade in' : 'Fade out';
    final rampName = 'Speed ramp';
    void drag(String name, int value) =>
        setState(() => _dragging[name] = value);
    void done(String name) => setState(() => _dragging.remove(name));
    final fadeMaxUs = _maxFor(
      math.min(
        maxFadeUs,
        clip.durationUs - (atStart ? clip.fades.outUs : clip.fades.inUs),
      ),
    );
    // Speeds a ramp would have: its own, or the default of a new one.
    final inSpeed = clip.speed.rampInUs > 0
        ? clip.speed.rampInSpeed
        : (clip.speed.base != 1 ? clip.speed.base : 2.0);
    final outSpeed = clip.speed.rampOutUs > 0 ? clip.speed.rampOutSpeed : 1.0;
    final rampMaxUs = _maxFor(
      math.min(
        maxFadeUs,
        atStart
            ? SpeedCurve.maxRampInUs(
                sourceSpanUs: clip.sourceSpanUs,
                inSpeed: inSpeed,
                outUs: clip.speed.rampOutUs,
                outSpeed: outSpeed,
              )
            : SpeedCurve.maxRampOutUs(
                sourceSpanUs: clip.sourceSpanUs,
                speed: clip.speed.base,
                inUs: clip.speed.rampInUs,
                inSpeed: inSpeed,
                outSpeed: outSpeed,
              ),
      ),
    );
    const speedKey = 'Velocidad: velocidad';
    final rampSpeed = atStart ? inSpeed : outSpeed;
    // Only videos have a speed to ramp.
    final hasRamp = !clip.isImage && project.indexOfClip(clip.id) >= 0;
    final effects = [
      _Effect(
        name: fadeName,
        valueUs:
            _dragging[fadeName] ??
            (atStart ? clip.fades.inUs : clip.fades.outUs),
        maxUs: fadeMaxUs,
        defaultUs: defaultFadeUs,
        hint: 'El clip es demasiado corto',
        onChanged: (value) => drag(fadeName, value),
        onCommit: (value) {
          if (atStart) {
            editor.setFades(clip.id, fadeInUs: value);
          } else {
            editor.setFades(clip.id, fadeOutUs: value);
          }
          done(fadeName);
        },
      ),
      if (hasRamp)
        _Effect(
          name: rampName,
          valueUs:
              _dragging[rampName] ??
              (atStart ? clip.speed.rampInUs : clip.speed.rampOutUs),
          maxUs: rampMaxUs,
          defaultUs: defaultSpeedRampUs,
          hint: 'El clip es demasiado corto',
          speedStop: _dragging[speedKey] ?? nearestSpeedStop(rampSpeed),
          onSpeedChanged: (stop) => drag(speedKey, stop),
          onSpeedCommit: (stop) {
            if (atStart) {
              editor.setSpeedRamps(clip.id, inSpeed: speedStops[stop]);
            } else {
              editor.setSpeedRamps(clip.id, outSpeed: speedStops[stop]);
            }
            done(speedKey);
          },
          onChanged: (value) => drag(rampName, value),
          onCommit: (value) {
            if (atStart) {
              editor.setSpeedRamps(clip.id, inUs: value);
            } else {
              editor.setSpeedRamps(clip.id, outUs: value);
            }
            done(rampName);
          },
        ),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TabBar(
                controller: _tabs,
                tabs: const [
                  Tab(text: 'Inicio'),
                  Tab(text: 'Final'),
                ],
              ),
              const SizedBox(height: 16),
              _EdgeEffects(
                // Keeps the sliders' drag state apart per tab.
                key: ValueKey(atStart),
                effects: effects,
                onClear: () {
                  setState(_dragging.clear);
                  editor.clearEdgeEffects(clip.id, atStart: atStart);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [roomUs] on the sliders' steps.
  static int _maxFor(int roomUs) =>
      math.max(0, roomUs) ~/ fadeStepUs * fadeStepUs;
}

/// An effect of one end of the clip: a fade or a speed ramp, with a length.
class _Effect {
  const _Effect({
    required this.name,
    required this.valueUs,
    required this.maxUs,
    required this.defaultUs,
    required this.hint,
    required this.onChanged,
    required this.onCommit,
    this.speedStop,
    this.onSpeedChanged,
    this.onSpeedCommit,
  });

  final String name;
  final int valueUs;

  /// Longest length; below [fadeStepUs] the effect is not available.
  final int maxUs;
  final int defaultUs;

  /// Why the effect is not available.
  final String hint;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onCommit;

  /// For a speed effect: the stop of [speedStops] it reaches, with its
  /// callbacks while dragging and when released.
  final int? speedStop;
  final ValueChanged<int>? onSpeedChanged;
  final ValueChanged<int>? onSpeedCommit;

  bool get on => valueUs > 0;
  bool get available => maxUs >= fadeStepUs;
}

/// The selectable effect tiles of one edge ("Ninguno" and each effect) and,
/// for every selected effect, its length.
class _EdgeEffects extends StatelessWidget {
  const _EdgeEffects({super.key, required this.effects, required this.onClear});

  final List<_Effect> effects;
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
            _EffectTile(
              label: 'Ninguno',
              selected: effects.every((effect) => !effect.on),
              onTap: onClear,
            ),
            for (final effect in effects)
              _EffectTile(
                label: effect.name,
                selected: effect.on,
                onTap: effect.available
                    ? () => effect.onCommit(
                        math.min(effect.defaultUs, effect.maxUs),
                      )
                    : null,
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

  final _Effect effect;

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
        SizedBox(
          width: 48,
          child: Text(
            formatSpeed(speedStops[stop]),
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// The length slider of a selected effect.
class _LengthSlider extends StatelessWidget {
  const _LengthSlider({required this.effect});

  final _Effect effect;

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
              label: _seconds(effect.valueUs),
              onChanged: (value) => effect.onChanged(value.round()),
              onChangeEnd: (value) => effect.onCommit(value.round()),
            ),
          ),
          SizedBox(
            width: 48,
            child: Text(
              _seconds(effect.valueUs),
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "0,5 s".
  static String _seconds(int us) =>
      '${(us / 1e6).toStringAsFixed(1).replaceAll('.', ',')} s';
}

/// A square effect choice with its name in the middle; disabled without
/// [onTap].
class _EffectTile extends StatelessWidget {
  const _EffectTile({required this.label, required this.selected, this.onTap});

  static const _sizePx = 76.0;

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: colors.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.primary : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: painting.Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: _sizePx,
            child: Center(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: enabled
                      ? (selected ? colors.primary : colors.onSurface)
                      : colors.onSurface.withValues(alpha: 0.38),
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
