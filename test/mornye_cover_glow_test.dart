import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_artwork_contrast.dart';
import 'package:mornye/widgets/mornye_cover_glow.dart';
import 'package:mornye/widgets/mornye_motion_glow.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// A one-colour cover file, its lowest fifth in [bottom] if given, decoded
/// into the image cache the way the glow asks for it.
Future<String> _cover(
  WidgetTester tester,
  Directory directory,
  Color color, {
  Color? bottom,
}) => tester
    .runAsync(() async {
      final file = File(
        '${directory.path}/${color.toARGB32()}-${bottom?.toARGB32()}.png',
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(color, BlendMode.src);
      if (bottom != null) {
        canvas.drawRect(
          const Rect.fromLTRB(0, 25.6, 32, 32),
          Paint()..color = bottom,
        );
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(32, 32);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      final provider = coverImageProvider(
        file.path,
        cacheWidth: PlayerArtwork.miniCacheWidth,
      )!;
      final stream = provider.resolve(ImageConfiguration.empty);
      final done = Completer<void>();
      late final ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        info.dispose();
        stream.removeListener(listener);
        done.complete();
      });
      stream.addListener(listener);
      await done.future;
      return file.path;
    })
    .then((path) => path!);

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cover-glow-');
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single;
    view.physicalSize = const Size(400, 800);
    view.devicePixelRatio = 1;
  });
  tearDown(() {
    directory.deleteSync(recursive: true);
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.single.reset();
  });

  const painting = ValueKey('glow-painting');

  /// One pixel of what the glow paints on the 400 by 800 page, as RGBA with
  /// the colour already weighed by its coverage.
  Future<List<int>> painted(WidgetTester tester, int x, int y) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(painting),
    );
    final data = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    final index = (y * 400 + x) * 4;
    return data!.sublist(index, index + 4);
  }

  /// Shows the glow and lets it read the cover's pixels.
  Future<void> pumpGlow(
    WidgetTester tester, {
    required String? artUri,
    bool visible = true,
    bool preload = false,
    bool reducedMotion = false,
    double fadeStart = 0.72,
    Widget Function(Widget glow)? page,
  }) async {
    final glow = MornyeCoverGlow(
      artUri: artUri,
      visible: visible,
      preload: preload,
      fadeStart: fadeStart,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: RepaintBoundary(
              key: painting,
              child: page?.call(glow) ?? glow,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(MornyeCoverGlow),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  List<RawImage> layers(WidgetTester tester) =>
      tester.widgetList<RawImage>(find.byType(RawImage)).toList();

  Future<(ui.Image, Uint8List)> pixels(WidgetTester tester) async {
    final image = layers(tester).last.image!;
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    return (image, data!.buffer.asUint8List());
  }

  List<int> pixel((ui.Image, Uint8List) drawn, int x, int y) {
    final (image, data) = drawn;
    final index = (y * image.width + x) * 4;
    return data.sublist(index, index + 4);
  }

  testWidgets('a cover ends in a soft copy, then its lower edge colour', (
    tester,
  ) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    await pumpGlow(tester, artUri: red);
    await tester.pump();

    expect(opacity(tester), 1);
    expect(layers(tester), hasLength(1));
    // A square cover on a 400 dp page is 400 dp tall and fades from 72%.
    final glow = tester.getRect(find.byType(RawImage));
    expect(glow.top, 400 * 0.72);
    expect(glow.bottom, 800);

    // Drawn at a quarter of the physical pixels.
    final drawn = await pixels(tester);
    expect(drawn.$1.width, 100);
    expect(drawn.$1.height, 128);
    // The soft copy comes in from nothing at the top of the fade.
    expect(pixel(drawn, 50, 0)[3], lessThan(16));
    // The one colour is the cover shaded for the white labels.
    const shade = 1 - MornyeMotionGlow.colourShade;
    final bottom = pixel(drawn, 50, 127);
    expect(bottom[0], closeTo(0xd0 * shade, 3));
    expect(bottom[1], closeTo(0x20 * shade, 3));
    expect(bottom[2], closeTo(0x20 * shade, 3));
    expect(bottom[3], 255);
    // It is one colour across the page.
    expect(pixel(drawn, 0, 127), pixel(drawn, 99, 127));
  });

  testWidgets('a white cover gives a colour the dark layer clears', (
    tester,
  ) async {
    final white = await _cover(tester, directory, const Color(0xffffffff));
    await pumpGlow(tester, artUri: white);

    final bottom = pixel(await pixels(tester), 50, 127);
    // Under the controls' full dark layer white labels keep their 3.5:1.
    const kept = 1 - mornyeControlsDimAlpha;
    final dimmed = Color.fromARGB(
      255,
      (bottom[0] * kept).round(),
      (bottom[1] * kept).round(),
      (bottom[2] * kept).round(),
    ).computeLuminance();
    expect(dimmed, lessThanOrEqualTo(mornyeLabelBackgroundLuminance + 0.01));
    expect(dimmed, greaterThan(mornyeLabelBackgroundLuminance - 0.03));
  });

  testWidgets('the cover melts down the page without a band', (tester) async {
    final white = await _cover(tester, directory, const Color(0xffffffff));
    // The whole page: the cover, its glow and the dark layer for the labels.
    await pumpGlow(
      tester,
      artUri: white,
      page: (glow) => Stack(
        fit: StackFit.expand,
        children: [
          MornyePlayerBackground(
            artUri: null,
            fadeStart: ui.lerpDouble(0.72, 1, MornyeMotionGlow.colourStart)!,
            artwork: const ColoredBox(color: Colors.white),
          ),
          glow,
          const MornyeControlsDim(strength: 1, fadeStart: 0.72),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final rows = [
      for (var y = 200; y < 800; y += 10) (await painted(tester, 200, y))[0],
    ];
    expect(rows.first, 255);
    // One even colour under the controls, not a page that grows darker.
    expect(rows.sublist(30).toSet(), {rows.last});
    for (var i = 1; i < rows.length; i++) {
      // Never lighter again, and no steep stretch: that shows as a band.
      expect(
        rows[i - 1] - rows[i],
        inInclusiveRange(-1, 14),
        reason: 'from ${190 + i * 10} dp: $rows',
      );
    }
  });

  testWidgets('nothing of the cover shows twice below its edge', (
    tester,
  ) async {
    // Blue above, red in the lowest fifth: blue must not come back below.
    final cover = await _cover(
      tester,
      directory,
      const Color(0xff2020d0),
      bottom: const Color(0xffd02020),
    );
    await pumpGlow(tester, artUri: cover);

    final drawn = await pixels(tester);
    // The cover's edge is row 28 of the drawn image.
    for (var y = 30; y < drawn.$1.height; y++) {
      final row = pixel(drawn, 50, y);
      expect(row[0], greaterThan(row[2]), reason: 'row $y');
    }
  });

  test('the one colour is the lower edge as the page shows it', () {
    // White above. The lower 30%: green at both sides, red then blue in
    // the middle.
    const width = 10, height = 10;
    final pixels = ByteData(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final index = (y * width + x) * 4;
        final (red, green, blue) = y < 7
            ? (255, 255, 255)
            : x < 2 || x > 7
            ? (0, 200, 0)
            : x < 5
            ? (200, 0, 0)
            : (0, 0, 200);
        pixels
          ..setUint8(index, red)
          ..setUint8(index + 1, green)
          ..setUint8(index + 2, blue)
          ..setUint8(index + 3, 255);
      }
    }
    const shade = 1 - MornyeMotionGlow.colourShade;
    Color edge(Size artwork) => MornyeCoverGlow.lowerEdgeColour(
      pixels,
      width: width,
      height: height,
      artwork: artwork,
    );
    final square = edge(const Size(100, 100));
    expect(square.r * 255, closeTo(60 * shade, 0.5));
    expect(square.g * 255, closeTo(80 * shade, 0.5));
    expect(square.b * 255, closeTo(60 * shade, 0.5));
    // A tall page crops the sides: only the middle of the edge shows.
    final tall = edge(const Size(20, 100));
    expect(tall.r * 255, closeTo(100 * shade, 0.5));
    expect(tall.g, 0);
    expect(tall.b * 255, closeTo(100 * shade, 0.5));
  });

  testWidgets('a rebuild reuses the glow until the fade height changes', (
    tester,
  ) async {
    final cover = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpGlow(tester, artUri: cover);
    await tester.pumpAndSettle();
    final first = layers(tester).single;
    await pumpGlow(tester, artUri: cover);
    final next = layers(tester).single;
    expect(next.image, same(first.image));
    expect(next.opacity, same(first.opacity));
    await pumpGlow(tester, artUri: cover, fadeStart: 0.6);
    expect(layers(tester).single.image, isNot(same(first.image)));
    expect(tester.getTopLeft(find.byType(RawImage)).dy, 240);
  });

  testWidgets('a new cover fades in over the previous glow', (tester) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    final blue = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpGlow(tester, artUri: red);
    await tester.pump();
    final first = layers(tester).single.image;

    // The first glow has come in whole.
    await tester.pumpAndSettle();
    // A row where the soft copy is partly clear and the cover shows through.
    var row = 288;
    while ((await painted(tester, 200, row))[3] < 96) {
      row++;
    }
    final before = [
      await painted(tester, 200, row),
      await painted(tester, 200, 799),
    ];
    expect(before[0][3], lessThan(192));
    expect(before[1][3], 255);

    await pumpGlow(tester, artUri: blue);
    // The change starts once the sharp cover is decoded.
    for (var i = 0; i < 100 && layers(tester).isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    final during = [
      await painted(tester, 200, row),
      await painted(tester, 200, 799),
    ];
    // Part way: blue has come in and red has not left.
    expect(during[1][2], greaterThan(before[1][2] + 20));
    expect(during[1][0], greaterThan(before[1][2] + 20));
    expect(during[1][3], 255);
    // Both glows are as clear in that row, so their mix is too. The old one
    // left whole under the new one would hide more of the cover there.
    expect(during[0][3], closeTo(before[0][3], 3));

    await tester.pumpAndSettle();

    expect(layers(tester), hasLength(1));
    expect(layers(tester).single.image, isNot(same(first)));
    expect(layers(tester).single.opacity!.value, 1);
    expect((await painted(tester, 200, row))[3], closeTo(before[0][3], 3));
  });

  testWidgets('a new glow waits for the sharp cover above it', (tester) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    final blue = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpGlow(tester, artUri: red);
    await tester.pumpAndSettle();
    final before = layers(tester).single.image;

    // The player's own decode of the blue cover is still on its way.
    final sharp = coverImageProvider(
      blue,
      cacheWidth: PlayerArtwork.transitionCacheWidth(
        tester.element(find.byType(MornyeCoverGlow)),
      ),
    )!;
    final decode = Completer<ImageInfo>();
    PaintingBinding.instance.imageCache.putIfAbsent(
      await sharp.obtainKey(ImageConfiguration.empty),
      () => OneFrameImageStreamCompleter(decode.future),
    );
    await pumpGlow(tester, artUri: blue);
    expect(layers(tester).single.image, same(before));

    decode.complete(ImageInfo(image: before!.clone()));
    await tester.pump();
    await tester.pump();
    // Both glows are mixed now.
    expect(layers(tester), isEmpty);
    await tester.pumpAndSettle();
    expect(layers(tester).single.image, isNot(same(before)));
    // No other test may find this picture.
    PaintingBinding.instance.imageCache.clear();
  });

  testWidgets('reduced motion swaps the glow at once', (tester) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    final blue = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpGlow(tester, artUri: red, reducedMotion: true);
    await tester.pump();

    await pumpGlow(tester, artUri: blue, reducedMotion: true);
    await tester.pump();

    expect(layers(tester), hasLength(1));
    expect(layers(tester).single.opacity!.value, 1);
  });

  testWidgets('unused still glow leaves the cover decode idle until shown', (
    tester,
  ) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    final key = await coverImageProvider(
      red,
      cacheWidth: PlayerArtwork.miniCacheWidth,
    )!.obtainKey(ImageConfiguration.empty);
    bool listening() =>
        PaintingBinding.instance.imageCache.statusForKey(key).live;
    expect(listening(), isFalse);
    await pumpGlow(tester, artUri: red, visible: false);
    expect(listening(), isFalse);
    await pumpGlow(tester, artUri: red);
    await tester.pumpAndSettle();
    expect(listening(), isTrue);
    final [r, _, b, _] = await painted(tester, 200, 799);
    expect(r, greaterThan(b * 2));
  });

  testWidgets('behind lyrics it leaves and draws nothing new', (tester) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    await pumpGlow(tester, artUri: red, visible: false, preload: true);
    await tester.pump();

    expect(opacity(tester), 0);
    expect(layers(tester), isEmpty);

    // The decode and its colours are ready before the panel leaves.
    final key = await coverImageProvider(
      red,
      cacheWidth: PlayerArtwork.miniCacheWidth,
    )!.obtainKey(ImageConfiguration.empty);
    expect(PaintingBinding.instance.imageCache.statusForKey(key).live, isTrue);
    await pumpGlow(tester, artUri: red);
    await tester.pump();

    expect(opacity(tester), 1);
    expect(layers(tester), hasLength(1));
  });

  testWidgets('a song without a cover keeps the plain fade', (tester) async {
    await pumpGlow(tester, artUri: null);
    await tester.pump();

    expect(opacity(tester), 0);
    expect(layers(tester), isEmpty);
  });
}
