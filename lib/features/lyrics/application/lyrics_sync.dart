import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../editor/application/editor_controller.dart';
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
class LyricsSyncController extends Notifier<Set<String>> {
  final _tried = <LyricsSyncKey>{};
  final _queue = <LyricsSyncKey>[];
  final _ready = <LyricsSyncKey, String>{};
  LyricsSyncKey? _running;
  SpeechJob? _job;

  @override
  Set<String> build() {
    ref.listen(
      editorProvider.select((state) => state.project),
      (_, project) => _onProject(project),
    );
    // Not during build: the first look may already change state.
    Future.microtask(() => _onProject(ref.read(editorProvider).project));
    return const {};
  }

  void _onProject(Project project) {
    final waiting = waitingLyrics(project);
    final running = _running;
    if (running != null && !waiting.contains(running)) {
      _job?.cancel();
    }
    _queue.removeWhere((key) => !waiting.contains(key));
    for (final key in waiting) {
      if (_tried.add(key)) _queue.add(key);
    }
    _applyReady(project);
    Future.microtask(_next);
  }

  Future<void> _next() async {
    if (_running != null || _queue.isEmpty) return;
    final key = _running = _queue.removeAt(0);
    state = {...state, key.lrc};
    try {
      final aligned = await _sync(key);
      if (aligned != null) {
        _ready[key] = aligned;
        _applyReady(ref.read(editorProvider).project);
      }
    } catch (_) {
      // Left as it was: the lyrics keep their line times.
    } finally {
      _running = null;
      _job = null;
      state = {...state}..remove(key.lrc);
      Future.microtask(_next);
    }
  }

  Future<String?> _sync(LyricsSyncKey key) async {
    final language = guessLyricsLanguage(
      LrcParser.parse(key.lrc).map((line) => line.text).join('\n'),
    );
    final pack = language == null ? null : asrPackFor(language);
    if (language == null || pack == null) return null;
    final recognizer = ref.read(speechRecognizerProvider);
    if (!await recognizer.available()) return null;
    final models = await ref.read(asrModelStoreProvider).ensure(pack);
    if (!_stillWaiting(key)) return null;
    final job = _job = recognizer.transcribe(
      uri: key.sourceUri,
      models: models,
      language: language,
    );
    final words = await job.words;
    return alignLyrics(LrcParser.parse(key.lrc), [
      for (final word in words) (text: word.text, startUs: word.startUs),
    ]);
  }

  bool _stillWaiting(LyricsSyncKey key) =>
      waitingLyrics(ref.read(editorProvider).project).contains(key);

  // Lands the results still wanted; one that arrives during a trim waits for
  // its end. Taken out first: landing it notifies the listener again.
  void _applyReady(Project project) {
    final waiting = waitingLyrics(project);
    _ready.removeWhere((key, _) => !waiting.contains(key));
    if (_ready.isEmpty) return;
    final ready = Map.of(_ready);
    _ready.clear();
    final applied = ref
        .read(editorProvider.notifier)
        .amend((project) => withAlignedLyrics(project, ready));
    if (!applied) _ready.addAll(ready);
  }
}

final lyricsSyncProvider = NotifierProvider<LyricsSyncController, Set<String>>(
  LyricsSyncController.new,
);

/// The lyrics of [project] that need word times: following an audio, not
/// synced yet, and with some line that does not time its words.
Set<LyricsSyncKey> waitingLyrics(Project project) => {
  for (final overlay in project.overlays) ?_keyOf(project, overlay.content),
};

LyricsSyncKey? _keyOf(Project project, Object content) {
  if (content is! LyricsContent || content.alignedLrc != null) return null;
  final audioId = content.audioId;
  if (audioId == null) return null;
  final index = project.indexOfAudio(audioId);
  if (index < 0) return null;
  final untimed = content.lines.any(
    (line) => line.text.isNotEmpty && !line.hasWordTiming,
  );
  if (!untimed) return null;
  return (lrc: content.lrc, sourceUri: project.audios[index].sourceUri);
}

/// [project] with each lyrics in [aligned] given its word times.
Project withAlignedLyrics(Project project, Map<LyricsSyncKey, String> aligned) {
  var result = project;
  for (final overlay in project.overlays) {
    final key = _keyOf(project, overlay.content);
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
