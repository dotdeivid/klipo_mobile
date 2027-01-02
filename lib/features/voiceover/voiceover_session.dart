import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../editor/domain/clip.dart';
import 'voiceover_ports.dart';

/// What the session needs from the editor's preview.
abstract interface class VoiceoverPlayback {
  /// Where the playhead is, on the timeline.
  TimelineUs get positionUs;

  /// Where the video ends; playing from there does nothing.
  TimelineUs get videoEndUs;

  Future<void> pause();

  /// Starts playing; completes once the player is really moving.
  Future<void> play();

  /// Emits when playback stops on its own (the end of the video).
  Stream<void> get stopped;

  /// Silences the preview so the microphone does not pick it up.
  void silence();

  /// Gives the preview its sound back.
  void restoreSound();
}

enum VoiceoverPhase { idle, counting, recording, saving, done }

class VoiceoverState {
  const VoiceoverState({
    this.phase = VoiceoverPhase.idle,
    this.countdown = 0,
    this.message,
    this.canOpenSettings = false,
  });

  final VoiceoverPhase phase;

  /// Seconds left of the 3-2-1 before recording; 0 outside it.
  final int countdown;

  /// A problem to tell the user (Spanish), if any.
  final String? message;

  /// The message is about a permission only the app settings can change.
  final bool canOpenSettings;

  bool get busy =>
      phase == VoiceoverPhase.counting ||
      phase == VoiceoverPhase.recording ||
      phase == VoiceoverPhase.saving;
}

/// One voice-over: asks the permission, counts down, records the microphone
/// while the preview plays from the playhead, and hands the result over as an
/// audio clip.
class VoiceoverSession extends ValueNotifier<VoiceoverState> {
  VoiceoverSession({
    required this._permission,
    required this._recorder,
    required this._playback,
    required this._audioNames,
    required this._onRecorded,
    this._newId = newClipId,
    Duration Function()? clock,
    Future<void> Function(Duration)? delay,
  }) : _clock = clock ?? _stopwatchClock(),
       _delay = delay ?? _wait,
       super(const VoiceoverState());

  /// Time between the player starting to move and the user hearing it, plus
  /// the microphone's own input delay: the voice is this much later than the
  /// video it answers.
  static const outputLatency = Duration(milliseconds: 80);

  /// Shorter takes are discarded as empty.
  static const minTakeUs = 300000;

  static final _name = RegExp(r'^Voz en off (\d+)$');

  final MicPermissionPort _permission;
  final VoiceRecorderPort _recorder;
  final VoiceoverPlayback _playback;
  final Iterable<String?> Function() _audioNames;
  final void Function(AudioClip clip, TimelineUs startUs) _onRecorded;
  final String Function() _newId;
  final Duration Function() _clock;
  final Future<void> Function(Duration) _delay;

  StreamSubscription<void>? _stoppedSubscription;
  var _run = 0;
  var _startUs = TimelineUs.zero;
  var _offsetUs = 0;

  /// Timeline position where the recording started (the playhead's).
  TimelineUs get startUs => _startUs;

  /// Starts the whole flow: permission, countdown, recording.
  Future<void> start() async {
    if (value.busy) return;
    final run = ++_run;
    bool cancelled() => run != _run;
    try {
      if (!await _ensurePermission()) return;
      if (cancelled()) return;
      _startUs = _playback.positionUs;
      if (_startUs >= _playback.videoEndUs) {
        _fail('Mové el cursor antes del final del video para grabar.');
        return;
      }
      await _playback.pause();
      for (var left = 3; left > 0; left--) {
        value = VoiceoverState(phase: VoiceoverPhase.counting, countdown: left);
        await _delay(const Duration(seconds: 1));
        if (cancelled()) return;
      }
      _playback.silence();
      await _recorder.start();
      if (cancelled()) {
        await _recorder.cancel();
        return;
      }
      final micAt = _clock();
      // Nothing of an earlier take: stopped before the player moves, none
      // of this one is trimmed.
      _offsetUs = 0;
      value = const VoiceoverState(phase: VoiceoverPhase.recording);
      await _playback.play();
      final playerAt = _clock();
      // Cancelled, or already stopped while the player started.
      if (cancelled() || value.phase != VoiceoverPhase.recording) return;
      // The mic ran before the player moved: that head of the take answers
      // nothing and is trimmed, so the voice lines up with the video.
      _offsetUs = (playerAt - micAt + outputLatency).inMicroseconds;
      _stoppedSubscription = _playback.stopped.listen((_) => stop());
    } on Object {
      await _abort();
      if (!cancelled()) _fail('No se pudo grabar con el micrófono.');
    }
  }

  /// Ends the recording and hands the clip over.
  Future<void> stop() async {
    if (value.phase != VoiceoverPhase.recording) return;
    final run = _run;
    value = const VoiceoverState(phase: VoiceoverPhase.saving);
    await _stoppedSubscription?.cancel();
    _stoppedSubscription = null;
    try {
      await _playback.pause();
      final take = await _recorder.stop();
      _playback.restoreSound();
      if (run != _run) {
        await _discard(take);
        return;
      }
      final offsetUs = math.min(_offsetUs, take.durationUs);
      if (take.durationUs - offsetUs < minTakeUs) {
        await _discard(take);
        _fail('La grabación quedó vacía. Probá de nuevo.');
        return;
      }
      final clip = AudioClip(
        id: _newId(),
        sourceUri: take.uri,
        sourceDurationUs: SourceUs(take.durationUs),
        startUs: SourceUs(offsetUs),
        endUs: SourceUs(take.durationUs),
        name: 'Voz en off ${_nextNumber()}',
      );
      _onRecorded(clip, _startUs);
      value = const VoiceoverState(phase: VoiceoverPhase.done);
    } on Object {
      _playback.restoreSound();
      _fail('No se pudo guardar la grabación.');
    }
  }

  /// Discards what is being recorded (or counted down) and adds nothing.
  Future<void> cancel() async {
    _run++;
    await _abort();
    if (value.phase != VoiceoverPhase.done) value = const VoiceoverState();
  }

  Future<void> openSettings() => _permission.openSettings();

  Future<bool> _ensurePermission() async {
    var status = await _permission.status();
    if (status != MicPermission.granted) status = await _permission.request();
    switch (status) {
      case MicPermission.granted:
        return true;
      case MicPermission.denied:
        _fail('Necesitamos el micrófono para grabar tu voz.');
      case MicPermission.permanentlyDenied:
        _fail(
          'El micrófono está bloqueado. Activalo en los ajustes de la app '
          'para grabar tu voz.',
          canOpenSettings: true,
        );
    }
    return false;
  }

  /// Deletes a take nobody will use; the file would otherwise wait for the
  /// storage cleanup.
  Future<void> _discard(VoiceTake take) async {
    try {
      await _recorder.deleteTake(take.uri);
    } on Object {
      // The cleanup of old takes gets it later.
    }
  }

  Future<void> _abort() async {
    await _stoppedSubscription?.cancel();
    _stoppedSubscription = null;
    try {
      await _playback.pause();
      await _recorder.cancel();
    } on Object {
      // Nothing left to undo.
    }
    _playback.restoreSound();
  }

  void _fail(String message, {bool canOpenSettings = false}) {
    value = VoiceoverState(message: message, canOpenSettings: canOpenSettings);
  }

  int _nextNumber() {
    var highest = 0;
    for (final name in _audioNames()) {
      final number = int.tryParse(_name.firstMatch(name ?? '')?.group(1) ?? '');
      if (number != null) highest = math.max(highest, number);
    }
    return highest + 1;
  }

  static Future<void> _wait(Duration duration) => Future.delayed(duration);

  static Duration Function() _stopwatchClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  @override
  void dispose() {
    // Leaving the panel mid-recording discards it.
    if (value.busy) {
      _run++;
      _abort();
    }
    super.dispose();
  }
}
