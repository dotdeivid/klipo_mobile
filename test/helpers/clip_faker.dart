import 'package:klipo_mobile/editor/domain/clip.dart';

int _fakeCount = 0;

/// Builds a valid [Clip]. By default it covers a 10 s source in full; a
/// picture ([isImage]) lasts 3 s of its stretchable source.
Clip fakeClip({
  String? id,
  String? sourceUri,
  int sourceDurationUs = 10000000,
  int startUs = 0,
  int? endUs,
  String? name,
  bool isImage = false,
}) {
  final n = _fakeCount++;
  return Clip(
    id: id ?? 'clip-$n',
    sourceUri: sourceUri ?? 'content://media/video/$n',
    sourceDurationUs: isImage ? maxImageDurationUs : sourceDurationUs,
    startUs: startUs,
    endUs: endUs ?? (isImage ? defaultImageDurationUs : sourceDurationUs),
    name: name,
    isImage: isImage,
  );
}
