import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../editor/application/editor_controller.dart';
import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay_edits.dart';
import '../../../editor/domain/project.dart';
import '../../../speech/asr_model_store.dart';
import '../../../speech/asr_models.dart';
import '../../../speech/speech_recognizer.dart';
import '../domain/caption_lrc.dart';
import '../domain/lyrics_content.dart';
import '../domain/lyrics_style.dart';

/// Captions of a voice recording, heard on the device: an empty overlay
/// over the audio, locked to it, shows "Transcribiendo…" until the words
/// arrive and fill it, with no undo step of their own (undoing the add
/// removes the captions). When it cannot work (no model and no internet to
/// download it, nothing heard) the overlay goes away and a short notice
/// says why. Captions whose transcription was left behind (the project
/// closed, the app stopped) are removed when their project shows again.
///
/// Its state is the audios being transcribed now, for the badge.
class CaptionsController extends Notifier<Set<String>> {
  /// Results that arrived during a trim: they land when it ends.
  final _waiting = <Project Function(Project)>[];

  /// The transcription running for each audio, stopped when its captions
  /// go away (deleted, undone).
  final _jobs = <String, SpeechJob>{};

  @override
  Set<String> build() {
    ref.onDispose(() {
      for (final job in _jobs.values) {
        job.cancel();
      }
      _jobs.clear();
    });
    ref.listen(editorProvider.select((s) => s.trim == null), (_, idle) {
      if (idle) _land();
    });
    ref.listen(editorProvider.select((s) => s.project), (_, project) {
      _stopGone(project);
      _clearAbandoned(project);
    });
    Future.microtask(() => _clearAbandoned(ref.read(editorProvider).project));
    return const {};
  }

  /// Whether empty captions of audio [audioId] are on [project].
  static bool _waitsFor(Project project, String audioId) =>
      project.overlays.any(
        (o) => switch (o.content) {
          LyricsContent(lrc: '', audioId: final a) => a == audioId,
          _ => false,
        },
      );

  void _stopGone(Project project) {
    for (final MapEntry(key: audioId, value: job) in [..._jobs.entries]) {
      if (!_waitsFor(project, audioId)) {
        _jobs.remove(audioId);
        job.cancel();
      }
    }
  }

  /// Empty captions with no transcription running for their audio.
  void _clearAbandoned(Project project) {
    final abandoned = [
      for (final o in project.overlays)
        if (o.content case LyricsContent(lrc: '', :final audioId?)
            when !state.contains(audioId))
          o.id,
    ];
    if (abandoned.isEmpty) return;
    _change((p) {
      var result = p;
      for (final id in abandoned) {
        result = result.removeOverlay(id);
      }
      return result;
    });
  }

  /// Adds captions in [language] (a code such as "es") of what is said in
  /// [audio]. Null once added; otherwise the notice to show.
  Future<String?> add(AudioClip audio, String language) async {
    if (state.contains(audio.id)) return 'Ese audio ya se está transcribiendo.';
    // Running before its overlay lands, so it is never taken as abandoned.
    final pack = asrPackFor(language);
    final recognizer = ref.read(speechRecognizerProvider);
    if (pack == null || !await recognizer.available()) {
      return 'Este dispositivo no puede transcribir ese idioma.';
    }
    state = {...state, audio.id};
    final id = ref
        .read(editorProvider.notifier)
        .overlays
        .addOverlay(
          LyricsContent(
            lrc: '',
            font: LyricsContent.fontFor(LyricsStyle.block),
            sizeFraction: LyricsContent.sizeFor(LyricsStyle.block),
            songOffsetUs: audio.startUs.us,
            audioId: audio.id,
            lockedToAudio: true,
          ),
          startUs: audio.timelineStartUs,
          durationUs: audio.durationUs,
        );
    if (id == null) {
      state = {...state}..remove(audio.id);
      return 'Terminá de recortar y probá de nuevo.';
    }
    try {
      final String? lrc;
      try {
        final models = await ref.read(asrModelStoreProvider).ensure(pack);
        // Gone during the download.
        if (!_waitsFor(ref.read(editorProvider).project, audio.id)) return null;
        final job = _jobs[audio.id] = recognizer.transcribe(
          uri: audio.sourceUri,
          models: models,
          language: language,
          vad: true,
        );
        final words = await job.words;
        _jobs.remove(audio.id);
        // What the audio can show, even trimmed out: something said where
        // it plays now.
        final kept = [
          for (final w in words)
            if (w.endUs > audio.limitStartUs.us &&
                w.startUs < audio.limitEndUs.us)
              (text: w.text, startUs: w.startUs, endUs: w.endUs),
        ];
        final heard = kept.any(
          (w) => w.endUs > audio.startUs.us && w.startUs < audio.endUs.us,
        );
        lrc = heard ? captionLrc(kept) : null;
      } on SpeechException catch (e) {
        // Its captions went away, or got a text of their own: kept.
        if (e.code == 'cancelled') return null;
        _change((p) => p.removeOverlay(id));
        return 'No se pudo transcribir el audio.';
      } on Object catch (error) {
        // Gone with the editor: nothing left to change or tell.
        if (!ref.mounted) return null;
        _change((p) => p.removeOverlay(id));
        return switch (error) {
          SocketException() || TimeoutException() || HttpException() =>
            'Sin conexión: no se pudo descargar el modelo de voz.',
          AsrModelException() => 'No se pudo descargar el modelo de voz.',
          _ => 'No se pudo transcribir el audio.',
        };
      }
      if (lrc == null) {
        _change((p) => p.removeOverlay(id));
        return 'No se escuchó voz en el audio.';
      }
      _change(
        (p) => p.updateOverlay(
          id,
          (o) => switch (o.content) {
            // Unless a text was written in meanwhile.
            final LyricsContent c when c.lrc.isEmpty => o.copyWith(
              content: c.copyWith(lrc: lrc),
            ),
            _ => o,
          },
        ),
      );
      return null;
    } finally {
      _jobs.remove(audio.id);
      if (ref.mounted) {
        state = {...state}..remove(audio.id);
        // Empty captions it left (undone and back again) go away.
        _clearAbandoned(ref.read(editorProvider).project);
      }
    }
  }

  void _change(Project Function(Project) change) {
    _waiting.add(change);
    _land();
  }

  void _land() {
    if (_waiting.isEmpty) return;
    final changes = [..._waiting];
    final landed = ref.read(editorProvider.notifier).amend((project) {
      var result = project;
      for (final change in changes) {
        result = change(result);
      }
      return result;
    });
    if (landed) _waiting.removeRange(0, changes.length);
  }
}

final captionsProvider = NotifierProvider<CaptionsController, Set<String>>(
  CaptionsController.new,
);
