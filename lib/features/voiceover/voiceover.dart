// Optional feature module: record the microphone while the video plays and add it as an audio clip (an extra option of the Audio panel).
//
// The core only knows the `AudioSourceOption` contribution (lib/core/features/).
// To remove this module: delete this folder, pigeons/voiceover_api.dart, the
// Kotlin package com.klipo.klipo_mobile.voiceover, the RECORD_AUDIO permission
// and the MainActivity entries, and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=voiceover.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'voiceover_panel.dart';

final voiceoverFeature = KlipoFeature(
  id: 'voiceover',
  audioSources: [
    AudioSourceOption(
      id: 'voiceover',
      order: 10,
      icon: Icons.mic_none,
      title: 'Voz en off',
      subtitle: 'Grabá con el micrófono mientras se reproduce el video',
      onSelected: (context, ref) async => showVoiceoverPanel(context, ref),
    ),
  ],
);
