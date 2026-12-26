import 'export_resolution.dart';

/// Highest frame rate of an export. Faster sources are reduced to it; slower
/// ones keep their own rate, so 60 fps keeps the original.
enum ExportFrameRate {
  fps30(30, '30 fps'),
  fps60(60, '60 fps · original');

  const ExportFrameRate(this.fps, this.label);

  final int fps;
  final String label;
}

/// Bitrate level of an export, relative to the recommended one (the source's
/// bitrate scaled to the output size).
enum ExportQuality {
  low('Baja'),
  recommended('Original'),
  high('Alta');

  const ExportQuality(this.label);

  final String label;
}

/// How every output of a batch is encoded, besides its size.
class ExportOptions {
  const ExportOptions({
    this.frameRate = ExportFrameRate.fps60,
    this.quality = ExportQuality.recommended,
  });

  final ExportFrameRate frameRate;
  final ExportQuality quality;

  /// The options saved under [fps] and [qualityName], or the default for a
  /// value that is missing or unknown.
  factory ExportOptions.fromSaved(int? fps, String? qualityName) =>
      ExportOptions(
        frameRate: ExportFrameRate.values.firstWhere(
          (r) => r.fps == fps,
          orElse: () => ExportFrameRate.fps60,
        ),
        quality: ExportQuality.values.firstWhere(
          (q) => q.name == qualityName,
          orElse: () => ExportQuality.recommended,
        ),
      );
}

/// What the user picked in the export dialog.
class ExportChoice {
  const ExportChoice(this.resolutions, [this.options = const ExportOptions()]);

  final List<ExportResolution> resolutions;
  final ExportOptions options;
}
