import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_sync.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/speech/asr_model_store.dart';
import 'package:klipo_mobile/speech/asr_models.dart';
import 'package:klipo_mobile/speech/speech_recognizer.dart';

import '../../../helpers/clip_faker.dart';
import '../../../helpers/overlay_faker.dart';

const _lrc = '[00:01.00]Loca vos no entendés\n[00:04.00]Se fueron';
const _heard = [
  SpeechWord('loca', 1000000, 1200000),
  SpeechWord('vos', 1500000, 1700000),
  SpeechWord('no', 2000000, 2100000),
  SpeechWord('entendés', 2500000, 2900000),
  SpeechWord('se', 4000000, 4100000),
  SpeechWord('fueron', 4600000, 4900000),
];

/// Hears the same words in every file, after [gate] completes when given; or fails.
class _FakeRecognizer implements SpeechRecognizer {
  _FakeRecognizer({this.gate, this.fails = false});

  final Completer<void>? gate;
  final bool fails;
  final heardUris = <String>[];
  var cancelled = 0;

  @override
  Future<bool> available() async => true;

  @override
  SpeechJob transcribe({
    required String uri,
    required AsrModelPaths models,
    required String language,
  }) {
    heardUris.add(uri);
    final cancel = Completer<List<SpeechWord>>();
    Future<List<SpeechWord>> run() async {
      await gate?.future;
      if (fails) throw const SpeechException('no_audio');
      return _heard;
    }

    return SpeechJob(Future.any([run(), cancel.future]), () {
      cancelled++;
      cancel.completeError(const SpeechException('cancelled'));
    });
  }
}

/// Has every model at once, without downloading.
class _FakeStore extends AsrModelStore {
  _FakeStore() : super(() async => Directory.systemTemp, (_) => throw 'no');

  @override
  Future<AsrModelPaths> ensure(AsrPack pack) async =>
      const AsrModelPaths(pack: 'p.tzf', vad: 'v.onnx');
}

/// Lets queued work finish, including the alignment on its own isolate.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('lyrics get word times in the background, with no undo step', () async {
    LyricsContent lyricsOf(ProviderContainer c) =>
        c.read(editorProvider).project.overlays.single.content as LyricsContent;

    Future<(ProviderContainer, _FakeRecognizer)> start(
      _FakeRecognizer recognizer, {
      String lrc = _lrc,
      String? audioId = 'song',
    }) async {
      final container = ProviderContainer(
        overrides: [
          speechRecognizerProvider.overrideWithValue(recognizer),
          asrModelStoreProvider.overrideWithValue(_FakeStore()),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(editorProvider.notifier)
          .open(
            Project(
              [fakeClip(id: 'v')],
              .original,
              false,
              [fakeAudio(id: 'song', sourceUri: 'file:///loca.m4a')],
              [
                fakeOverlay(
                  id: 'l',
                  content: LyricsContent(lrc: lrc, audioId: audioId),
                ),
              ],
            ),
          );
      container.read(lyricsSyncProvider);
      await _settle();
      return (container, recognizer);
    }

    // Synced: the words take the times heard; undo has nothing to take back.
    var (container, recognizer) = await start(_FakeRecognizer());
    final synced = lyricsOf(container);
    expect(recognizer.heardUris, ['file:///loca.m4a']);
    expect(synced.lrc, _lrc);
    expect(
      [for (final w in synced.lines.first.words) w.startUs],
      [1000000, 1500000, 2000000, 2500000],
    );
    expect(container.read(editorProvider).canUndo, isFalse);
    expect(container.read(lyricsSyncProvider), isEmpty);

    // The same lyrics added again take the result without listening again.
    container
        .read(editorProvider.notifier)
        .overlays
        .addOverlay(
          LyricsContent(lrc: _lrc, audioId: 'song'),
          startUs: TimelineUs.zero,
        );
    await _settle();
    expect(recognizer.heardUris, hasLength(1));
    expect(
      [
        for (final o in container.read(editorProvider).project.overlays)
          (o.content as LyricsContent).alignedLrc,
      ],
      [synced.alignedLrc, synced.alignedLrc],
    );

    // Nothing to do: words already timed, or no song to listen to.
    for (final (lrc, audioId) in [
      ('[00:01.00]<00:01.00>Loca <00:01.50>vos', 'song'),
      (_lrc, null),
    ]) {
      (container, recognizer) = await start(
        _FakeRecognizer(),
        lrc: lrc,
        audioId: audioId,
      );
      expect(recognizer.heardUris, isEmpty, reason: lrc);
      expect(lyricsOf(container).alignedLrc, isNull, reason: lrc);
    }

    // A failure leaves the lyrics as they were, and is not retried.
    (container, recognizer) = await start(_FakeRecognizer(fails: true));
    expect(lyricsOf(container).alignedLrc, isNull);
    container.read(editorProvider.notifier).toggleSelection('l');
    await pumpEventQueue();
    expect(recognizer.heardUris, hasLength(1));

    // Shown as syncing while it runs; new lyrics stop it.
    final gate = Completer<void>();
    (container, recognizer) = await start(_FakeRecognizer(gate: gate));
    expect(container.read(lyricsSyncProvider).map((k) => k.lrc), [_lrc]);
    container
        .read(editorProvider.notifier)
        .overlays
        .updateOverlay(
          'l',
          (o) => o.copyWith(content: lyricsOf(container).copyWith(lrc: 'x')),
        );
    await pumpEventQueue();
    expect(recognizer.cancelled, 1);
    gate.complete();
    await pumpEventQueue();
    expect(lyricsOf(container).alignedLrc, isNull);
    expect(container.read(lyricsSyncProvider), isEmpty);
    // Stopped, it runs again when the lyrics come back (undo).
    container.read(editorProvider.notifier).undo();
    await _settle();
    expect(recognizer.heardUris, hasLength(2));
    expect(lyricsOf(container).alignedLrc, isNotNull);
  });
}
