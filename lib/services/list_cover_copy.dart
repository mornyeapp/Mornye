import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mornye/services/ffmpeg_metadata.dart';

/// The longer side of the copy of a cover that lists decode.
const listCoverSize = 640;

/// Writes a copy of the picture [source] that is at most [listCoverSize]
/// pixels on its longer side, off the UI isolate. The copy is [stem] with the
/// extension of its format; null when the picture cannot be read.
Future<File?> writeListCover(String source, String stem) async {
  final longest = await _longestSide(source);
  if (longest == null) return null;
  if (longest <= listCoverSize) return File(source).copy('$stem.jpg');
  final output = '$stem.${await _mayBeSeeThrough(source) ? 'png' : 'jpg'}';
  final written = await FFmpegMetadata.resizeCoverArt(
    inputPath: source,
    outputPath: output,
    maxDimension: listCoverSize,
  );
  return written ? File(output) : null;
}

/// Reads the picture's header only.
Future<int?> _longestSide(String path) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromFilePath(path);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    return math.max(descriptor.width, descriptor.height);
  } catch (_) {
    return null;
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// JPEG has no alpha, and a see-through cover must not turn black.
Future<bool> _mayBeSeeThrough(String path) async {
  final input = await File(path).open();
  try {
    final header = await input.read(26);
    if (header.length < 26) return false;
    if (header[0] == 0x89 && header[1] == 0x50) {
      // PNG colour types 0 and 2 are plain gray and RGB.
      return header[25] != 0 && header[25] != 2;
    }
    return !(header[0] == 0xff && header[1] == 0xd8);
  } finally {
    await input.close();
  }
}
