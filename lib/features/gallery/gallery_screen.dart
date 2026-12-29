import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery_folder_list.dart';
import 'gallery_grid.dart';
import 'gallery_providers.dart';
import 'generated/gallery_api.g.dart';

export 'gallery_providers.dart';

/// Full-screen gallery: every device folder in one list; a folder opens a
/// grid of its videos and photos. Pops with the chosen URIs in the order
/// chosen (null when the user leaves without choosing).
class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key, required this.multiple});

  final bool multiple;

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  final _selected = ValueNotifier<List<String>>([]);
  late Future<List<GalleryFolderMessage>> _folders = ref
      .read(galleryRepositoryProvider)
      .folders();
  GalleryFolderMessage? _folder;

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  void _toggle(String uri) {
    final next = [..._selected.value];
    next.contains(uri) ? next.remove(uri) : next.add(uri);
    _selected.value = next;
  }

  void _tapItem(String uri) {
    if (widget.multiple) return _toggle(uri);
    Navigator.of(context).pop([uri]);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      galleryRepositoryProvider,
    ); // keeps the thumbnail cache while open
    final folder = _folder;
    return PopScope(
      canPop: folder == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _folder = null);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            folder == null ? 'Todos los álbumes' : albumName(folder.name),
          ),
          actions: [
            if (widget.multiple)
              ValueListenableBuilder(
                valueListenable: _selected,
                builder: (context, selected, _) => TextButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(selected),
                  child: Text(
                    selected.isEmpty ? 'Listo' : 'Listo (${selected.length})',
                  ),
                ),
              ),
          ],
        ),
        body: folder == null
            ? GalleryFolderList(
                folders: _folders,
                onOpen: (f) => setState(() => _folder = f),
                onRetry: () => setState(
                  () =>
                      _folders = ref.read(galleryRepositoryProvider).folders(),
                ),
              )
            : GalleryFolderGrid(
                key: ValueKey(folder.id),
                folder: folder,
                selected: _selected,
                showOrder: widget.multiple,
                onTap: _tapItem,
              ),
      ),
    );
  }
}
