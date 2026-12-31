import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../../editor/application/thumbnail_loader.dart';
import '../../../projects/application/projects_controller.dart';
import '../../../projects/domain/saved_project.dart';

/// Saved projects, newest first. Tapping one opens it; a long press starts
/// selecting: then taps pick projects to delete together. Shows nothing
/// while there are none.
class ProjectsRow extends ConsumerStatefulWidget {
  const ProjectsRow({super.key, required this.onOpen});

  final void Function(SavedProject saved) onOpen;

  @override
  ConsumerState<ProjectsRow> createState() => _ProjectsRowState();
}

class _ProjectsRowState extends ConsumerState<ProjectsRow> {
  /// Ids of the projects picked; empty when not selecting.
  Set<String> _selected = const {};

  bool get _selecting => _selected.isNotEmpty;

  void _toggle(String id) => setState(() {
    _selected = _selected.contains(id)
        ? ({..._selected}..remove(id))
        : {..._selected, id};
  });

  void _clear() => setState(() => _selected = const {});

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(projectsProvider).value ?? const [];
    if (projects.isEmpty) return const SizedBox.shrink();
    // Projects deleted elsewhere drop out of the selection.
    final ids = {for (final saved in projects) saved.id};
    final selected = _selected.intersection(ids);
    return PopScope(
      // Back leaves the selection first.
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clear();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SizedBox(
              height: 40,
              child: selected.isEmpty
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Proyectos',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    )
                  : _SelectionBar(
                      count: selected.length,
                      onCancel: _clear,
                      onDelete: () => _confirmDelete(selected),
                    ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: _ProjectCard.height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              itemCount: projects.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final saved = projects[index];
                return _ProjectCard(
                  key: ValueKey(saved.id),
                  saved: saved,
                  selected: selected.contains(saved.id),
                  onTap: _selecting
                      ? () => _toggle(saved.id)
                      : () => widget.onOpen(saved),
                  onLongPress: () => _toggle(saved.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(Set<String> ids) async {
    final one = ids.length == 1;
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          one ? '¿Eliminar el proyecto?' : '¿Eliminar ${ids.length} proyectos?',
        ),
        content: const Text('Los videos originales no se borran.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (delete != true || !mounted) return;
    _clear();
    await ref.read(projectsProvider.notifier).delete(ids);
  }
}

/// How many projects are picked, with the way out and the delete action.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.onCancel,
    required this.onDelete,
  });

  final int count;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: onCancel,
          tooltip: 'Cancelar',
          icon: const Icon(Icons.close),
        ),
        const SizedBox(width: 4),
        Text(
          count == 1 ? '1 seleccionado' : '$count seleccionados',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Spacer(),
        FilledButton.tonalIcon(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Eliminar'),
        ),
      ],
    );
  }
}

class _ProjectCard extends ConsumerWidget {
  const _ProjectCard({
    super.key,
    required this.saved,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  static const _coverHeight = 140.0;
  static const height = _coverHeight + 52;

  final SavedProject saved;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = saved.project;
    final aspect = project.canvasAspectRatio.clamp(0.5, 2.0);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    return SizedBox(
      width: _coverHeight * aspect,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: _coverHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: Colors.black,
                      child: _Cover(saved: saved),
                    ),
                    if (selected) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.25,
                          ),
                          border: Border.all(
                            color: theme.colorScheme.primary,
                            width: 3,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Icon(
                          Icons.check_circle,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              formatTimecode(project.durationUs.us),
              style: textTheme.labelLarge,
            ),
            Text(_shortDate(saved.updatedAt), style: textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Day and month in Spanish, like `24 dic`; the year only when it is not
/// the current one.
String _shortDate(DateTime time) {
  final local = time.toLocal();
  final dayMonth = '${local.day} ${_months[local.month - 1]}';
  return local.year == DateTime.now().year
      ? dayMonth
      : '$dayMonth ${local.year}';
}

/// First frame of the project, fitted in its black canvas.
class _Cover extends ConsumerStatefulWidget {
  const _Cover({required this.saved});

  final SavedProject saved;

  @override
  ConsumerState<_Cover> createState() => _CoverState();
}

class _CoverState extends ConsumerState<_Cover> {
  ThumbnailRequest? _request;
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Cover old) {
    super.didUpdateWidget(old);
    final clip = widget.saved.project.clips.first;
    final oldClip = old.saved.project.clips.first;
    if (clip.sourceUri != oldClip.sourceUri ||
        clip.startUs != oldClip.startUs) {
      _load();
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  void _load() {
    _request?.cancel();
    final clip = widget.saved.project.clips.first;
    final request = ref
        .read(thumbnailLoaderProvider)
        .load(
          uri: clip.sourceUri,
          timeUs: clip.startUs.us,
          minShortEdgePx: 240,
          exact: false,
        );
    _request = request;
    request.bytes.then((bytes) {
      if (mounted && identical(_request, request)) {
        setState(() => _bytes = bytes);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.expand();
    return Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true);
  }
}
