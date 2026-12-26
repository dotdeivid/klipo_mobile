import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/choice_tile.dart';
import '../../editor/presentation/widgets/editor_panel.dart';

/// Lets the user choose the transition from clip [clipId] into the next one
/// and how long it lasts. Every change is applied at once.
Future<void> showTransitionSheet(
  BuildContext context,
  WidgetRef ref,
  String clipId,
) {
  return showEditorPanel<void>(
    context,
    builder: (context) => _TransitionSheet(clipId: clipId),
  );
}

/// The transitions on offer, with their names.
const _types = [
  (TransitionType.fadeBlack, 'Fade to black'),
  (TransitionType.zoom, 'Zoom'),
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

class _TransitionSheetState extends ConsumerState<_TransitionSheet> {
  /// Duration shown while the slider is dragged; committed on release.
  int? _dragging;

  late final PlaybackController _playback = ref.read(playbackProvider.notifier);

  @override
  void dispose() {
    // Dismissed mid-drag: nothing was committed, so go back to the project.
    if (_dragging != null) _playback.restorePreview();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final index = project.indexOfClip(widget.clipId);
    if (index < 0) return const SizedBox.shrink();
    final transition = project.clips[index].transition;
    final limitUs = project.transitionLimitAt(index) ~/ _stepUs * _stepUs;
    final editor = ref.read(editorProvider.notifier);
    final durationUs = _dragging ?? transition?.durationUs ?? 0;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        // Full width, so the content hugs the left edge in every state.
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Transición',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  ChoiceTile(
                    label: 'Ninguna',
                    selected: transition == null,
                    onTap: () {
                      setState(() => _dragging = null);
                      editor.setTransition(widget.clipId, null);
                    },
                  ),
                  for (final (type, label) in _types)
                    ChoiceTile(
                      label: label,
                      selected: transition?.type == type,
                      onTap: limitUs < minTransitionUs
                          ? null
                          : () => editor.setTransition(
                              widget.clipId,
                              ClipTransition(
                                type: type,
                                durationUs:
                                    transition?.durationUs ??
                                    _defaultFor(limitUs),
                              ),
                            ),
                    ),
                ],
              ),
              if (limitUs < minTransitionUs)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Los clips son demasiado cortos',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (transition != null && limitUs > minTransitionUs) ...[
                const SizedBox(height: 12),
                Text(
                  'Duración',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: durationUs
                            .clamp(minTransitionUs, limitUs)
                            .toDouble(),
                        min: minTransitionUs.toDouble(),
                        max: limitUs.toDouble(),
                        divisions: (limitUs - minTransitionUs) ~/ _stepUs,
                        label: _seconds(durationUs),
                        onChanged: (value) {
                          setState(() => _dragging = value.round());
                          _playback.previewProject(
                            project.setTransition(
                              widget.clipId,
                              transition.copyWith(durationUs: value.round()),
                            ),
                          );
                        },
                        onChangeEnd: (value) {
                          setState(() => _dragging = null);
                          editor.setTransition(
                            widget.clipId,
                            transition.copyWith(durationUs: value.round()),
                          );
                        },
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      child: Text(
                        _seconds(durationUs),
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
          ),
        ),
      ),
    );
  }

  /// One second, or what fits.
  static int _defaultFor(int limitUs) => limitUs < 1000000 ? limitUs : 1000000;

  /// "0,5 s".
  static String _seconds(int us) =>
      '${(us / 1e6).toStringAsFixed(1).replaceAll('.', ',')} s';
}
