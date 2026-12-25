import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/lut_tools.dart';

void main() {
  test('cube files become the N x N^2 image the engine expects', () {
    // A 2^3 cube whose red channel is 1 only at lattice point (1, 0, 1).
    const cube = '''
# comment
TITLE "tiny"
DOMAIN_MIN 0 0 0
DOMAIN_MAX 1 1 1
LUT_3D_SIZE 2

0 0 0
0 0 0
0 0 0
0 0 0
0 0 0
1 0 0
0 0 0
0 1 1
''';
    final lut = parseCube(cube);
    expect(lut.size, 2);
    // Red varies fastest: entry 5 is r=1, g=0, b=1.
    expect(lut.at(1, 0, 1), [1, 0, 0]);
    expect(lut.at(1, 1, 1), [0, 1, 1]);

    // Pixel (x = B, y = N * R + G) holds the color of (R, G, B).
    final image = toLutImage(lut);
    expect((image.width, image.height), (2, 4));
    final p = image.getPixel(1, 2 * 1 + 0);
    expect((p.r, p.g, p.b), (255, 0, 0));
    final q = image.getPixel(1, 2 * 1 + 1);
    expect((q.r, q.g, q.b), (0, 255, 255));

    // Halfway in red and blue, the red corner weighs 1/4.
    expect(lut.lookup(0.5, 0, 0.5), [0.25, 0, 0]);
    expect(lut.lookup(1, 0, 1), [1, 0, 0]);
    expect(
      () => parseCube('LUT_3D_SIZE 2\n0 0 0\n'),
      throwsFormatException,
      reason: 'a cube with missing entries is refused',
    );
  });

  test('an identity cube resamples to itself at another size', () {
    final data = Float64List(27 * 3);
    var i = 0;
    for (var b = 0; b < 3; b++) {
      for (var g = 0; g < 3; g++) {
        for (var r = 0; r < 3; r++) {
          data[i++] = r / 2;
          data[i++] = g / 2;
          data[i++] = b / 2;
        }
      }
    }
    final big = CubeLut(3, data).resampled(5);
    expect(big.size, 5);
    expect(big.at(1, 2, 3), [0.25, 0.5, 0.75]);
  });
}
