import '../../editor/domain/project.dart';

/// Every file [project] uses: clip and audio sources plus whatever its
/// overlays reference. A project's files must stay readable while it exists.
Set<String> sourceUrisOf(Project project) => {
  for (final clip in [...project.clips, ...project.audios]) clip.sourceUri,
  for (final overlay in project.overlays) ...overlay.content.referencedUris,
};
