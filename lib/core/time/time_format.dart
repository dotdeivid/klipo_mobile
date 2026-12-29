/// Formats a duration in microseconds as `mm:ss`, or `h:mm:ss` from one hour.
String formatTimecode(int us) {
  final totalSeconds = (us < 0 ? 0 : us) ~/ Duration.microsecondsPerSecond;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds)}'
      : '${two(minutes)}:${two(seconds)}';
}

/// Short clip length like `4.2s`, or `1:05.3` from one minute.
String formatClipDuration(int us) {
  final tenths = ((us < 0 ? 0 : us) / 100000).round();
  final seconds = tenths ~/ 10;
  final decimal = tenths % 10;
  if (seconds < 60) return '$seconds.${decimal}s';
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return '${seconds ~/ 60}:$rest.$decimal';
}

/// A short length in seconds with one decimal: "0,5 s", "2,0 s".
String formatSeconds(int us) =>
    '${(us / 1e6).toStringAsFixed(1).replaceAll('.', ',')} s';

/// "1,5×", "0,25×", "2×".
String formatSpeed(double speed) {
  final text = speed == speed.roundToDouble()
      ? speed.toStringAsFixed(0)
      : speed.toString();
  return '${text.replaceAll('.', ',')}×';
}
