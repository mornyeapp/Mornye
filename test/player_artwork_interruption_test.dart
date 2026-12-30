import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_artwork.dart';

class _Covers {
  _Covers(this.tester);

  final WidgetTester tester;
  final _key = GlobalKey();
  static const _colors = [
    Color(0xffff0000),
    Color(0xff00ff00),
    Color(0xff0000ff),
    Color(0xffffffff),
  ];

  String _path(int index) => '/interrupt-cover-$index.png';

  Future<void> prepare() async {
    final cache = PaintingBinding.instance.imageCache;
    addTearDown(() {
      cache.clear();
      cache.clearLiveImages();
    });
    for (final (i, color) in _colors.indexed) {
      final image = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        final picture = recorder.endRecording();
        final result = await picture.toImage(1, 1);
        picture.dispose();
        return result;
      });
      cache.putIfAbsent(
        FileImage(File(_path(i))),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)),
        ),
      );
    }
    await show(0);
  }

  Completer<ImageInfo> delay(int index) {
    final pending = Completer<ImageInfo>();
    PaintingBinding.instance.imageCache.putIfAbsent(
      FileImage(File(_path(index))),
      () => OneFrameImageStreamCompleter(pending.future),
    );
    return pending;
  }

  Future<void> show(int index, {bool hidden = false, bool fade = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: !hidden,
          child: Center(
            child: SizedBox.square(
              dimension: 16,
              child: RepaintBoundary(
                key: _key,
                child: PlayerArtwork(
                  artUri: _path(index),
                  colorScheme: const ColorScheme.dark(),
                  crossfade: fade
                      ? const AppMotionSpec(
                          Duration(milliseconds: 200),
                          Curves.linear,
                        )
                      : null,
                  crossfadeScale: const AppMotionSpec(
                    Duration(milliseconds: 300),
                    Curves.easeOut,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  // Inspect the composited pixel. A correct target opacity can still
  // flash the previous cover at full strength in a layer below it.
  Future<List<int>> pixel() async {
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
    return (await tester.runAsync(() async {
      final image = await box.toImage();
      final data = await image.toByteData();
      image.dispose();
      const offset = 4 * (8 * 16 + 8);
      return [for (var i = 0; i < 4; i++) data!.getUint8(offset + i)];
    }))!;
  }
}

void main() {
  testWidgets('returning to a loaded cover reverses the visible mix', (
    tester,
  ) async {
    final covers = _Covers(tester);
    await covers.prepare();
    await covers.show(1);
    await tester.pump(const Duration(milliseconds: 40));
    final before = await covers.pixel();
    expect(before[1], closeTo(51, 2));

    await covers.show(0);
    expect(await covers.pixel(), before);
    await tester.pump(const Duration(microseconds: 8333));
    expect((await covers.pixel())[1], lessThan(before[1]));
    expect(find.byType(RawImage), findsNWidgets(2));
    final returning = await covers.pixel();
    await covers.show(1);
    expect(await covers.pixel(), returning);
    await tester.pumpAndSettle();
    expect(await covers.pixel(), [0, 255, 0, 255]);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('a return during growth need not wait for the scale to finish', (
    tester,
  ) async {
    final covers = _Covers(tester);
    await covers.prepare();
    await covers.show(1);
    await tester.pump(const Duration(milliseconds: 266));
    expect(await covers.pixel(), [0, 255, 0, 255]);
    await covers.show(0);
    await tester.pump(const Duration(milliseconds: 16));
    final retreat = await covers.pixel();
    expect(retreat[0], greaterThan(0));
    await covers.show(1);
    expect(await covers.pixel(), retreat);
    await tester.pumpAndSettle();
    expect(await covers.pixel(), [0, 255, 0, 255]);
  });

  for (final (delay, gap) in [(24, 24), (34, 66), (125, 53), (0, 76)]) {
    testWidgets('a burst holds the mix after $delay and $gap ms', (
      tester,
    ) async {
      final covers = _Covers(tester);
      await covers.prepare();
      await covers.show(1);
      await tester.pump(Duration(milliseconds: delay));
      await covers.show(2);
      await tester.pump(Duration(milliseconds: gap));
      final before = await covers.pixel();
      await covers.show(3);
      expect(await covers.pixel(), before);
      expect(find.byType(RawImage).evaluate().length, lessThanOrEqualTo(3));
      await tester.pumpAndSettle();
      expect(await covers.pixel(), [255, 255, 255, 255]);
      expect(find.byType(RawImage), findsOneWidget);
    });
  }

  testWidgets('system Reduce Motion ends a running cover swap', (tester) async {
    final covers = _Covers(tester);
    await covers.prepare();
    await covers.show(1);
    await tester.pump(const Duration(milliseconds: 40));
    expect(await covers.pixel(), isNot([0, 255, 0, 255]));
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      reduceMotion: true,
    );
    await tester.pump();
    expect(await covers.pixel(), [0, 255, 0, 255]);
    expect(find.byType(RawImage), findsOneWidget);
    await covers.show(2);
    expect(await covers.pixel(), [0, 0, 255, 255]);
  });

  for (final change in ['hide', 'reduce', 'disable', 'already reduced']) {
    testWidgets('a late first cover settles on $change', (tester) async {
      final covers = _Covers(tester);
      await covers.prepare();
      final image = tester.widget<RawImage>(find.byType(RawImage));
      final decoded = ImageInfo(image: image.image!.clone());
      await tester.pumpWidget(const SizedBox.shrink());
      final platform = tester.platformDispatcher;
      addTearDown(platform.clearAccessibilityFeaturesTestValue);
      if (change == 'already reduced') {
        platform.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(reduceMotion: true);
      }
      final pending = covers.delay(4);
      await covers.show(4, fade: false);
      pending.complete(decoded);
      await tester.pump();
      await tester.pump();
      if (change != 'already reduced') {
        await tester.pump(const Duration(milliseconds: 40));
        expect(await covers.pixel(), isNot([255, 0, 0, 255]));
        if (change == 'hide') {
          await covers.show(4, hidden: true, fade: false);
          await covers.show(4, fade: false);
        } else {
          platform.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
            reduceMotion: change == 'reduce',
            disableAnimations: change == 'disable',
          );
          await tester.pump();
        }
      }
      expect(await covers.pixel(), [255, 0, 0, 255]);
    });
  }

  testWidgets('a hidden player returns to the chosen cover at rest', (
    tester,
  ) async {
    final covers = _Covers(tester);
    await covers.prepare();
    await covers.show(1);
    await tester.pump(const Duration(milliseconds: 64));
    await covers.show(1, hidden: true);
    await covers.show(1);
    expect(await covers.pixel(), [0, 255, 0, 255]);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('a burst under the player settles before the first frame back', (
    tester,
  ) async {
    final covers = _Covers(tester);
    await covers.prepare();
    for (final i in [1, 2]) {
      await covers.show(i);
      await tester.pump(const Duration(milliseconds: 33));
    }
    await covers.show(3);
    await covers.show(3, hidden: true);
    await tester.pumpAndSettle();
    await covers.show(3);
    expect(await covers.pixel(), [255, 255, 255, 255]);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('a cancelled fourth decode cannot cover the returned song', (
    tester,
  ) async {
    final covers = _Covers(tester);
    await covers.prepare();
    final pending = covers.delay(4);
    for (final i in [1, 2]) {
      await covers.show(i);
      await tester.pump(const Duration(milliseconds: 24));
    }
    await covers.show(4);
    await tester.pumpAndSettle();
    expect(await covers.pixel(), [0, 255, 0, 255]);
    await covers.show(0);
    await tester.pumpAndSettle();
    final displayed = tester.widget<RawImage>(find.byType(RawImage));
    pending.complete(ImageInfo(image: displayed.image!.clone()));
    await tester.pumpAndSettle();
    expect(await covers.pixel(), [255, 0, 0, 255]);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('interleaved skips and returns keep one opaque base', (
    tester,
  ) async {
    final covers = _Covers(tester);
    await covers.prepare();
    const sequence = [1, 2, 0, 1, 2, 3, 1, 0, 2, 1];
    for (final step in [0, 8, 50, 125, 200]) {
      for (final song in sequence) {
        await covers.show(song);
        await tester.pump(Duration(milliseconds: step));
        final fades = tester.widgetList<FadeTransition>(
          find.descendant(
            of: find.byType(PlayerArtwork),
            matching: find.byType(FadeTransition),
          ),
        );
        expect(fades.length, lessThanOrEqualTo(3));
        expect(fades.first.opacity.value, 1);
      }
      await tester.pumpAndSettle();
      expect(await covers.pixel(), [0, 255, 0, 255]);
      expect(find.byType(RawImage), findsOneWidget);
    }
  });
}
