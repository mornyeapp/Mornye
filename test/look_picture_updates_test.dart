import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  late LookPictures store;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('look_updates');
    final before = LookPictures.instance;
    store = LookPictures.instance = LookPictures(directory: () async => folder);
    addTearDown(() async {
      LookPictures.instance = before;
      store.dispose();
      await folder.delete(recursive: true);
    });
  });

  test('closing the chooser drops even a picture still decoding', () async {
    var changes = 0;
    store.addListener(() => changes++);
    final reading = store.load('asset:rain');
    expect(store.load('asset:rain'), same(reading));
    store.keepOnly({});
    expect(await reading, isNotNull);
    expect(store.peek('asset:rain'), isNull);
    expect(changes, 0);
    expect(await store.load('asset:rain'), isNotNull);
    expect(store.peek('asset:rain'), isNotNull);
    expect(changes, 1);
  });

  test('an earlier read cannot replace one for the next visit', () async {
    var changes = 0;
    store.addListener(() => changes++);
    final old = store.load('asset:moon');
    store.keepOnly({});
    final latest = store.load('asset:moon');
    await old;
    final current = await latest;
    expect(current, isNotNull);
    expect(store.peek('asset:moon'), same(current));
    expect(changes, 1);
  });

  test('a narrow portrait still fits the picture cache', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff223344), ui.BlendMode.src);
    final drawing = recorder.endRecording();
    final tall = await drawing.toImage(1, LookPicture.largest * 2);
    final data = await tall.toByteData(format: ui.ImageByteFormat.png);
    tall.dispose();
    drawing.dispose();
    final picture = await LookPicture.read(Uint8List.sublistView(data!));
    addTearDown(picture.image.dispose);
    expect(picture.image.height, LookPicture.largest);
    expect(picture.image.width, 1);
  });

  test('unused restored pictures stay on disk', () async {
    const id = 'p434';
    final changes = store.changesFor(id);
    var count = 0;
    void watch() => count++;
    changes.addListener(watch);
    changes.removeListener(watch);
    final data = await rootBundle.load('assets/player/moon.webp');
    final backup = File(p.join(folder.path, 'backup'));
    await backup.writeAsBytes(Uint8List.sublistView(data));
    await store.restore({id: backup.path});
    expect(store.peek(id), isNull);
    changes.addListener(watch);
    expect(await store.load(id), isNotNull);
    expect(count, 1);
    changes.removeListener(watch);
    await store.remove(id);
    expect(count, 1);
  });

  testWidgets('only the matching preview follows a changed picture', (
    tester,
  ) async {
    final id = (await tester.runAsync(() async {
      final data = await rootBundle.load('assets/player/rain.webp');
      return store.add(Uint8List.sublistView(data));
    }))!;
    final calls = <String?, int>{};
    final images = <String?, LookPicture?>{};
    Widget strip(List<String?> ids) => Row(
      textDirection: TextDirection.ltr,
      children: [
        for (final id in ids)
          LookPictureBuilder(
            id: id,
            builder: (context, picture) {
              calls[id] = (calls[id] ?? 0) + 1;
              images[id] = picture;
              return const SizedBox.shrink();
            },
          ),
      ],
    );
    await tester.pumpWidget(strip([id, null]));
    expect(images[id], isNotNull);
    calls.clear();
    await tester.runAsync(() => store.load('asset:moon'));
    await tester.pump();
    expect(calls, isEmpty);

    await tester.pumpWidget(strip(['asset:moon', id]));
    calls.clear();
    await tester.runAsync(() => store.remove(id));
    await tester.pump();
    expect(calls, {id: 1});
    expect(images[id], isNull);
    expect(images['asset:moon'], isNotNull);
  });

  testWidgets('restoring an on-screen picture replaces its empty spot', (
    tester,
  ) async {
    const id = 'p218';
    await tester.runAsync(() async {
      final data = await rootBundle.load('assets/player/moon.webp');
      await File(
        p.join(folder.path, id),
      ).writeAsBytes(Uint8List.sublistView(data));
      await store.load(id);
    });
    LookPicture? visible;
    await tester.pumpWidget(
      LookPictureBuilder(
        id: id,
        builder: (context, picture) {
          visible = picture;
          return const SizedBox.shrink();
        },
      ),
    );
    expect(visible, isNotNull);
    await tester.runAsync(() => store.remove(id));
    await tester.pump();
    expect(visible, isNull);
    await tester.runAsync(() async {
      final data = await rootBundle.load('assets/player/plant.webp');
      final backup = File(p.join(folder.path, 'backup'));
      await backup.writeAsBytes(Uint8List.sublistView(data));
      await store.restore({id: backup.path});
    });
    await tester.pump();
    expect(visible, isNotNull);
  });
}
