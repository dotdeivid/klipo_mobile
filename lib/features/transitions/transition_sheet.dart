import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time/time_format.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/choice_tile.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/live_preview_draft.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';

/// Lets the user choose the transition from clip [clipId] into the next one
/// and how long it lasts. Every change is applied at once.
Future<void> showTransitionSheet(
  BuildContext context,
  WidgetRef ref,
  String clipId,
) {
  return showEditorPanel<void>(
    context,
    id: ('transition', clipId),
    builder: (context) => _TransitionSheet(clipId: clipId),
  );
}

/// The transitions on offer, with their names.
const _types = [
  (TransitionType.fadeBlack, 'Fade to black'),
  (TransitionType.zoom, 'Zoom'),
  (TransitionType.zoomOut, 'Zoom out'),
  (TransitionType.blur, 'Blur'),
];

/// Step of the duration slider.
const _stepUs = 100000;

class _TransitionSheet extends ConsumerStatefulWidget {
  const _TransitionSheet({required this.clipId});

  final String clipId;

  @override
  ConsumerState<_TransitionSheet> createState() => _TransitionSheetState();
}

class _TransitionSheetState extends ConsumerState<_TransitionSheet>
    with LivePreviewDraft<_TransitionSheet, int> {
  // Read eagerly: the deferred restore after dispose cannot touch `ref`.
  late final PlaybackController _playback;

  @override
  void initState() {
    super.initState();
    _playback = ref.read(playbackProvider.notifier);
  }

  /// Previews the transition of the clip with [durationUs].
  @override
  void preview(int durationUs) {
    final project = ref.read(editorProvider).project;
    final transition = project.findVisual(widget.clipId)?.transition;
    if (transition == null) return;
    _playback.previewProject(
      project.setTransition(
        widget.clipId,
        transition.copyWith(durationUs: durationUs),
      ),
    );
  }

  @override
  void restore() => _playback.restorePreview();

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final index = project.indexOfClip(widget.clipId);
    if (index < 0) return const SizedBox.shrink();
    final transition = project.clips[index].transition;
    final limitUs = project.transitionLimitAt(index) ~/ _stepUs * _stepUs;
    final editor = ref.read(editorProvider.notifier);
    final durationUs = draft ?? transition?.durationUs ?? 0;

    return SheetScaffold(
      title: 'Transición',
      headerGap: 12,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ChoiceTile(
              label: 'Ninguna',
              selected: transition == null,
              onTap: () =>
                  commit(() => editor.clips.setTransition(widget.clipId, null)),
            ),
            for (final (type, label) in _types)
              ChoiceTile(
                label: label,
                selected: transition?.type == type,
                onTap: limitUs < minTransitionUs
                    ? null
                    : () => editor.clips.setTransition(
                        widget.clipId,
                        ClipTransition(
                          type: type,
                          durationUs:
                              transition?.durationUs ?? _defaultFor(limitUs),
                        ),
                      ),
              ),
          ],
        ),
        if (limitUs < minTransitionUs)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'No hay lugar: los clips son cortos o sus otras transiciones lo ocupan',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (transition != null && limitUs > minTransitionUs) ...[
          const SizedBox(height: 12),
          Text('Duración', style: Theme.of(context).textTheme.labelMedium),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: durationUs.clamp(minTransitionUs, limitUs).toDouble(),
                  min: minTransitionUs.toDouble(),
                  max: limitUs.toDouble(),
                  divisions: (limitUs - minTransitionUs) ~/ _stepUs,
                  label: formatSeconds(durationUs),
                  onChanged: (value) => update(value.round()),
                  onChangeEnd: (value) => commit(
                    () => editor.clips.setTransition(
                      widget.clipId,
                      transition.copyWith(durationUs: value.round()),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text(
                  formatSeconds(durationUs),
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// One second, or what fits.
  static int _defaultFor(int limitUs) => limitUs < 1000000 ? limitUs : 1000000;
}
