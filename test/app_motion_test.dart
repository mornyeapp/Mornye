import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';

void main() {
  test('spring curves start at rest and settle within their duration', () {
    for (final curve in [
      SpringCurve.expressiveFast,
      SpringCurve.expressiveDefault,
      SpringCurve.expressiveSlow,
      SpringCurve.standardFast,
      SpringCurve.standardDefault,
      SpringCurve.standardSlow,
      SpringCurve.effectsFast,
      SpringCurve.effectsDefault,
    ]) {
      expect(curve.transform(0), 0);
      expect(curve.transform(1), 1);
      expect(curve.transform(0.98), closeTo(1, 0.01));
      expect(curve.duration.inMilliseconds, inInclusiveRange(100, 1200));
    }
  });

  test('spatial springs overshoot while effects springs do not', () {
    double peak(SpringCurve curve) => [
      for (var t = 0.0; t <= 1; t += 0.01) curve.transform(t),
    ].reduce((a, b) => a > b ? a : b);

    expect(peak(SpringCurve.expressiveDefault), greaterThan(1));
    expect(peak(SpringCurve.expressiveSlow), greaterThan(1));
    expect(peak(SpringCurve.effectsDefault), lessThanOrEqualTo(1));
  });

  test('a leaving child goes the way the spring moves, fastest first', () {
    for (final spec in [
      MornyeMotion.standard,
      MornyeMotion.effects,
      AppMotionSpec(
        SpringCurve.effectsDefault.duration,
        SpringCurve.effectsDefault,
      ),
    ]) {
      // A switcher runs the leaving curve from 1 down to 0: a quarter of the
      // way through the time it reads the curve at 0.75.
      final shown = spec.leaving.transform(0.75);
      expect(shown, closeTo(1 - spec.curve.transform(0.25), 1e-9));
      expect(shown, lessThan(0.6));
      // The entrance curve run backwards would still show nearly all of it.
      expect(spec.curve.transform(0.75), greaterThan(0.9));
      expect(spec.leaving.transform(1), 1);
      expect(spec.leaving.transform(0), 0);
    }
  });

  test('Mornye springs settle without overshoot, except the snappy one', () {
    double peak(AppMotionSpec spec) => [
      for (var t = 0.0; t <= 1; t += 0.005) spec.curve.transform(t),
    ].reduce((a, b) => a > b ? a : b);

    for (final spec in [
      MornyeMotion.fast,
      MornyeMotion.standard,
      MornyeMotion.slow,
      MornyeMotion.effectsFast,
      MornyeMotion.effects,
    ]) {
      expect(spec.curve.transform(0), 0);
      expect(spec.curve.transform(1), 1);
      expect(peak(spec), lessThanOrEqualTo(1));
      expect(spec.duration.inMilliseconds, inInclusiveRange(150, 800));
    }
    expect(peak(MornyeMotion.snappy), inExclusiveRange(1, 1.05));
    expect(peak(MornyeMotion.glassPress), inExclusiveRange(1.01, 1.05));
    expect(peak(MornyeMotion.glassMorph), inExclusiveRange(1.01, 1.04));
    // Most of the way early: a spring is not a slow ease.
    expect(MornyeMotion.standard.curve.transform(0.5), greaterThan(0.9));
    expect(
      MornyeMotion.fast.duration,
      lessThan(MornyeMotion.standard.duration),
    );
    expect(
      MornyeMotion.standard.duration,
      lessThan(MornyeMotion.slow.duration),
    );
  });

  const eased = AppMotionSpec(Duration(milliseconds: 250), Curves.easeOutCubic);

  Future<AppMotionSpec> resolve(
    WidgetTester tester, {
    required ThemeData theme,
    bool reduceMotion = false,
    AppMotionSpec fallback = eased,
    AppMotionSpec? mornye,
  }) async {
    late AppMotionSpec spec;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Builder(
            builder: (context) {
              spec = AppMotion.spatial(context, fallback, mornye: mornye);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    // MaterialApp animates theme changes between pumps.
    await tester.pumpAndSettle();
    return spec;
  }

  testWidgets('Material uses its springs; reduced motion keeps the fallback', (
    tester,
  ) async {
    final material = await resolve(tester, theme: AppTheme.light());
    expect(material.curve, isA<SpringCurve>());
    expect(material, isNot(same(MornyeMotion.standard)));
    for (final theme in [
      AppTheme.light(),
      MornyeTheme.build(Brightness.light),
    ]) {
      final spec = await resolve(tester, theme: theme, reduceMotion: true);
      expect(spec.curve, Curves.easeOutCubic);
      expect(spec.duration, const Duration(milliseconds: 250));
    }
  });

  group('a steady start', () {
    // One second at the test display's 60 frames a second.
    const frame = 1 / 60;

    // The caller disposes it: a test checks its tickers before tear down.
    AnimationController run(WidgetTester tester) => AnimationController(
      vsync: SteadyStartTicks(tester),
      duration: const Duration(seconds: 1),
    );

    Future<void> onTime(WidgetTester tester, int frames) async {
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Matcher near(double value) => moreOrLessEquals(value, epsilon: 1e-5);

    test('a missing or invalid display rate falls back to 60 Hz', () {
      for (final rate in [null, 0.0, double.nan, double.infinity]) {
        expect(SteadyStartTicks.frameForRate(rate).inMicroseconds, 16667);
      }
      expect(SteadyStartTicks.frameForRate(120).inMicroseconds, 8333);
    });

    testWidgets('one frame follows the current view and tolerates no view', (
      tester,
    ) async {
      const child = SizedBox.shrink();
      await tester.pumpWidget(child);
      int micros() => SteadyStartTicks.frameFor(
        tester.element(find.byWidget(child)),
      ).inMicroseconds;
      addTearDown(tester.view.display.resetRefreshRate);
      tester.view.display.refreshRate = 120;
      expect(micros(), 8333);
      tester.view.display.refreshRate = 90;
      expect(micros(), 11111);
      tester.view.display.refreshRate = 10;
      expect(micros(), 16667);
      await tester.pumpWidget(const LookupBoundary(child: child));
      expect(micros(), 16667);
    });

    testWidgets('follows frames that come on time', (tester) async {
      final controller = run(tester)..forward();
      await tester.pump();
      for (var i = 1; i <= 20; i++) {
        await onTime(tester, 1);
        expect(controller.value, near(0.016 * i));
      }
      controller.dispose();
    });

    for (final hz in [60.0, 90.0, 120.0]) {
      testWidgets('a stall 33 ms into an entrance costs one frame at $hz Hz', (
        tester,
      ) async {
        tester.view.display.refreshRate = hz;
        addTearDown(tester.view.display.resetRefreshRate);
        final controller = run(tester)..forward();
        final interval = Duration(microseconds: (1e6 / hz).round());
        await tester.pump();
        // The same opening takes two, three or four frames.
        final count = (hz / 30).round();
        for (var i = 1; i <= count; i++) {
          await tester.pump(interval);
          expect(controller.value, near(i / hz));
        }
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.value, near((count + 1) / hz));
        await tester.pump(interval);
        expect(controller.value, near((count + 2) / hz));
        // A later stall keeps its actual time.
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.value, near((count + 2) / hz + 0.05));
        controller.dispose();
      });
    }

    testWidgets('a change of display rate reaches an entrance in progress', (
      tester,
    ) async {
      addTearDown(tester.view.display.resetRefreshRate);
      tester.view.display.refreshRate = 60;
      final controller = run(tester)..forward();
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      // The phone steps up to 120 Hz after the touch.
      tester.view.display.refreshRate = 120;
      await tester.pump(const Duration(milliseconds: 30));
      expect(controller.value, near(0.025));
      tester.view.display.refreshRate = 60;
      await tester.pump(const Duration(milliseconds: 30));
      expect(controller.value, near(0.055));
      controller.dispose();
    });

    testWidgets('a late frame near the start counts as one frame', (
      tester,
    ) async {
      final controller = run(tester)..forward();
      await tester.pump();
      // The first frame took a fifth of the run, and the next one as long.
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, near(frame));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, near(frame * 2));
      await onTime(tester, 10);
      expect(controller.value, near(frame * 2 + 0.16));
      // The run plays whole: it is not over when its own time is.
      await tester.pump(const Duration(milliseconds: 800));
      expect(controller.isAnimating, isTrue);
      expect(controller.value, near(frame * 2 + 0.96));
      await onTime(tester, 1);
      expect(controller.isCompleted, isTrue);
      controller.dispose();
    });

    testWidgets('a late frame further in keeps the time it took', (
      tester,
    ) async {
      final controller = run(tester)..forward();
      await tester.pump();
      await onTime(tester, 10);
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, near(0.36));
      controller.dispose();
    });

    testWidgets('frames that stay slow are not waited for', (tester) async {
      addTearDown(tester.view.display.resetRefreshRate);
      for (final hz in [60.0, 120.0]) {
        tester.view.display.refreshRate = hz;
        final controller = run(tester)..forward();
        await tester.pump();
        // A device at 20 frames a second: only the first three count as late.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(controller.value, near(3 / hz + 0.05 * 7));
        controller.dispose();
      }
    });

    for (final hz in [60, 90, 120]) {
      testWidgets('a missed frame is spread without lasting drift at $hz Hz', (
        tester,
      ) async {
        tester.view.display.refreshRate = hz.toDouble();
        addTearDown(tester.view.display.resetRefreshRate);
        final frame = SteadyStartTicks.frameForRate(hz.toDouble());
        final clock = AnimationController(
          vsync: SteadyStartTicks(tester, smoothGaps: true),
          duration: const Duration(seconds: 1),
        );
        clock.forward();
        await tester.pump();
        var elapsed = Duration.zero;
        Future<double> advance(int count) async {
          final before = clock.value;
          elapsed += frame * count;
          await tester.pump(frame * count);
          return (clock.value - before) * 1e6 / frame.inMicroseconds;
        }

        for (var i = 0; i < 12; i++) {
          expect(await advance(1), closeTo(1, .001));
        }
        // A 33 to 42 ms gap while the page is travelling fastest.
        expect(
          await advance(hz == 120 ? 5 : hz ~/ 30),
          inInclusiveRange(1.49, 2.13),
        );
        for (var i = 0; i < 10; i++) {
          expect(await advance(1), inInclusiveRange(.999, 1.34));
        }
        expect(clock.value, near(elapsed.inMicroseconds / 1e6));

        await advance(2);
        clock.reverse(from: .8);
        await tester.pump();
        expect(await advance(1), closeTo(-1, .001));
        clock.dispose();
      });
    }

    for (final hz in [90, 120, 144]) {
      testWidgets('a $hz Hz hold can be faster than the reported 60 Hz', (
        tester,
      ) async {
        tester.view.display.refreshRate = 60;
        addTearDown(tester.view.display.resetRefreshRate);
        final tick = SteadyStartTicks.frameForRate(hz.toDouble());
        var held = true;
        final clock = AnimationController(
          vsync: SteadyStartTicks(tester, held: () => held, smoothGaps: true),
          duration: const Duration(seconds: 1),
        )..forward();
        await tester.pump();
        await tester.pump(tick);
        held = false;
        // The cover arrived after one good sample and a cold frame.
        await tester.pump(const Duration(milliseconds: 50));
        expect(clock.value, near(1 / hz));
        await tester.pump(tick);
        await tester.pump(const Duration(microseconds: 33333));
        expect(clock.value, near(3 / hz));
        clock.dispose();
      });

      testWidgets('regular $hz Hz frames reveal a stale 60 Hz rate', (
        tester,
      ) async {
        tester.view.display.refreshRate = 60;
        addTearDown(tester.view.display.resetRefreshRate);
        final tick = SteadyStartTicks.frameForRate(hz.toDouble());
        final clock = AnimationController(
          vsync: SteadyStartTicks(tester, smoothGaps: true),
          duration: const Duration(seconds: 1),
        )..forward();
        await tester.pump();
        for (var i = 0; i < 16; i++) {
          await tester.pump(tick);
        }
        final at = clock.value;
        await tester.pump(tick * 2);
        expect((clock.value - at) * hz, closeTo(1.5, .001));
        for (var i = 0; i < 3; i++) {
          await tester.pump(tick);
        }
        expect(clock.value - at, near(5 / hz));
        // A new run gets its own cadence.
        clock.forward(from: 0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(clock.value, near(frame));
        clock.dispose();
      });
    }

    testWidgets('fast ticks give way to a slower sustained rate', (
      tester,
    ) async {
      tester.view.display.refreshRate = 60;
      addTearDown(tester.view.display.resetRefreshRate);
      for (final hz in [60, 30]) {
        final clock = AnimationController(
          vsync: SteadyStartTicks(tester, smoothGaps: true),
          duration: const Duration(seconds: 1),
        )..forward();
        await tester.pump();
        const fast = Duration(microseconds: 8333);
        final slow = SteadyStartTicks.frameForRate(hz.toDouble());
        for (var i = 0; i < 12; i++) {
          await tester.pump(fast);
        }
        final speeds = <double>[];
        for (var i = 0; i < 12; i++) {
          final before = clock.value;
          await tester.pump(slow);
          speeds.add((clock.value - before) * hz);
        }
        final after = clock.value;
        await tester.pump(fast);
        await tester.pump(fast);
        final back = clock.value;
        await tester.pump(fast * 2);
        final dropped = clock.value;
        clock.dispose();
        expect(after, near((fast * 12 + slow * 12).inMicroseconds / 1e6));
        if (hz == 60) {
          expect(speeds.skip(1), everyElement(inInclusiveRange(.99, 1.09)));
        }
        expect(back - after, near(.016666));
        expect(dropped - back, near(.0125));
      }
    });

    testWidgets('two long uneven stalls retire an inferred fast rate', (
      tester,
    ) async {
      tester.view.display.refreshRate = 60;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      )..forward();
      await tester.pump();
      // A busy Settings push. After two uneven stalls the next 60 Hz
      // tick needs to recover time, not add to the wait for a fast tick.
      const tick = Duration(microseconds: 8333);
      for (final frames in [1, 1, 3, 1, 1, 8, 5]) {
        await tester.pump(tick * frames);
      }
      final stalled = clock.value;
      await tester.pump(tick * 2);
      final back = clock.value;
      await tester.pump(tick * 8);
      final after = clock.value;
      for (var i = 0; i < 12; i++) {
        await tester.pump(tick * 2);
      }
      final recovered = clock.value;
      clock.dispose();
      expect(back - stalled, inInclusiveRange(.016, .0223));
      expect(after - back, inInclusiveRange(.008, .034));
      // Only the two cold frames in the opening lose time permanently.
      expect(recovered, near(45 * tick.inMicroseconds / 1e6));
    });

    testWidgets('the display can publish a lower rate during a fast run', (
      tester,
    ) async {
      tester.view.display.refreshRate = 60;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      )..forward();
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      final before = clock.value;
      tester.view.display.refreshRate = 30;
      await tester.pump(const Duration(microseconds: 33333));
      final after = clock.value;
      clock.dispose();
      expect(after - before, near(.033333));
    });

    testWidgets('one short tick does not change the reported 60 Hz rate', (
      tester,
    ) async {
      tester.view.display.refreshRate = 60;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      )..forward();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(clock.value, near(.001 + frame));
      clock.dispose();
    });

    testWidgets('a second cold frame cannot skip the visible opening', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      const tick = Duration(microseconds: 8333);
      clock.forward();
      await tester.pump();
      // A cold album on a 120 Hz display produced these intervals. Only
      // about 30 ms of motion have been drawn after the first 75 ms.
      for (final count in [1, 2, 6]) {
        await tester.pump(tick * count);
      }
      final before = clock.value;
      await tester.pump(tick * 6);
      expect(clock.value - before, inInclusiveRange(.008, .01251));
      // Continuing at the slower rate must still move the page forward.
      final after = clock.value;
      for (var i = 0; i < 5; i++) {
        await tester.pump(tick * 6);
      }
      expect(clock.value - after, inInclusiveRange(.225, .26));
      clock.dispose();
    });

    testWidgets('a second hitch near peak speed catches up without a jump', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      const tick = Duration(microseconds: 8333);
      clock.forward();
      await tester.pump();
      // The first album opened with a 42 ms stall, four good frames and
      // a 58 ms stall. The first stall already counted as one tick.
      for (final count in [1, 1, 5, 1, 1, 1, 1]) {
        await tester.pump(tick * count);
      }
      final before = clock.value;
      await tester.pump(tick * 7);
      expect(clock.value - before, inInclusiveRange(.008, .01251));
      // Leaving the opening window must not release the delay all at once.
      final late = clock.value;
      await tester.pump(tick * 3);
      expect(clock.value - late, inInclusiveRange(.008, .025));
      for (var i = 0; i < 20; i++) {
        final previous = clock.value;
        await tester.pump(tick);
        expect(clock.value - previous, inInclusiveRange(.008, .0112));
      }
      // The second hitch adds no time to the animation.
      expect(clock.value, near((tick * 37).inMicroseconds / 1e6));
      clock.dispose();
    });

    testWidgets('a long hitch early in live motion pays back on later ticks', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      const tick = Duration(microseconds: 8333);
      for (final (background, repeated) in [
        (false, false),
        (false, true),
        (true, false),
      ]) {
        clock.forward(from: 0);
        await tester.pump();
        for (var i = 0; i < 8; i++) {
          await tester.pump(tick);
        }
        if (background) {
          final lifecycle = tester.binding.handleAppLifecycleStateChanged;
          lifecycle(AppLifecycleState.inactive);
          lifecycle(AppLifecycleState.hidden);
          lifecycle(AppLifecycleState.inactive);
          lifecycle(AppLifecycleState.resumed);
        }
        final before = clock.value;
        await tester.pump(tick * 14);
        if (background) {
          expect(clock.value, near(22 * tick.inMicroseconds / 1e6));
          continue;
        }
        expect(clock.value - before, inInclusiveRange(.008, .01251));
        if (repeated) {
          final first = clock.value;
          await tester.pump(tick * 14);
          expect(clock.value - first, inInclusiveRange(.116, .156));
        }
        for (var i = 0; i < 40; i++) {
          final previous = clock.value;
          await tester.pump(tick);
          expect(clock.value - previous, inInclusiveRange(.008, .0112));
        }
        final ticks = repeated ? 76 : 62;
        expect(clock.value, near(ticks * tick.inMicroseconds / 1e6));
      }
      clock.dispose();
    });

    testWidgets('cold gaps settle without penalizing a steady slow start', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      const tick = Duration(microseconds: 8333);
      clock.forward();
      await tester.pump();
      for (final frames in [4, 3, 4, 4, 6]) {
        final before = clock.value;
        await tester.pump(tick * frames);
        expect(clock.value - before, inInclusiveRange(.008, .025));
      }
      // Only the three opening ticks lose time permanently. The rest of
      // the gaps must be paid back by normal ticks at the original pace.
      for (var i = 0; i < 20; i++) {
        await tester.pump(tick);
      }
      expect(clock.value, near(33 * tick.inMicroseconds / 1e6));
      clock.forward(from: 0);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(tick * 4);
      }
      expect(clock.value, near(31 * tick.inMicroseconds / 1e6));
      clock.dispose();
    });

    testWidgets('bounded gaps and a refresh rate switch share one clock', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      clock.forward();
      await tester.pump();
      var elapsed = Duration.zero;
      Future<double> advance(int micros) async {
        final before = clock.value;
        final tick = Duration(microseconds: micros);
        elapsed += tick;
        await tester.pump(tick);
        return (clock.value - before) * 1000;
      }

      for (var i = 0; i < 15; i++) {
        await advance(8333);
      }
      // The first stall can defer 24 ms. A second cannot add more.
      expect(await advance(50000), closeTo(26, .001));
      expect(await advance(83333), closeTo(83.333, .001));
      for (var i = 0; i < 9; i++) {
        await advance(8333);
      }
      expect(clock.value, near(elapsed.inMicroseconds / 1e6));

      expect(await advance(83333), closeTo(59.333, .001));
      // The next ticks arrive on time at 60 Hz, even though they would
      // count as missed frames at the rate when the route opened.
      tester.view.display.refreshRate = 60;
      for (var i = 0; i < 5; i++) {
        await advance(16667);
      }
      expect(clock.value, near(elapsed.inMicroseconds / 1e6));
      expect(await advance(50000), closeTo(26, .001));
      await advance(100000);
      expect(clock.value, near(elapsed.inMicroseconds / 1e6));
      clock.dispose();
    });

    for (final (hz, fastFrames) in [(120, 1), (120, 15), (144, 12)]) {
      testWidgets(
        'a sustained half rate after $fastFrames ticks at $hz Hz keeps pace',
        (tester) async {
          tester.view.display.refreshRate = hz.toDouble();
          addTearDown(tester.view.display.resetRefreshRate);
          final clock = AnimationController(
            vsync: SteadyStartTicks(tester, smoothGaps: true),
            duration: const Duration(seconds: 1),
          );
          final frame = SteadyStartTicks.frameForRate(hz.toDouble());
          var elapsed = Duration.zero;
          Future<double> speed(Duration interval) async {
            final before = clock.value;
            elapsed += interval;
            await tester.pump(interval);
            return (clock.value - before) * 1e6 / interval.inMicroseconds;
          }

          clock.forward();
          await tester.pump();
          for (var i = 0; i < fastFrames; i++) {
            await speed(frame);
          }
          // Frame timestamps can slow down while the reported rate stays
          // unchanged. Still smooth the first gap as a single missed frame.
          expect(await speed(frame * 2), closeTo(.75, .001));
          final rates = <double>[];
          for (var i = 0; i < 11; i++) {
            final jitter = Duration(microseconds: i.isEven ? -80 : 80);
            rates.add(await speed(frame * 2 + jitter));
          }
          final afterSlowFrames = clock.value;
          final resumed = await speed(frame);
          clock.dispose();
          expect(afterSlowFrames, near((elapsed - frame).inMicroseconds / 1e6));
          expect(rates, everyElement(inInclusiveRange(.999, 1.1)));
          expect(resumed, closeTo(1, .001));
        },
      );
    }

    testWidgets('a gap at the sustained rate costs a missed slow tick', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      const slow = Duration(microseconds: 16667);
      const fast = Duration(microseconds: 8333);
      clock.forward();
      await tester.pump();
      await tester.pump(fast);
      for (var i = 0; i < 8; i++) {
        await tester.pump(slow);
      }
      final before = clock.value;
      await tester.pump(slow * 2);
      final dropped = clock.value;
      for (var i = 0; i < 8; i++) {
        await tester.pump(slow);
      }
      final recovered = clock.value;
      await tester.pump(fast);
      final resumed = clock.value;
      await tester.pump(fast * 2);
      final missedFastFrame = clock.value;
      clock.dispose();
      expect(dropped - before, closeTo(.025, .0001));
      expect(recovered, near((fast + slow * 18).inMicroseconds / 1e6));
      expect(resumed - recovered, near(.008333));
      expect(missedFastFrame - resumed, closeTo(.0125, .0001));
    });

    testWidgets('a slower steady rate and resuming do not build up delay', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final clock = AnimationController(
        vsync: SteadyStartTicks(tester, smoothGaps: true),
        duration: const Duration(seconds: 1),
      );
      clock.forward();
      await tester.pump();
      await onTime(tester, 10);
      expect(clock.value, near(.16));
      await tester.pump(const Duration(milliseconds: 8));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      expect(clock.value, inInclusiveRange(.464 - 1e-6, .488));
      await tester.pump(const Duration(milliseconds: 200));
      expect(clock.value, near(.688));
      clock.dispose();
    });

    testWidgets('returning to an early close retires it on the first frame', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      for (final smooth in [false, true]) {
        final clock = AnimationController(
          vsync: SteadyStartTicks(tester, smoothGaps: smooth),
          duration: const Duration(seconds: 1),
        );
        try {
          clock.reverse(from: 1);
          await tester.pump();
          await tester.pump(const Duration(microseconds: 8333));
          expect(clock.value, near(1 - .008333));
          final lifecycle = tester.binding.handleAppLifecycleStateChanged;
          lifecycle(AppLifecycleState.inactive);
          lifecycle(AppLifecycleState.hidden);
          lifecycle(AppLifecycleState.paused);
          lifecycle(AppLifecycleState.hidden);
          lifecycle(AppLifecycleState.inactive);
          lifecycle(AppLifecycleState.resumed);
          await tester.pump(const Duration(seconds: 2));
          expect(clock.isDismissed, isTrue);
          // Returning must not remove the cold-start guard from a new run.
          clock.forward();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(clock.value, near(.008333));
        } finally {
          clock.dispose();
        }
      }
    });

    testWidgets('losing focus without hiding keeps the cold frame guard', (
      tester,
    ) async {
      final clock = run(tester)..forward();
      await tester.pump();
      await onTime(tester, 1);
      final lifecycle = tester.binding.handleAppLifecycleStateChanged;
      lifecycle(AppLifecycleState.inactive);
      lifecycle(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 200));
      expect(clock.value, near(.016 + frame));
      clock.dispose();
    });

    testWidgets('each run counts from its own start', (tester) async {
      final controller = run(tester)..forward();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await onTime(tester, 10);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(controller.isCompleted, isTrue);
      controller.reverse();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, near(1 - frame));
      await onTime(tester, 1);
      expect(controller.value, near(1 - frame - 0.016));
      controller.dispose();
    });

    testWidgets('reversing during a frame starts a fresh clock', (
      tester,
    ) async {
      final controller = run(tester)..forward(from: 0.5);
      await tester.pump();
      tester.binding.scheduleFrameCallback((_) => controller.reverse());
      await onTime(tester, 1);
      final turn = controller.value;
      // A ticker started inside a frame can begin with a nonzero elapsed
      // time, even one larger than the whole previous run.
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.value, near(turn - frame));
      controller.dispose();
    });

    testWidgets('a value set by hand is not a late frame', (tester) async {
      final controller = run(tester);
      controller.value = 0.4;
      expect(controller.value, 0.4);
      controller.forward();
      await tester.pump();
      await onTime(tester, 1);
      expect(controller.value, near(0.416));
      controller.dispose();
    });

    AnimationController heldRun(WidgetTester tester, bool Function() held) =>
        AnimationController(
          vsync: SteadyStartTicks(tester, held: held),
          duration: const Duration(seconds: 1),
        );

    testWidgets('a held run stays at its start, then plays whole', (
      tester,
    ) async {
      var held = true;
      final controller = heldRun(tester, () => held)..forward();
      await tester.pump();
      await onTime(tester, 5);
      expect(controller.value, 0);
      held = false;
      await onTime(tester, 1);
      expect(controller.value, near(0.016));
      await onTime(tester, 10);
      expect(controller.value, near(0.176));
      controller.dispose();
    });

    for (final hz in [60, 120]) {
      testWidgets('a held opening remembers its cadence at $hz Hz', (
        tester,
      ) async {
        tester.view.display.refreshRate = hz.toDouble();
        addTearDown(tester.view.display.resetRefreshRate);
        final frame = SteadyStartTicks.frameForRate(hz.toDouble());
        var held = true;
        final clock = AnimationController(
          vsync: SteadyStartTicks(tester, held: () => held, smoothGaps: true),
          duration: const Duration(seconds: 1),
        )..forward();
        await tester.pump();
        await tester.pump(frame);
        expect(clock.value, 0);
        held = false;
        // The cover became ready during a missed tick. The first step of
        // the spring should still be visible.
        await tester.pump(frame * 2);
        final micros = frame.inMicroseconds;
        expect(clock.value, near(micros / 1e6));
        for (var i = 0; i < 4; i++) {
          await tester.pump(frame);
        }
        expect(clock.value, near(5 * micros / 1e6));
        // A slow display throughout the hold is not a missed tick.
        held = true;
        clock.forward(from: 0);
        await tester.pump();
        await tester.pump(frame * 2);
        held = false;
        await tester.pump(frame * 2);
        expect(clock.value, near(2 * micros / 1e6));
        clock.dispose();
      });
    }

    testWidgets('a hold ends at its limit', (tester) async {
      final controller = heldRun(tester, () => true)..forward();
      await tester.pump();
      await onTime(tester, 12);
      expect(controller.value, 0);
      // The thirteenth frame is past the limit.
      await onTime(tester, 1);
      expect(controller.value, near(0.016));
      controller.dispose();
    });

    testWidgets('a run that has moved is not held', (tester) async {
      var held = false;
      final controller = heldRun(tester, () => held)..forward();
      await tester.pump();
      await onTime(tester, 5);
      held = true;
      await onTime(tester, 1);
      expect(controller.value, near(0.096));
      controller.dispose();
    });

    testWidgets('a route holds its entrance for a page that asks', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Home')),
        ),
      );
      final ready = Completer<void>();
      final route = SteadyPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Album')),
      );
      navigator.currentState!.push(route);
      await tester.pump();
      route.holdStart(ready.future);
      await onTime(tester, 5);
      expect(route.animation!.value, 0);
      ready.complete();
      await onTime(tester, 2);
      expect(route.animation!.value, greaterThan(0));
      // Asked again on its way in, it keeps going.
      final moving = route.animation!.value;
      route.holdStart(Completer<void>().future);
      await onTime(tester, 2);
      expect(route.animation!.value, greaterThan(moving));
      await tester.pumpAndSettle();
      expect(find.text('Album'), findsOneWidget);
    });
  });

  group('Animation speed', () {
    tearDown(() => MotionPace.speed = 1);

    test('leaves the designed motion alone at normal speed', () {
      final designed = MornyeMotion.standard;
      expect(MornyeMotion.standard, same(designed));
      expect(
        MotionPace.duration(const Duration(milliseconds: 300)),
        const Duration(milliseconds: 300),
      );
      expect(MornyeMotion.standardSpring, same(MornyeMotion.standardSpring));
    });

    test('shortens and lengthens the presets, keeping their curves', () {
      final designed = MornyeMotion.standard;
      final page = AppMotion.materialPage;
      MotionPace.speed = 2;
      expect(MornyeMotion.standard.duration, designed.duration * 0.5);
      expect(MornyeMotion.standard.curve, same(designed.curve));
      expect(AppMotion.materialPage.duration, page.duration * 0.5);
      MotionPace.speed = 0.5;
      expect(MornyeMotion.standard.duration, designed.duration * 2);
      for (final invalid in [0.0, -1.0, double.nan, double.infinity]) {
        MotionPace.speed = invalid;
        expect(MornyeMotion.standard, same(designed));
      }
    });

    test('a paced spring is the designed spring on a faster clock', () {
      final designed = MornyeMotion.snappySpring;
      MotionPace.speed = 2;
      final paced = MornyeMotion.snappySpring;
      final a = SpringSimulation(designed, 0, 1, 0);
      final b = SpringSimulation(paced, 0, 1, 0);
      for (final t in [0.05, 0.1, 0.2, 0.35, 0.6]) {
        expect(b.x(t / 2), closeTo(a.x(t), 1e-9));
      }
    });

    testWidgets('Material and Mornye sites follow it; reduced motion does '
        'not', (tester) async {
      final themes = [AppTheme.light(), MornyeTheme.build(Brightness.light)];
      for (final theme in themes) {
        final designed = await resolve(tester, theme: theme);
        MotionPace.speed = 2;
        final fast = await resolve(tester, theme: theme);
        expect(fast.duration, designed.duration * 0.5);
        expect(fast.curve, same(designed.curve));
        final reduced = await resolve(tester, theme: theme, reduceMotion: true);
        expect(reduced.duration, const Duration(milliseconds: 250));
        MotionPace.speed = 1;
      }
    });
  });

  testWidgets('Mornye uses its own spring where the site animates', (
    tester,
  ) async {
    final theme = MornyeTheme.build(Brightness.light);
    expect(await resolve(tester, theme: theme), same(MornyeMotion.standard));

    // A site that does not move outside Material stays still.
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    expect(await resolve(tester, theme: theme, fallback: still), same(still));

    // A site may name its own Mornye motion.
    expect(
      await resolve(tester, theme: theme, mornye: MornyeMotion.snappy),
      same(MornyeMotion.snappy),
    );
    expect(
      await resolve(
        tester,
        theme: AppTheme.light(),
        mornye: MornyeMotion.snappy,
      ),
      isNot(same(MornyeMotion.snappy)),
    );
  });

  testWidgets(
    'surfaceEntrance uses style springs, leaving curves, MotionPace and Reduce Motion',
    (tester) async {
      addTearDown(() => MotionPace.speed = 1);
      Future<AnimationStyle?> readStyle(
        ThemeData theme, {
        bool reduceMotion = false,
      }) async {
        AnimationStyle? style;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduceMotion),
              child: Builder(
                builder: (context) {
                  style = AppMotion.surfaceEntrance(context);
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return style;
      }

      final mornyeStyle = await readStyle(MornyeTheme.build(Brightness.light));
      expect(mornyeStyle, isNotNull);
      expect(mornyeStyle!.duration, MornyeMotion.slow.duration);
      expect(mornyeStyle.curve, MornyeMotion.slow.curve);
      expect(mornyeStyle.reverseDuration, MornyeMotion.fast.duration);
      expect(mornyeStyle.reverseCurve, same(MornyeMotion.fastLeaving));
      expect(
        mornyeStyle.reverseCurve!.transform(0.75),
        closeTo(MornyeMotion.fast.leaving.transform(0.75), 1e-9),
      );

      final materialStyle = await readStyle(AppTheme.light());
      expect(materialStyle, isNotNull);
      expect(materialStyle!.curve, isA<SpringCurve>());
      expect(materialStyle.reverseCurve, isNotNull);
      // Reversing must move fastest-first rather than holding near open.
      expect(materialStyle.reverseCurve!.transform(0.75), lessThan(0.6));

      MotionPace.speed = 2;
      final fastMornye = await readStyle(MornyeTheme.build(Brightness.light));
      expect(fastMornye!.duration, mornyeStyle.duration! * 0.5);
      expect(fastMornye.reverseDuration, mornyeStyle.reverseDuration! * 0.5);
      MotionPace.speed = 1;

      for (final theme in [
        AppTheme.light(),
        MornyeTheme.build(Brightness.light),
      ]) {
        final reduced = await readStyle(theme, reduceMotion: true);
        expect(reduced, AnimationStyle.noAnimation);
      }
    },
  );
}
