import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/theme_reveal.dart';

Future<ValueNotifier<Color>> _pump(
  WidgetTester tester, {
  bool? still,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
}) async {
  final color = ValueNotifier(Colors.white);
  addTearDown(color.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: MaterialMotionScope(
          tier: tier,
          child: ThemeReveal(child: child!),
        ),
      ),
      home: ValueListenableBuilder(
        valueListenable: color,
        builder: (context, value, _) => GestureDetector(
          onTap: () {
            ThemeReveal.from(context, const Offset(40, 40));
            color.value = Colors.black;
          },
          child: ColoredBox(color: value),
        ),
      ),
    ),
  );
  return color;
}

/// The old page, painted over the new one while the shape opens.
Finder get _before => find.descendant(
  of: find.byType(ThemeReveal),
  matching: find.byWidgetPredicate(
    (widget) => widget is AbsorbPointer && widget.child is CustomPaint,
  ),
);

void main() {
  testWidgets('a low budget applies the selection without capturing the page', (
    tester,
  ) async {
    final color = await _pump(tester, tier: MaterialMotionTier.low);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(color.value, Colors.black);
    expect(ThemeReveal.isRunning.value, isFalse);
    expect(_before, findsNothing);
  });

  testWidgets('the center reveals the new theme and the far corner waits', (
    tester,
  ) async {
    await _pump(tester, tier: MaterialMotionTier.mid);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    await tester.pump(ThemeReveal.duration ~/ 2);
    expect(_before, findsOneWidget);
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final samples = await tester.runAsync(() async {
      // The root layer includes the view's logical-to-physical transform.
      final image = await layer.toImage(
        Offset.zero & tester.view.physicalSize,
        pixelRatio: 1 / tester.view.devicePixelRatio,
      );
      try {
        final pixels = (await image.toByteData())!;
        return (
          pixels.getUint32(4 * (image.width * 40 + 40)),
          pixels.getUint32(4 * (image.width * (image.height - 5) - 5)),
        );
      } finally {
        image.dispose();
      }
    });
    expect(samples, (0x000000ff, 0xffffffff));
    await tester.pumpAndSettle();
  });

  testWidgets('a request to reduce motion releases an active overlay', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(_before, findsOneWidget);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expect(ThemeReveal.isRunning.value, isFalse);
    expect(_before, findsNothing);
  });

  for (final pressure in [false, true]) {
    final cause = pressure ? 'memory pressure' : 'hiding the app';
    testWidgets('$cause releases the reveal and leaves the new page usable', (
      tester,
    ) async {
      final color = await _pump(tester);
      await tester.tapAt(const Offset(200, 200));
      await tester.pump();
      expect(ThemeReveal.isRunning.value, isTrue);
      if (pressure) {
        tester.binding.handleMemoryPressure();
      } else {
        final lifecycle = tester.binding.handleAppLifecycleStateChanged;
        lifecycle(AppLifecycleState.inactive);
        expect(ThemeReveal.isRunning.value, isTrue);
        lifecycle(AppLifecycleState.hidden);
        lifecycle(AppLifecycleState.inactive);
        lifecycle(AppLifecycleState.resumed);
      }
      expect(ThemeReveal.isRunning.value, isFalse);
      await tester.pump();
      expect(color.value, Colors.black);
      expect(_before, findsNothing);
      await tester.tapAt(const Offset(200, 200));
      await tester.pump();
      expect(_before, findsOneWidget);
      await tester.pumpAndSettle();
      expect(ThemeReveal.isRunning.value, isFalse);
    });
  }

  testWidgets('a missing Android surface prevents a synchronous snapshot', (
    tester,
  ) async {
    const surface = MethodChannel('com.zarz.mornye/surface');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(surface, (_) async => false);
    addTearDown(() {
      messenger.setMockMethodCallHandler(surface, null);
      RasterSnapshots.debugReset();
    });
    await RasterSnapshots.start();
    final color = await _pump(tester);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(color.value, Colors.black);
    expect(_before, findsNothing);
    expect(ThemeReveal.isRunning.value, isFalse);
  });

  testWidgets('the old page gives way to the new one, then is let go', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(ThemeReveal.isRunning.value, isTrue);
    expect(_before, findsOneWidget);
    await tester.pump(ThemeReveal.duration ~/ 2);
    expect(_before, findsOneWidget);
    await tester.pumpAndSettle();
    expect(ThemeReveal.isRunning.value, isFalse);
    expect(_before, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion changes the theme at once', (tester) async {
    final color = await _pump(tester, still: true);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(color.value, Colors.black);
    expect(ThemeReveal.isRunning.value, isFalse);
    expect(_before, findsNothing);
  });
}
