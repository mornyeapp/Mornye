import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/animated_cover.dart';

const webp =
    'UklGRoQAAABXRUJQVlA4WAoAAAACAAAAAQAAAQAAQU5JTQYAAAAAAAAAAABBTk1GKAAAAAAAAAAAAAEAAAEAAGQAAAJWUDhMDwAAAC8BQAAABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAAEAAAEAAGQAAABWUDhMDwAAAC8BQAAABxDR//4HIqL/AQA=';
const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP8zwACTGCSAQANHQEDgslx/wAAAABJRU5ErkJggg==';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root, pictures;
  late TrackArtworkFolder folder;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('track-artwork-');
    pictures = await Directory('${root.path}/pictures').create();
    folder = TrackArtworkFolder(cacheDirectory: () async => root);
    addTearDown(() async {
      folder.dispose();
      await root.delete(recursive: true);
    });
  });

  Future<void> write(String name, String encoded) async {
    final file = File('${pictures.path}/$name');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(base64Decode(encoded));
  }

  Future<void> select() =>
      folder.select((path: pictures.path, name: 'Covers', bookmark: ''));

  for (final (extension, data) in [('gif', animatedCoverGif), ('webp', webp)]) {
    test(
      '$extension retains both frames and supplies a still first frame',
      () async {
        await write('01 - Intro.$extension', data);
        await select();
        final art = (await folder.resolve(
          'network://nas/Music/01%20-%20Intro.m4a',
          'Intro',
          'Artist',
          'Album',
        ))!;
        final poster = await ui.instantiateImageCodec(
          await File(art.poster).readAsBytes(),
        );
        final moving = await ui.instantiateImageCodec(
          await File(art.animation!).readAsBytes(),
        );
        try {
          expect(poster.frameCount, 1);
          expect(moving.frameCount, 2);
          final frame = await poster.getNextFrame();
          try {
            final rgba = await frame.image.toByteData();
            expect(rgba!.buffer.asUint8List().take(4), [255, 0, 0, 255]);
          } finally {
            frame.image.dispose();
          }
        } finally {
          poster.dispose();
          moving.dispose();
        }
        await File(art.animation!).delete();
        await folder.refresh();
        final recovered = await folder.resolve(
          'network://nas/Music/01%20-%20Intro.m4a',
          'Intro',
          'Artist',
          'Album',
        );
        expect(recovered, art);
        expect(await File(art.animation!).exists(), isTrue);
      },
    );
  }

  test(
    'album-specific artwork wins, removal restores flat or embedded artwork',
    () async {
      await write('Intro.png', png);
      await write('Artist/Live/Intro.GIF', animatedCoverGif);
      await select();
      Future<TrackArtwork?>? art(String album) =>
          folder.resolve(r'C:\Music\Intro.flac', 'Track 1', 'ARTIST', album);
      expect((await art('Live'))!.animation, isNotNull);
      expect((await art('Studio'))!.animation, isNull);
      final restored = TrackArtworkFolder(cacheDirectory: () async => root);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.folder, folder.folder);
      await File('${pictures.path}/Artist/Live/Intro.GIF').delete();
      await folder.refresh();
      expect((await art('Live'))!.animation, isNull);
      await File('${pictures.path}/Intro.png').delete();
      await folder.refresh();
      expect(art('Live'), isNull);
    },
  );

  test('iOS opens the bookmarked folder for indexing and reading', () async {
    const channel = MethodChannel('com.zarz.mornye/backend');
    final calls = <String>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      final arguments = call.arguments as Map<Object?, Object?>;
      if (call.method == 'startAccessingIosBookmark') {
        expect(arguments['bookmark'], 'saved');
        return {'path': pictures.path, 'token': 'lease'};
      }
      expect(call.method, 'stopAccessingIosBookmark');
      expect(arguments['token'], 'lease');
      return null;
    });
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await write('Intro.png', png);
    await folder.select((
      path: '/previous/location',
      name: 'Covers',
      bookmark: 'saved',
    ));
    final art = await folder.resolve(
      'file:///music/Intro.m4a',
      'First song',
      '',
      '',
    );
    expect(await File(art!.poster).exists(), isTrue);
    expect(calls, [
      'startAccessingIosBookmark',
      'stopAccessingIosBookmark',
      'startAccessingIosBookmark',
      'stopAccessingIosBookmark',
    ]);
  });

  test(
    'SAF matches an opaque song by filename and handles unknown image size',
    () async {
      const channel = MethodChannel('com.zarz.mornye/backend');
      const tree = 'content://example/tree/42';
      const document = '$tree/document/70';
      const song = 'content://example/document/123';
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        final arguments = call.arguments as Map<Object?, Object?>;
        switch (call.method) {
          case 'listSafFolder':
            expect(arguments['folder_uri'], '$tree/document/42');
            return [
              {'name': 'Intro.gif', 'uri': document, 'folder': false},
            ];
          case 'safStat':
            return arguments['uri'] == song
                ? {'display_name': 'Intro.m4a'}
                : {'exists': true, 'size': null, 'modified': 100};
          case 'safCopyToTemp':
            final file = File('${root.path}/staged.gif');
            await file.writeAsBytes(base64Decode(animatedCoverGif));
            return file.path;
        }
        throw UnsupportedError(call.method);
      });
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await folder.select((path: tree, name: 'Covers', bookmark: ''));
      final art = (await folder.resolve(song, 'First track', '', ''))!;
      expect(await File(art.poster).exists(), isTrue);
      expect(folder.ready(song, 'First track', '', ''), art);
      expect(
        await folder.resolve('network://nas/id/123', 'Intro', '', ''),
        art,
      );
      expect(await File('${root.path}/staged.gif').exists(), isFalse);
      await folder.select(null);
      expect(folder.resolve('network://nas/id/123', 'Intro', '', ''), isNull);
    },
  );
}
