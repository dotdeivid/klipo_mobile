import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import '../domain/saved_project.dart';
import 'project_codec.dart';

/// Keeps each project as `<id>.json` in one directory.
class ProjectRepository {
  ProjectRepository(this._directory);

  final Future<Directory> Function() _directory;

  /// Saved projects, most recently edited first. Files that cannot be read
  /// are skipped, so one bad file does not hide the others.
  Future<List<SavedProject>> list() async {
    final directory = await _directory();
    final projects = <SavedProject>[];
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entry.readAsString());
        projects.add(ProjectCodec.decode(json as Map<String, Object?>));
      } on Object catch (error) {
        developer.log('Skipping ${entry.path}: $error', name: 'klipo');
      }
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return projects;
  }

  /// Writes to a temporary file first, so a crash never leaves a half
  /// written project behind.
  Future<void> save(SavedProject saved) async {
    final file = await _fileOf(saved.id);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode(ProjectCodec.encode(saved)),
      flush: true,
    );
    await temp.rename(file.path);
  }

  Future<void> delete(String id) async {
    final file = await _fileOf(id);
    if (await file.exists()) await file.delete();
  }

  Future<File> _fileOf(String id) async {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Not a project id');
    }
    return File('${(await _directory()).path}/$id.json');
  }
}
