import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/features/voiceover/voiceover_ports.dart';
import 'package:klipo_mobile/features/voiceover/voiceover_session.dart';

class _Mic implements MicPermissionPort {
  _Mic(this.status_, [this.afterRequest]);

  MicPermission status_;
  MicPermission? afterRequest;
  var settingsOpened = false;

  @override
  Future<MicPermission> status() async => status_;

  @override
  Future<MicPermission> request() async => afterRequest ?? status_;

  @override
  Future<void> openSettings() async => settingsOpened = true;
}

/// Records into a log shared with the playback fake, so order is checkable.
class _Recorder implements VoiceRecorderPort {
  _Recorder(this.log, this.clock);

  final List<String> log;
  final _Clock clock;
  var takeUs = 5000000;
  var cancelled = 0;
  final deleted = <String>[];

  @override
  Future<void> start() async => log.add('mic');

  @override
  Future<VoiceTake> stop() async {
    log.add('mic-stop');
    return VoiceTake(uri: 'file:///voice/a.m4a', durationUs: takeUs);
  }

  @override
  Future<void> cancel() async => cancelled++;

  @override
  Future<void> deleteTake(String uri) async => deleted.add(uri);
}

class _Clock {
  var now = Duration.zero;
  Duration call() => now;
}

class _Playback implements VoiceoverPlayback {
  _Playback(this.log, this.clock);

  final List<String> log;
  final _Clock clock;

  /// How long after the mic the player really starts moving.
  var startDelay = const Duration(milliseconds: 120);
  final ended = StreamController<void>.broadcast(sync: true);

  @override
  TimelineUs positionUs = const TimelineUs(2000000);

  @override
  TimelineUs videoEndUs = const TimelineUs(10000000);

  @override
  Stream<void> get stopped => ended.stream;

  @override
  Future<void> pause() async => log.add('pause');

  @override
  Future<void> play() async {
    clock.now += startDelay;
    log.add('play');
  }

  @override
  void silence() => log.add('silence');

  @override
  void restoreSound() => log.add('restore');
}

void main() {
  test('records over the video and adds a clip lined up with it', () async {
    final log = <String>[];
    final clock = _Clock();
    late _Playback playback;
    late _Recorder recorder;
    final added = <(AudioClip, TimelineUs)>[];

    VoiceoverSession build({
      _Mic? mic,
      List<String?> names = const [],
      int takeUs = 5000000,
    }) {
      log.clear();
      clock.now = Duration.zero;
      playback = _Playback(log, clock);
      recorder = _Recorder(log, clock)..takeUs = takeUs;
      return VoiceoverSession(
        permission: mic ?? _Mic(MicPermission.granted),
        recorder: recorder,
        playback: playback,
        audioNames: () => names,
        onRecorded: (clip, startUs) => added.add((clip, startUs)),
        newId: () => 'id',
        clock: clock.call,
        delay: (_) async {},
      );
    }

    // Placement, latency offset, naming and mute/restore order.
    var session = build(
      names: ['Voz en off 2', 'Canción', null, 'Voz en off 1'],
    );
    await session.start();
    expect(session.value.phase, VoiceoverPhase.recording);
    expect(log, ['pause', 'silence', 'mic', 'play']);
    await session.stop();
    expect(log.skip(4), ['pause', 'mic-stop', 'restore']);
    var (clip, startUs) = added.single;
    expect(startUs, 2000000, reason: 'where the playhead was');
    // The player started 120 ms after the mic, plus the fixed output latency.
    final head =
        const Duration(milliseconds: 120) + VoiceoverSession.outputLatency;
    expect(clip.startUs, head.inMicroseconds);
    expect(clip.endUs, 5000000);
    expect(clip.name, 'Voz en off 3');
    expect(session.value.phase, VoiceoverPhase.done);

    // Cancel during the recording discards it and restores the sound.
    added.clear();
    session = build();
    await session.start();
    await session.cancel();
    await session.stop();
    expect(added, isEmpty);
    expect(recorder.cancelled, 1);
    expect(log.last, 'restore');
    expect(session.value.phase, VoiceoverPhase.idle);

    // The end of the video stops it by itself.
    added.clear();
    session = build();
    await session.start();
    playback.ended.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(added, hasLength(1));

    // An empty take is discarded with a message.
    added.clear();
    session = build(takeUs: 200000);
    await session.start();
    await session.stop();
    expect(added, isEmpty);
    expect(session.value.message, contains('vacía'));
    expect(recorder.deleted, [
      'file:///voice/a.m4a',
    ], reason: 'the file goes now');

    // Permission: denied, then blocked for good (offers the settings).
    added.clear();
    var mic = _Mic(MicPermission.denied);
    session = build(mic: mic);
    await session.start();
    expect(session.value.message, contains('micrófono'));
    expect(session.value.canOpenSettings, isFalse);
    expect(log, isEmpty, reason: 'nothing played or recorded');

    mic = _Mic(MicPermission.denied, MicPermission.permanentlyDenied);
    session = build(mic: mic);
    await session.start();
    expect(session.value.canOpenSettings, isTrue);
    await session.openSettings();
    expect(mic.settingsOpened, isTrue);
    expect(added, isEmpty);
  });
}
