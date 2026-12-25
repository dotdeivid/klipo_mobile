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
