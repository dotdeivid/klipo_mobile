import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/klipo_colors.dart';
import 'gallery_providers.dart';
import 'gallery_repository.dart';

class GalleryThumbnail extends ConsumerStatefulWidget {
  const GalleryThumbnail({super.key, required this.uri});

  final String uri;

  @override
  ConsumerState<GalleryThumbnail> createState() => GalleryThumbnailState();
}

class GalleryThumbnailState extends ConsumerState<GalleryThumbnail> {
  late final GalleryRepository _repository = ref.read(
    galleryRepositoryProvider,
  );
  late Future<Uint8List?> _bytes = _repository.thumbnail(widget.uri);

  @override
  void didUpdateWidget(GalleryThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri) {
      _repository.cancelThumbnail(oldWidget.uri);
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

class GalleryBadge extends StatelessWidget {
  const GalleryBadge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = KlipoColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.mediaChip,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(
          text,
          style: TextStyle(color: colors.onMedia, fontSize: 11),
        ),
      ),
    );
  }
}

class GallerySelectionMark extends StatelessWidget {
  const GallerySelectionMark(this.number, {super.key});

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
