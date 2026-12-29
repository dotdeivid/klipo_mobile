import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import '../domain/project_uris.dart';
import '../domain/saved_project.dart';
import '../../core/features/contracts/overlay_content_codec.dart';
import 'project_codec.dart';

/// Keeps each project as `<id>.json` in one directory.
class ProjectRepository {
  ProjectRepository(
    this._directory, {
    OverlayContentCodecs codecs = OverlayContentCodecs.none,
  }) : _codecs = codecs; // ignore: prefer_initializing_formals

  final Future<Directory> Function() _directory;

  /// Reads and writes the overlay kinds features add; any other is kept raw.
  final OverlayContentCodecs _codecs;

  /// Writes and deletes run one after another: two saves of a project never
  /// share its temporary file.
  Future<void> _last = Future.value();

  Future<void> _serial(Future<void> Function() action) {
    final next = _last.then((_) => action());
    _last = next.catchError((Object error) {
      developer.log('A queued write failed: $error', name: 'klipo.projects');
    });
    return next;
  }

  /// Saved projects, most recently edited first. Files that cannot be read
  /// are skipped, so one bad file does not hide the others.
  Future<List<SavedProject>> list() async => (await _load()).projects;

  /// Reads and decodes every project file once. The JSON text is parsed off
  /// the UI isolate; the codecs (which may hold feature closures) run here.
  Future<_Loaded> _load() async {
    final directory = await _directory();
    final texts = <String>[];
    var failed = false;
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        texts.add(await entry.readAsString());
      } on Object catch (error) {
        failed = true;
        developer.log('Skipping ${entry.path}: $error', name: 'klipo');
      }
    }
    // One isolate parses every file: spawning one per project costs more
    // than parsing small files. A file that does not parse comes back null.
    final decoded = await _decodeAll(texts);
    final projects = <SavedProject>[];
    for (final json in decoded) {
      try {
        if (json == null) throw const FormatException('Not JSON');
        projects.add(
          ProjectCodec.decode(json as Map<String, Object?>, codecs: _codecs),
        );
      } on Object catch (error) {
        failed = true;
        developer.log('Skipping a project file: $error', name: 'klipo');
      }
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return _Loaded(projects, failed);
  }

  /// Writes to a temporary file first, so a crash never leaves a half
  /// written project behind.
  Future<void> save(SavedProject saved) => _serial(() async {
    final file = await _fileOf(saved.id);
    final temp = File('${file.path}.tmp');
    // Encoded off the UI isolate: a big project is a lot of JSON.
    final data = ProjectCodec.encode(saved, codecs: _codecs);
    final text = await _encode(data);
    await temp.writeAsString(text, flush: true);
    await temp.rename(file.path);
  });

  Future<void> delete(String id) => _serial(() async {
    final file = await _fileOf(id);
    if (await file.exists()) await file.delete();
  });

  /// Every file the saved projects use, or null when a project cannot be
  /// read: its files are unknown, so none may be given up.
  Future<Set<String>?> sourceUris() async => (await loadAll()).uris;

  /// The projects and their files from a single read of the directory, so
  /// startup decodes each project once. `uris` is null as in [sourceUris].
  Future<({List<SavedProject> projects, Set<String>? uris})> loadAll() async {
    final loaded = await _load();
    return (
      projects: loaded.projects,
      uris: loaded.failed
          ? null
          : {
              for (final saved in loaded.projects)
                ...sourceUrisOf(saved.project),
            },
    );
  }

  Future<File> _fileOf(String id) async {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Not a project id');
    }
    return File('${(await _directory()).path}/$id.json');
  }
}

/// Every readable project, and whether any file could not be read.
class _Loaded {
  const _Loaded(this.projects, this.failed);

  final List<SavedProject> projects;
  final bool failed;
}

// Top-level, so the isolate closures capture only their argument: a closure
// made inside a method would also carry the repository (and its pending
// futures), which cannot be sent to another isolate.

/// Parses every file in one isolate; a file that does not parse comes back
/// null (spawning one isolate per project costs more than parsing it).
Future<List<Object?>> _decodeAll(List<String> texts) => Isolate.run(
  () => [
    for (final text in texts)
      () {
        try {
          return jsonDecode(text);
        } on FormatException {
          return null;
        }
      }(),
  ],
);

Future<String> _encode(Object? data) => Isolate.run(() => jsonEncode(data));
