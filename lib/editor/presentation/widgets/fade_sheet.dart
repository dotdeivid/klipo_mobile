import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../domain/clip.dart' show Clip;

import 'package:flutter/painting.dart' as painting;

import '../../domain/project_edits.dart';

/// Fade length used when a fade is turned on.
const defaultFadeUs = 500000;

/// Longest fade offered.
const maxFadeUs = 10 * 1000000;

/// Shortest fade, and the step of the sliders.
const fadeStepUs = 100000;

/// Lets the user fade clip or audio [clipId] in and out, with a length for
/// each. Fade in and fade out together never exceed the clip. The "Inicio"
/// tab holds the effects at the clip's start, "Final" those at its end.
Future<void> showFadeSheet(BuildContext context, WidgetRef ref, String clipId) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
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

  /// Length shown while the slider is dragged; committed when it is released.
  int? _dragging;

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
    final valueUs = _dragging ?? (atStart ? clip.fadeInUs : clip.fadeOutUs);
    final maxUs = _maxFor(
      clip,
      other: atStart ? clip.fadeOutUs : clip.fadeInUs,
    );
    final editor = ref.read(editorProvider.notifier);
    void commit(int value) {
      if (atStart) {
        editor.setFades(clip.id, fadeInUs: value);
      } else {
        editor.setFades(clip.id, fadeOutUs: value);
      }
      setState(() => _dragging = null);
    }

    return SafeArea(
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
            _FadeChoices(
              // Keeps the slider's drag state apart per tab.
              key: ValueKey(atStart),
              effectName: atStart ? 'Fade in' : 'Fade out',
              valueUs: valueUs,
              maxUs: maxUs,
              onChanged: (value) => setState(() => _dragging = value),
              onChangeEnd: commit,
            ),
          ],
        ),
      ),
    );
  }

  /// Longest this fade can be next to the [other] one, on the slider's steps.
  static int _maxFor(Clip clip, {required int other}) {
    final room = math.min(maxFadeUs, clip.durationUs - other);
    return room ~/ fadeStepUs * fadeStepUs;
  }
}

/// The selectable effect tiles of one edge ("Ninguno" or the fade) and, when
/// the fade is selected, its length.
class _FadeChoices extends StatelessWidget {
  const _FadeChoices({
    super.key,
    required this.effectName,
    required this.valueUs,
    required this.maxUs,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String effectName;
  final int valueUs;
  final int maxUs;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final on = valueUs > 0;
    final canFade = maxUs >= fadeStepUs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _EffectTile(
              label: 'Ninguno',
              selected: !on,
              onTap: () => onChangeEnd(0),
            ),
            const SizedBox(width: 12),
            _EffectTile(
              label: effectName,
              selected: on,
              onTap: canFade
                  ? () => onChangeEnd(math.min(defaultFadeUs, maxUs))
                  : null,
            ),
          ],
        ),
        if (!canFade)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'El clip es demasiado corto',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (on && maxUs > fadeStepUs)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Slider(
                    value: valueUs.clamp(fadeStepUs, maxUs).toDouble(),
                    min: fadeStepUs.toDouble(),
                    max: maxUs.toDouble(),
                    divisions: (maxUs - fadeStepUs) ~/ fadeStepUs,
                    label: _seconds(valueUs),
                    onChanged: (value) => onChanged(value.round()),
                    onChangeEnd: (value) => onChangeEnd(value.round()),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    _seconds(valueUs),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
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
