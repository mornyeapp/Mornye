import 'dart:math' as math;
import 'dart:ui' show GestureSettings;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/swipe_progress_haptic.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/fixed_settings.dart';

void main() {
  const hapticsChannel = MethodChannel('com.zarz.mornye/haptics');
  late List<bool> queued;

  /// Intensities sent to the native pulse channel.
  late List<double> haptics;

  /// The usage each pulse asked for; null means media.
  late List<Object?> usages;

  /// Whether a pulse at or above the commit strength was sent.
  bool committedPulse() =>
      haptics.any((value) => value >= SwipeProgressHaptic.commitIntensity);

  setUp(() {
    queued = [];
    haptics = [];
    usages = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hapticsChannel, (call) async {
          if (call.method == 'pulse') {
            final arguments = call.arguments as Map;
            haptics.add(arguments['intensity'] as double);
            usages.add(arguments['usage']);
          }
          return null;
        });
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugAndroidTvOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hapticsChannel, null);
  });

  /// A song row whose swipe goes through the app's availability rule.
  Widget row(int index, {bool selecting = false}) => Consumer(
    builder: (context, ref, _) => TrackCard(
      leading: const SizedBox.square(dimension: 40),
      title: 'Song $index',
      isSelectionMode: selecting,
      onTap: () {},
      queueSwipe: queueSwipeEnabled(ref)
          ? QueueSwipeActions(({required playNext}) async {
              queued.add(playNext);
              return true;
            })
          : null,
    ),
  );

  Future<void> pumpList(
    WidgetTester tester, {
    bool enabled = true,
    bool mornye = false,
    bool selecting = false,
    TextDirection direction = TextDirection.ltr,
    Widget Function(Widget list)? wrap,
    int count = 30,
    double interfaceSize = 1,
  }) async {
    final list = ListView(
      children: [for (var i = 0; i < count; i++) row(i, selecting: selecting)],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(AppSettings(swipeToQueue: enabled)),
          ),
          playerUiEnabledProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // The app's messenger: a new confirmation replaces the last one.
          builder: (_, child) => interfaceSize == 1
              ? AppScaffoldMessenger(child: child!)
              : AdaptiveUiScaler(
                  userScale: interfaceSize,
                  child: AppScaffoldMessenger(child: child!),
                ),
          home: Directionality(
            textDirection: direction,
            child: Scaffold(body: wrap == null ? list : wrap(list)),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder song(int index) => find.text('Song $index');

  /// A slow drag, so its release is not a fling.
  Future<void> slowDrag(WidgetTester tester, Finder finder, Offset by) async {
    await tester.timedDrag(finder, by, const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  group('direction', () {
    testWidgets('toward the end plays next, toward the start queues last', (
      tester,
    ) async {
      await pumpList(tester);
      await slowDrag(tester, song(0), const Offset(220, 0));
      expect(queued, [true]);
      expect(find.text('Playing next'), findsOneWidget);

      await slowDrag(tester, song(1), const Offset(-220, 0));
      expect(queued, [true, false]);
      expect(find.text('Added to queue'), findsOneWidget);
    });

    testWidgets('right-to-left layouts swap the directions', (tester) async {
      await pumpList(tester, direction: TextDirection.rtl);
      await slowDrag(tester, song(0), const Offset(220, 0));
      await slowDrag(tester, song(1), const Offset(-220, 0));
      expect(queued, [false, true]);
    });

    testWidgets('Mornye rows take the same directions', (tester) async {
      await pumpList(tester, mornye: true);
      await slowDrag(tester, song(0), const Offset(220, 0));
      await slowDrag(tester, song(1), const Offset(-220, 0));
      expect(queued, [true, false]);
    });

    testWidgets('the row springs back and is never removed', (tester) async {
      await pumpList(tester);
      final rest = tester.getTopLeft(song(0));
      await slowDrag(tester, song(0), const Offset(220, 0));
      expect(song(0), findsOneWidget);
      expect(tester.getTopLeft(song(0)), rest);
    });
  });

  group('release', () {
    for (final mornye in [false, true]) {
      testWidgets('a flung row keeps the finger\'s speed before it returns '
          '(Mornye: $mornye)', (tester) async {
        await pumpList(tester, mornye: mornye);
        final rest = tester.getTopLeft(song(0)).dx;
        await tester.fling(song(0), const Offset(100, 0), 1500);
        await tester.pump();
        final released = tester.getTopLeft(song(0)).dx;
        // The touch slop is not part of the swipe.
        expect(released, greaterThan(rest + 70));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getTopLeft(song(0)).dx, greaterThan(released));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(song(0)).dx, rest);
        expect(queued, [true]);
      });

      testWidgets('a flick back toward rest never carries the row past it '
          '(Mornye: $mornye)', (tester) async {
        await pumpList(tester, mornye: mornye);
        final rest = tester.getTopLeft(song(0)).dx;
        final gesture = await tester.startGesture(tester.getCenter(song(0)));
        var time = Duration.zero;
        for (var i = 0; i < 10; i++) {
          time += const Duration(milliseconds: 16);
          await gesture.moveBy(const Offset(10, 0), timeStamp: time);
          await tester.pump(const Duration(milliseconds: 16));
        }
        // A pause, then a quick flick most of the way back.
        time += const Duration(milliseconds: 300);
        for (var i = 0; i < 5; i++) {
          time += const Duration(milliseconds: 6);
          await gesture.moveBy(const Offset(-10, 0), timeStamp: time);
        }
        await gesture.up(timeStamp: time);
        await tester.pump();
        expect(tester.getTopLeft(song(0)).dx, greaterThan(rest + 20));
        for (var frame = 0; frame < 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getTopLeft(song(0)).dx, greaterThanOrEqualTo(rest));
          expect(find.text('Add to queue'), findsNothing);
        }
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(song(0)).dx, rest);
        expect(queued, isEmpty);
      });
    }
  });

  group('threshold', () {
    for (final sign in [-1.0, 1.0]) {
      testWidgets('cancelling an armed pull ($sign) runs no action', (
        tester,
      ) async {
        await pumpList(tester);
        final at = tester.getTopLeft(song(0));
        final finger = await tester.startGesture(tester.getCenter(song(0)));
        await finger.moveBy(Offset(24 * sign, 0));
        await finger.moveBy(Offset(165 * sign, 0));
        await tester.pump();
        expect(committedPulse(), isTrue);
        await finger.cancel();
        await tester.pumpAndSettle();
        expect(queued, isEmpty);
        expect(tester.getTopLeft(song(0)), at);
        await slowDrag(tester, song(0), Offset(200 * sign, 0));
        expect(queued, [sign > 0]);
      });

      testWidgets('a returning row ($sign) stays under a second finger', (
        tester,
      ) async {
        await pumpList(tester);
        final start = tester.getCenter(song(0));
        final rest = tester.getTopLeft(song(0)).dx;
        double offset() => (tester.getTopLeft(song(0)).dx - rest) * sign;

        final first = await tester.startGesture(start);
        await first.moveBy(Offset(24 * sign, 0));
        await first.moveBy(Offset(260 * sign, 0));
        await tester.pump();
        await first.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expect(queued, [sign > 0]);
        haptics.clear();
        final again = await tester.startGesture(start);
        await again.moveBy(Offset(-24 * sign, 0));
        await tester.pump();
        final held = offset();
        expect(held, greaterThan(128));
        await again.moveBy(Offset(-2 * sign, 0));
        await tester.pump(const Duration(microseconds: 8333));
        expect(offset(), inInclusiveRange(held - 2, held));
        await again.up();
        await tester.pumpAndSettle();
        expect(offset(), closeTo(0, .001));
        expect(queued, [sign > 0]);
        expect(committedPulse(), isFalse);
      });

      testWidgets('a returning row ($sign) can be deliberately armed again', (
        tester,
      ) async {
        await pumpList(tester);
        final start = tester.getCenter(song(0));
        final first = await tester.startGesture(start);
        await first.moveBy(Offset(24 * sign, 0));
        await first.moveBy(Offset(260 * sign, 0));
        await tester.pump();
        await first.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        haptics.clear();
        final again = await tester.startGesture(start);
        await again.moveBy(Offset(-24 * sign, 0));
        await again.moveBy(Offset(-160 * sign, 0));
        await tester.pump();
        expect(committedPulse(), isFalse);
        await again.moveBy(Offset(100 * sign, 0));
        await tester.pump();
        await again.up();
        await tester.pumpAndSettle();
        expect(queued, [sign > 0, sign > 0]);
        expect(committedPulse(), isTrue);
      });
    }

    testWidgets('a short drag does nothing', (tester) async {
      await pumpList(tester);
      await slowDrag(tester, song(0), const Offset(100, 0));
      await slowDrag(tester, song(0), const Offset(-100, 0));
      expect(queued, isEmpty);
      // Soft ticks on the way at most; never the commit pulse.
      expect(committedPulse(), isFalse);
    });

    testWidgets('crossing pulses once and shows the action; coming back '
        'before letting go cancels', (tester) async {
      await pumpList(tester);
      final gesture = await tester.startGesture(tester.getCenter(song(0)));
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The ramp's ticks depend on the real clock's throttle; the commit
      // pulse comes last, once.
      expect(haptics.last, SwipeProgressHaptic.commitIntensity);
      // UI feedback: Android follows the touch feedback setting.
      expect(usages, everyElement('touch'));
      expect(
        haptics.where((value) => value >= SwipeProgressHaptic.commitIntensity),
        hasLength(1),
      );
      final count = haptics.length;
      expect(find.text('Play next'), findsOneWidget);
      for (var i = 0; i < 15; i++) {
        await gesture.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(queued, isEmpty);
      // Dragging back gives nothing.
      expect(haptics, hasLength(count));
    });

    testWidgets('a fling past half the threshold commits', (tester) async {
      await pumpList(tester);
      await tester.fling(song(0), const Offset(-100, 0), 1500);
      await tester.pumpAndSettle();
      expect(queued, [false]);
    });

    testWidgets('a short fling does not commit', (tester) async {
      await pumpList(tester);
      await tester.fling(song(0), const Offset(40, 0), 1500);
      await tester.pumpAndSettle();
      expect(queued, isEmpty);
    });
  });

  group('availability', () {
    testWidgets('the setting off leaves rows without the swipe', (
      tester,
    ) async {
      await pumpList(tester, enabled: false);
      await slowDrag(tester, song(0), const Offset(220, 0));
      expect(queued, isEmpty);
      expect(find.text('Playing next'), findsNothing);
    });

    testWidgets('desktop and Android TV leave rows without the swipe', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      await pumpList(tester);
      await slowDrag(tester, song(0), const Offset(220, 0));
      debugDesktopPlatformOverride = false;
      debugAndroidTvOverride = true;
      await pumpList(tester, count: 29);
      await slowDrag(tester, song(1), const Offset(220, 0));
      expect(queued, isEmpty);
    });

    testWidgets('selection mode turns the swipe off', (tester) async {
      await pumpList(tester, selecting: true);
      await slowDrag(tester, song(0), const Offset(220, 0));
      expect(queued, isEmpty);
    });

    testWidgets('a touch at the screen edge stays with the system', (
      tester,
    ) async {
      await pumpList(tester);
      final y = tester.getCenter(song(0)).dy;
      await tester.timedDragFrom(
        Offset(8, y),
        const Offset(300, 0),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(queued, isEmpty);
    });

    for (final size in [0.8, 1.3]) {
      testWidgets(
        'the screen edge is found on screen at Interface size $size',
        (tester) async {
          tester.view.physicalSize = const Size(400, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await pumpList(tester, interfaceSize: size);
          final y = tester.getCenter(song(0)).dy;
          // 4 px from the right edge of the window stays with the system.
          await tester.timedDragFrom(
            Offset(396, y),
            const Offset(-250, 0),
            const Duration(milliseconds: 600),
          );
          await tester.pumpAndSettle();
          expect(queued, isEmpty);

          // 40 px in, the row takes the swipe toward its start.
          await tester.timedDragFrom(
            Offset(360, y),
            const Offset(-250, 0),
            const Duration(milliseconds: 600),
          );
          await tester.pumpAndSettle();
          expect(queued, [false]);
        },
      );
    }

    testWidgets('rows inside a page view leave the swipe to the pages', (
      tester,
    ) async {
      final controller = PageController();
      addTearDown(controller.dispose);
      await pumpList(
        tester,
        wrap: (list) => PageView(
          controller: controller,
          children: [list, const SizedBox.expand()],
        ),
      );
      await slowDrag(tester, song(0), const Offset(-500, 0));
      expect(queued, isEmpty);
      expect(controller.page, 1);
    });
  });

  group('a pager that shares the finger', () {
    /// An Android phone, whose drags begin after 8 logical pixels, with the
    /// songs on [songsPage] of three pages. The row commits at 100 and gives
    /// a pull to the page at 200.
    Future<PageController> pumpPages(
      WidgetTester tester, {
      int songsPage = 0,
      TextDirection direction = TextDirection.ltr,
      ValueNotifier<bool>? listed,
    }) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.gestureSettings = const GestureSettings(physicalTouchSlop: 8);
      addTearDown(tester.view.reset);
      final controller = PageController(initialPage: songsPage);
      addTearDown(controller.dispose);
      await pumpList(
        tester,
        direction: direction,
        wrap: (list) => QueueSwipePager(
          controller: controller,
          child: PageView(
            controller: controller,
            children: [
              for (var page = 0; page < 3; page++)
                if (page != songsPage)
                  const SizedBox.expand()
                else if (listed == null)
                  list
                else
                  ValueListenableBuilder(
                    valueListenable: listed,
                    builder: (_, shown, _) =>
                        shown ? list : const SizedBox.expand(),
                  ),
            ],
          ),
        ),
      );
      return controller;
    }

    for (final delay in [12, 600]) {
      testWidgets('a cancelled pull recovers the page after $delay ms', (
        tester,
      ) async {
        final pages = await pumpPages(tester, songsPage: 1);
        final finger = await tester.startGesture(tester.getCenter(song(0)));
        await finger.moveBy(const Offset(-14, 0));
        await finger.moveBy(const Offset(-210, 0));
        await tester.pump();
        await tester.pump(Duration(milliseconds: delay));
        if (delay == 600) expect(pages.page, greaterThan(1.5));
        await finger.cancel();
        await tester.pumpAndSettle();
        expect(queued, isEmpty);
        expect(pages.page, 1);
        await slowDrag(tester, song(0), const Offset(160, 0));
        expect(queued, [true]);
      });
    }

    testWidgets('a pull let go of runs the row\'s action', (tester) async {
      final pages = await pumpPages(tester, songsPage: 1);
      await slowDrag(tester, song(0), const Offset(-160, 0));
      expect(queued, [false]);
      await slowDrag(tester, song(1), const Offset(160, 0));
      expect(queued, [false, true]);
      // Let go in motion, yet slower than a flick.
      await tester.fling(song(2), const Offset(-150, 0), 750);
      await tester.pumpAndSettle();
      expect(queued, [false, true, false]);
      expect(pages.page, 1);
    });

    for (final (side, page) in [(-1.0, 2), (1.0, 0)]) {
      testWidgets('a pull that goes on turns to page $page', (tester) async {
        final pages = await pumpPages(tester, songsPage: 1);
        await slowDrag(tester, song(0), Offset(side * 260, 0));
        expect(pages.page, page);
        expect(queued, isEmpty);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('a flick turns to page $page, short or long', (tester) async {
        for (final (by, speed) in [(50.0, 800.0), (150.0, 1000.0)]) {
          final pages = await pumpPages(tester, songsPage: 1);
          await tester.fling(song(0), Offset(side * by, 0), speed);
          await tester.pumpAndSettle();
          expect(pages.page, page);
          expect(queued, isEmpty);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('right-to-left layouts turn the other way', (tester) async {
      final pages = await pumpPages(tester, direction: TextDirection.rtl);
      await slowDrag(tester, song(0), const Offset(260, 0));
      expect(pages.page, 1);
      expect(queued, isEmpty);
    });

    testWidgets('without a page that way every pull is the row\'s', (
      tester,
    ) async {
      final pages = await pumpPages(tester);
      await slowDrag(tester, song(0), const Offset(300, 0));
      await tester.fling(song(1), const Offset(150, 0), 2000);
      await tester.pumpAndSettle();
      expect(queued, [true, true]);
      expect(pages.page, 0);
    });

    testWidgets('a fast pull announces its action once the finger stops', (
      tester,
    ) async {
      final pages = await pumpPages(tester);
      final gesture = await tester.startGesture(tester.getCenter(song(0)));
      for (var i = 1; i <= 7; i++) {
        await gesture.moveBy(
          const Offset(-20, 0),
          timeStamp: Duration(milliseconds: 10 * i),
        );
      }
      expect(committedPulse(), isFalse);
      await tester.pump(const Duration(milliseconds: 60));
      expect(committedPulse(), isTrue);
      await gesture.up(timeStamp: const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(queued, [false]);
      expect(pages.page, 0);
    });

    testWidgets('a pull that comes back leaves the page and the queue', (
      tester,
    ) async {
      final pages = await pumpPages(tester);
      final gesture = await tester.startGesture(tester.getCenter(song(0)));
      for (final by in [-1, 1]) {
        for (var i = 0; i < 28; i++) {
          await gesture.moveBy(Offset(10.0 * by, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        if (by < 0) expect(pages.page, greaterThan(0.4));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pages.page, 0);
      expect(queued, isEmpty);
    });

    testWidgets('the song held moves on to the finger without a jump', (
      tester,
    ) async {
      final pages = await pumpPages(tester);
      final rest = tester.getTopLeft(song(0)).dx;
      final gesture = await tester.startGesture(tester.getCenter(song(0)));
      var last = rest;
      var longest = 0.0;
      Future<void> frame() async {
        await tester.pump(const Duration(milliseconds: 16));
        final now = tester.getTopLeft(song(0)).dx;
        expect(now, lessThan(last + 0.5));
        longest = math.max(longest, last - now);
        last = now;
      }

      // The first 10 are the touch slop.
      for (var i = 0; i < 22; i++) {
        await gesture.moveBy(const Offset(-10, 0));
        await frame();
      }
      expect(pages.page, greaterThan(0));
      for (var i = 0; i < 40; i++) {
        await frame();
      }
      expect(longest, lessThan(30));
      expect(last, closeTo(rest - 210, 1));
      expect(pages.page, closeTo(210 / 400, 0.01));
      expect(find.text('Add to queue'), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pages.page, 1);
    });

    testWidgets('a drag wider than tall is the row\'s, a taller one scrolls', (
      tester,
    ) async {
      final pages = await pumpPages(tester);
      await slowDrag(tester, song(3), const Offset(-160, -110));
      expect(queued, [false]);
      final before = tester.getTopLeft(song(3)).dy;
      await slowDrag(tester, song(3), const Offset(-110, -160));
      expect(tester.getTopLeft(song(3)).dy, lessThan(before - 100));
      expect(queued, [false]);
      expect(pages.page, 0);
    });

    testWidgets('a row that leaves under the finger lets the page settle', (
      tester,
    ) async {
      final listed = ValueNotifier(true);
      addTearDown(listed.dispose);
      final pages = await pumpPages(tester, listed: listed);
      final gesture = await tester.startGesture(tester.getCenter(song(0)));
      for (var i = 0; i < 23; i++) {
        await gesture.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(pages.page, greaterThan(0));
      listed.value = false;
      await tester.pumpAndSettle();
      expect(pages.page! % 1, 0);
      await gesture.up();
      expect(tester.takeException(), isNull);
    });
  });

  group('scrolling', () {
    testWidgets('only a row swiped sideways needs a spring controller', (
      tester,
    ) async {
      await pumpList(tester);
      final springs = find.descendant(
        of: find.byType(QueueSwipe),
        matching: find.byWidgetPredicate((widget) {
          if (widget is! RepaintingTranslation) return false;
          final animation = widget.distance;
          return animation is AnimationController &&
              animation.upperBound == double.infinity;
        }),
      );
      expect(find.byType(QueueSwipe), findsWidgets);
      expect(springs, findsNothing);
      await slowDrag(tester, song(4), const Offset(0, -120));
      expect(springs, findsNothing);
      final row = tester.element(song(4));
      await slowDrag(tester, song(4), const Offset(60, 0));
      expect(springs, findsOneWidget);
      expect(tester.element(song(4)), same(row));
      expect(queued, isEmpty);
    });

    testWidgets('a vertical drag scrolls the list', (tester) async {
      await pumpList(tester);
      final before = tester.getTopLeft(song(3)).dy;
      await slowDrag(tester, song(3), const Offset(0, -200));
      expect(tester.getTopLeft(song(3)).dy, lessThan(before - 150));
      expect(queued, isEmpty);
      expect(haptics, isEmpty);
    });

    testWidgets('a drag less than twice as wide as tall scrolls', (
      tester,
    ) async {
      await pumpList(tester);
      final before = tester.getTopLeft(song(3)).dy;
      // Wider than tall, so a plain horizontal drag would win the arena.
      await slowDrag(tester, song(3), const Offset(220, -150));
      expect(tester.getTopLeft(song(3)).dy, lessThan(before - 100));
      expect(queued, isEmpty);
    });
  });

  testWidgets('screen readers get both actions on the row', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpList(tester);
    final node = tester.getSemantics(song(0));
    final ids = node.getSemanticsData().customSemanticsActionIds ?? const [];
    final playNext = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Play next'),
    );
    final addToQueue = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Add to queue'),
    );
    expect(ids, containsAll([playNext, addToQueue]));

    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      addToQueue,
    );
    await tester.pumpAndSettle();
    expect(queued, [false]);
    semantics.dispose();
  });
}
