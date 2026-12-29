import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import '../../editor/domain/overlay.dart';
import '../domain/saved_project.dart';
import 'overlay_content_codec.dart';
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
  Future<List<SavedProject>> list() async {
    final directory = await _directory();
    final projects = <SavedProject>[];
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entry.readAsString());
        projects.add(
          ProjectCodec.decode(json as Map<String, Object?>, codecs: _codecs),
        );
      } on Object catch (error) {
        developer.log('Skipping ${entry.path}: $error', name: 'klipo');
      }
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return projects;
  }

  /// Writes to a temporary file first, so a crash never leaves a half
  /// written project behind.
  Future<void> save(SavedProject saved) => _serial(() async {
    final file = await _fileOf(saved.id);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode(ProjectCodec.encode(saved, codecs: _codecs)),
      flush: true,
    );
    await temp.rename(file.path);
  });

  Future<void> delete(String id) => _serial(() async {
    final file = await _fileOf(id);
    if (await file.exists()) await file.delete();
  });

  /// Every file the saved projects use, or null when a project cannot be
  /// read: its files are unknown, so none may be given up.
  Future<Set<String>?> sourceUris() async {
    final directory = await _directory();
    final uris = <String>{};
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entry.readAsString());
        final project = ProjectCodec.decode(
          json as Map<String, Object?>,
          codecs: _codecs,
        );
        uris.addAll([
          for (final clip in [
            ...project.project.clips,
            ...project.project.audios,
          ])
            clip.sourceUri,
          for (final overlay in project.project.overlays)
            if (overlay.content case ImageContent(:final sourceUri)) sourceUri,
        ]);
      } on Object {
        return null;
      }
    }
    return uris;
  }

  Future<File> _fileOf(String id) async {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Not a project id');
    }
    return File('${(await _directory()).path}/$id.json');
  }
}
