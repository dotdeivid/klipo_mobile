import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/klipo_colors.dart';
import 'gallery_tiles.dart';
import 'generated/gallery_api.g.dart';

class GalleryFolderList extends ConsumerWidget {
  const GalleryFolderList({
    super.key,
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
    final colors = KlipoColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GalleryThumbnail(uri: folder.coverUri),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, colors.mediaScrim],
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
                        color: colors.onMedia,
                      ),
                    ),
                    Text(
                      '${folder.count}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onMediaMuted,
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
