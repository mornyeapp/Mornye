import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_opening.dart';
import 'package:mornye/utils/raster_snapshots.dart';

const _home = Key('home');
const _frame = Duration(milliseconds: 16);

Future<OnboardingOpening> _show(
  WidgetTester tester, {
  required VoidCallback onOpen,
  VoidCallback? onTap,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: GestureDetector(
        key: _home,
        onTap: onTap,
        child: const ColoredBox(color: Colors.white),
      ),
    ),
  );
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(Colors.blue, ui.BlendMode.src);
  final picture = recorder.endRecording();
  final opening = OnboardingOpening(
    picture: picture.toImageSync(12, 16),
    from: const Offset(100, 200),
    echo: (Colors.blue, Colors.green),
    onOpen: onOpen,
  );
  picture.dispose();
  Overlay.of(tester.element(find.byKey(_home))).insert(opening.entry);
  return opening;
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

void main() {
  for (final frames in [0, 2, 6]) {
    testWidgets(
      'a pause without a frame lets Home take taps after $frames frames',
      (tester) async {
        final lifecycle = tester.binding.handleAppLifecycleStateChanged;
        lifecycle(AppLifecycleState.resumed);
        addTearDown(() => lifecycle(AppLifecycleState.resumed));
        var opened = 0;
        var taps = 0;
        final opening = await _show(
          tester,
          onOpen: () => opened++,
          onTap: () => taps++,
        );
        // Setup can still be saving, waiting for fast frames or already open.
        if (frames > 0) opening.start();
        await _frames(tester, frames);
        lifecycle(AppLifecycleState.inactive);
        expect(opening.picture.debugDisposed, isFalse);
        lifecycle(AppLifecycleState.hidden);
        lifecycle(AppLifecycleState.paused);
        lifecycle(AppLifecycleState.hidden);
        lifecycle(AppLifecycleState.inactive);
        lifecycle(AppLifecycleState.resumed);
        expect(opening.picture.debugDisposed, isTrue);
        opening.start();
        await tester.pump();
        await tester.tapAt(const Offset(50, 50));
        expect(taps, 1);
        expect(opened, 1);
      },
    );
  }

  testWidgets('a replacement Android surface drops the old picture', (
    tester,
  ) async {
    const surface = MethodChannel('com.zarz.mornye/surface');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(surface, (_) async => true);
    addTearDown(() {
      messenger.setMockMethodCallHandler(surface, null);
      RasterSnapshots.debugReset();
    });
    await RasterSnapshots.start();
    var opened = 0;
    final opening = await _show(tester, onOpen: () => opened++);
    opening.start();
    await _frames(tester, 2);
    expect(opened, 0);
    for (final ready in [false, true]) {
      await messenger.handlePlatformMessage(
        surface.name,
        surface.codec.encodeMethodCall(MethodCall('displayed', ready)),
        (_) {},
      );
    }
    expect(opening.picture.debugDisposed, isTrue);
    await tester.pump();
    expect(opening.entry.mounted, isFalse);
    expect(opened, 1);
  });

  testWidgets('the opening releases its picture when motion is reduced', (
    tester,
  ) async {
    var opened = 0;
    final opening = await _show(tester, onOpen: () => opened++);
    opening.start();
    await _frames(tester, 6);
    expect(opening.picture.debugDisposed, isFalse);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expect(opening.picture.debugDisposed, isTrue);
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('memory pressure releases the picture before the next frame', (
    tester,
  ) async {
    var opened = 0;
    final opening = await _show(tester, onOpen: () => opened++);
    opening.start();
    await _frames(tester, 2);
    tester.binding.handleMemoryPressure();
    expect(opening.picture.debugDisposed, isTrue);
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('removing the overlay while setup saves releases the picture', (
    tester,
  ) async {
    var opened = 0;
    final opening = await _show(tester, onOpen: () => opened++);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(opening.picture.debugDisposed, isTrue);
    opening.start();
    expect(opened, 1);
  });

  testWidgets('a complete reveal opens Home once after three quick frames', (
    tester,
  ) async {
    var opened = 0;
    final opening = await _show(tester, onOpen: () => opened++);
    opening.start();
    await _frames(tester, 3);
    expect(opened, 0);
    await tester.pump(_frame);
    expect(opened, 1);
    expect(opening.picture.debugDisposed, isFalse);
    await tester.pumpAndSettle();
    expect(opening.picture.debugDisposed, isTrue);
    expect(opening.entry.mounted, isFalse);
    expect(opened, 1);
  });
}
