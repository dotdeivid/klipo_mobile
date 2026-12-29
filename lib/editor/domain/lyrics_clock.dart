import 'clip.dart';
import 'overlay.dart';

/// Maps the timeline to the song time of a lyrics overlay. Lyrics linked to
/// an audio follow it: moving, sliding or splitting the audio keeps them in
/// sync, at its speed. Otherwise (or once the audio is gone) the overlay's
/// own song offset applies. Past the audio's ends time runs at 1x.
class LyricsClock {
  factory LyricsClock.of(
    Overlay overlay,
    LyricsContent content,
    List<Clip> audios,
  ) {
    for (final audio in audios) {
      if (audio.id == content.audioId) return LyricsClock._(audio, 0);
    }
    return LyricsClock._(null, content.songOffsetUs - overlay.startUs);
  }

  LyricsClock._(this._audio, this._offsetUs);

  final Clip? _audio;

  /// Song time minus timeline time, without an audio.
  final int _offsetUs;

  int songAt(int timelineUs) {
    final audio = _audio;
    if (audio == null) return timelineUs + _offsetUs;
    final intoUs = timelineUs - audio.timelineStartUs;
    if (intoUs < 0) return audio.startUs + intoUs;
    if (intoUs > audio.durationUs) {
      return audio.endUs + intoUs - audio.durationUs;
    }
    return audio.startUs + audio.sourceOffset(intoUs);
  }

  int timelineAt(int songUs) {
    final audio = _audio;
    if (audio == null) return songUs - _offsetUs;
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
}
