import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';

import 'performance_probe.dart';

const _packOnly = bool.fromEnvironment('MORNYE_MOTION_PACK_ONLY');

/// Exercise the archive writer separately from the platform PNG encoder.
/// Several different photo ids can contain copies of the same bytes.
class _ReadyPhotos extends LookPictures {
  final encoded = <String, Uint8List>{};

  @override
  Future<Uint8List> copyToShare(String id) async => encoded[id]!;
}

/// Keep the real share indicator turning during packaging and re-import.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  testWidgets('share a photo player and open it again', (tester) async {
    final root = await Directory.systemTemp.createTemp('photo_player');
    addTearDown(() => root.delete(recursive: true));
    final folder = Directory('${root.path}/other');
    final other = LookPictures(directory: () async => folder);
    final mine = LookPictures(
      directory: () async => Directory('${root.path}/mine'),
    );
    final ids = <String>[];
    for (final asset in ['rain', 'train', 'dawn', 'snow', 'mug', 'plant']) {
      ids.add(await mine.add(await _photo(asset)));
    }

    final desk = readyPlayerLooks.firstWhere((look) => look.id == 'desk');
    PlayerLook withPhotos(Iterable<String> ids) => desk
        .copyWith(id: 'desk-1', base: 'desk')
        .withPage(
          LookForm.phone,
          desk
              .page(LookForm.phone)
              .copyWith(
                stickers: [
                  for (final (i, id) in ids.indexed)
                    LookSticker(
                      id: 's$i',
                      at: LookItem(cx: 80 + i * 25.0, cy: 200, w: 80),
                      style: StickerStyle.plain,
                      picture: id,
                    ),
                ],
              ),
        );
    final probe = PerformanceProbe(binding, tester, suite: 'look_archives');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: AppLoadingIndicator(size: 24))),
      ),
    );
    await probe.wait(const Duration(milliseconds: 450));
    late Uint8List packed;
    if (_packOnly) {
      final photos = _ReadyPhotos();
      final copies = [for (final id in ids) (await mine.copyToShare(id))!];
      final sizes = <String, int>{};
      final delays = <String, List<int>>{};
      final writes = <String, List<int>>{};
      for (final count in [6, 36, 54]) {
        for (var i = 0; i < count; i++) {
          photos.encoded['p${i + 1}'] = copies[i % copies.length];
        }
        final look = withPhotos(photos.encoded.keys);
        final name = 'zip_$count';
        await probe.measure(name, () async {
          await binding.endOfFrame;
          // Time a queued UI event as well as the whole write. A blocked
          // message loop between two builds is invisible to buildDuration.
          final tick = Completer<int>();
          final watch = Stopwatch()..start();
          Timer.run(() => tick.complete(watch.elapsedMicroseconds));
          packed = await PlayerLookFile.write(
            look,
            name: 'Desk',
            by: '',
            pictures: photos,
          );
          (writes[name] ??= []).add(watch.elapsedMicroseconds);
          (delays[name] ??= []).add(await tick.future);
          // Retain both sides of a long synchronous write.
          await binding.endOfFrame;
          await binding.endOfFrame;
        }, continuous: true);
        sizes[name] = packed.length;
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(
        metadata: {
          'zip_sizes': sizes,
          // The first pair is the unmeasured warmup of each scenario.
          'zip_write_us': writes,
          'zip_ui_wait_us': delays,
        },
      );
      photos.dispose();
      mine.dispose();
      other.dispose();
      return;
    }
    final look = withPhotos(ids);
    await probe.measure('pack', () async {
      await binding.endOfFrame;
      packed = await PlayerLookFile.write(
        look,
        name: 'Desk',
        by: '',
        pictures: mine,
      );
      await binding.endOfFrame;
    }, continuous: true);

    // Model a second visit, after 120 unrelated photos have been added.
    final first = await PlayerLookFile.read(packed, pictures: other);
    expect(first.pictures.where(LookPictures.isOwn), hasLength(ids.length));
    final photo = await rootBundle.load('assets/player/toy.webp');
    for (var i = 0; i < 120; i++) {
      await File(
        '${folder.path}/p9$i',
      ).writeAsBytes(Uint8List.sublistView(photo));
    }
    await probe.measure('open_again', () async {
      await binding.endOfFrame;
      final read = await PlayerLookFile.read(packed, pictures: other);
      await binding.endOfFrame;
      expect(read.pictures, first.pictures);
    }, continuous: true);
    expect(await other.added(), hasLength(ids.length + 120));
    await tester.pumpWidget(const SizedBox.shrink());
    await probe.finish(
      metadata: {'photo_count': ids.length, 'packed_size': packed.length},
    );
    mine.dispose();
    other.dispose();
  });
}

/// Leave a clear rim so every platform exports the same PNG payload.
Future<Uint8List> _photo(String name) async {
  final data = await rootBundle.load('assets/player/$name.webp');
  final codec = await ui.instantiateImageCodec(
    Uint8List.sublistView(data),
    targetWidth: 1024,
  );
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImage(image, const ui.Offset(1, 1), ui.Paint());
  final drawing = recorder.endRecording();
  final padded = await drawing.toImage(image.width + 2, image.height + 2);
  drawing.dispose();
  image.dispose();
  final bytes = await padded.toByteData(format: ui.ImageByteFormat.png);
  padded.dispose();
  return Uint8List.sublistView(bytes!);
}
