import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../editor/application/editor_controller.dart';
import '../../../editor/domain/audio_edits.dart';
import '../../../editor/domain/overlay_edits.dart';
import '../../../editor/domain/project.dart';
import '../../../speech/asr_model_store.dart';
import '../../../speech/asr_models.dart';
import '../../../speech/lyrics_language.dart';
import '../../../speech/speech_recognizer.dart';
import '../domain/lrc_parser.dart';
import '../domain/lyrics_aligner.dart';
import '../domain/lyrics_content.dart';

/// Lyrics that follow a song, waiting for word times: the same [lrc] on the
/// same audio file is synced once.
typedef LyricsSyncKey = ({String lrc, String sourceUri});

/// Gives line-timed lyrics a time for each word, by listening to their song
/// on the device, without the user asking: when lyrics are chosen and when a
/// project with lyrics not synced yet opens. While it runs the lyrics show as
/// before; the result lands with no undo step of its own. Lyrics that already
/// time their words, or follow no audio, are left alone; any failure (no
/// internet for the first model download, a language without a model, lyrics
/// that do not match the song) leaves them as they are, silently. Removing
/// the lyrics or changing their text stops the work.
///
/// Its state is the lyrics being synced now, for the "Sincronizando…" badge.
class LyricsSyncController extends Notifier<Set<LyricsSyncKey>> {
  /// What each finished sync gave: word-timed lyrics, or null when it cannot
  /// work (no model for the language, lyrics that do not match the song, a
  /// failure). Kept for the session, so lyrics that come back (redo, added
  /// again) take it at once; a stopped sync leaves nothing and runs again.
  final _results = <LyricsSyncKey, String?>{};
  final _queue = <LyricsSyncKey>[];
  LyricsSyncKey? _running;
  SpeechJob? _job;

  @override
  Set<LyricsSyncKey> build() {
    ref.onDispose(() => _job?.cancel());
    ref.listen(
      editorProvider.select((state) => state.project),
      (_, project) => _onProject(project),
    );
    // A result that arrived during a trim lands when the trim ends.
    ref.listen(editorProvider.select((state) => state.trim == null), (_, idle) {
      if (idle) _onProject(ref.read(editorProvider).project);
    });
    // Not during build: the first look may already change state.
    Future.microtask(() => _onProject(ref.read(editorProvider).project));
    return const {};
  }

  void _onProject(Project project) {
    final waiting = waitingLyrics(project);
    final running = _running;
    if (running != null && !waiting.contains(running)) _job?.cancel();
    _queue.removeWhere((key) => !waiting.contains(key));
    for (final key in waiting) {
      if (!_results.containsKey(key) &&
          key != _running &&
          !_queue.contains(key)) {
        _queue.add(key);
      }
    }
    _apply(waiting);
    Future.microtask(_next);
  }

  Future<void> _next() async {
    if (_running != null || _queue.isEmpty) return;
    final key = _running = _queue.removeAt(0);
    state = {...state, key};
    try {
      _results[key] = await _sync(key);
    } on _Stopped {
      // Nothing kept: it runs again if the lyrics come back.
    } catch (_) {
      _results[key] = null; // left as it was: the lyrics keep their line times
    } finally {
      _running = null;
      _job = null;
      if (ref.mounted) {
        state = {...state}..remove(key);
        _onProject(ref.read(editorProvider).project);
      }
    }
  }

  Future<String?> _sync(LyricsSyncKey key) async {
    final lines = LrcParser.parse(key.lrc);
    final language = guessLyricsLanguage(
      lines.map((line) => line.text).join('\n'),
    );
    final pack = language == null ? null : asrPackFor(language);
    if (language == null || pack == null) return null;
    final recognizer = ref.read(speechRecognizerProvider);
    if (!await recognizer.available()) return null;
    final models = await ref.read(asrModelStoreProvider).ensure(pack);
    if (!waitingLyrics(ref.read(editorProvider).project).contains(key)) {
      throw const _Stopped();
    }
    final job = _job = recognizer.transcribe(
      uri: key.sourceUri,
      models: models,
      language: language,
    );
    final List<SpeechWord> words;
    try {
      words = await job.words;
    } on SpeechException catch (e) {
      if (e.code == 'cancelled') throw const _Stopped();
      rethrow;
    }
    final heard = [
      for (final word in words) (text: word.text, startUs: word.startUs),
    ];
    // Long recordings make many word pairs to weigh: off the UI thread.
    return Isolate.run(() => alignLyrics(lines, heard));
  }

  // Lands the results of the lyrics [waiting], with no undo step; during a
  // trim they wait for its end.
  void _apply(Set<LyricsSyncKey> waiting) {
    final ready = {for (final key in waiting) key: ?_results[key]};
    if (ready.isEmpty) return;
    ref
        .read(editorProvider.notifier)
        .amend((project) => withAlignedLyrics(project, ready));
  }
}

/// A sync stopped because its lyrics went away or changed.
class _Stopped implements Exception {
  const _Stopped();
}

final lyricsSyncProvider =
    NotifierProvider<LyricsSyncController, Set<LyricsSyncKey>>(
      LyricsSyncController.new,
    );

/// The lyrics of [project] that need word times: following an audio, not
/// synced yet, and with some line that does not time its words.
Set<LyricsSyncKey> waitingLyrics(Project project) => {
  for (final overlay in project.overlays)
    ?lyricsSyncKeyOf(project, overlay.content),
};

/// What [content] waits to be synced with in [project], or null when it
/// does not wait.
LyricsSyncKey? lyricsSyncKeyOf(Project project, Object content) {
  if (content is! LyricsContent || content.alignedLrc != null) return null;
  final audioId = content.audioId;
  // The song: an audio, or a video clip with its music.
  final song = audioId == null ? null : project.soundOf(audioId);
  if (song == null) return null;
  final untimed = content.lines.any(
    (line) => line.text.isNotEmpty && !line.hasWordTiming,
  );
  if (!untimed) return null;
  return (lrc: content.lrc, sourceUri: song.sourceUri);
}

/// [project] with each lyrics in [aligned] given its word times.
Project withAlignedLyrics(Project project, Map<LyricsSyncKey, String> aligned) {
  var result = project;
  for (final overlay in project.overlays) {
    final key = lyricsSyncKeyOf(project, overlay.content);
    final timed = key == null ? null : aligned[key];
    if (timed == null) continue;
    final content = overlay.content as LyricsContent;
    result = result.updateOverlay(
      overlay.id,
      (o) => o.copyWith(content: content.withAlignment(timed)),
    );
  }
  return result;
}
