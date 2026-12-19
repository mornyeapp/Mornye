import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

const _box = ValueKey('box');

void main() {
  Future<List<String>> pump(
    WidgetTester tester, {
    Size view = const Size(400, 800),
    bool mornye = false,
    bool reducedMotion = false,
    bool tapBounce = true,
    ShapeBorder? pressedShape,
  }) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: Center(
              child: ExpressivePressable(
                color: Colors.grey,
                shape: const StadiumBorder(),
                pressedShape: pressedShape,
                tapBounce: tapBounce,
                onTap: () => taps.add('tap'),
                onLongPress: () => taps.add('hold'),
                child: const SizedBox(key: _box, width: 200, height: 100),
              ),
            ),
          ),
        ),
      ),
    );
    return taps;
  }

  /// The drawn width of the pressed surface over its laid out width.
  double scale(WidgetTester tester) =>
      tester.getRect(find.byKey(_box)).width / 200;

  double corner(WidgetTester tester) {
    final material = tester.widget<Material>(
      find
          .ancestor(of: find.byKey(_box), matching: find.byType(Material))
          .first,
    );
    final shape = material.shape!;
    final path = shape.getOuterPath(const Rect.fromLTWH(0, 0, 200, 100));
    // How far in from the corner the top edge starts.
    for (var x = 0.0; x <= 100; x += 0.5) {
      if (path.contains(Offset(x, 0.5))) return x;
    }
    return 100;
  }

  /// Frames until the surface is back at rest, with the lowest and highest
  /// scale seen and how long it took.
  Future<({double low, double high, Duration took})> settle(
    WidgetTester tester,
  ) async {
    var low = scale(tester);
    var high = low;
    var took = Duration.zero;
    do {
      await tester.pump(const Duration(milliseconds: 8));
      took += const Duration(milliseconds: 8);
      low = math.min(low, scale(tester));
      high = math.max(high, scale(tester));
      expect(took, lessThan(const Duration(seconds: 2)));
    } while (scale(tester) != 1);
    // Then it stays still.
    await tester.pumpAndSettle();
    expect(scale(tester), 1);
    return (low: low, high: high, took: took);
  }

  testWidgets('nothing ticks or moves before a press', (tester) async {
    await pump(tester);
    expect(tester.binding.transientCallbackCount, 0);
    expect(scale(tester), 1);
  });

  testWidgets('a held press gives and its release springs back', (
    tester,
  ) async {
    final taps = await pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_box)),
    );
    // The press shows once the tap is sure.
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 200));
    // Held, it stays exactly where the press put it.
    expect(scale(tester), ExpressivePressable.defaultPressedScale);

    await gesture.up();
    await tester.pump();
    final release = await settle(tester);
    expect(taps, ['tap']);
    // A small spring past rest, and done inside half a second.
    expect(release.high, greaterThan(1));
    expect(release.high, lessThan(1.005));
    expect(release.took, lessThanOrEqualTo(const Duration(milliseconds: 500)));
  });

  testWidgets('a quick tap still gives a little and comes back', (
    tester,
  ) async {
    final taps = await pump(tester);
    await tester.tap(find.byKey(_box));
    await tester.pump();
    final bounce = await settle(tester);
    expect(taps, ['tap']);
    expect(bounce.low, lessThan(0.99));
    expect(bounce.low, greaterThan(ExpressivePressable.defaultPressedScale));
    expect(scale(tester), 1);
  });

  testWidgets('a surface something opens over does not bounce on a tap', (
    tester,
  ) async {
    await pump(tester, tapBounce: false);
    await tester.tap(find.byKey(_box));
    await tester.pump();
    final bounce = await settle(tester);
    expect(bounce.low, greaterThan(0.995));
    expect(scale(tester), 1);
  });

  testWidgets('a hold gives until its menu opens', (tester) async {
    final taps = await pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_box)),
    );
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 200));
    expect(scale(tester), lessThan(0.98));
    await tester.pump(kLongPressTimeout);
    await settle(tester);
    expect(taps, ['hold']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scale(tester), 1);
  });

  testWidgets('a pressed shape squares off and rounds back', (tester) async {
    await pump(
      tester,
      pressedShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    );
    expect(corner(tester), greaterThan(40));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_box)),
    );
    await tester.pump(kPressTimeout);
    var last = corner(tester);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      final now = corner(tester);
      // The ends only square off, and never past the pressed 12.
      expect(now, lessThanOrEqualTo(last + 0.5));
      expect(now, greaterThanOrEqualTo(8));
      last = now;
    }
    expect(corner(tester), lessThan(10));
    await gesture.up();
    await tester.pump();
    await settle(tester);
    expect(corner(tester), greaterThan(40));
  });

  testWidgets('reduced motion, Mornye and a tablet keep the ink alone', (
    tester,
  ) async {
    for (final (name, mornye, reduced, view) in [
      ('reduced motion', false, true, const Size(400, 800)),
      ('Mornye', true, false, const Size(400, 800)),
      ('tablet', false, false, const Size(800, 1200)),
    ]) {
      final taps = await pump(
        tester,
        mornye: mornye,
        reducedMotion: reduced,
        view: view,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 100));
      expect(scale(tester), 1, reason: name);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scale(tester), 1, reason: name);
      expect(taps, ['tap'], reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the press follows the animation speed', (tester) async {
    addTearDown(() => MotionPace.speed = 1);
    final took = <double, Duration>{};
    for (final speed in [1.0, 0.5]) {
      MotionPace.speed = speed;
      await pump(tester);
      await tester.tap(find.byKey(_box));
      await tester.pump();
      final bounce = await settle(tester);
      took[speed] = bounce.took;
      // The same dip at any pace.
      expect(bounce.low, inInclusiveRange(0.98, 0.99), reason: 'speed $speed');
      await tester.pumpWidget(const SizedBox());
    }
    expect(
      took[0.5]!.inMilliseconds,
      closeTo(took[1.0]!.inMilliseconds * 2, 40),
    );
  });

  testWidgets('a phone pressable gives on a phone and is the bare surface '
      'elsewhere', (tester) async {
    for (final (name, mornye, view, phone) in [
      ('phone', false, const Size(400, 800), true),
      ('Mornye', true, const Size(400, 800), false),
      ('tablet', false, const Size(800, 1200), false),
    ]) {
      tester.view.physicalSize = view;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      ValueChanged<bool>? handed;
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: PhonePressable(
                builder: (context, onHighlightChanged) {
                  handed = onHighlightChanged;
                  return InkWell(
                    onTap: () {},
                    onHighlightChanged: onHighlightChanged,
                    child: const SizedBox(key: _box, width: 200, height: 100),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(
        find.byType(ExpressivePressable),
        phone ? findsOneWidget : findsNothing,
        reason: name,
      );
      expect(handed != null, phone, reason: name);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 100));
      expect(scale(tester), phone ? lessThan(1) : 1, reason: name);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scale(tester), 1, reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
