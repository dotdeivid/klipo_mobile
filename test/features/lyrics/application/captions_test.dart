import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/features/lyrics/application/captions.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/speech/asr_model_store.dart';
import 'package:klipo_mobile/speech/speech_recognizer.dart';

import '../../../helpers/clip_faker.dart';
import '../../../helpers/speech_fakes.dart';

const _said = [
  SpeechWord('hola', 1000000, 1400000),
  SpeechWord('a', 1500000, 1600000),
  SpeechWord('todos', 1700000, 2200000),
];

void main() {
  test('captions of a voice-over land locked to it, or not at all', () async {
    final voice = fakeAudio(
      id: 'voice',
      sourceUri: 'file:///voz.m4a',
      sourceDurationUs: 4000000,
      timelineStartUs: 2000000,
    );
    ProviderContainer start(
      FakeRecognizer recognizer, {
      bool offline = false,
      AudioClip? audio,
    }) {
      final container = ProviderContainer(
        overrides: [
          speechRecognizerProvider.overrideWithValue(recognizer),
          asrModelStoreProvider.overrideWithValue(
            FakeModelStore(offline: offline),
          ),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(editorProvider.notifier)
          .open(Project([fakeClip()]).copyWith(audios: [audio ?? voice]));
      return container;
    }

    // Heard: while it works the empty captions wait, marked; then they fill
    // in, over the audio and locked to it. One undo removes them.
    final gate = Completer<void>();
    final recognizer = FakeRecognizer(words: _said, gate: gate);
    final container = start(recognizer);
    final adding = container.read(captionsProvider.notifier).add(voice, 'es');
    await Future<void>.delayed(Duration.zero);
    expect(container.read(captionsProvider), {'voice'});
    gate.complete();
    expect(await adding, isNull);
    final overlay = container.read(editorProvider).project.overlays.single;
    final captions = overlay.content as LyricsContent;
    expect(recognizer.asked, [(language: 'es', vad: true)]);
    expect(recognizer.heardUris, ['file:///voz.m4a']);
    expect((overlay.startUs.us, overlay.durationUs.us), (2000000, 4000000));
    expect((captions.audioId, captions.lockedToAudio), ('voice', true));
    expect([for (final l in captions.lines) l.text], ['hola a todos', '']);
    expect(container.read(captionsProvider), isEmpty);
    container.read(editorProvider.notifier).undo();
    expect(container.read(editorProvider).project.overlays, isEmpty);

    // A text written while it works stays.
    final slow = Completer<void>();
    final typed = start(FakeRecognizer(words: _said, gate: slow));
    final pending = typed.read(captionsProvider.notifier).add(voice, 'es');
    await Future<void>.delayed(Duration.zero);
    final placeholder = typed.read(editorProvider).project.overlays.single;
    typed
        .read(editorProvider.notifier)
        .overlays
        .updateOverlay(
          placeholder.id,
          (o) => o.copyWith(
            content: (o.content as LyricsContent).copyWith(
              lrc: '[00:00.00]Mi texto',
            ),
          ),
        );
    slow.complete();
    expect(await pending, isNull);
    expect(
      (typed.read(editorProvider).project.overlays.single.content
              as LyricsContent)
          .lrc,
      '[00:00.00]Mi texto',
    );

    // Empty captions left by a closed project go away when it opens.
    final reopened = start(FakeRecognizer());
    reopened.read(captionsProvider);
    reopened
        .read(editorProvider.notifier)
        .open(
          Project([fakeClip()])
              .copyWith(audios: [voice], overlays: [placeholder]),
        );
    await Future<void>.delayed(Duration.zero);
    expect(reopened.read(editorProvider).project.overlays, isEmpty);

    // Undone while it works: the transcription stops, and it can start
    // again at once.
    final stuck = FakeRecognizer(words: _said, gate: Completer<void>());
    final undone = start(stuck);
    final first = undone.read(captionsProvider.notifier).add(voice, 'es');
    await Future<void>.delayed(Duration.zero);
    undone.read(editorProvider.notifier).undo();
    expect(await first, isNull);
    expect(stuck.cancelled, 1);
    expect(undone.read(captionsProvider), isEmpty);
    expect(undone.read(editorProvider).project.overlays, isEmpty);

    // Trimmed to where nothing is said (words elsewhere in the file): as
    // silence.
    final quiet = voice.copyWith(startUs: const SourceUs(3000000));
    final trimmed = start(FakeRecognizer(words: _said), audio: quiet);
    expect(
      await trimmed.read(captionsProvider.notifier).add(quiet, 'es'),
      'No se escuchó voz en el audio.',
    );
    expect(trimmed.read(editorProvider).project.overlays, isEmpty);

    // Without the model and no internet, or nothing said: a notice, and
    // nothing stays.
    final cases = <String, (FakeRecognizer, bool, String)>{
      'offline': (
        FakeRecognizer(words: _said),
        true,
        'Sin conexión: no se pudo descargar el modelo de voz.',
      ),
      'silence': (FakeRecognizer(), false, 'No se escuchó voz en el audio.'),
    };
    for (final MapEntry(key: name, value: (fake, offline, notice))
        in cases.entries) {
      final c = start(fake, offline: offline);
      expect(
        await c.read(captionsProvider.notifier).add(voice, 'es'),
        notice,
        reason: name,
      );
      expect(c.read(editorProvider).project.overlays, isEmpty, reason: name);
    }
  });
}
