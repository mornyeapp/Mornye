import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/widget_capture.dart';

/// A solid picture whose colors change from pixel to pixel.
Uint8List _solid(int width, int height) {
  final pixels = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    pixels[i * 4] = (i * 7) & 0xff;
    pixels[i * 4 + 1] = (i * 13) & 0xff;
    pixels[i * 4 + 2] = (i ~/ width * 5) & 0xff;
    pixels[i * 4 + 3] = 255;
  }
  return pixels;
}

void _empty(Uint8List pixels, int width, ui.Rect area) {
  for (var y = area.top.toInt(); y < area.bottom; y++) {
    for (var x = area.left.toInt(); x < area.right; x++) {
      pixels.fillRange((y * width + x) * 4, (y * width + x) * 4 + 4, 0);
    }
  }
}

void main() {
  testWidgets('a written picture decodes to the pixels it was given', (
    tester,
  ) async {
    const width = 37;
    const height = 23;
    final pixels = _solid(width, height);
    final png = encodeRgbaPng(pixels, width, height);
    final decoded = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (width, height));
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      image.dispose();
      codec.dispose();
      return bytes!.buffer.asUint8List();
    });
    expect(decoded, pixels);
  });

  test('a solid picture has no holes', () {
    expect(countCaptureHoles(_solid(64, 48), 64, 48), 0);
  });

  test('a block left empty is counted', () {
    final pixels = _solid(64, 48);
    _empty(pixels, 64, const ui.Rect.fromLTWH(0, 0, 16, 16));
    // The two outermost rows and columns are left out.
    expect(countCaptureHoles(pixels, 64, 48), 14 * 14);
    expect(countCaptureHoles(pixels, 64, 48), greaterThan(captureHolesAllowed));
  });

  test('an edge that is not solid does not count', () {
    final pixels = _solid(64, 48);
    _empty(pixels, 64, const ui.Rect.fromLTWH(0, 0, 64, 2));
    _empty(pixels, 64, const ui.Rect.fromLTWH(62, 0, 2, 48));
    expect(countCaptureHoles(pixels, 64, 48), 0);
  });
}
