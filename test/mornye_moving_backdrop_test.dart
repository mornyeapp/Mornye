import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/mornye_artwork_contrast.dart';
import 'package:mornye/widgets/mornye_moving_backdrop.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// A cover file with one colour in each half, decoded into the image cache
/// the way the backdrop asks for it.
Future<String> _cover(
  WidgetTester tester,
  Directory directory,
  Color left, [
  Color? right,
]) => tester
    .runAsync(() async {
      final name = '${left.toARGB32()}-${right?.toARGB32()}';
      final file = File('${directory.path}/$name.png');
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(const Rect.fromLTWH(0, 0, 32, 64), Paint()..color = left)
        ..drawRect(
          const Rect.fromLTWH(32, 0, 32, 64),
          Paint()..color = right ?? left,
        );
      final picture = recorder.endRecording();
      final image = await picture.toImage(64, 64);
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
    directory = Directory.systemTemp.createTempSync('moving-backdrop-');
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single;
    view.physicalSize = const Size(400, 800);
    view.devicePixelRatio = 1;
  });
  tearDown(() {
    DecorativePhase.debugResetClock();
    directory.deleteSync(recursive: true);
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.single.reset();
  });

  const painting = ValueKey('backdrop-painting');

  /// What the backdrop paints on the 400 by 800 page, as RGBA.
  Future<List<int>> painted(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(painting),
    );
    final data = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    return data!;
  }

  List<int> pixel(List<int> page, int x, int y) {
    final index = (y * 400 + x) * 4;
    return page.sublist(index, index + 4);
  }

  double luminance(List<int> rgba) =>
      Color.fromARGB(255, rgba[0], rgba[1], rgba[2]).computeLuminance();

  Future<void> pumpBackdrop(
    WidgetTester tester, {
    required String? artUri,
    bool visible = true,
    bool moving = true,
    bool reducedMotion = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: RepaintBoundary(
              key: painting,
              child: MornyeMovingBackdrop(
                artUri: artUri,
                visible: visible,
                moving: moving,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(MornyeMovingBackdrop),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  testWidgets('takes the cover\'s colour and keeps white labels readable', (
    tester,
  ) async {
    final red = await _cover(tester, directory, const Color(0xffd02020));
    await pumpBackdrop(tester, artUri: red);
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(tester), 1);
    var page = await painted(tester);
    for (final (x, y) in [(20, 20), (200, 400), (380, 780)]) {
      final [r, g, b, a] = pixel(page, x, y);
      expect(a, 255, reason: '$x,$y');
      expect(r, greaterThan(g * 2), reason: '$x,$y');
      expect(r, greaterThan(b * 2), reason: '$x,$y');
    }

    // The brightest cover there is ends no lighter than labels allow.
    final white = await _cover(tester, directory, const Color(0xffffffff));
    await pumpBackdrop(tester, artUri: white);
    await tester.pump(const Duration(seconds: 1));
    page = await painted(tester);
    for (final (x, y) in [(20, 20), (200, 400), (380, 780)]) {
      expect(
        luminance(pixel(page, x, y)),
        lessThanOrEqualTo(mornyeLabelBackgroundLuminance + 0.01),
        reason: '$x,$y',
      );
    }
  });

  testWidgets('a paused backdrop skips repaints on parent rebuilds', (
    tester,
  ) async {
    final cover = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpBackdrop(tester, artUri: cover, moving: false);
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(
        of: find.byType(MornyeMovingBackdrop),
        matching: find.byType(RepaintBoundary),
      ),
    );
    boundary.debugResetMetrics();
    for (var i = 0; i < 5; i++) {
      await pumpBackdrop(tester, artUri: cover, moving: false);
    }
    expect(
      boundary.debugAsymmetricPaintCount + boundary.debugSymmetricPaintCount,
      0,
    );
  });

  testWidgets('drifts while music plays and stands still otherwise', (
    tester,
  ) async {
    final cover = await _cover(
      tester,
      directory,
      const Color(0xffd02020),
      const Color(0xff2040d0),
    );
    await pumpBackdrop(tester, artUri: cover);
    await tester.pump(const Duration(seconds: 1));
    expect(DecorativePhase.debugClockRunning, isTrue);
    final start = await painted(tester);
    // A quarter of the loop on.
    await tester.pump(MornyeMovingBackdrop.loop ~/ 4);
    final later = await painted(tester);
    expect(later, isNot(start));

    // Paused: it keeps the frame it stopped on.
    await pumpBackdrop(tester, artUri: cover, moving: false);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await tester.pump(MornyeMovingBackdrop.loop ~/ 4);
    expect(await painted(tester), later);

    await pumpBackdrop(tester, artUri: cover);
    expect(DecorativePhase.debugClockRunning, isTrue);
    // Behind artwork that fills the page nothing is drawn or moved.
    await pumpBackdrop(tester, artUri: cover, visible: false);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(opacity(tester), 0);
  });

  testWidgets('reduced motion shows the colours without moving them', (
    tester,
  ) async {
    final first = await _cover(tester, directory, const Color(0xffd02020));
    final second = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpBackdrop(tester, artUri: first, reducedMotion: true);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(opacity(tester), 1);

    // The next song's colours are there at once, with no fade between.
    await pumpBackdrop(tester, artUri: second, reducedMotion: true);
    final [r, _, b, _] = pixel(await painted(tester), 200, 400);
    expect(b, greaterThan(r * 2));
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  testWidgets('a song without a cover leaves the page as it was', (
    tester,
  ) async {
    await pumpBackdrop(tester, artUri: null);
    expect(opacity(tester), 0);
    expect(DecorativePhase.debugClockRunning, isFalse);

    final cover = await _cover(tester, directory, const Color(0xffd02020));
    await pumpBackdrop(tester, artUri: cover);
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(tester), 1);

    await pumpBackdrop(tester, artUri: null);
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(tester), 0);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waits for a shown surface to draw, keeping the old colours', (
    tester,
  ) async {
    const surface = MethodChannel('com.zarz.mornye/surface');
    final messenger = tester.binding.defaultBinaryMessenger;
    Future<void> display(bool displayed) => messenger.handlePlatformMessage(
      surface.name,
      surface.codec.encodeMethodCall(MethodCall('displayed', displayed)),
      (_) {},
    );
    messenger.setMockMethodCallHandler(surface, (_) async => true);
    addTearDown(() {
      messenger.setMockMethodCallHandler(surface, null);
      RasterSnapshots.debugReset();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    await RasterSnapshots.start();
    final red = await _cover(tester, directory, const Color(0xffd02020));
    final blue = await _cover(tester, directory, const Color(0xff2040d0));
    await pumpBackdrop(tester, artUri: red);
    await tester.pump(const Duration(seconds: 1));

    // Back from the background: the first frames draw the old fields.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await display(false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(opacity(tester), 1);
    var [r, _, b, _] = pixel(await painted(tester), 200, 400);
    expect(r, greaterThan(b * 2));

    // The next song's cover waits too, then fades in.
    await pumpBackdrop(tester, artUri: blue);
    await tester.pump(const Duration(seconds: 1));
    [r, _, b, _] = pixel(await painted(tester), 200, 400);
    expect(r, greaterThan(b * 2));
    await display(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    [r, _, b, _] = pixel(await painted(tester), 200, 400);
    expect(b, greaterThan(r * 2));
    expect(tester.takeException(), isNull);
  });

  test('the moving background is off until it is asked for', () {
    expect(const AppSettings().playerMovingBackground, isFalse);
    expect(AppSettings.fromJson(const {}).playerMovingBackground, isFalse);
    final on = const AppSettings().copyWith(playerMovingBackground: true);
    expect(AppSettings.fromJson(on.toJson()).playerMovingBackground, isTrue);
  });
}
