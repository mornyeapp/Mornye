import 'dart:io';
import 'dart:ui' as ui;

import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/utils/cover_art_utils.dart';

/// A cover's address: a URL, a file URI or the plain path of a file.
Uri? coverUriOf(String source) {
  final uri = Uri.tryParse(source);
  if (uri != null && const {'http', 'https', 'file'}.contains(uri.scheme)) {
    return uri;
  }
  return source.isEmpty ? null : Uri.file(source);
}

/// The file with the cover at [uri], fetched into the cover cache if need
/// be; null when it is no picture the app would load.
Future<File?> coverFileOf(Uri? uri) async {
  if (uri == null) return null;
  final File file;
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    final url = uri.toString();
    file = await CoverCacheManager.instance.getSingleFile(
      url,
      key: coverCacheKey(url, width: coverSides.last),
    );
  } else if (uri.scheme == 'file' || !uri.hasScheme) {
    file = File(uri.scheme == 'file' ? uri.toFilePath() : uri.toString());
  } else {
    return null;
  }
  if (!await file.exists() || await file.length() > 20 * 1024 * 1024) {
    return null;
  }
  return file;
}

/// [file] as a square of [side] pixels, and its average color. The caller
/// disposes the image.
Future<({ui.Image image, ui.Color average})> decodeCover(
  File file,
  int side,
) async {
  final codec = await ui.instantiateImageCodec(
    await file.readAsBytes(),
    targetWidth: side,
    targetHeight: side,
  );
  try {
    final image = (await codec.getNextFrame()).image;
    final rgba = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    var red = 0.0;
    var green = 0.0;
    var blue = 0.0;
    var weight = 0.0;
    for (var i = 0; rgba != null && i < rgba.lengthInBytes; i += 64) {
      final alpha = rgba.getUint8(i + 3) / 255;
      red += rgba.getUint8(i) * alpha;
      green += rgba.getUint8(i + 1) * alpha;
      blue += rgba.getUint8(i + 2) * alpha;
      weight += alpha;
    }
    return (
      image: image,
      average: weight == 0
          ? const ui.Color(0xff292433)
          : ui.Color.fromARGB(
              255,
              (red / weight).round(),
              (green / weight).round(),
              (blue / weight).round(),
            ),
    );
  } finally {
    codec.dispose();
  }
}
