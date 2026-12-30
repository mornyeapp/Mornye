import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

import 'support/player_surface.dart';

void main() {
  ByteData pixels(List<(Color, int)> runs) {
    final data = ByteData(runs.fold(0, (sum, run) => sum + run.$2) * 4);
    var offset = 0;
    for (final (color, count) in runs) {
      for (var i = 0; i < count; i++, offset += 4) {
        data
          ..setUint8(offset, (color.r * 255).round())
          ..setUint8(offset + 1, (color.g * 255).round())
          ..setUint8(offset + 2, (color.b * 255).round())
          ..setUint8(offset + 3, 255);
      }
    }
    return data;
  }

  test('a dark cover with one clear colour keeps that colour, not gray', () {
    // Mostly black art with a pale avocado strip, as in issue #658.
    final color = coverSourceColor(
      pixels([
        (const Color(0xff050505), 65),
        (const Color(0xffd4ddac), 30),
        (const Color(0xff6a6e72), 5),
      ]),
    )!;
    final hsl = HSLColor.fromColor(color);
    expect(hsl.hue, inInclusiveRange(60, 80));
    expect(hsl.saturation, greaterThan(0.3));
  });

  test('a small colourful detail does not tint a neutral cover', () {
    final color = coverSourceColor(
      pixels([(const Color(0xff808080), 95), (const Color(0xffff0000), 5)]),
    )!;
    expect(HSLColor.fromColor(color).saturation, lessThan(0.1));
  });

  Future<void> writeCover(File file, Color color) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(color, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(32, 32);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    await file.writeAsBytes(bytes!.buffer.asUint8List());
  }

  testWidgets(
    'same-path cover replacement refreshes palette and decoded image',
    (tester) async {
      await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'palette-replace-',
        );
        final file = File('${directory.path}/cover.png');
        final cache = PaintingBinding.instance.imageCache;

        try {
          await writeCover(file, Colors.blue);
          expect(
            (await CoverPalette.resolveSourceColor(file.path))?.toARGB32(),
            Colors.blue.toARGB32(),
          );
          final first = await CoverPalette.resolve(file.path, Brightness.light);
          expect(first, isNotNull);
          final oldKey = await CoverPalette.cacheKeyFor(
            file.path,
            Brightness.light,
          );
          // The small source-key lookup may evict a file while Flutter still
          // retains its decoded image. A later edit must stay fresh too.
          for (var index = 0; index < 513; index++) {
            await CoverPalette.resolve(
              '${directory.path}/missing-$index.png',
              Brightness.light,
            );
          }
          expect(CoverPalette.peek(file.path, Brightness.light), isNull);
          await writeCover(file, Colors.red);
          await file.setLastModified(
            DateTime.now().add(const Duration(seconds: 1)),
          );
          expect(
            await CoverPalette.cacheKeyFor(file.path, Brightness.light),
            isNot(oldKey),
          );
          expect(
            (await CoverPalette.resolveSourceColor(file.path))?.toARGB32(),
            Colors.red.toARGB32(),
          );
          final second = await CoverPalette.resolve(
            file.path,
            Brightness.light,
          );
          expect(second, isNot(same(first)));
          expect(
            CoverPalette.sourceColor(file.path, Brightness.light)?.toARGB32(),
            Colors.red.toARGB32(),
          );
        } finally {
          cache.clear();
          cache.clearLiveImages();
          await directory.delete(recursive: true);
        }
      });
    },
  );

  test(
    'a decode finishing off screen waits for a fresh surface to read pixels',
    () async {
      await startPlayerSurface(displayed: true);
      const url = 'https://example.com/surface-cover.png';
      final sample = ResizeImage(
        cachedCoverImageProvider(url),
        width: 112,
        height: 112,
        policy: ResizeImagePolicy.fit,
      );
      final key = await sample.obtainKey(ImageConfiguration.empty);
      final cache = PaintingBinding.instance.imageCache;
      addTearDown(() => cache.evict(key));
      Future<ImageInfo> solid(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1, 1);
        picture.dispose();
        return ImageInfo(image: image);
      }

      final pending = Completer<ImageInfo>();
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(pending.future),
      );
      final color = CoverPalette.resolveSourceColor(url);
      await Future<void>.delayed(Duration.zero);
      await displayPlayerSurface(false);
      pending.complete(await solid(Colors.red));
      await Future<void>.delayed(Duration.zero);

      // A new surface can have a different decoded image for the same key.
      cache.evict(key);
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(solid(Colors.blue)),
      );
      await displayPlayerSurface(true);
      expect((await color)?.toARGB32(), Colors.blue.toARGB32());
    },
  );

  Future<void> withCover(Future<void> Function(File) use) async {
    final directory = await Directory.systemTemp.createTemp('palette-shared-');
    final file = File('${directory.path}/cover.png');
    try {
      await writeCover(file, Colors.blue);
      await use(file);
    } finally {
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      await directory.delete(recursive: true);
    }
  }

  Future<ImageStreamCompleter> sampleOf(File file) async {
    final key = await ResizeImage(
      FileImage(file),
      width: 112,
      height: 112,
      policy: ResizeImagePolicy.fit,
    ).obtainKey(ImageConfiguration.empty);
    return PaintingBinding.instance.imageCache.putIfAbsent(
      key,
      () => fail('the sample should already be decoded'),
    )!;
  }

  testWidgets('the palette can reuse the visible source colour sample', (
    tester,
  ) async {
    await tester.runAsync(
      () => withCover((file) async {
        final color = await CoverPalette.resolveSourceColor(file.path);
        expect(color?.toARGB32(), Colors.blue.toARGB32());
        final first = await sampleOf(file);
        final scheme = await CoverPalette.resolve(file.path, Brightness.light);
        expect(scheme, isNotNull);
        expect(await sampleOf(file), same(first));
      }),
    );
  });

  testWidgets('both brightnesses share one job while the source is available', (
    tester,
  ) async {
    const backend = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
    await tester.runAsync(
      () => withCover((file) async {
        final busy = Completer<void>();
        final release = Completer<void>();
        var jobs = 0;
        messenger.setMockMethodCallHandler(backend, (call) async {
          if (call.method == 'runNativeDataJob') {
            if (++jobs == 1) busy.complete();
            await release.future;
          }
          throw MissingPluginException();
        });
        final light = CoverPalette.resolve(file.path, Brightness.light);
        try {
          await busy.future.timeout(const Duration(seconds: 3));
          final first = await sampleOf(file);
          final dark = CoverPalette.resolve(
            file.uri.toString(),
            Brightness.dark,
          );
          // A surface using just the original colour never waits for a scheme.
          final source = await CoverPalette.resolveSourceColor(
            file.path,
          ).timeout(const Duration(seconds: 3));
          release.complete();
          final schemes = await Future.wait([light, dark]);
          expect(source?.toARGB32(), Colors.blue.toARGB32());
          expect(schemes.first?.brightness, Brightness.light);
          expect(schemes.last?.brightness, Brightness.dark);
          expect(jobs, 1);
          expect(await sampleOf(file), same(first));
        } finally {
          if (!release.isCompleted) release.complete();
        }
      }),
    );
  });

  testWidgets('an edited sample retires the other brightness as well', (
    tester,
  ) async {
    await tester.runAsync(
      () => withCover((file) async {
        final first = await CoverPalette.resolve(file.path, Brightness.light);
        expect(first, isNotNull);
        final sample = await sampleOf(file);
        await writeCover(file, Colors.red);
        await file.setLastModified(
          DateTime.now().add(const Duration(seconds: 2)),
        );
        final dark = await CoverPalette.resolve(file.path, Brightness.dark);
        expect(dark, isNotNull);
        expect(await sampleOf(file), isNot(same(sample)));
        expect(
          CoverPalette.peekSourceColor(file.path)?.toARGB32(),
          Colors.red.toARGB32(),
        );
        expect(CoverPalette.peek(file.path, Brightness.light), isNot(first));
        expect(
          CoverPalette.sourceColor(file.path, Brightness.light),
          isNot(Colors.blue),
        );
        final light = await CoverPalette.resolve(file.path, Brightness.light);
        expect(light, isNotNull);
        expect(light, isNot(first));
        expect(
          CoverPalette.sourceColor(file.path, Brightness.light)?.toARGB32(),
          Colors.red.toARGB32(),
        );
      }),
    );
  });

  testWidgets('an edit discovered while quantizing supersedes the old read', (
    tester,
  ) async {
    const backend = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
    await tester.runAsync(
      () => withCover((file) async {
        final busy = Completer<void>();
        final release = Completer<void>();
        messenger.setMockMethodCallHandler(backend, (call) async {
          if (call.method == 'runNativeDataJob' && !busy.isCompleted) {
            busy.complete();
            await release.future;
          }
          throw MissingPluginException();
        });
        final old = CoverPalette.resolve(file.path, Brightness.light);
        try {
          await busy.future.timeout(const Duration(seconds: 3));
          await writeCover(file, Colors.red);
          await file.setLastModified(
            DateTime.now().add(const Duration(seconds: 2)),
          );
          final fresh = await CoverPalette.resolveSourceColor(file.path);
          expect(fresh?.toARGB32(), Colors.red.toARGB32());
          final next = CoverPalette.resolve(file.path, Brightness.light);
          expect(next, isNot(same(old)));
          final scheme = await next.timeout(const Duration(seconds: 3));
          expect(scheme, isNotNull);
          release.complete();
          expect(await old, anyOf(isNull, same(scheme)));
          expect(CoverPalette.peek(file.path, Brightness.light), same(scheme));
          expect(CoverPalette.peekSourceColor(file.path), fresh);
        } finally {
          if (!release.isCompleted) release.complete();
          await old;
        }
      }),
    );
  });

  testWidgets('palette requests share a small aspect-preserving decode', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('palette-test-');
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
      try {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 512, 256),
          Paint()..color = Colors.blue,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(512, 256);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        final file = File('${directory.path}/cover.png');
        await file.writeAsBytes(bytes!.buffer.asUint8List());

        final first = CoverPalette.resolve(file.path, Brightness.light);
        final second = CoverPalette.resolve(file.path, Brightness.light);
        expect(identical(first, second), isTrue);
        final scheme = await first;
        expect(scheme, isNotNull);
        expect(
          CoverPalette.sourceColor(file.path, Brightness.light)?.toARGB32(),
          Colors.blue.toARGB32(),
        );
        // The original is 512 x 256. Its cached decode fits inside 112 x 112
        // while preserving the 2:1 aspect ratio, instead of retaining 512 KiB.
        expect(cache.currentSizeBytes, 112 * 56 * 4);
        expect(
          await CoverPalette.resolve(file.path, Brightness.light),
          same(scheme),
        );
      } finally {
        cache.clear();
        cache.clearLiveImages();
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets('a page opened again after many others has its colours at once', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('palette-kept-');
      try {
        Future<String> cover(int index) async {
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawColor(
            HSVColor.fromAHSV(1, index * 9.0, 0.8, 0.8).toColor(),
            BlendMode.src,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(16, 16);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          picture.dispose();
          final file = File('${directory.path}/$index.png');
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          return file.path;
        }

        final first = await cover(0);
        final scheme = await CoverPalette.resolve(first, Brightness.dark);
        expect(scheme, isNotNull);
        for (var index = 1; index < 36; index++) {
          await CoverPalette.resolve(await cover(index), Brightness.dark);
        }
        expect(CoverPalette.peek(first, Brightness.dark), scheme);
      } finally {
        PaintingBinding.instance.imageCache.clear();
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets('a file URI and its path share one palette entry', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('palette-uri-');
      final cache = PaintingBinding.instance.imageCache;
      try {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(32, 32);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        final file = File('${directory.path}/cover.png');
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        final uri = Uri.file(file.path).toString();

        expect(
          await CoverPalette.cacheKeyFor(uri, Brightness.light),
          await CoverPalette.cacheKeyFor(file.path, Brightness.light),
        );
        final scheme = await CoverPalette.resolve(uri, Brightness.light);
        expect(scheme, isNotNull);
        expect(CoverPalette.peek(file.path, Brightness.light), same(scheme));
        expect(
          (await CoverPalette.resolveSourceColor(uri))?.toARGB32(),
          Colors.teal.toARGB32(),
        );
        expect(
          CoverPalette.peekSourceColor(file.path)?.toARGB32(),
          Colors.teal.toARGB32(),
        );
      } finally {
        cache.clear();
        cache.clearLiveImages();
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets('source colour path matches the full palette bit for bit', (
    tester,
  ) async {
    // Seed and source colour each cover produced before the palette pipeline
    // moved into one background job, as (width, height, paint, seed, source).
    final covers = <String, (int, int, void Function(Canvas), int, int)>{
      'blue': (
        32,
        32,
        (canvas) => canvas.drawColor(Colors.blue, BlendMode.src),
        0xff2196f3,
        0xff2196f3,
      ),
      'dark with one colour': (
        100,
        100,
        (canvas) => canvas
          ..drawColor(const Color(0xff050505), BlendMode.src)
          ..drawRect(
            const Rect.fromLTWH(0, 0, 100, 30),
            Paint()..color = const Color(0xffd4ddac),
          )
          ..drawRect(
            const Rect.fromLTWH(0, 95, 100, 5),
            Paint()..color = const Color(0xff6a6e72),
          ),
        0xffd4ddac,
        0xffd4ddac,
      ),
      'gray stripes': (
        64,
        64,
        (canvas) {
          const stripes = [
            Color(0xff0a0a0a),
            Color(0xff8a8a8a),
            Color(0xfff2f2f2),
          ];
          for (var index = 0; index < stripes.length; index++) {
            canvas.drawRect(
              Rect.fromLTWH(index * 64 / 3, 0, 64, 64),
              Paint()..color = stripes[index],
            );
          }
        },
        0xff4285f4,
        0xff828282,
      ),
      'gray with a red detail': (
        100,
        100,
        (canvas) => canvas
          ..drawColor(const Color(0xff808080), BlendMode.src)
          ..drawCircle(const Offset(70, 30), 12, Paint()..color = Colors.red),
        0xfff44336,
        0xff7f7f7f,
      ),
      'wide gradient': (
        300,
        180,
        (canvas) => canvas.drawRect(
          const Rect.fromLTWH(0, 0, 300, 180),
          Paint()
            ..shader = const LinearGradient(
              colors: [
                Colors.red,
                Colors.orange,
                Colors.yellow,
                Colors.green,
                Colors.blue,
                Colors.purple,
              ],
            ).createShader(const Rect.fromLTWH(0, 0, 300, 180)),
        ),
        0xfff86321,
        0xfffda61b,
      ),
      'translucent': (
        80,
        120,
        (canvas) => canvas
          ..drawRect(
            const Rect.fromLTWH(0, 0, 80, 60),
            Paint()..color = const Color(0x99e91e63),
          )
          ..drawRect(
            const Rect.fromLTWH(0, 60, 40, 60),
            Paint()..color = const Color(0xff1a237e),
          ),
        0xff8c123b,
        0xffe91e62,
      ),
    };
    const backend = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var paletteJobs = 0;
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method == 'runNativeDataJob') paletteJobs++;
      // Keep the host quantizer, as without a native backend.
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(backend, null));

    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('palette-same-');
      try {
        for (final MapEntry(
              key: name,
              value: (width, height, paint, seed, source),
            )
            in covers.entries) {
          final recorder = ui.PictureRecorder();
          paint(Canvas(recorder));
          final picture = recorder.endRecording();
          final image = await picture.toImage(width, height);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          picture.dispose();
          final path = '${directory.path}/$name.png';
          await File(path).writeAsBytes(bytes!.buffer.asUint8List());

          final color = await CoverPalette.resolveSourceColor(path);
          expect(color?.toARGB32(), source, reason: name);
          expect(CoverPalette.peekSourceColor(path), color, reason: name);
          // No quantization and no scheme for this cover yet.
          expect(paletteJobs, 0, reason: name);
          for (final brightness in Brightness.values) {
            expect(CoverPalette.peek(path, brightness), isNull, reason: name);
          }

          for (final brightness in Brightness.values) {
            expect(
              await CoverPalette.resolve(path, brightness),
              ColorScheme.fromSeed(
                seedColor: Color(seed),
                brightness: brightness,
              ),
              reason: '$name ${brightness.name}',
            );
            expect(
              CoverPalette.sourceColor(path, brightness)?.toARGB32(),
              source,
              reason: name,
            );
          }
          expect(
            await CoverPalette.resolve(
              path,
              Brightness.dark,
              neutralGrayscale: true,
            ),
            isNearGrayscaleCover(Color(source))
                ? ColorScheme.fromSeed(
                    seedColor: Color(source),
                    brightness: Brightness.dark,
                    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
                  )
                : same(CoverPalette.peek(path, Brightness.dark)),
            reason: name,
          );
          // The second brightness comes from the kept seed.
          expect(paletteJobs, 1, reason: name);
          paletteJobs = 0;
        }
      } finally {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets('source colour builder reads the cached colour', (tester) async {
    final directory = await tester.runAsync(
      () => Directory.systemTemp.createTemp('palette-builder-'),
    );
    addTearDown(() async {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await tester.runAsync(() => directory!.delete(recursive: true));
    });
    final path = '${directory!.path}/cover.png';
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.green, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(16, 16);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      await File(path).writeAsBytes(bytes!.buffer.asUint8List());
      await CoverPalette.resolveSourceColor(path);
    });

    for (final (source, expected) in [
      (path, Colors.green.toARGB32()),
      (null, null),
      ('', null),
    ]) {
      Color? built;
      await tester.pumpWidget(
        CoverSourceColorBuilder(
          imageSource: source,
          builder: (context, color) {
            built = color;
            return const SizedBox();
          },
        ),
      );
      expect(built?.toARGB32(), expected, reason: source);
    }
  });

  testWidgets('a player keeps the last colour until the next is read', (
    tester,
  ) async {
    late Directory directory;
    Future<String> cover(String name, Color color) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(color, BlendMode.src);
      final image = await recorder.endRecording().toImage(16, 16);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${directory.path}/$name.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      return file.path;
    }

    late String green, blue;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('kept-colour-');
      green = await cover('green', Colors.green);
      blue = await cover('blue', Colors.blue);
      await CoverPalette.resolveSourceColor(green);
    });
    addTearDown(() => directory.deleteSync(recursive: true));
    Color? built;
    Future<void> show(String source) => tester.pumpWidget(
      CoverSourceColorBuilder(
        imageSource: source,
        keepsLast: true,
        builder: (context, color) {
          built = color;
          return const SizedBox();
        },
      ),
    );
    Future<void> read(String source, {required Color? before}) async {
      await tester.runAsync(() async {
        await show(source);
        expect(built?.toARGB32(), before?.toARGB32());
        await CoverPalette.resolveSourceColor(source);
      });
      await tester.pump();
    }

    await show(green);
    expect(built?.toARGB32(), Colors.green.toARGB32());
    await read(blue, before: Colors.green);
    expect(built?.toARGB32(), Colors.blue.toARGB32());
    // A cover that cannot be read has no colour to keep.
    await read('${directory.path}/missing.png', before: Colors.blue);
    expect(built, isNull);
  });

  testWidgets('white and near-black artwork keeps a neutral source colour', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('neutral-cover-');
      try {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 100, 100),
          Paint()..color = Colors.white,
        );
        canvas.drawRect(
          const Rect.fromLTWH(50, 0, 50, 100),
          Paint()..color = const Color(0xff02020f),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(100, 100);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        final file = File('${directory.path}/monochrome.png');
        await file.writeAsBytes(bytes!.buffer.asUint8List());

        expect(
          await CoverPalette.resolve(file.path, Brightness.dark),
          isNotNull,
        );
        final color = CoverPalette.sourceColor(file.path, Brightness.dark)!;
        expect(color.r, color.g);
        expect(color.g, color.b);
        expect(color.r, inInclusiveRange(0.49, 0.52));
      } finally {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await directory.delete(recursive: true);
      }
    });
  });
}
