import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/ui/feature_registry.dart';
import '../../../core/time/time_format.dart';
import '../../application/editor_controller.dart';
import '../../domain/project.dart';
import 'editor_panel.dart';
import 'sheet_scaffold.dart';

/// Lets the user pick an element with sound (an audio or a video clip) and a
/// text that can follow one (lyrics, captions), then moves the text over the
/// element and locks it to it. [soundId] and [overlayId] start picked when
/// given.
Future<void> showSyncPanel(
  BuildContext context, {
  String? soundId,
  String? overlayId,
}) => showEditorPanel<void>(
  context,
  builder: (context) => _SyncPanel(soundId: soundId, overlayId: overlayId),
);

/// The elements of [project] a text can follow, named by their place in
/// their row and where they start.
List<(String, String)> syncSoundsOf(Project project) => [
  for (final (index, clip) in project.clips.indexed)
    if (!clip.isImage)
      (
        clip.id,
        'Clip ${index + 1} · ${formatTimecode(project.clipStartUs(index).us)}',
      ),
  for (final (index, audio) in project.audios.indexed)
    (
      audio.id,
      '${audio.name ?? 'Audio ${index + 1}'}'
          ' · ${formatTimecode(audio.timelineStartUs.us)}',
    ),
];

class _SyncPanel extends ConsumerStatefulWidget {
  const _SyncPanel({this.soundId, this.overlayId});

  final String? soundId;
  final String? overlayId;

  @override
  ConsumerState<_SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends ConsumerState<_SyncPanel> {
  late String? _soundId = widget.soundId;
  late String? _overlayId = widget.overlayId;

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final kinds = ref.watch(featureRegistryProvider).overlayKinds;
    final sounds = syncSoundsOf(project);
    final texts = [
      for (final overlay in project.overlays)
        if (overlay.content.canLinkAudio)
          (
            overlay.id,
            '${kinds.of(overlay.content)?.labelOf(overlay.content) ?? 'Texto'}'
                ' · ${formatTimecode(overlay.startUs.us)}',
          ),
    ];
    // A picked one that is gone (deleted meanwhile) is no longer picked.
    final soundId = sounds.any((s) => s.$1 == _soundId) ? _soundId : null;
    final overlayId = texts.any((t) => t.$1 == _overlayId) ? _overlayId : null;
    return SheetScaffold(
      title: 'Sincronizar',
      headerGap: 16,
      children: [
        _Picker(
          label: 'Elemento con música',
          value: soundId,
          options: sounds,
          onChanged: (id) => setState(() => _soundId = id),
        ),
        const SizedBox(height: 16),
        _Picker(
          label: 'Texto',
          value: overlayId,
          options: texts,
          onChanged: (id) => setState(() => _overlayId = id),
        ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            icon: const Icon(Icons.sync),
            label: const Text('Sincronizar'),
            onPressed: soundId == null || overlayId == null
                ? null
                : () {
                    ref
                        .read(editorProvider.notifier)
                        .overlays
                        .syncTo(overlayId, soundId);
                    Navigator.of(context).maybePop();
                  },
          ),
        ),
      ],
    );
  }
}

/// A labelled choice among [options] (id, name).
class _Picker extends StatelessWidget {
  const _Picker({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<(String, String)> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownMenu<String>(
    key: ValueKey(value),
    label: Text(label),
    initialSelection: value,
    expandedInsets: EdgeInsets.zero,
    requestFocusOnTap: false,
    onSelected: onChanged,
    dropdownMenuEntries: [
      for (final (id, name) in options)
        DropdownMenuEntry(value: id, label: name),
    ],
  );
}
