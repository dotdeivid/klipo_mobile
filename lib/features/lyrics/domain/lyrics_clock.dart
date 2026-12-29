import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import 'lyrics_content.dart';

/// Maps the timeline to the song time of a lyrics overlay. Lyrics linked to
/// an audio follow it: moving, sliding or splitting the audio keeps them in
/// sync, at its speed, and the parts split from it are followed too (they
/// share its source and never overlap it in the song, unlike a duplicate).
/// Otherwise (or once the audio is gone) the overlay's own song offset
/// applies. Outside the parts time runs at 1x from the closest one.
class LyricsClock {
  factory LyricsClock.of(
    Overlay overlay,
    LyricsContent content,
    List<AudioClip> audios,
  ) {
    for (final linked in audios) {
      if (linked.id != content.audioId) continue;
      final parts = [linked];
      for (final audio in audios) {
        if (audio.sourceUri == linked.sourceUri &&
            parts.every(
              (p) => audio.endUs <= p.startUs || audio.startUs >= p.endUs,
            )) {
          parts.add(audio);
        }
      }
      return LyricsClock._(parts, 0);
    }
    return LyricsClock._(const [], content.songOffsetUs - overlay.startUs);
  }

  LyricsClock._(this._parts, this._offsetUs);

  /// The linked audio and the parts split from it.
  final List<AudioClip> _parts;

  /// The audios the lyrics follow: the linked one and the parts split from
  /// it; empty without an audio.
  List<AudioClip> get parts => List.unmodifiable(_parts);

  /// Song time minus timeline time, without an audio.
  final int _offsetUs;

  int songAt(int timelineUs) {
    if (_parts.isEmpty) return timelineUs + _offsetUs;
    final audio = _closest(
      (a) => _distance(timelineUs, a.timelineStartUs, a.durationUs),
    );
    final intoUs = timelineUs - audio.timelineStartUs;
    if (intoUs < 0) return audio.startUs + intoUs;
    if (intoUs > audio.durationUs) {
      return audio.endUs + intoUs - audio.durationUs;
    }
    return audio.startUs + audio.sourceOffset(intoUs);
  }

  int timelineAt(int songUs) {
    if (_parts.isEmpty) return songUs - _offsetUs;
    final audio = _closest((a) => _distance(songUs, a.startUs, a.sourceSpanUs));
    final intoUs = songUs - audio.startUs;
    if (intoUs < 0) return audio.timelineStartUs + intoUs;
    if (intoUs > audio.sourceSpanUs) {
      return audio.timelineStartUs +
          audio.durationUs +
          intoUs -
          audio.sourceSpanUs;
    }
    return audio.timelineStartUs + audio.timelineOffset(intoUs);
  }

  /// The part with the smallest [distance] (0 inside it); the first on a tie.
  AudioClip _closest(int Function(AudioClip) distance) {
    var best = _parts.first;
    var bestDistance = distance(best);
    for (final part in _parts.skip(1)) {
      final d = distance(part);
      if (d < bestDistance) {
        best = part;
        bestDistance = d;
      }
    }
    return best;
  }

  static int _distance(int t, int startUs, int lengthUs) => t < startUs
      ? startUs - t
      : t > startUs + lengthUs
      ? t - startUs - lengthUs
      : 0;
}
