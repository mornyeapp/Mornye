import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('WidgetCapture');

/// Renders the [RepaintBoundary] behind [boundaryKey] to a PNG named
/// [fileName] in the temporary directory.
///
/// [opaque] says the boundary paints every pixel solid. On Android such a
/// picture is checked for holes before it is kept, see [_captureWhole].
///
/// Returns null when the boundary is not laid out or the image cannot be
/// encoded, so each caller decides how to report that.
Future<File?> captureBoundaryToPngFile(
  GlobalKey boundaryKey, {
  required double pixelRatio,
  required String fileName,
  bool opaque = false,
}) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;
  final Uint8List? png;
  if (opaque && defaultTargetPlatform == TargetPlatform.android) {
    png = await _captureWhole(boundary, pixelRatio);
  } else {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    image.dispose();
    png = bytes?.buffer.asUint8List();
  }
  if (png == null) return null;
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/$fileName');
  await file.writeAsBytes(png, flush: true);
  return file;
}

const _captureDraws = 3;
const _captureReadsPerDraw = 2;

/// Some Android graphics drivers hand a picture back with part of it still
/// empty. Reads it again, then draws it again, and keeps only a whole one.
Future<Uint8List?> _captureWhole(
  RenderRepaintBoundary boundary,
  double pixelRatio,
) async {
  for (var draw = 1; draw <= _captureDraws; draw++) {
    if (draw > 1) await WidgetsBinding.instance.endOfFrame;
    if (!boundary.attached) return null;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      for (var read = 1; read <= _captureReadsPerDraw; read++) {
        if (read > 1) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        final pixels = await image.toByteData(
          format: ImageByteFormat.rawStraightRgba,
        );
        if (pixels == null) break;
        final (png, holes) = await compute(_encodeCapture, (
          pixels.buffer.asUint8List(),
          image.width,
          image.height,
        ));
        if (png != null) {
          if (draw > 1 || read > 1) {
            _log.i('Picture whole at draw $draw, read $read');
          }
          return png;
        }
        _log.w(
          'Picture came back with $holes empty pixels '
          '(${image.width}x${image.height}, draw $draw, read $read)',
        );
      }
    } finally {
      image.dispose();
    }
  }
  return null;
}

(Uint8List?, int) _encodeCapture((Uint8List, int, int) capture) {
  final (pixels, width, height) = capture;
  final holes = countCaptureHoles(pixels, width, height);
  if (holes > captureHolesAllowed) return (null, holes);
  return (encodeRgbaPng(pixels, width, height), holes);
}

/// More empty pixels than this mark a picture as broken. A driver leaves
/// whole blocks empty, never a few pixels.
const captureHolesAllowed = 16;

/// The pixels of a solid picture that are not solid, in straight RGBA
/// [pixels]. The two outermost rows and columns are not counted.
@visibleForTesting
int countCaptureHoles(Uint8List pixels, int width, int height) {
  var holes = 0;
  for (var y = 2; y < height - 2; y++) {
    final row = y * width * 4;
    for (var x = 2; x < width - 2; x++) {
      if (pixels[row + x * 4 + 3] < 250) holes++;
    }
  }
  return holes;
}

/// A PNG of straight RGBA [pixels], written here so a checked picture is
/// not read from the GPU a second time.
@visibleForTesting
Uint8List encodeRgbaPng(Uint8List pixels, int width, int height) {
  final stride = width * 4;
  // Each row follows its filter byte: 2, the difference to the row above.
  final rows = Uint8List((stride + 1) * height);
  for (var y = 0; y < height; y++) {
    final from = y * stride;
    final to = y * (stride + 1);
    rows[to] = 2;
    for (var i = 0; i < stride; i++) {
      final above = y == 0 ? 0 : pixels[from - stride + i];
      rows[to + 1 + i] = pixels[from + i] - above;
    }
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    // Color type 6: RGB with alpha.
    ..setUint8(9, 6);
  final png = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  _addPngChunk(png, 'IHDR', header.buffer.asUint8List());
  _addPngChunk(png, 'IDAT', ZLibEncoder().convert(rows));
  _addPngChunk(png, 'IEND', const []);
  return png.takeBytes();
}

final _crcTable = Uint32List.fromList([
  for (var n = 0; n < 256; n++)
    Iterable<int>.generate(
      8,
    ).fold(n, (c, _) => c.isOdd ? 0xedb88320 ^ (c >> 1) : c >> 1),
]);

void _addPngChunk(BytesBuilder png, String type, List<int> data) {
  var crc = 0xffffffff;
  for (final part in [type.codeUnits, data]) {
    for (final byte in part) {
      crc = _crcTable[(crc ^ byte) & 0xff] ^ (crc >> 8);
    }
  }
  png
    ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
    ..add(type.codeUnits)
    ..add(data)
    ..add((ByteData(4)..setUint32(0, crc ^ 0xffffffff)).buffer.asUint8List());
}
