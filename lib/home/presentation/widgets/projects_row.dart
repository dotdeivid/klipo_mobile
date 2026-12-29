import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../../editor/application/thumbnail_loader.dart';
import '../../../projects/application/projects_controller.dart';
import '../../../projects/domain/saved_project.dart';

/// Saved projects, newest first. Tapping one opens it; a long press offers
/// to delete it. Shows nothing while there are none.
class ProjectsRow extends ConsumerWidget {
  const ProjectsRow({super.key, required this.onOpen});

  final void Function(SavedProject saved) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider).value ?? const [];
    if (projects.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            'Proyectos',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: _ProjectCard.height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            itemCount: projects.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (context, index) => _ProjectCard(
              key: ValueKey(projects[index].id),
              saved: projects[index],
              onOpen: onOpen,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProjectCard extends ConsumerWidget {
  const _ProjectCard({super.key, required this.saved, required this.onOpen});

  static const _coverHeight = 140.0;
  static const height = _coverHeight + 52;

  final SavedProject saved;
  final void Function(SavedProject saved) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = saved.project;
    final aspect = project.canvasAspectRatio.clamp(0.5, 2.0);
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: _coverHeight * aspect,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onOpen(saved),
        onLongPress: () => _confirmDelete(context, ref),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: _coverHeight,
                width: double.infinity,
                child: ColoredBox(
                  color: Colors.black,
                  child: _Cover(saved: saved),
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

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar el proyecto?'),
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
    if (delete == true) {
      await ref.read(projectsProvider.notifier).delete(saved.id);
    }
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
