import '../../domain/canvas_format.dart';

/// Name and typical use of each canvas, as shown to the user.
extension CanvasFormatLabels on CanvasFormat {
  String get title => switch (this) {
    CanvasFormat.original => 'Original',
    _ => '$aspectWidth:$aspectHeight',
  };

  String get useCase => switch (this) {
    CanvasFormat.original => 'Igual al video',
    CanvasFormat.portrait9x16 => 'TikTok · Reels · Shorts',
    CanvasFormat.landscape16x9 => 'YouTube',
    CanvasFormat.square => 'Cuadrado',
    CanvasFormat.portrait4x5 => 'Instagram',
    CanvasFormat.portrait3x4 => 'Vertical',
    CanvasFormat.landscape4x3 => 'Clásico',
  };
}
