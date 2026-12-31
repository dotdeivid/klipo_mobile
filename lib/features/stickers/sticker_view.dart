import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../overlays/loop_frame.dart';
import 'domain/sticker_content.dart';

/// The animation of [content] as it shows [elapsedUs] after its overlay
/// starts, looping: the frame follows the playback position (the export draws
/// the same one), it does not run free.
class StickerView extends StatefulWidget {
  const StickerView({
    required this.content,
    required this.elapsedUs,
    super.key,
  });

  final StickerContent content;
  final int elapsedUs;

  @override
  State<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends State<StickerView> {
  late Future<LottieComposition> _composition = _load();

  Future<LottieComposition> _load() => AssetLottie(widget.content.asset).load();

  @override
  void didUpdateWidget(StickerView old) {
    super.didUpdateWidget(old);
    // The asset only: a new loop offset (split, trim) needs no reload.
    if (old.content.asset != widget.content.asset) _composition = _load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<LottieComposition>(
    future: _composition,
    builder: (context, snapshot) {
      final composition = snapshot.data;
      if (composition == null) return const SizedBox.shrink();
      final frames = composition.durationFrames;
      final index = loopFrameIndex(
        elapsedUs: widget.elapsedUs,
        frames: frames,
        frameRate: composition.frameRate,
      );
      return RawLottie(
        composition: composition,
        progress: index / frames,
        fit: BoxFit.contain,
      );
    },
  );
}
