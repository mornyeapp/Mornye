import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

const _box = ValueKey('box');

/// A finger's full press on the 200 by 100 test surface.
final _full = ExpressivePressable.touchScale(const Size(200, 100));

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

  for (final hz in [60.0, 120.0]) {
    testWidgets(
      'the first frame answers a press with a hold action at $hz Hz',
      (tester) async {
        tester.view.display.refreshRate = hz;
        addTearDown(tester.view.display.resetRefreshRate);
        final taps = await pump(tester);
        final frame = SteadyStartTicks.frameForRate(hz);
        double? first;
        for (var visit = 0; visit < 2; visit++) {
          final gesture = await tester.startGesture(
            tester.getCenter(find.byKey(_box)),
          );
          await tester.pump(frame);
          final width = scale(tester);
          expect(width, inExclusiveRange(_full, 1));
          expect(width, closeTo(first ??= width, 0.0001));
          await tester.pump(frame);
          expect(scale(tester), lessThan(width));
          await gesture.cancel();
          await tester.pumpAndSettle();
          expect(scale(tester), 1);
        }
        expect(taps, isEmpty);
      },
    );
  }

  testWidgets('a tap released between frames gives on the first paint', (
    tester,
  ) async {
    final taps = await pump(tester);
    await tester.tapAt(tester.getCenter(find.byKey(_box)));
    await tester.pump();
    expect(scale(tester), inExclusiveRange(_full, 1));
    expect(taps, ['tap']);
    await tester.pumpAndSettle();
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
    // Held, it stays exactly where the press put it: a finger's give for
    // its size, about 11 dp off its 200.
    expect(scale(tester), closeTo(_full, 1e-9));
    expect(200 * (1 - _full), closeTo(11.3, 0.1));

    await gesture.up();
    await tester.pump();
    final release = await settle(tester);
    expect(taps, ['tap']);
    // A small spring past rest, under a sixth of the press, and done
    // inside half a second.
    expect(release.high, greaterThan(1));
    expect(release.high, lessThan(1 + (1 - _full) / 6));
    expect(release.took, lessThanOrEqualTo(const Duration(milliseconds: 500)));
  });

  testWidgets('a quick tap goes most of the way in before it comes back', (
    tester,
  ) async {
    final taps = await pump(tester);
    await tester.tapAt(tester.getCenter(find.byKey(_box)));
    await tester.pump();
    final bounce = await settle(tester);
    expect(taps, ['tap']);
    expect(bounce.low, lessThanOrEqualTo(1 - (1 - _full) * 0.75));
    expect(bounce.low, greaterThan(_full));
    expect(scale(tester), 1);
  });

  testWidgets('a surface something opens over does not bounce on a tap', (
    tester,
  ) async {
    final taps = await pump(tester, tapBounce: false);
    await tester.tapAt(tester.getCenter(find.byKey(_box)));
    await tester.pump();
    final bounce = await settle(tester);
    expect(taps, ['tap']);
    expect(bounce.low, greaterThan(0.995));
    expect(scale(tester), 1);
  });

  testWidgets('a press without a bounce never deepens after release', (
    tester,
  ) async {
    await pump(tester, tapBounce: false);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_box)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    final contact = scale(tester);
    expect(contact, lessThan(1));
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 8));
    expect(scale(tester), greaterThanOrEqualTo(contact));
    await tester.pumpAndSettle();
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
      await tester.tapAt(tester.getCenter(find.byKey(_box)));
      await tester.pump();
      final bounce = await settle(tester);
      took[speed] = bounce.took;
      // The same dip at any pace: most of the press, never all of it.
      expect(
        bounce.low,
        inInclusiveRange(1 - (1 - _full) * 0.9, 1 - (1 - _full) * 0.75),
        reason: 'speed $speed',
      );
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

    testWidgets('a held press gives its size\'s few dp and springs back, '
        'and the control keeps its tap', (tester) async {
      final taps = await pumpTracked(tester);
      expect(tester.binding.transientCallbackCount, 0);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_box)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 200));
      final width = tester.getRect(find.byKey(_box)).width;
      expect(200 - width, closeTo(ExpressivePressable.touchGive(200), 0.1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drawnScale(tester, 200), 1);
      expect(taps, ['tap']);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a quick tap goes most of the way in', (tester) async {
      final taps = await pumpTracked(tester);
      await tester.tapAt(tester.getCenter(find.byKey(_box)));
      expect(taps, ['tap']);
      await tester.pump();
      var low = 1.0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        low = math.min(low, drawnScale(tester, 200));
      }
      expect(low, lessThanOrEqualTo(1 - (1 - _full) * 0.75));
      await tester.pumpAndSettle();
      expect(drawnScale(tester, 200), 1);
    });

    testWidgets('a finger presses a chip, a tile and a wide row alike, the '
        'smallest stop at the nav bar depth, and a click gives 6 dp', (
      tester,
    ) async {
      for (final (width, height, give) in [
        (393.0, 68.0, 12.0),
        (360.0, 68.0, 12.0),
        (190.0, 190.0, 11.0),
        (100.0, 40.0, 8.0),
      ]) {
        await pumpTracked(tester, width: width, height: height);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(_box)),
        );
        await tester.pump(kPressTimeout);
        await tester.pump(const Duration(milliseconds: 300));
        final drawn = tester.getRect(find.byKey(_box)).width;
        expect(width - drawn, closeTo(give, 0.05), reason: '$width');
        await gesture.up();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
      // A mouse sits close to the screen: a click keeps its 6 dp.
      for (final width in [360.0, 90.0]) {
        await pumpTracked(tester, width: width, height: 32);
        final mouse = await tester.startGesture(
          tester.getCenter(find.byKey(_box)),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(kPressTimeout);
        await tester.pump(const Duration(milliseconds: 300));
        final drawn = tester.getRect(find.byKey(_box)).width;
        expect(
          width - drawn,
          closeTo(ExpressivePressable.defaultPressedGive, 0.1),
          reason: 'click $width',
        );
        await mouse.up();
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
      // Moving by the second frame, a dp in before the 100 ms delay ends.
      expect(drawnScale(tester, 200), lessThan(0.998));
      await tester.pump(const Duration(milliseconds: 32));
      expect(200 * (1 - drawnScale(tester, 200)), greaterThan(1));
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

    testWidgets('a cancelled touch can outlive a press tracker', (
      tester,
    ) async {
      final reports = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: PressTracker(
            onHighlightChanged: reports.add,
            child: const ColoredBox(color: Colors.teal),
          ),
        ),
      );
      final hand = await tester.startGesture(const Offset(120, 120));
      expect(reports, [true]);
      await tester.pumpWidget(const SizedBox.shrink());
      await hand.cancel();
      expect(tester.takeException(), isNull);
      expect(reports, [true]);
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

  group('a surface in a scroll view, frame by frame', () {
    /// A card, a chip and a wide row as the app builds them: each its own
    /// `InkWell` handed the press, in a list that scrolls.
    Future<List<String>> pumpList(
      WidgetTester tester, {
      bool enabled = true,
      bool innerButton = false,
    }) async {
      tester.view.physicalSize = const Size(393, 851);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final taps = <String>[];
      Widget surface(String name, double width, double height) => Center(
        child: ExpressivePressable.builder(
          builder: (context, onHighlightChanged) => InkWell(
            onTap: enabled ? () => taps.add(name) : null,
            onHighlightChanged: onHighlightChanged,
            child: SizedBox(
              key: ValueKey(name),
              width: width,
              height: height,
              child: innerButton
                  ? Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                        key: ValueKey('$name-button'),
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => taps.add('$name-button'),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                surface('card', 160, 214),
                const SizedBox(height: 24),
                surface('chip', 100, 40),
                const SizedBox(height: 24),
                surface('row', 361, 68),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
      return taps;
    }

    /// How many dp [name]'s width gives at each 16 ms frame of a touch held
    /// for [holdMs], to rest.
    Future<List<double>> trace(
      WidgetTester tester,
      String name,
      int holdMs,
    ) async {
      final key = find.byKey(ValueKey(name));
      final width = tester.getSize(key).width;
      final gesture = await tester.startGesture(tester.getCenter(key));
      final gives = <double>[];
      for (var t = 0; t <= 800; t += 16) {
        if (t >= holdMs && t - 16 < holdMs) await gesture.up();
        gives.add(width - tester.getRect(key).width);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(tester.getRect(key).width, width);
      return gives;
    }

    double most(List<double> gives) => gives.reduce(math.max);

    for (final source in [null, '/local/cover.png']) {
      testWidgets('an album press reaches the tile through $source', (
        tester,
      ) async {
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  Center(
                    child: ExpressivePressable.builder(
                      tapBounce: false,
                      builder: (_, highlight) => MornyeZoomSource(
                        child: InkWell(
                          onTap: () => taps++,
                          onHighlightChanged: highlight,
                          child: AlbumCoverPress(
                            source: source,
                            child: const SizedBox.square(
                              key: _box,
                              dimension: 160,
                              child: ColoredBox(color: Colors.blue),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final cover = find.byKey(_box);
        final finger = await tester.startGesture(tester.getCenter(cover));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getRect(cover).width, inExclusiveRange(159, 160));
        await finger.up();
        await tester.pumpAndSettle();
        expect(taps, 1);
        expect(tester.getRect(cover).width, 160);
      });
    }

    testWidgets(
      'a row starts to give on the first frame without taking the drag',
      (tester) async {
        final taps = await pumpList(tester);
        final card = find.byKey(const ValueKey('card'));
        final width = tester.getRect(card).width;
        final finger = await tester.startGesture(tester.getCenter(card));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getRect(card).width, inExclusiveRange(width - 1, width));
        await finger.moveBy(const Offset(0, -45));
        await finger.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(card).width, width);
        expect(taps, isEmpty);
      },
    );

    testWidgets('a 90 ms tap shows most of the press on a card, a chip and '
        'a wide row, then springs a little past rest', (tester) async {
      final taps = await pumpList(tester);
      for (final (name, size) in [
        ('card', const Size(160, 214)),
        ('chip', const Size(100, 40)),
        ('row', const Size(361, 68)),
      ]) {
        final full = size.width * (1 - ExpressivePressable.touchScale(size));
        final gives = await trace(tester, name, 90);
        // Moving by the second frame, not waiting out the tap delay.
        expect(gives[2], greaterThan(0), reason: name);
        // At least three quarters of the press, deepest within 200 ms.
        final deepest = gives.indexOf(most(gives)) * 16;
        expect(most(gives), greaterThanOrEqualTo(full * 0.75), reason: name);
        expect(deepest, lessThanOrEqualTo(200), reason: name);
        // Back past rest by a sliver, never a second dip.
        final past = gives.reduce(math.min);
        expect(past, lessThan(0), reason: name);
        expect(past, greaterThan(-full / 6), reason: name);
      }
      expect(taps, ['card', 'chip', 'row']);
    });

    testWidgets('a 350 ms hold presses all the way: a card to 0.95, a chip '
        'to 0.92, a wide row by 12 dp', (tester) async {
      await pumpList(tester);
      final card = await trace(tester, 'card', 350);
      final chip = await trace(tester, 'chip', 350);
      final row = await trace(tester, 'row', 350);
      expect(1 - most(card) / 160, lessThan(0.955));
      expect(1 - most(chip) / 100, closeTo(0.92, 0.002));
      expect(most(row), closeTo(12, 0.05));
      // Each is all the way in by 250 ms and holds there until let go.
      for (final gives in [card, chip, row]) {
        expect(gives[16], closeTo(most(gives), 0.15));
        expect(gives[21], closeTo(most(gives), 0.05));
      }
    });

    testWidgets('a scroll that starts on a surface stays within 2 dp', (
      tester,
    ) async {
      final taps = await pumpList(tester);
      for (final name in ['card', 'chip', 'row']) {
        final key = find.byKey(ValueKey(name));
        final width = tester.getSize(key).width;
        final gesture = await tester.startGesture(tester.getCenter(key));
        var most = 0.0;
        // A slow drag: 5 dp a frame, past the touch slop by 64 ms.
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (frame < 12) await gesture.moveBy(const Offset(0, -5));
          most = math.max(most, width - tester.getRect(key).width);
        }
        expect(most, lessThan(2), reason: name);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(key).width, width, reason: name);
        await tester.drag(find.byType(ListView), const Offset(0, 60));
        await tester.pumpAndSettle();
      }
      expect(taps, isEmpty);
    });

    testWidgets('a reduced-motion tap cannot leave a later press lit', (
      tester,
    ) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      final taps = await pumpList(tester);
      expect(most(await trace(tester, 'card', 90)), 0);
      expect(taps, ['card']);

      dispatcher.clearAccessibilityFeaturesTestValue();
      await pumpList(tester, enabled: false);
      final held = await trace(tester, 'card', 400);
      expect(most(held), lessThan(2.5));
      expect(held[40].abs(), lessThan(0.05));
    });

    testWidgets("a finger on a disabled ink lets go, and on a card's own "
        'button leaves the card still', (tester) async {
      await pumpList(tester, enabled: false);
      final held = await trace(tester, 'card', 400);
      // A fifth of the press at most, back once the ink stays dark.
      expect(most(held), lessThan(2.5));
      expect(held[40].abs(), lessThan(0.05));
      final tapped = await trace(tester, 'card', 90);
      expect(most(tapped), lessThan(2.5));
      await tester.pumpWidget(const SizedBox());

      final taps = await pumpList(tester, innerButton: true);
      final card = find.byKey(const ValueKey('card'));
      final width = tester.getSize(card).width;
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('card-button'))),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getRect(card).width, width);
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, ['card-button']);
    });
  });
}
