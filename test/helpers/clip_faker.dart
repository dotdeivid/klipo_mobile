import 'package:klipo_mobile/editor/domain/clip.dart';

int _fakeCount = 0;

/// Builds a valid [VisualClip]. By default it covers a 10 s source in full; a
/// picture ([isImage]) lasts 3 s of its stretchable source.
VisualClip fakeClip({
  String? id,
  String? sourceUri,
  int sourceDurationUs = 10000000,
  int startUs = 0,
  int? endUs,
  bool isImage = false,
}) {
  final n = _fakeCount++;
  return VisualClip(
    id: id ?? 'clip-$n',
    sourceUri: sourceUri ?? 'content://media/video/$n',
    sourceDurationUs: isImage ? maxImageDuration : SourceUs(sourceDurationUs),
    startUs: SourceUs(startUs),
    endUs: endUs != null
        ? SourceUs(endUs)
        : (isImage ? defaultImageDuration : SourceUs(sourceDurationUs)),
    isImage: isImage,
  );
}

/// Builds a valid [AudioClip]. By default it covers a 10 s source in full and
/// starts at 0 of the timeline.
AudioClip fakeAudio({
  String? id,
  String? sourceUri,
  int sourceDurationUs = 10000000,
  int startUs = 0,
  int? endUs,
  String? name,
  int timelineStartUs = 0,
}) {
  final n = _fakeCount++;
  return AudioClip(
    id: id ?? 'audio-$n',
    sourceUri: sourceUri ?? 'content://media/audio/$n',
    sourceDurationUs: SourceUs(sourceDurationUs),
    startUs: SourceUs(startUs),
    endUs: SourceUs(endUs ?? sourceDurationUs),
    name: name,
    timelineStartUs: TimelineUs(timelineStartUs),
  );
}
