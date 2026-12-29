import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/editor_panel.dart';

/// Lets the user adjust the colors of clip [clipId], or of every clip when
/// null: five sliders, seen live while dragged and committed (one undo step)
/// when released.
Future<void> showAdjustSheet(
  BuildContext context,
  WidgetRef ref,
  String? clipId,
) {
  return showEditorPanel<void>(
    context,
    isScrollControlled: true,
    builder: (context) => _AdjustSheet(clipId: clipId),
  );
}

/// Sliders this close to the middle snap to 0.
const _detent = 4;

class _Slot {
  const _Slot(this.label, this.signed, this.read, this.write);

  final String label;
  final bool signed;
  final int Function(ClipAdjust) read;
  final ClipAdjust Function(ClipAdjust, int) write;
}

final _slots = [
  _Slot(
    'Brillo',
    true,
    (a) => a.brightness,
    (a, v) => a.copyWith(brightness: v),
  ),
  _Slot(
    'Contraste',
    true,
    (a) => a.contrast,
    (a, v) => a.copyWith(contrast: v),
  ),
  _Slot(
    'Saturación',
    true,
    (a) => a.saturation,
    (a, v) => a.copyWith(saturation: v),
  ),
  _Slot(
    'Temperatura',
    true,
    (a) => a.temperature,
    (a, v) => a.copyWith(temperature: v),
  ),
  _Slot('Viñeta', false, (a) => a.vignette, (a, v) => a.copyWith(vignette: v)),
];

class _AdjustSheet extends ConsumerStatefulWidget {
  const _AdjustSheet({required this.clipId});

  final String? clipId;

  @override
  ConsumerState<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends ConsumerState<_AdjustSheet> {
  /// Shown while a slider is dragged; committed when the finger lifts.
  ClipAdjust? _dragging;

  late final PlaybackController _playback = ref.read(playbackProvider.notifier);

  @override
  void dispose() {
    // Unmounted mid-drag (swipe-dismiss, rotation): the preview was never
    // committed, so go back to what the project has.
    if (_dragging != null) _playback.restoreAdjust();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clipId = widget.clipId;
    final adjusts = clipId == null
        ? {for (final c in project.clips) c.adjust}
        : {project.findVisual(clipId)?.adjust ?? ClipAdjust.neutral};
    // With every clip, the shared adjustments; clips that differ show none.
    final stored = adjusts.length == 1 ? adjusts.first : ClipAdjust.neutral;
    final shown = _dragging ?? stored;
    final editor = ref.read(editorProvider.notifier);

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    clipId == null ? 'Ajustes de todos los clips' : 'Ajustar',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  if (clipId != null && project.clips.length > 1)
                    TextButton(
                      onPressed: () => editor.setAdjust(null, stored),
                      child: const Text('Aplicar a todos'),
                    ),
                ],
              ),
              for (final slot in _slots)
                _AdjustSlider(
                  slot: slot,
                  value: slot.read(shown),
                  onChanged: (value) {
                    final next = slot.write(shown, value);
                    setState(() => _dragging = next);
                    // Seen while dragging; committed when released.
                    _playback.previewAdjust(clipId, next);
                  },
                  onChangeEnd: (value) {
                    editor.setAdjust(clipId, slot.write(shown, value));
                    setState(() => _dragging = null);
                  },
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: shown.isNeutral
                      ? null
                      : () {
                          editor.setAdjust(clipId, ClipAdjust.neutral);
                          setState(() => _dragging = null);
                        },
                  child: const Text('Restablecer'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdjustSlider extends StatelessWidget {
  const _AdjustSlider({
    required this.slot,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final _Slot slot;
  final int value;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  int _snap(double v) {
    final rounded = v.round();
    return slot.signed && rounded.abs() <= _detent ? 0 : rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Text(slot.label, style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              Text(
                '$value',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        Slider(
          value: value.toDouble(),
          min: slot.signed ? ClipAdjust.minValue.toDouble() : 0,
          max: ClipAdjust.maxValue.toDouble(),
          divisions: slot.signed ? 200 : 100,
          label: '$value',
          semanticFormatterCallback: (v) => '${slot.label} ${v.round()}',
          onChanged: (v) => onChanged(_snap(v)),
          onChangeEnd: (v) => onChangeEnd(_snap(v)),
        ),
      ],
    );
  }
}
