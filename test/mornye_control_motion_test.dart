import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/mornye_liquid_backdrop.dart';
import 'package:mornye/widgets/mornye_selection_pill.dart';
import 'package:mornye/widgets/repainting_shader_mask.dart';

/// The Mornye controls a finger moves keep the finger's velocity when let
/// go, and go on from their own velocity when a new value interrupts them.
void main() {
  group('selection pill', () {
    late int selected;
    late StateSetter update;

    Future<void> pumpPill(
      WidgetTester tester, {
      bool reduced = false,
      bool masked = false,
    }) async {
      selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: SizedBox(
                width: 300,
                height: 64,
                child: StatefulBuilder(
                  builder: (_, setState) {
                    update = setState;
                    return MornyeSelectionPill(
                      labels: const ['A', 'B', 'C'],
                      selectedIndex: selected,
                      selectionColor: masked ? Colors.blue : null,
                      padding: EdgeInsets.zero,
                      onChanged: (value) => update(() => selected = value),
                      itemBuilder: (_, index, _) =>
                          Center(child: Text(['A', 'B', 'C'][index])),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// The resting pill's directional alignment: -1, 0 and 1 for the slots.
    double pill(WidgetTester tester) {
      final control = find.byType(MornyeSelectionPill);
      final fill = find.descendant(
        of: control,
        matching: find.byType(DecoratedBox),
      );
      final travel =
          tester.getSize(control).width - tester.getSize(fill.first).width;
      return 2 *
          (tester.getCenter(fill.first).dx - tester.getCenter(control).dx) /
          travel;
    }

    testWidgets('a new selection mid-move goes on from the pill velocity', (
      tester,
    ) async {
      await pumpPill(tester);
      update(() => selected = 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final before = pill(tester);
      expect(before, inExclusiveRange(-1.0, 1.0));

      // Back to the first slot: the pill first carries on to the right,
      // without a jump, before it turns.
      update(() => selected = 0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final after = pill(tester);
      expect(after, greaterThan(before));
      expect(after - before, lessThan(0.25));

      await tester.pumpAndSettle();
      expect(pill(tester), -1);
    });

    testWidgets('the masks rest while the spring passes the end slot', (
      tester,
    ) async {
      await pumpPill(tester, masked: true);
      final mask = tester.widget<RepaintingShaderMask>(
        find.byType(RepaintingShaderMask).first,
      );
      var requests = 0;
      void repaint() => requests++;
      mask.repaint.addListener(repaint);
      addTearDown(() => mask.repaint.removeListener(repaint));
      update(() => selected = 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(requests, greaterThan(0));
      requests = 0;
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(microseconds: 8333));
        expect(pill(tester), 1);
      }
      expect(requests, 0);
      update(() => selected = 1);
      await tester.pumpAndSettle();
      expect(requests, greaterThan(0));
      expect(pill(tester), 0);
    });

    Future<double> furthestAfterRelease(
      WidgetTester tester,
      Duration dragTime,
    ) async {
      await pumpPill(tester);
      // From the first slot's center to the middle slot's center.
      final start = tester.getCenter(find.text('A'));
      await tester.timedDragFrom(start, const Offset(100, 0), dragTime);
      var furthest = pill(tester);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (pill(tester) > furthest) furthest = pill(tester);
      }
      await tester.pumpAndSettle();
      expect(selected, 1);
      expect(pill(tester), 0);
      return furthest;
    }

    testWidgets('a released pill keeps the finger velocity', (tester) async {
      final quick = await furthestAfterRelease(
        tester,
        const Duration(milliseconds: 100),
      );
      final slow = await furthestAfterRelease(
        tester,
        const Duration(seconds: 2),
      );
      // A quick drag carries the pill past its slot before it settles.
      expect(quick, greaterThan(0.05));
      expect(quick, greaterThan(slow + 0.04));
    });

    group('lens', () {
      late double lift;

      setUp(() => debugSelectionLensSupported = true);
      tearDown(() => debugSelectionLensSupported = null);

      Future<void> pumpLens(WidgetTester tester, {bool masked = false}) async {
        selected = 0;
        lift = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: MornyeTheme.build(Brightness.light),
            home: Center(
              child: SizedBox(
                width: 300,
                height: 64,
                child: StatefulBuilder(
                  builder: (_, setState) {
                    update = setState;
                    return MornyeSelectionPill(
                      labels: const ['A', 'B', 'C'],
                      selectedIndex: selected,
                      padding: EdgeInsets.zero,
                      liquidInteraction: true,
                      selectionColor: masked ? Colors.blue : null,
                      onChanged: (value) => update(() => selected = value),
                      interactionBuilder: (_, progress, child) {
                        lift = progress;
                        return child;
                      },
                      itemBuilder: (_, index, _) =>
                          Center(child: Text(['A', 'B', 'C'][index])),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('a quick tap carries the lens to the new slot, then sets '
          'it down', (tester) async {
        await pumpLens(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('C')),
        );
        await tester.pump(const Duration(milliseconds: 32));
        await gesture.up();
        await tester.pump();
        final atRelease = lift;
        expect(atRelease, lessThan(0.5));

        // The finger is gone and the pill is on its way: the lens goes on
        // rising instead of falling back.
        var highest = lift;
        var highestAt = pill(tester);
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (lift > highest) {
            highest = lift;
            highestAt = pill(tester);
          }
        }
        expect(highest, greaterThan(0.8));
        expect(highest, greaterThan(atRelease + 0.3));
        expect(highestAt, inExclusiveRange(-1.0, 1.0));

        await tester.pumpAndSettle();
        expect(selected, 2);
        expect(pill(tester), 1);
        expect(lift, 0);
      });

      testWidgets('a selection changed without a touch is carried too', (
        tester,
      ) async {
        await pumpLens(tester);
        update(() => selected = 2);
        await tester.pump();
        var highest = 0.0;
        var highestAt = -1.0;
        for (var frame = 0; frame < 14; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (lift > highest) {
            highest = lift;
            highestAt = pill(tester);
          }
        }
        expect(highest, greaterThan(0.8));
        expect(highestAt, inExclusiveRange(-1.0, 1.0));
        await tester.pumpAndSettle();
        expect(pill(tester), 1);
        expect(lift, 0);
      });

      testWidgets('Reduce Motion stops a moving pill and its lens', (
        tester,
      ) async {
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await pumpLens(tester, masked: true);
        update(() => selected = 2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(pill(tester), inExclusiveRange(-1, 1));
        expect(lift, greaterThan(0));
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pump();
        expect(pill(tester), 1);
        expect(lift, 0);
        expect(tester.binding.transientCallbackCount, 0);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await tester.pump();
        expect(lift, 0);
        expect(tester.binding.transientCallbackCount, 0);
        update(() => selected = 0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(lift, greaterThan(0));
        await tester.pumpAndSettle();
      });

      testWidgets('the pill rests without carrying a transparent lens', (
        tester,
      ) async {
        addTearDown(() => MotionPace.speed = 1);
        const frame = Duration(microseconds: 8333);
        final counts = <int>[];
        for (final speed in [1.0, 0.5]) {
          MotionPace.speed = speed;
          await pumpLens(tester, masked: true);
          update(() => selected = 2);
          await tester.pump();
          var frames = 0;
          while (tester.binding.hasScheduledFrame) {
            await tester.pump(frame);
            if (lift > 0) expect((lift * 255).round(), greaterThan(0));
            expect(++frames, lessThan(300));
          }
          expect(lift, 0);
          expect(pill(tester), 1);
          counts.add(frames);
        }
        // At 120 Hz the default spring should be idle within 800 ms.
        expect(counts.first, lessThanOrEqualTo(96));
        expect(counts.last, closeTo(2 * counts.first, 2));
      });

      testWidgets('sliding a fully lifted lens only repaints its slots', (
        tester,
      ) async {
        await pumpLens(tester, masked: true);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('A')),
        );
        await gesture.moveBy(const Offset(30, 0));
        await tester.pumpAndSettle();
        final lens = find.byWidgetPredicate(
          (widget) => widget is MornyeLiquidBackdrop && widget.interaction,
        );
        final glass = tester.widget<MornyeLiquidBackdrop>(lens);
        final before = tester.getCenter(lens);
        final slots = find
            .descendant(
              of: find.byType(FractionallySizedBox),
              matching: find.byWidgetPredicate((_) => true),
            )
            .evaluate()
            .toSet();
        expect(slots, contains(tester.element(lens)));
        final previous = debugOnRebuildDirtyWidget;
        final rebuilt = <Widget>[];
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (slots.contains(element)) rebuilt.add(element.widget);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        await gesture.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(tester.getCenter(lens).dx, closeTo(before.dx + 100, 0.01));
        expect(tester.widget<MornyeLiquidBackdrop>(lens), same(glass));
        expect(rebuilt, isEmpty);
        await gesture.up();
        await tester.pumpAndSettle();
      });

      testWidgets('the lens is down once the pill is near its slot, and a '
          'bounce does not lift it again', (tester) async {
        await pumpLens(tester);
        update(() => selected = 2);
        await tester.pump();
        var landed = false;
        var previous = 0.0;
        for (var frame = 0; frame < 80; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (!landed && lift < previous) landed = true;
          // Once it starts down it only goes down.
          if (landed) expect(lift, lessThanOrEqualTo(previous + 1e-9));
          previous = lift;
        }
        expect(landed, isTrue);
        expect(lift, 0);
      });

      testWidgets('a held finger keeps the lens after the pill arrives', (
        tester,
      ) async {
        await pumpLens(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('B')),
        );
        await tester.pumpAndSettle();
        expect(pill(tester), 0);
        expect(lift, 1);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(lift, 0);
        expect(selected, 1);
      });
    });

    testWidgets('reduced motion moves the pill at once', (tester) async {
      await pumpPill(tester, reduced: true);
      update(() => selected = 2);
      await tester.pump();
      expect(pill(tester), 1);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('switch', () {
    late bool value;

    Future<void> pumpSwitch(
      WidgetTester tester, {
      bool reduced = false,
      TextDirection direction = TextDirection.ltr,
      double? width,
    }) async {
      value = false;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: Center(
                  child: Directionality(
                    textDirection: direction,
                    child: SizedBox(
                      width: width,
                      child: StatefulBuilder(
                        builder: (context, setState) => AppSwitch(
                          value: value,
                          onChanged: (next) => setState(() => value = next),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// The painted thumb's alignment: -1 off, 1 on.
    double thumb(WidgetTester tester) {
      final control = find.byType(AppSwitch);
      final knob = find.descendant(
        of: control,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).color == Colors.white,
        ),
      );
      return (tester.getCenter(knob).dx - tester.getCenter(control).dx) / 11;
    }

    testWidgets('the thumb slides without rebuilding its position', (
      tester,
    ) async {
      await pumpSwitch(tester);
      final control = find.byType(AppSwitch);
      await tester.tap(control);
      await tester.pump();
      final before = thumb(tester);
      final builders = find
          .descendant(of: control, matching: find.byType(AnimatedBuilder))
          .evaluate()
          .toSet();
      final previous = debugOnRebuildDirtyWidget;
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (builders.contains(element)) rebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      await tester.pump(const Duration(milliseconds: 48));
      expect(thumb(tester), inExclusiveRange(before, 1.0));
      expect(rebuilds, 0);
      await tester.pumpAndSettle();
    });

    testWidgets('the thumb stays inside a narrow right-to-left track', (
      tester,
    ) async {
      await pumpSwitch(tester, direction: TextDirection.rtl, width: 53);
      // Two points of padding on each side leave 12 points of travel.
      expect(thumb(tester), closeTo(6 / 11, 0.001));
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(thumb(tester), closeTo(-6 / 11, 0.001));
    });

    testWidgets('a second tap mid-move goes on from the thumb velocity', (
      tester,
    ) async {
      await pumpSwitch(tester);
      await tester.tap(find.byType(AppSwitch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final before = thumb(tester);
      expect(value, isTrue);
      expect(before, inExclusiveRange(-1.0, 1.0));

      await tester.tap(find.byType(AppSwitch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(value, isFalse);
      // Still travelling on, then back, with no jump to either side.
      expect(thumb(tester), greaterThanOrEqualTo(before));
      expect(thumb(tester) - before, lessThan(0.5));

      await tester.pumpAndSettle();
      expect(thumb(tester), -1);
    });

    Future<double> thumbAfterRelease(
      WidgetTester tester,
      Duration dragTime,
    ) async {
      await pumpSwitch(tester);
      // Just past the middle of the 22dp travel, after the drag slop.
      final center = tester.getCenter(find.byType(AppSwitch));
      final gesture = await tester.startGesture(center - const Offset(20, 0));
      for (var step = 1; step <= 8; step++) {
        await gesture.moveBy(
          const Offset(4, 0),
          timeStamp: dragTime * step ~/ 8,
        );
        await tester.pump(dragTime ~/ 8);
      }
      await gesture.up(timeStamp: dragTime);
      expect(thumb(tester), closeTo(1 / 11, 0.001));
      // The spring starts with the next build, then moves a frame.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final early = thumb(tester);
      await tester.pumpAndSettle();
      expect(value, isTrue);
      expect(thumb(tester), 1);
      return early;
    }

    testWidgets('a released thumb keeps the finger velocity', (tester) async {
      final quick = await thumbAfterRelease(
        tester,
        const Duration(milliseconds: 80),
      );
      final slow = await thumbAfterRelease(tester, const Duration(seconds: 2));
      // A frame after release a quick drag has carried the thumb further.
      expect(quick, greaterThan(slow + 0.05));
    });

    testWidgets('reduced motion moves the thumb at once', (tester) async {
      await pumpSwitch(tester, reduced: true);
      await tester.tap(find.byType(AppSwitch));
      await tester.pump();
      expect(thumb(tester), 1);
    });
  });
}
