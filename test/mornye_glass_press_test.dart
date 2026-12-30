import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';

void main() {
  const box = ValueKey('glass');

  Future<void> pumpPress(
    WidgetTester tester, {
    required VoidCallback onTap,
    bool reduceMotion = false,
    bool iosReduce = false,
    bool enabled = true,
    double side = 36,
    bool visible = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduceMotion,
          reduceMotion: iosReduce,
        ),
        child: Scaffold(
          body: Center(
            child: TickerMode(
              enabled: visible,
              child: MornyeGlassPress(
                radius: 18,
                enabled: enabled,
                child: GestureDetector(
                  key: box,
                  onTap: onTap,
                  child: SizedBox.square(
                    dimension: side,
                    child: const ColoredBox(color: Colors.grey),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Lets the spring reach the pressed state; it starts on the first frame.
  Future<void> hold(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  /// Read the painted size and centre relative to the fixed hit target.
  Matrix4? deformation(WidgetTester tester) {
    final target = tester.getRect(find.byType(MornyeGlassPress));
    final paint = tester.getRect(find.byKey(box));
    if (target == paint) return null;
    final d = paint.center - target.center;
    return Matrix4.diagonal3Values(
      paint.width / target.width,
      paint.height / target.height,
      1,
    )..setTranslationRaw(d.dx, d.dy, 0);
  }

  testWidgets('touching a returning control keeps the last lean', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final centre = tester.getCenter(find.byKey(box));
    final first = await tester.startGesture(centre);
    await hold(tester);
    await first.moveBy(const Offset(40, -20));
    await tester.pump();
    await first.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final caught = tester.getRect(find.byKey(box));
    expect(caught.center.dx - centre.dx, greaterThan(1));
    final second = await tester.startGesture(centre);
    await tester.pump();
    expect(tester.getRect(find.byKey(box)), caught);
    await hold(tester);
    expect(tester.getCenter(find.byKey(box)), centre);
    await second.up();
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the light follows a mouse after the hover spring settles', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final centre = tester.getCenter(find.byKey(box));
    await mouse.moveTo(centre);
    await tester.pumpAndSettle();
    final paint = tester.widget<CustomPaint>(
      find
          .ancestor(of: find.byKey(box), matching: find.byType(CustomPaint))
          .first,
    );
    var updates = 0;
    void count() => updates++;
    paint.foregroundPainter!.addListener(count);
    await mouse.moveTo(centre + const Offset(8, 0));
    paint.foregroundPainter!.removeListener(count);
    expect(updates, greaterThan(0));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse release over the button leaves it centred', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final centre = tester.getCenter(find.byKey(box));
    await mouse.moveTo(centre);
    await mouse.down(centre);
    await hold(tester);
    await mouse.moveBy(const Offset(14, 0));
    await tester.pump();
    expect(tester.getCenter(find.byKey(box)).dx, greaterThan(centre.dx));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byKey(box)), centre);
    expect(deformation(tester)!.entry(0, 0), closeTo(1.03, 0.001));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
  });

  testWidgets('the spring updates paint directly on every 120 Hz frame', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await tester.pump();
    final glass = find
        .descendant(
          of: find.byType(MornyeGlassPress),
          matching: find.byType(AnimatedBuilder),
        )
        .evaluate()
        .toSet();
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (glass.contains(element)) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    var last = tester.getRect(find.byKey(box)).width;
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(microseconds: 8333));
      final width = tester.getRect(find.byKey(box)).width;
      expect(width, greaterThan(last));
      last = width;
    }
    expect(builds, 0);
    await press.up();
    await tester.pumpAndSettle();
  });

  testWidgets('iOS Reduce Motion holds a dragged button in its bounds', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {}, iosReduce: true);
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await hold(tester);
    await press.moveBy(const Offset(14, -8));
    await tester.pump();
    expect(deformation(tester), isNull);
    await press.cancel();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('swells under a press, keeps its target and rests with no '
      'ticker', (tester) async {
    var taps = 0;
    await pumpPress(tester, onTap: () => taps++);
    final bounds = tester.getRect(find.byKey(box));
    expect(deformation(tester), isNull);

    final press = await tester.startGesture(bounds.center);
    await hold(tester);
    final held = deformation(tester)!.getMaxScaleOnAxis();
    expect(held, closeTo(1 + 3.6 / 36, 0.01));
    // Layout and the hit target stay at rest.
    expect(tester.renderObject<RenderBox>(find.byKey(box)).size.width, 36);

    await press.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(deformation(tester)!.getMaxScaleOnAxis(), lessThan(held));
    // At 120 Hz the 300 ms rebound should be idle within 400 ms of release.
    final frames = await tester.pumpAndSettle(
      const Duration(microseconds: 8333),
    );
    expect(frames, lessThanOrEqualTo(40));
    expect(taps, 1);
    expect(deformation(tester), isNull);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('wobbles past rest on release', (tester) async {
    await pumpPress(tester, onTap: () {});
    final center = tester.getCenter(find.byKey(box));
    final press = await tester.startGesture(center);
    await hold(tester);
    await press.up();
    await tester.pump();

    var lowest = double.infinity;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final matrix = deformation(tester);
      if (matrix != null) {
        lowest = lowest < matrix.entry(0, 0) ? lowest : matrix.entry(0, 0);
      }
    }
    expect(lowest, lessThan(1));
    await tester.pumpAndSettle();
  });

  testWidgets('leans along a drag and drops it on cancel', (tester) async {
    var taps = 0;
    await pumpPress(tester, onTap: () => taps++);
    final center = tester.getCenter(find.byKey(box));
    final press = await tester.startGesture(center);
    await hold(tester);
    await press.moveBy(const Offset(40, 0));
    await tester.pump();
    final matrix = deformation(tester)!;
    expect(matrix.entry(0, 0), greaterThan(matrix.entry(1, 1)));
    expect(matrix.getTranslation().x, greaterThan(0));

    await press.cancel();
    await tester.pumpAndSettle();
    expect(taps, 0);
    expect(deformation(tester), isNull);
  });

  testWidgets('a changing control keeps the swell within five points', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await hold(tester);
    await pumpPress(tester, onTap: () {}, side: 84);
    expect(tester.getRect(find.byKey(box)).width, closeTo(89, 0.001));
    await press.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a hidden button does not come back with a press', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await hold(tester);
    await press.moveBy(const Offset(40, 0));
    await tester.pump();
    await pumpPress(tester, onTap: () {}, visible: false);
    await press.cancel();
    await pumpPress(tester, onTap: () {});
    expect(deformation(tester), isNull);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('an immediate second drag cannot add the first lean twice', (
    tester,
  ) async {
    await pumpPress(tester, onTap: () {});
    final centre = tester.getCenter(find.byKey(box));
    final press = await tester.startGesture(centre);
    await hold(tester);
    await press.moveBy(const Offset(40, 0));
    await press.cancel();
    final again = await tester.startGesture(centre);
    await again.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(tester.getCenter(find.byKey(box)).dx - centre.dx, closeTo(3, 0.001));
    await again.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse over it lifts it a little', (tester) async {
    await pumpPress(tester, onTap: () {});
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(box)));
    await tester.pumpAndSettle();
    expect(
      deformation(tester)!.getMaxScaleOnAxis(),
      closeTo(1 + 0.3 * 3.6 / 36, 0.01),
    );
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(deformation(tester), isNull);
  });

  testWidgets('Reduce Motion keeps the shape still', (tester) async {
    var taps = 0;
    await pumpPress(tester, onTap: () => taps++, reduceMotion: true);
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await tester.pump();
    expect(deformation(tester), isNull);
    await press.up();
    await tester.pump();
    expect(taps, 1);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('Reduce Motion stops the spring and keeps the press', (
    tester,
  ) async {
    var taps = 0;
    void tap() => taps++;
    await pumpPress(tester, onTap: tap);
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(deformation(tester), isNotNull);
    await pumpPress(tester, onTap: tap, reduceMotion: true);
    expect(deformation(tester), isNull);
    expect(tester.binding.transientCallbackCount, 0);
    await pumpPress(tester, onTap: tap);
    expect(deformation(tester)!.getMaxScaleOnAxis(), closeTo(1.1, 0.001));
    expect(tester.binding.transientCallbackCount, 0);
    await press.up();
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(deformation(tester), isNull);
  });

  testWidgets('disabling a held control cancels the old press', (tester) async {
    var taps = 0;
    void tap() => taps++;
    await pumpPress(tester, onTap: tap);
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(deformation(tester), isNotNull);
    await pumpPress(tester, onTap: tap, enabled: false);
    expect(tester.binding.transientCallbackCount, 0);
    await press.up();
    await pumpPress(tester, onTap: tap);
    expect(deformation(tester), isNull);
    final next = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await hold(tester);
    expect(deformation(tester), isNotNull);
    await next.up();
    await tester.pumpAndSettle();
    expect(deformation(tester), isNull);
    expect(taps, 1);
  });

  testWidgets('a disabled control stays still', (tester) async {
    await pumpPress(tester, onTap: () {}, enabled: false);
    final press = await tester.startGesture(tester.getCenter(find.byKey(box)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(deformation(tester), isNull);
    await press.up();
    await tester.pumpAndSettle();
  });
}
