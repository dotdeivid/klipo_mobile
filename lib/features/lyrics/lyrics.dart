// Optional feature module: animated lyrics over the video.
//
// For now it only offers, in development builds, a sample to try the lyrics
// overlay; the "Animación" panel with the lrclib search comes later.
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/overlay.dart';
import 'sample_lrc.dart';

final lyricsFeature = KlipoFeature(
  id: 'lyrics',
  editorTools: [
    if (kDebugMode)
      EditorTool(
        id: 'sample_lyrics',
        icon: Icons.lyrics_outlined,
        label: 'Letra (dev)',
        placements: const {EditorContext.idle: 35},
        onPressed: (context, ref, _) => addSampleLyrics(ref),
      ),
  ],
);

/// Adds the sample lyrics at the playhead, lasting until their last line
/// ends.
Future<void> addSampleLyrics(WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  final content = LyricsContent(lrc: sampleLrc);
  final lastStartUs = content.lines.isEmpty ? 0 : content.lines.last.startUs;
  ref
      .read(editorProvider.notifier)
      .addOverlay(
        content,
        startUs: ref.read(playbackPositionProvider),
        durationUs: lastStartUs + 2000000,
      );
}
