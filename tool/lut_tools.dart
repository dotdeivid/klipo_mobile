// Pure helpers of tool/build_filters.dart: reading .cube files and turning
// them into the LUT image the engine loads (Media3's SingleColorLut).

import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A 3D color LUT of [size]^3 entries, each an RGB triple in 0..1.
/// [data] holds them with red varying fastest, like a .cube file.
class CubeLut {
  CubeLut(this.size, this.data) : assert(data.length == size * size * size * 3);

  final int size;
  final Float64List data;

  /// The color at lattice point ([r], [g], [b]), as three doubles.
  List<double> at(int r, int g, int b) {
    final i = (r + size * (g + size * b)) * 3;
    return [data[i], data[i + 1], data[i + 2]];
  }

  /// The LUT applied to a color (components in 0..1), interpolating
  /// trilinearly between lattice points.
  List<double> lookup(double r, double g, double b) {
    final scale = size - 1;
    final coords = [r, g, b].map((v) => v.clamp(0.0, 1.0) * scale).toList();
    final base = [for (final c in coords) c.floor().clamp(0, size - 2)];
    final frac = [for (var i = 0; i < 3; i++) coords[i] - base[i]];
    final out = [0.0, 0.0, 0.0];
    for (var corner = 0; corner < 8; corner++) {
      final dr = corner & 1, dg = (corner >> 1) & 1, db = (corner >> 2) & 1;
      final weight =
          (dr == 1 ? frac[0] : 1 - frac[0]) *
          (dg == 1 ? frac[1] : 1 - frac[1]) *
          (db == 1 ? frac[2] : 1 - frac[2]);
      if (weight == 0) continue;
      final c = at(base[0] + dr, base[1] + dg, base[2] + db);
      for (var k = 0; k < 3; k++) {
        out[k] += weight * c[k];
      }
    }
    return out;
  }

  /// The same LUT sampled on a lattice of [newSize]^3 points.
  CubeLut resampled(int newSize) {
    if (newSize == size) return this;
    final out = Float64List(newSize * newSize * newSize * 3);
    final scale = newSize - 1;
    var i = 0;
    for (var b = 0; b < newSize; b++) {
      for (var g = 0; g < newSize; g++) {
        for (var r = 0; r < newSize; r++) {
          final c = lookup(r / scale, g / scale, b / scale);
          out[i++] = c[0];
          out[i++] = c[1];
          out[i++] = c[2];
        }
      }
    }
    return CubeLut(newSize, out);
  }
}

/// Parses the text of a 3D .cube file. Comments, TITLE and blank lines are
/// skipped; DOMAIN_MIN/DOMAIN_MAX are applied so values end up in 0..1.
CubeLut parseCube(String text) {
  int? size;
  var min = [0.0, 0.0, 0.0];
  var max = [1.0, 1.0, 1.0];
  final values = <double>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith('TITLE')) {
      continue;
    }
    final parts = line.split(RegExp(r'\s+'));
    switch (parts.first) {
      case 'LUT_3D_SIZE':
        size = int.parse(parts[1]);
      case 'LUT_1D_SIZE':
        throw const FormatException('1D LUTs are not supported');
      case 'DOMAIN_MIN':
        min = parts.skip(1).map(double.parse).toList();
      case 'DOMAIN_MAX':
        max = parts.skip(1).map(double.parse).toList();
      default:
        if (parts.length != 3) {
          throw FormatException('Unexpected line: $line');
        }
        for (var k = 0; k < 3; k++) {
          values.add((double.parse(parts[k]) - min[k]) / (max[k] - min[k]));
        }
    }
  }
  if (size == null || values.length != size * size * size * 3) {
    throw const FormatException('Missing LUT_3D_SIZE or wrong entry count');
  }
  return CubeLut(size, Float64List.fromList(values));
}

/// The LUT as the N x N^2 image SingleColorLut.createFromBitmap expects: the
/// color of lattice point (R, G, B) sits at x = B, y = N * R + G.
img.Image toLutImage(CubeLut lut) {
  final n = lut.size;
  final image = img.Image(width: n, height: n * n, numChannels: 3);
  int channel(double v) => (v.clamp(0.0, 1.0) * 255).round();
  for (var r = 0; r < n; r++) {
    for (var g = 0; g < n; g++) {
      for (var b = 0; b < n; b++) {
        final c = lut.at(r, g, b);
        image.setPixelRgb(
          b,
          n * r + g,
          channel(c[0]),
          channel(c[1]),
          channel(c[2]),
        );
      }
    }
  }
  return image;
}

/// A copy of [source] with [lut] applied to every pixel.
img.Image applyLut(CubeLut lut, img.Image source) {
  final out = img.Image(
    width: source.width,
    height: source.height,
    numChannels: 3,
  );
  for (final p in source) {
    final c = lut.lookup(p.r / 255, p.g / 255, p.b / 255);
    out.setPixelRgb(
      p.x,
      p.y,
      (c[0].clamp(0.0, 1.0) * 255).round(),
      (c[1].clamp(0.0, 1.0) * 255).round(),
      (c[2].clamp(0.0, 1.0) * 255).round(),
    );
  }
  return out;
}
