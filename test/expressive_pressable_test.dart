import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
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

  testWidgets('reduced motion and Mornye keep the ink alone', (tester) async {
    for (final (name, mornye, reduced, view) in [
      ('reduced motion', false, true, const Size(400, 800)),
      ('reduced motion tablet', false, true, const Size(800, 1200)),
      ('Mornye', true, false, const Size(400, 800)),
      ('Mornye tablet', true, false, const Size(800, 1200)),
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

  testWidgets('a phone pressable gives in the Material look at any size and '
      'is the bare surface in Mornye', (tester) async {
    for (final (name, mornye, view, phone) in [
      ('phone', false, const Size(400, 800), true),
      ('Mornye', true, const Size(400, 800), false),
      ('tablet', false, const Size(800, 1200), true),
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

  group('a control that keeps its own ink', () {
    /// A plain button inside the tracking form, [width] by [height].
    Future<List<String>> pumpTracked(
      WidgetTester tester, {
      double width = 200,
      double height = 100,
      bool enabled = true,
      Size view = const Size(400, 800),
      bool scrolls = false,
    }) async {
      tester.view.physicalSize = view;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final taps = <String>[];
      final button = PhonePressGive(
        enabled: enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => taps.add('tap') : null,
          child: SizedBox(key: _box, width: width, height: height),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: scrolls
                ? ListView(
                    children: [
                      Center(child: button),
                      const SizedBox(height: 2000),
                    ],
                  )
                : Center(child: button),
          ),
        ),
      );
      return taps;
    }

    double drawnScale(WidgetTester tester, double width) =>
        tester.getRect(find.byKey(_box)).width / width;

    testWidgets('a held press gives about 6 dp and springs back, and the '
        'control keeps its tap', (tester) async {
      final taps = await pumpTracked(tester);
      expect(tester.binding.transientCallbackCount, 0);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 200));
      final width = tester.getRect(find.byKey(_box)).width;
      expect(200 - width, closeTo(ExpressivePressable.defaultPressedGive, 0.1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drawnScale(tester, 200), 1);
      expect(taps, ['tap']);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a quick tap still dips', (tester) async {
      await pumpTracked(tester);
      await tester.tap(find.byKey(_box));
      await tester.pump();
      var low = 1.0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        low = math.min(low, drawnScale(tester, 200));
      }
      expect(low, lessThan(0.995));
      await tester.pumpAndSettle();
      expect(drawnScale(tester, 200), 1);
    });

    testWidgets('a wide row and a small button give the same few dp, and '
        'the smallest stop at the nav bar depth', (tester) async {
      for (final (width, height) in [(360.0, 68.0), (90.0, 32.0)]) {
        await pumpTracked(tester, width: width, height: height);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(_box)),
        );
        await tester.pump(kPressTimeout);
        await tester.pump(const Duration(milliseconds: 300));
        final drawn = tester.getRect(find.byKey(_box)).width;
        expect(width - drawn, closeTo(6, 0.1), reason: '$width');
        await gesture.up();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
      await pumpTracked(tester, width: 40, height: 40);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        drawnScale(tester, 40),
        closeTo(ExpressivePressable.smallestGiveScale, 0.001),
      );
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a finger that scrolls away lets go, and a disabled control '
        'does not give', (tester) async {
      final taps = await pumpTracked(tester, scrolls: true);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 100));
      expect(drawnScale(tester, 200), lessThan(1));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(drawnScale(tester, 200), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, isEmpty);
      await tester.pumpWidget(const SizedBox());

      await pumpTracked(tester, enabled: false);
      final held = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 100));
      expect(drawnScale(tester, 200), 1);
      await held.up();
      await tester.pumpAndSettle();
    });

    testWidgets('in a scroll view a held finger gives at once, before the '
        'tap delay', (tester) async {
      final taps = await pumpTracked(tester, scrolls: true);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(drawnScale(tester, 200), lessThan(0.995));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, ['tap']);
      expect(drawnScale(tester, 200), 1);
    });

    testWidgets('in a scroll view a held finger goes on deeper after the '
        'scroll window without a still frame', (tester) async {
      await pumpTracked(tester, scrolls: true);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump();
      final widths = <double>[];
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        widths.add(tester.getRect(find.byKey(_box)).width);
      }
      // Each frame through the window narrows on from the one before.
      for (var i = 1; i < widths.length; i++) {
        expect(widths[i], lessThan(widths[i - 1] - 0.05), reason: '$widths');
      }
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a scroll that takes the finger in its first frames finds it '
        'under a third pressed, and it springs straight back', (tester) async {
      await pumpTracked(tester, scrolls: true);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      final atScroll = drawnScale(tester, 200);
      expect(atScroll, lessThan(1));
      expect(
        200 * (1 - atScroll),
        lessThan(ExpressivePressable.defaultPressedGive / 3),
      );
      var low = atScroll;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        low = math.min(low, drawnScale(tester, 200));
      }
      expect(low, greaterThanOrEqualTo(atScroll - 0.0005));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drawnScale(tester, 200), 1);
    });

    testWidgets("a row's own button keeps its press", (tester) async {
      final reports = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PressTracker(
                yieldToInnerControls: true,
                onHighlightChanged: reports.add,
                child: InkWell(
                  key: _box,
                  onTap: () {},
                  child: SizedBox(
                    width: 300,
                    height: 64,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        icon: const Icon(Icons.more_vert),
                        onPressed: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(reports, isEmpty);
      await tester.tapAt(
        tester.getRect(find.byKey(_box)).centerLeft + const Offset(20, 0),
      );
      await tester.pump();
      expect(reports, [true, false]);
    });

    testWidgets('a tablet and a computer give too, and a mouse click gives '
        'at once', (tester) async {
      addTearDown(() => debugDesktopPlatformOverride = null);
      for (final (name, desktop) in [('tablet', false), ('computer', true)]) {
        debugDesktopPlatformOverride = desktop;
        final taps = await pumpTracked(tester, view: const Size(1280, 800));
        final mouse = await tester.startGesture(
          tester.getCenter(find.byKey(_box)),
          kind: PointerDeviceKind.mouse,
        );
        // No tap delay for a mouse: it gives from the first frames.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(drawnScale(tester, 200), lessThan(0.995), reason: name);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(taps, ['tap'], reason: name);
        expect(drawnScale(tester, 200), 1, reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('on TV the control is returned as it is', (tester) async {
      addTearDown(() => debugAndroidTvOverride = null);
      debugAndroidTvOverride = true;
      await pumpTracked(tester, view: const Size(1280, 720));
      expect(find.byType(ExpressivePressable), findsNothing);
      expect(find.byType(PressTracker), findsNothing);
    });
  });
}
