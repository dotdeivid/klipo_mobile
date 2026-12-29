import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery_paging_controller.dart';
import 'gallery_providers.dart';
import 'gallery_tiles.dart';
import 'generated/gallery_api.g.dart';

/// The videos and photos of [folder], read a page at a time while scrolling.
class GalleryFolderGrid extends ConsumerStatefulWidget {
  const GalleryFolderGrid({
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
  ConsumerState<GalleryFolderGrid> createState() => _GalleryFolderGridState();
}

class _GalleryFolderGridState extends ConsumerState<GalleryFolderGrid> {
  late final GalleryPagingController _paging = GalleryPagingController(
    ref.read(galleryRepositoryProvider),
    widget.folder.id,
  );

  @override
  void initState() {
    super.initState();
    _paging.loadMore();
  }

  @override
  void dispose() {
    _paging.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _paging,
      builder: (context, _) {
        final items = _paging.items;
        if (items.isEmpty && !_paging.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return GridView.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 160,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            if (index >= items.length - 30) _paging.loadMoreAfterBuild();
            final item = items[index];
            return GestureDetector(
              onTap: () => widget.onTap(item.uri),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GalleryThumbnail(uri: item.uri),
                  if (item.isVideo)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: GalleryBadge(_duration(item.durationMs)),
                    ),
                  if (widget.showOrder)
                    ValueListenableBuilder(
                      valueListenable: widget.selected,
                      builder: (context, selected, _) {
                        final order = selected.indexOf(item.uri);
                        return order < 0
                            ? const SizedBox.shrink()
                            : GallerySelectionMark(order + 1);
                      },
                    ),
                ],
              ),
            );
          },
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
