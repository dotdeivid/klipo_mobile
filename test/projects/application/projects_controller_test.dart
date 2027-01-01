import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/editor_ports.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/projects/application/projects_controller.dart';
import 'package:klipo_mobile/projects/data/project_repository.dart';
import 'package:klipo_mobile/projects/domain/project_uris.dart';
import 'package:klipo_mobile/projects/domain/saved_project.dart';

import '../../helpers/clip_faker.dart';

/// In-memory projects; the initial read waits for [finishLoad].
class _FakeRepository implements ProjectRepository {
  _FakeRepository(this.stored);

  final List<SavedProject> stored;
  final _load = Completer<void>();

  void finishLoad() => _load.complete();

  @override
  Future<({List<SavedProject> projects, Set<String>? uris})> loadAll() async {
    await _load.future;
    return (projects: [...stored], uris: await sourceUris());
  }

  @override
  Future<List<SavedProject>> list() async => [...stored];

  @override
  Future<void> save(SavedProject saved) async {
    stored
      ..removeWhere((s) => s.id == saved.id)
      ..add(saved);
  }

  /// When set, deleting files waits for it.
  Completer<void>? deleteGate;

  @override
  Future<void> delete(String id) async {
    await deleteGate?.future;
    stored.removeWhere((s) => s.id == id);
  }

  @override
  Future<Set<String>?> sourceUris() async => {
    for (final s in stored) ...sourceUrisOf(s.project),
  };
}

/// Records what the app gives up.
class _FakePicker implements MediaPickerPort {
  Set<String>? kept;

  @override
  Future<void> keepReadAccessOnly(Set<String> uris) async => kept = uris;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage implements ProjectStorage {
  Set<String>? usedFrames;

  @override
  Future<String> projectsDirectory() async => '';

  @override
  Future<void> deleteUnusedFrames(Set<String> usedUris) async =>
      usedFrames = usedUris;
}

SavedProject _saved(String id, String uri) => SavedProject(
  id: id,
  updatedAt: DateTime(2026),
  project: Project([fakeClip(id: 'c-$id', sourceUri: uri)]),
);

void main() {
  late _FakeRepository repository;
  late _FakePicker picker;
  late _FakeStorage storage;
  late ProviderContainer container;

  void setUpWith(List<SavedProject> stored) {
    repository = _FakeRepository(stored);
    picker = _FakePicker();
    storage = _FakeStorage();
    container = ProviderContainer(
      overrides: [
        ...editorPortOverrides,
        projectRepositoryProvider.overrideWithValue(repository),
        mediaPickerProvider.overrideWithValue(picker),
        projectStorageProvider.overrideWithValue(storage),
      ],
    );
    addTearDown(container.dispose);
  }

  test(
    'save during the initial load is not lost and delete updates the list',
    () async {
      setUpWith([
        _saved('old', 'content://old'),
        _saved('other', 'content://other'),
      ]);
      final notifier = container.read(projectsProvider.notifier);
      container.read(projectsProvider); // starts the load

      final saving = notifier.save('new', Project([fakeClip(id: 'n')]));
      repository.finishLoad();
      await saving;

      List<String> ids() =>
          container.read(projectsProvider).value!.map((s) => s.id).toList();
      expect(ids(), ['new', 'old', 'other']);

      await notifier.save('old', Project([fakeClip(id: 'o')]));
      expect(ids(), [
        'old',
        'new',
        'other',
      ], reason: 'a saved project moves to the top');

      repository.deleteGate = Completer();
      final deleting = notifier.delete({'new', 'other'});
      await pumpEventQueue();
      expect(ids(), ['old'], reason: 'they leave the list before the files');
      expect(repository.stored, hasLength(3));
      repository.deleteGate!.complete();
      await deleting;
      expect(ids(), ['old'], reason: 'several are deleted at once');
      expect(repository.stored.map((s) => s.id), ['old']);
    },
  );

  test(
    'releasing access keeps the files of the project open in the editor',
    () async {
      setUpWith([
        _saved('kept', 'content://kept'),
        _saved('gone', 'content://gone'),
      ]);
      repository.finishLoad();
      await container.read(projectsProvider.future);
      // Opened and not saved yet: only the editor knows its files.
      container
          .read(editorProvider.notifier)
          .open(Project([fakeClip(sourceUri: 'content://open')]));

      await container.read(projectsProvider.notifier).delete({'gone'});
      await Future<void>.delayed(Duration.zero);

      final expected = {'content://kept', 'content://open'};
      expect(picker.kept, expected);
      expect(storage.usedFrames, expected);
    },
  );
}
