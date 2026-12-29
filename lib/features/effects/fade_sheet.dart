import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';
import 'edge_effects_tab.dart';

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

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exists = ref.watch(
      editorProvider.select((s) => s.project.findClip(widget.clipId) != null),
    );
    if (!exists) return const SizedBox.shrink();

    return SheetScaffold(
      scrollable: true,
      children: [
        TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Inicio'),
            Tab(text: 'Final'),
          ],
        ),
        const SizedBox(height: 16),
        EdgeEffectsTab(
          // Keeps the sliders' drag state apart per tab.
          key: ValueKey(_tabs.index == 0),
          clipId: widget.clipId,
          atStart: _tabs.index == 0,
        ),
      ],
    );
  }
}
