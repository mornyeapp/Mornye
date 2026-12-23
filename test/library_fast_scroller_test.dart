import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/library_fast_scroller.dart';

void main() {
  Widget host({
    required ScrollController controller,
    int itemCount = 400,
    bool mornye = false,
    double interfaceSize = 1,
  }) => MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.light) : null,
    // The default 800x600 test window would take a tablet's own scale.
    builder: interfaceSize == 1
        ? null
        : (context, child) =>
              AdaptiveUiScaler(userScale: interfaceSize, child: child!),
    home: Scaffold(
      body: LibraryFastScroller(
        labelAt: (fraction) =>
            String.fromCharCode(65 + (fraction * 25).round()),
        child: ListView.builder(
          controller: controller,
          itemExtent: 56,
          itemCount: itemCount,
          itemBuilder: (context, index) => Text('Row $index'),
        ),
      ),
    ),
  );

  Finder thumb() => find.byWidgetPredicate(
    (widget) =>
        widget is GestureDetector && widget.onVerticalDragUpdate != null,
  );

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    for (final mornye in [false, true]) {
      testWidgets('one computer scrollbar on $platform (mornye: $mornye)', (
        tester,
      ) async {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final nativeScrollbar = find.byWidgetPredicate(
          (widget) => widget is RawScrollbar,
        );
        await tester.pumpWidget(host(controller: controller, mornye: mornye));
        await tester.pumpAndSettle();
        controller.jumpTo(10);
        await tester.pump();
        expect(thumb(), findsOneWidget);
        expect(nativeScrollbar, findsNothing);
        final track = tester.getSize(find.byType(LibraryFastScroller)).height;
        expect(tester.getSize(thumb()).height, 48);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          host(controller: controller, itemCount: 20, mornye: mornye),
        );
        await tester.pumpAndSettle();
        expect(controller.position.maxScrollExtent, lessThan(1000));
        // A shorter list has the same bar, as long as the share in view.
        expect(thumb(), findsOneWidget);
        expect(nativeScrollbar, findsNothing);
        final extent = controller.position.maxScrollExtent;
        expect(extent, greaterThan(0));
        expect(
          tester.getSize(thumb()).height,
          closeTo(track * track / (track + extent), 1),
        );
        controller.jumpTo(100);
        await tester.pump();
        expect(controller.offset, 100);
        // Only the pointer brings it out.
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.descendant(
                  of: thumb(),
                  matching: find.byType(AnimatedOpacity),
                ),
              )
              .opacity,
          0,
        );
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant({platform}));
    }
  }

  testWidgets('dragging the thumb scrolls and names the section', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller));
    // The thumb appears once the list scrolls.
    controller.jumpTo(10);
    await tester.pump();
    expect(thumb(), findsOneWidget);

    final gesture = await tester.startGesture(tester.getCenter(thumb()));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 260));
    await tester.pump();
    expect(controller.offset, greaterThan(1000));
    expect(find.textContaining(RegExp(r'^[A-Z]$')), findsOneWidget);

    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    expect(controller.offset, controller.position.maxScrollExtent);
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining(RegExp(r'^[A-Z]$')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a burst of thumb moves updates the list once per frame', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller));
    controller.jumpTo(1000);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(thumb()));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    final start = controller.offset;
    var updates = 0;
    controller.addListener(() => updates++);

    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, 2));
    }
    await tester.pump();
    expect(controller.offset, closeTo(start + 12 * 16, 0.01));
    expect(updates, 1);

    // Reach the end, reverse by two pixels and release before the next frame.
    await gesture.moveBy(const Offset(0, 2000));
    await gesture.moveBy(const Offset(0, -2));
    await gesture.up();
    expect(controller.offset, controller.position.maxScrollExtent - 2 * 16);
    expect(updates, 2);
    // A subsequent jump to search must win over any queued thumb move.
    controller.jumpTo(0);
    await tester.pump(const Duration(seconds: 2));
    expect(controller.offset, 0);
    expect(updates, 3);
    expect(tester.takeException(), isNull);
  });

  for (final size in [0.8, 1.3]) {
    testWidgets('a quick sweep keeps the thumb with the finger at Interface '
        'size $size', (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(controller: controller, interfaceSize: size),
      );
      controller.jumpTo(10);
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(thumb()));
      var time = const Duration(milliseconds: 16);
      Future<void> sweep() async {
        time += const Duration(milliseconds: 1);
        await gesture.moveBy(const Offset(0, 40), timeStamp: time);
        await tester.pump();
      }

      // Past the slop and up to full speed, the thumb moves as the finger.
      for (var i = 0; i < 5; i++) {
        await sweep();
      }
      final from = tester.getCenter(thumb()).dy;
      for (var i = 0; i < 3; i++) {
        await sweep();
      }
      expect(tester.getCenter(thumb()).dy - from, closeTo(120, 1));
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('thumb follows the actual scroll position', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller));
    final track = tester.getSize(find.byType(LibraryFastScroller)).height;
    for (final fraction in [0.25, 0.5, 0.75, 1.0]) {
      controller.jumpTo(controller.position.maxScrollExtent * fraction);
      await tester.pump();
      expect(
        tester.getTopLeft(thumb()).dy,
        closeTo((track - 52) * fraction, 1),
      );
    }
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('scrolling moves the same drag control and its hit target', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller));
    controller.jumpTo(100);
    await tester.pumpAndSettle();
    final control = tester.widget<GestureDetector>(thumb());
    final start = tester.getCenter(thumb());

    for (final fraction in [0.25, 0.5, 0.75]) {
      controller.jumpTo(controller.position.maxScrollExtent * fraction);
      await tester.pump();
      expect(tester.widget<GestureDetector>(thumb()), same(control));
    }
    final moved = tester.getCenter(thumb());
    expect(moved.dy, greaterThan(start.dy + 100));
    final before = controller.offset;
    final gesture = await tester.startGesture(moved);
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 50));
    await tester.pump();
    expect(controller.offset, greaterThan(before));
    expect(find.byKey(const ValueKey('library-scroll-bubble')), findsOneWidget);
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('small drags stay precise with ten thousand songs', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller, itemCount: 10000));
    controller.jumpTo(1000);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(thumb()));
    await gesture.moveBy(
      const Offset(0, 20),
      timeStamp: const Duration(milliseconds: 16),
    );
    await tester.pump();
    final before = controller.offset;
    await gesture.moveBy(
      const Offset(0, 2),
      timeStamp: const Duration(milliseconds: 116),
    );
    await tester.pump();
    expect(controller.offset - before, inInclusiveRange(1, 64));
    final beforeNudge = controller.offset;
    await gesture.moveBy(
      const Offset(0, 2),
      timeStamp: const Duration(milliseconds: 117),
    );
    await tester.pump();
    expect(controller.offset - beforeNudge, inInclusiveRange(1, 64));
    // A deliberate quick sweep still reaches the end of the library.
    await gesture.moveBy(
      const Offset(0, 700),
      timeStamp: const Duration(milliseconds: 132),
    );
    await tester.pump();
    expect(controller.offset, controller.position.maxScrollExtent);
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a held RTL thumb moves the bubble until its label changes', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: LibraryFastScroller(
            labelAt: (fraction) => fraction < 0.5 ? 'A' : 'B',
            child: ListView.builder(
              controller: controller,
              itemExtent: 56,
              itemCount: 400,
              itemBuilder: (_, index) => Text('Row $index'),
            ),
          ),
        ),
      ),
    );
    final extent = controller.position.maxScrollExtent;
    controller.jumpTo(extent * 0.2);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(thumb()).dx, 0);
    final gesture = await tester.startGesture(tester.getCenter(thumb()));
    await gesture.moveBy(const Offset(0, 24));
    await tester.pumpAndSettle();
    final bubble = find.byKey(const ValueKey('library-scroll-bubble'));
    final label = tester.widget(bubble);
    final first = tester.getRect(bubble);
    expect(find.text('A'), findsOneWidget);
    expect(first.left, greaterThan(tester.getTopRight(thumb()).dx));

    controller.jumpTo(extent * 0.4);
    await tester.pump();
    expect(tester.getRect(bubble).top, greaterThan(first.top));
    expect(tester.widget(bubble), same(label));
    controller.jumpTo(extent * 0.6);
    await tester.pump();
    expect(find.text('B'), findsOneWidget);
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    expect(bubble, findsNothing);
  });

  testWidgets('new pages update the thumb without moving a held list', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller, itemCount: 80));
    controller.jumpTo(1000);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(thumb()));
    await gesture.moveBy(
      const Offset(0, 20),
      timeStamp: const Duration(milliseconds: 16),
    );
    await tester.pump();
    final before = controller.offset;
    await tester.pumpWidget(host(controller: controller, itemCount: 160));
    await tester.pump();
    expect(controller.offset, before);
    final track = tester.getSize(find.byType(LibraryFastScroller)).height;
    expect(
      tester.getTopLeft(thumb()).dy,
      closeTo((track - 52) * before / controller.position.maxScrollExtent, 1),
    );
    await gesture.moveBy(
      const Offset(0, 2),
      timeStamp: const Duration(milliseconds: 116),
    );
    await tester.pump();
    expect(controller.offset - before, inInclusiveRange(1, 64));
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
  });

  for (final mornye in [false, true]) {
    testWidgets('a computer\'s pointer at the edge shows the thumb, which '
        'grows under it (mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          home: Scaffold(
            body: LibraryFastScroller(
              labelAt: (_) => 'November 2026',
              child: ListView.builder(
                controller: controller,
                itemExtent: 56,
                itemCount: 400,
                itemBuilder: (context, index) => Text('Row $index'),
              ),
            ),
          ),
        ),
      );
      final (rest, grown) = mornye ? (6.0, 10.0) : (8.0, 12.0);
      await tester.pumpAndSettle();
      double shown() => tester
          .widget<AnimatedOpacity>(
            find.descendant(
              of: thumb(),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;
      double width() => tester
          .getSize(
            find.descendant(of: thumb(), matching: find.byType(DecoratedBox)),
          )
          .width;
      expect(shown(), 0);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(400, 300));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(795, 300));
      await tester.pumpAndSettle();
      expect(shown(), 1);
      expect(width(), rest);

      await mouse.moveTo(tester.getCenter(thumb()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        width(),
        inExclusiveRange(rest, grown),
        reason: 'it grows, not jumps',
      );
      await tester.pumpAndSettle();
      expect(width(), grown);

      // The thumb stays under the mouse however slowly it is dragged, with a
      // label no larger than a tooltip.
      final from = tester.getCenter(thumb());
      await mouse.down(from);
      await mouse.moveBy(
        const Offset(0, 20),
        timeStamp: const Duration(milliseconds: 16),
      );
      await tester.pump();
      final held = tester.getCenter(thumb()).dy;
      for (var i = 1; i <= 10; i++) {
        await mouse.moveBy(
          const Offset(0, 6),
          timeStamp: Duration(milliseconds: 16 + i * 100),
        );
        await tester.pump();
      }
      expect(tester.getCenter(thumb()).dy - held, closeTo(60, 1));
      final label = find.byKey(const ValueKey('library-scroll-bubble'));
      expect(tester.getSize(label).height, lessThan(40));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(label, findsNothing);

      // It stays while the pointer is near and goes once it leaves.
      await mouse.moveTo(const Offset(795, 300));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(width(), rest);
      expect(shown(), 1);
      await mouse.moveTo(const Offset(400, 300));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(shown(), 0);
    });
  }

  testWidgets('short lists show no thumb', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller, itemCount: 20));
    controller.jumpTo(10);
    await tester.pump();
    expect(thumb(), findsNothing);
  });

  testWidgets('scrolling keeps the thumb visible without per-frame timers', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller));
    var hideTimers = 0;
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.descendant(of: thumb(), matching: find.byType(AnimatedOpacity)),
        )
        .opacity;

    await runZoned(
      () async {
        final gesture = await tester.startGesture(const Offset(200, 450));
        for (var index = 0; index < 100; index++) {
          await gesture.moveBy(const Offset(0, -2));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(controller.offset, greaterThan(100));
        expect(opacity(), 1);
        expect(hideTimers, 0);

        await tester.pump(const Duration(seconds: 2));
        expect(opacity(), 1);
        await gesture.up();
        await tester.pump();
        expect(hideTimers, 1);
        expect(opacity(), 1);
        await tester.pump(const Duration(milliseconds: 1400));
        expect(opacity(), 1);
        await tester.pump(const Duration(milliseconds: 100));
        expect(opacity(), 0);
        await tester.pumpAndSettle();
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (duration == const Duration(milliseconds: 1500)) hideTimers++;
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('short lists allocate no thumb hide timers while scrolling', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller: controller, itemCount: 20));
    var hideTimers = 0;
    await runZoned(
      () async {
        for (var index = 1; index <= 30; index++) {
          controller.jumpTo(index * 10);
          await tester.pump();
        }
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (duration == const Duration(milliseconds: 1500)) hideTimers++;
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    expect(hideTimers, 0);
    expect(thumb(), findsNothing);
  });

  testWidgets('thumb and date bubble stay clear of the pinned Library header', (
    tester,
  ) async {
    final outer = ScrollController();
    addTearDown(outer.dispose);
    const bottomInset = 100.0;
    const topInset = 24.0;
    const headerExtent = kToolbarHeight + topInset;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(1.8),
            padding: const EdgeInsets.only(top: topInset),
            viewPadding: const EdgeInsets.only(top: topInset),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: NestedScrollView(
            controller: outer,
            headerSliverBuilder: (context, _) => [
              const SliverAppBar(
                pinned: true,
                expandedHeight: 200,
                title: Text('Library'),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
            body: LibraryFastScroller(
              topPadding: headerExtent,
              bottomPadding: bottomInset,
              labelAt: (_) => 'October 2026',
              child: ListView.builder(
                itemExtent: 56,
                itemCount: 400,
                itemBuilder: (_, index) => Text('Row $index'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final inner = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(LibraryFastScroller),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    outer.jumpTo(outer.position.maxScrollExtent);
    inner.jumpTo(1);
    await tester.pump();
    expect(tester.getTopLeft(thumb()).dy, greaterThanOrEqualTo(headerExtent));

    final gesture = await tester.startGesture(tester.getCenter(thumb()));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(seconds: 1));
    final bubble = find.byKey(const ValueKey('library-scroll-bubble'));
    expect(bubble, findsOneWidget);
    expect(
      tester.getTopLeft(bubble).dy,
      greaterThanOrEqualTo(headerExtent + 8),
    );
    inner.jumpTo(inner.maxScrollExtent);
    await tester.pump(const Duration(seconds: 1));
    final body = tester.getRect(find.byType(LibraryFastScroller));
    expect(
      tester.getBottomRight(bubble).dy,
      lessThanOrEqualTo(body.bottom - bottomInset - 8),
    );
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));

    // The expanding header shortens the track without replacing the control.
    inner.jumpTo(0);
    outer.jumpTo(96);
    await tester.pump();
    final control = tester.widget<GestureDetector>(thumb());
    final start = tester.getTopLeft(thumb()).dy;
    for (final offset in [64.0, 32.0, 0.0]) {
      outer.jumpTo(offset);
      await tester.pump();
      expect(tester.widget<GestureDetector>(thumb()), same(control));
      expect(tester.getTopLeft(thumb()).dy, closeTo(start + 96 - offset, 1));
    }
    // An expanded header already puts the body below it; no extra gap is needed.
    final expandedBody = tester.getRect(find.byType(LibraryFastScroller));
    expect(tester.getTopLeft(thumb()).dy, closeTo(expandedBody.top, 1));
    expect(tester.takeException(), isNull);
  });
}
