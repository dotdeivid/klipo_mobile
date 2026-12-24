import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/playback_controller.dart';

/// Shows the native player texture with the right aspect ratio and rotation.
class PreviewView extends ConsumerWidget {
  const PreviewView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textureId = ref.watch(playbackProvider.select((s) => s.textureId));
    final geometry = ref.watch(playbackProvider.select((s) => s.geometry));

    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: textureId == null || geometry == null
            ? const SizedBox.shrink()
            : AspectRatio(
                aspectRatio: geometry.aspectRatio,
                child: RotatedBox(
                  quarterTurns: geometry.quarterTurns,
                  child: Texture(textureId: textureId),
                ),
              ),
      ),
    );
  }
}
