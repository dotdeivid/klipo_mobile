import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/audio_import.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/engine/engine_ports.dart';
import 'package:klipo_mobile/export/domain/export_failure.dart';

import '../../helpers/clip_faker.dart';

/// The sound of every file lasts [durationUs].
class _FakeProbe implements MediaProbe {
  _FakeProbe(this.durationUs);

  final int durationUs;

  @override
  Future<AudioSourceInfo> probeAudio(String uri) async => AudioSourceInfo(
    uri: uri,
    name: 'loca.mp4',
    durationUs: SourceUs(durationUs),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoPicker implements MediaPickerPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('the sound of a video clip keeps its part and speed', () async {
    final clip = fakeClip(
      sourceUri: 'content://video/1',
      startUs: 2000000,
      endUs: 8000000,
    ).copyWith(speed: const ClipSpeed(base: 2));
    final cases = <String, (int, (int, int))>{
      'the clip range of the file': (10000000, (2000000, 8000000)),
      'a sound shorter than the picture ends with it': (
        5000000,
        (2000000, 5000000),
      ),
    };
    for (final MapEntry(key: name, value: (soundUs, (startUs, endUs)))
        in cases.entries) {
      final audio = await AudioImporter(
        _NoPicker(),
        _FakeProbe(soundUs),
      ).audioOfClip(clip);
      expect(
        (audio.sourceUri, audio.startUs.us, audio.endUs.us, audio.speed.base),
        ('content://video/1', startUs, endUs, 2.0),
        reason: name,
      );
      expect(audio.sourceDurationUs.us, soundUs, reason: name);
    }

    // A sound that ends before the clip starts: the clip has no sound.
    await expectLater(
      AudioImporter(_NoPicker(), _FakeProbe(1000000)).audioOfClip(clip),
      throwsA(
        isA<EngineFailure>().having(
          (f) => f.kind,
          'kind',
          EngineFailureKind.noAudio,
        ),
      ),
    );
  });
}
