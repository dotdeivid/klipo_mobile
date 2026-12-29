import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../app/spacing.dart';
import '../../core/cache/cache_providers.dart';
import '../../core/features/ui/feature_registry.dart';
import '../../export/presentation/export_dialog.dart';
import '../../settings/application/editor_layout_controller.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import '../application/reorder_controller.dart';
import 'editor_actions.dart';
import 'timeline/timeline_view.dart';
import 'widgets/edit_section.dart';
import 'widgets/edit_toolbar.dart';
import 'widgets/editor_panel.dart';
import 'widgets/preview_view.dart';
import 'widgets/transport_bar.dart';

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key});

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Stop playback and save when the app leaves the foreground.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        ref.read(playbackProvider.notifier).pause();
        _save();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _save() {
    // The app-wide messenger outlives this screen when going back.
    final messenger = ScaffoldMessenger.of(context);
    ref.read(editorProvider.notifier).saveIfChanged().catchError((Object _) {
      messenger.showSnackBar(editorSnackBar('No se pudo guardar el proyecto'));
    });
  }

  /// Pauses, confirms leaving out what runs past the video's end, and opens
  /// the export dialog.
  Future<void> _requestExport() async {
    ref.read(playbackProvider.notifier).pause();
    final project = ref.read(editorProvider).project;
    if (project.hasContentPastVideo && !await _confirmContentCut(context)) {
      return;
    }
    if (!mounted) return;
    showExportDialog(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackProvider.select((state) => state.failure), (_, failure) {
      if (failure == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(editorSnackBar(failureMessage(failure)));
    });

    // Keeps the layout caches for as long as the editor is open.
    ref.watch(cacheScopeProvider);
    final size = MediaQuery.sizeOf(context);
    // A tablet held sideways: room for the tools beside the video.
    final wide =
        size.shortestSide >= Breakpoints.tablet && size.width > size.height;
    // Whoever restores the setting (the layout switch) turns this layout on.
    final side = ref.watch(editorSideLayoutProvider);
    final appBarActions = [
      for (final action
          in ref.watch(featureRegistryProvider).editorAppBarActions)
        ?action.builder(context, ref, wide),
    ];
    // Read above the Scaffold, which hides the keyboard from its body.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;

    return PopScope(
      // Going back to home saves the project.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _save();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          // Features may put tools here (e.g. the tablet layout switch).
          title: appBarActions.isEmpty
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: appBarActions),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                // Waits while a clip is trimmed or being moved.
                onPressed:
                    ref.watch(reorderingProvider) ||
                        ref.watch(editorProvider.select((s) => s.trim != null))
                    ? null
                    : _requestExport,
                child: const Text('Exportar'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: wide && side
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Expanded(
                      child: Column(
                        children: [
                          Expanded(child: PreviewView()),
                          TransportBar(),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: EditSection(
                              child: Column(
                                children: [
                                  const Expanded(child: EditorSidePanel()),
                                  // While typing, the panel takes the whole
                                  // column.
                                  Visibility(
                                    visible: !typing,
                                    maintainState: true,
                                    child: const TimelineView(),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // On the background, like the preview: the three
                          // sections alternate.
                          Visibility(
                            visible: !typing,
                            maintainState: true,
                            child: const EditToolbar(),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : const Column(
                  children: [
                    Expanded(child: PreviewView()),
                    TransportBar(),
                    EditSection(child: TimelineView()),
                    // On the background, like the preview: the three
                    // sections alternate.
                    EditToolbar(),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Warns that what runs past the video's end is left out of the export;
/// true to export anyway.
Future<bool> _confirmContentCut(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recursos fuera del timeline'),
        content: const Text(
          'Los elementos fuera del timeline no '
          'saldrán en el resultado final al exportar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continuar'),
          ),
        ],
      ),
    ) ??
    false;
