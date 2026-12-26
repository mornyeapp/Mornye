import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path_provider/path_provider.dart';

final openingKeepProvider = Provider<OpeningKeep>((ref) => const OpeningKeep());

final _log = AppLogger('OpeningKeep');

/// Small pictures of Home's covers from the last start, so that the opening
/// has them before Home has read its songs.
class OpeningKeep {
  const OpeningKeep();

  static const _side = 192;

  Future<File> _file() async =>
      File('${(await getApplicationCacheDirectory()).path}/opening_covers');

  /// The kept pictures in Home's order, none when they cannot be read.
  Future<List<ui.Image>> load({int maxPictures = 12}) async {
    try {
      final file = await _file();
      // Keep disk I/O off the first frame. Only decode pictures that can
      // actually fly, even if the cache came from a wider window.
      final bytes = await file.readAsBytes();
      final lengths = ByteData.sublistView(bytes);
      final pictures = <Uint8List>[];
      for (var at = 0; at < bytes.length && pictures.length < maxPictures;) {
        final start = at + 4;
        at = start + lengths.getUint32(at);
        pictures.add(Uint8List.sublistView(bytes, start, at));
      }
      return await Future.wait(
        pictures.map(_decode),
        cleanUp: (picture) => picture.dispose(),
      );
    } on PathNotFoundException {
      return const [];
    } catch (error) {
      _log.w('Could not read the kept covers: $error');
      return const [];
    }
  }

  static Future<ui.Image> _decode(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// Keeps [pictures] for the next start and lets go of them.
  Future<void> save(List<ui.Image> pictures) async {
    try {
      final bytes = BytesBuilder(copy: false);
      for (final picture in pictures) {
        final recorder = ui.PictureRecorder();
        paintImage(
          canvas: Canvas(recorder),
          rect: Offset.zero & Size.square(_side.toDouble()),
          image: picture,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        );
        final drawing = recorder.endRecording();
        final small = await drawing.toImage(_side, _side);
        drawing.dispose();
        final png = await small.toByteData(format: ui.ImageByteFormat.png);
        small.dispose();
        if (png == null) return;
        bytes
          ..add(
            (ByteData(4)..setUint32(0, png.lengthInBytes)).buffer.asUint8List(),
          )
          ..add(png.buffer.asUint8List());
      }
      final file = await _file();
      final next = File('${file.path}.new');
      await next.writeAsBytes(bytes.takeBytes());
      await next.rename(file.path);
    } catch (error) {
      _log.w('Could not keep the covers: $error');
    } finally {
      for (final picture in pictures) {
        picture.dispose();
      }
    }
  }
}
