import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/memory/memory_pressure.dart';
import 'gallery_repository.dart';
import 'generated/gallery_api.g.dart';

const _pageSize = 120;

/// Auto-disposed: the thumbnail cache goes when the gallery closes (the screen
/// watches it while open).
final galleryRepositoryProvider = Provider.autoDispose<GalleryRepository>((
  ref,
) {
  final repository = NativeGalleryRepository();
  ref.onDispose(
    ref.watch(memoryPressureProvider).listen(repository.clearCache),
  );
  return repository;
});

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
            ? _FolderList(
                folders: _folders,
                onOpen: (f) => setState(() => _folder = f),
                onRetry: () => setState(
                  () =>
                      _folders = ref.read(galleryRepositoryProvider).folders(),
                ),
              )
            : _FolderGrid(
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

class _FolderList extends ConsumerWidget {
  const _FolderList({
    required this.folders,
    required this.onOpen,
    required this.onRetry,
  });

  final Future<List<GalleryFolderMessage>> folders;
  final void Function(GalleryFolderMessage) onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder(
      future: folders,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: onRetry,
              child: const Text('No se pudo leer la galería. Reintentar'),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (data.isEmpty) {
          return const Center(child: Text('No hay videos ni fotos'));
        }
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            childAspectRatio: 0.83,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: data.length,
          itemBuilder: (context, index) {
            final folder = data[index];
            return _AlbumTile(folder: folder, onTap: () => onOpen(folder));
          },
        );
      },
    );
  }
}

/// An album as a tile: the cover fills it and the name and count sit over a
/// dark gradient at the bottom, like the system gallery's album grid.
class _AlbumTile extends StatelessWidget {
  const _AlbumTile({required this.folder, required this.onTap});

  final GalleryFolderMessage folder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Thumbnail(uri: folder.coverUri),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      albumName(folder.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '${folder.count}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Spanish names for the standard Android folders and for one without a
/// name (empty); others keep their own.
String albumName(String folder) => switch (folder) {
  '' => 'Sin nombre',
  'Camera' => 'Cámara',
  'Screenshots' => 'Capturas de pantalla',
  'Videocaptures' || 'Screen recordings' => 'Capturas de video',
  'Download' => 'Descargas',
  _ => folder,
};

class _FolderGrid extends ConsumerStatefulWidget {
  const _FolderGrid({
    super.key,
    required this.folder,
    required this.selected,
    required this.showOrder,
    required this.onTap,
  });

  final GalleryFolderMessage folder;
  final ValueNotifier<List<String>> selected;
  final bool showOrder;
  final void Function(String uri) onTap;

  @override
  ConsumerState<_FolderGrid> createState() => _FolderGridState();
}

class _FolderGridState extends ConsumerState<_FolderGrid> {
  final _items = <GalleryItemMessage>[];
  var _loading = false;
  var _done = false;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  /// Pagination never starts inside build: it waits for the frame to end.
  void _loadMoreAfterBuild() {
    if (_loading || _done) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadMore();
    });
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    _loading = true;
    try {
      final page = await ref
          .read(galleryRepositoryProvider)
          .items(widget.folder.id, offset: _items.length, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items.addAll(page);
        _done = page.length < _pageSize;
      });
    } on Object {
      if (mounted) setState(() => _done = true);
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && !_done) {
      return const Center(child: CircularProgressIndicator());
    }
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 160,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: _items.length,
      itemBuilder: (context, index) {
        if (index >= _items.length - 30) _loadMoreAfterBuild();
        final item = _items[index];
        return GestureDetector(
          onTap: () => widget.onTap(item.uri),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Thumbnail(uri: item.uri),
              if (item.isVideo)
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: _Badge(_duration(item.durationMs)),
                ),
              if (widget.showOrder)
                ValueListenableBuilder(
                  valueListenable: widget.selected,
                  builder: (context, selected, _) {
                    final order = selected.indexOf(item.uri);
                    return order < 0
                        ? const SizedBox.shrink()
                        : _SelectionMark(order + 1);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  static String _duration(int ms) {
    final seconds = (ms / 1000).round();
    final minutes = seconds ~/ 60;
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$rest';
  }
}

class _Thumbnail extends ConsumerStatefulWidget {
  const _Thumbnail({required this.uri});

  final String uri;

  @override
  ConsumerState<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends ConsumerState<_Thumbnail> {
  late final GalleryRepository _repository = ref.read(
    galleryRepositoryProvider,
  );
  late Future<Uint8List?> _bytes = _repository.thumbnail(widget.uri);

  @override
  void didUpdateWidget(_Thumbnail old) {
    super.didUpdateWidget(old);
    if (old.uri != widget.uri) {
      _repository.cancelThumbnail(old.uri);
      _bytes = _repository.thumbnail(widget.uri);
    }
  }

  @override
  void dispose() {
    _repository.cancelThumbnail(widget.uri);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
    );
    return FutureBuilder(
      future: _bytes,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return placeholder;
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 11),
      ),
    ),
  );
}

class _SelectionMark extends StatelessWidget {
  const _SelectionMark(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.35),
        border: Border.all(color: scheme.primary, width: 3),
      ),
      child: Align(
        alignment: Alignment.topRight,
        child: Container(
          margin: const EdgeInsets.all(4),
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primary,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: TextStyle(
              color: scheme.onPrimary,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}
