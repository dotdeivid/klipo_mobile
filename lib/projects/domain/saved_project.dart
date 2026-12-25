import '../../editor/domain/project.dart';

/// A project as kept on the device.
class SavedProject {
  const SavedProject({
    required this.id,
    required this.updatedAt,
    required this.project,
  });

  final String id;
  final DateTime updatedAt;
  final Project project;
}
