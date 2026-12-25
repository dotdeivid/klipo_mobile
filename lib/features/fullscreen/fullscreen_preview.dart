import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/feature_registry.dart';
import '../../core/time/time_format.dart';
import '../../editor/application/canvas_gesture_controller.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/presentation/widgets/overlay_layer.dart';
import '../../editor/presentation/widgets/preview_view.dart';

/// Pushes the fullscreen preview over the editor. The route is created
/// inside the editor's provider scope, so it shares its state.
Future<void> openFullscreenPreview(BuildContext context) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      pageBuilder: (_, _, _) => const FullscreenPreview(),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// The preview alone on black, without editing gestures, with a bar to play,
/// seek and exit.
class FullscreenPreview extends ConsumerStatefulWidget {
  const FullscreenPreview({super.key});

  @override
  ConsumerState<FullscreenPreview> createState() => _FullscreenPreviewState();
}

class _FullscreenPreviewState extends ConsumerState<FullscreenPreview> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textureId = ref.watch(playbackProvider.select((s) => s.textureId));
    final geometry = ref.watch(playbackProvider.select((s) => s.geometry));
    final aspectRatio = ref.watch(
      editorProvider.select((s) => s.project.canvasAspectRatio),
    );
    final transform = ref.watch(shownTransformProvider);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: textureId == null || geometry == null
                    ? const SizedBox.shrink()
                    : AspectRatio(
                        aspectRatio: aspectRatio,
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final size = box.biggest;
                            return ClipRect(
                              child: ColoredBox(
                                color: Colors.black,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    PreviewVideo(
                                      textureId: textureId,
                                      geometry: geometry,
                                      transform: transform,
                                      canvas: size,
                                    ),
                                    IgnorePointer(
                                      child: OverlayLayer(canvas: size),
                                    ),
                                    for (final layer
                                        in ref
                                            .watch(featureRegistryProvider)
                                            .previewLayers)
                                      IgnorePointer(
                                        child: layer.builder(
                                          context,
                                          ref,
                                          size,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ),
            const _FullscreenBar(),
          ],
        ),
      ),
    );
  }
}

class _FullscreenBar extends ConsumerStatefulWidget {
  const _FullscreenBar();

  @override
  ConsumerState<_FullscreenBar> createState() => _FullscreenBarState();
}

class _FullscreenBarState extends ConsumerState<_FullscreenBar> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final isPlaying = ref.watch(playbackProvider.select((s) => s.isPlaying));
    final positionUs = ref.watch(playbackPositionProvider);
    final durationUs = ref.watch(
      editorProvider.select((s) => s.project.durationUs),
    );
    final shownUs = math.min(positionUs, durationUs);
    const figures = TextStyle(
      color: Colors.white,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final playback = ref.read(playbackProvider.notifier);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            iconSize: 32,
            color: Colors.white,
            tooltip: isPlaying ? 'Pausa' : 'Reproducir',
            onPressed: playback.togglePlay,
            icon: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
          Text(formatTimecode(shownUs), style: figures),
          Expanded(
            child: Slider(
              value: durationUs <= 0 ? 0 : shownUs / durationUs,
              onChangeStart: durationUs <= 0
                  ? null
                  : (_) {
                      _dragging = true;
                      playback.beginScrub();
                    },
              onChanged: durationUs <= 0
                  ? null
                  : (v) => playback.scrubTo((v * durationUs).round()),
              onChangeEnd: (_) {
                if (_dragging) playback.endScrub();
                _dragging = false;
              },
            ),
          ),
          Text(formatTimecode(durationUs), style: figures),
          IconButton(
            color: Colors.white,
            tooltip: 'Salir de pantalla completa',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.fullscreen_exit_rounded),
          ),
        ],
      ),
    );
  }
}
